"""Measure the paired L solve in reversed full medium FT/240 runs."""
import argparse
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
BASE = "e410a282f2b68334af854ca17e3c8538f424fbd4"
MANIFEST = ROOT / "diagnostics/current-direct-ft.json"
AUDIT = ROOT / "diagnostics/ft-paired-upper-lookahead-integrated/reproduce/audit.py"
audit = runpy.run_path(str(AUDIT))
sha, read, save, toml, pin = (audit[k] for k in ("sha","read","save","toml","pinned_path"))
TRACE = ".toml.trajectory.tsv"
PLAN = (("index",0),("reference",1),("index",1),("index",2),("reference",2))


def inputs(check):
    assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip() == BASE
    subprocess.run(["git","diff","--exit-code",BASE,"--"],check=True)
    if check:
        subprocess.run([sys.executable,"-B",AUDIT],check=True)
        subprocess.run(["julia","--startup-file=no","-O1","-g0","--check-bounds=yes",SUITE/"fixtures.jl"],check=True)
    assert sha(SUITE/"kernel.jl") == "eefa8a5a9463d20c9d498763790d5ef71ce8237db0310f95815b08d836e485a7"
    current = read(MANIFEST)
    assert current["suite"] == "diagnostics/ft-paired-upper-lookahead-integrated"
    candidate = pin(current["medium_entrypoint"])
    model = ROOT / "diagnostics/medium-equality-sparsification/inputs/medium.mps"
    report = pin(current["evidence"]["medium_certificate"])
    ref = toml(report)
    assert sha(model) == ref["input_sha256"]
    trace = pin(current["evidence"]["medium_pivot_trace"])
    receipt = report.with_suffix(".started.json")
    files = (MANIFEST,AUDIT,model,candidate,report,trace,receipt,
             *(SUITE/n for n in ("run.py","worker.jl","candidate.jl","kernel.jl","fixtures.jl")))
    files += tuple(ROOT/"diagnostics"/p for p in (
        "ft-paired-upper-rotation-boundary-integrated/reproduce/fusion.jl",
        "ft-ftran-history-integrated/reproduce/paired.jl",
        "ft-ftran-history-integrated/reproduce/adaptive.jl",
        "ft-ftran-history-integrated/reproduce/stages.jl"))
    return ref,trace,receipt,{str(p.relative_to(ROOT)):sha(p) for p in files}


def validate(path,limit,ref,trace,arm):
    d = toml(path)
    for key in ("paired_upper_swap_boundary","paired_upper_output_fusion","paired_upper_singleton_suffix",
                "paired_upper_singleton_cache","paired_upper_single_diagonal_check"):
        assert d[key],key
    assert d["paired_rhs_layout"]["interleaved"]
    assert d["backend_fallbacks"] == d["mode_failures"] == 0
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert all(d["ast_body_checks"].values())
    assert d["input_sha256"] == ref["input_sha256"]
    expected = trace.read_bytes()
    if limit:
        assert d["status"] == "ITERATION_LIMIT" and d["iterations"] == limit
        assert d["core_options"] == dict(ref["core_options"],iteration_limit=str(limit))
        old_limit = f', {ref["core_options"]["iteration_limit"]}, '
        assert d["numerical_options"] == ref["numerical_options"].replace(old_limit,f", {limit}, ",1)
        lines = expected.splitlines(keepends=True)
        expected = b"".join([lines[0],*(line for line in lines[1:] if int(line.split()[0]) <= limit)])
    else:
        audit["compare"](d,ref,audit["NUMERICAL_KEYS"] + ("btran_alarm_refactorizations",))
        assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
        assert audit["monitor"](d) == audit["monitor"](ref)
    actual = path.with_suffix(TRACE)
    assert actual.read_bytes() == expected
    assert d["fill_feasibility_trace"]["records"] == len(expected.splitlines())-1
    assert d["paired_upper_direct_tail"] and d["architecture"] == ref["architecture"] == "aarch64"
    assert d["julia"] == ref["julia"] and d["blas"] == ref["blas"]
    assert d["paired_upper_lookahead"] and d["lower_proof_version"] == "arrays"
    assert all(d["lower_proof_source_checks"].values())
    t = d["paired_lower_full"]
    assert t["arm"] == arm and 0 < t["lower_ns"] < d["seconds"]*1e9
    assert t["valid"] == t["calls"] > 0 and t["fallbacks"] == 0
    assert t["follow_ns"] > 0
    if arm == "index":
        assert 0 < t["build_ns"] <= t["maintenance_ns"] < t["lower_ns"]
        assert 0 < t["builds"] <= t["calls"] and 0 <= t["visits"] <= t["terms"]
    else:
        assert t["builds"] == t["build_ns"] == t["maintenance_ns"] == 0
        assert t["visits"] == t["calls"]*343462
    if limit:
        assert t["checks"] == t["calls"]
    else:
        assert t["checks"] == 0 and t["calls"] == ref["paired_upper_lookahead_full"]["calls"]
        assert t["terms"] == 204981103
        assert d["adaptive_spans"] == ref["adaptive_spans"]
    keys = ("iterations","refactorizations","status","seconds","warmup_seconds","compile_seconds",
            "gc_seconds","allocated_bytes","allocations","peak_rss_bytes","objective_bits","primal_sha256")
    return dict(**{k:d[k] for k in keys if k in d},timing=t,
                records=d["fill_feasibility_trace"]["records"],report_sha256=sha(path),trace_sha256=sha(actual),
                lower=t["lower_ns"]/1e9,follow=t["follow_ns"]/1e9,
                maintenance=t["maintenance_ns"]/1e9,build=t["build_ns"]/1e9,
                lookup=(t["maintenance_ns"]-t["build_ns"])/1e9,
                solve=(t["lower_ns"]-t["maintenance_ns"])/1e9,
                combined=(t["lower_ns"]+t["follow_ns"])/1e9)


def run(arm,repeat,verify,ref,trace,receipt,sources):
    limit = 960 if repeat==0 else 0
    out = SUITE/"results"
    out.mkdir(exist_ok=True)
    report = out/f"medium-{arm}-{repeat}.toml"
    start,stop = (report.with_suffix(s) for s in (".started.json",".process.json"))
    old = read(receipt)
    old_root = str(Path(old["cmd"][9]).parents[2]) + "/"

    def relocate(value):
        return value.replace(old_root,str(ROOT)+"/")

    cmd = [relocate(v) for v in old["cmd"]]
    cmd[9],cmd[-2],cmd[-1] = str(SUITE/"worker.jl"),str(report),str(repeat or 1)
    assert cmd[:3] == ["taskset","-c","2"]
    settings = {k:relocate(v) for k,v in old["settings"].items() if not k.startswith("FT_LOOKAHEAD_")}
    assert settings["FT_REFACTOR_INTERVAL"] == "240" and settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
    settings.update(FT_LOWER_LIMIT=str(limit),FT_LOWER_ARM=arm)
    metadata = dict(head=BASE,sources=sources,cmd=cmd,settings=settings)
    if not verify and not stop.exists():
        assert not start.exists()
        assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip() == BASE
        subprocess.run(["git","diff","--exit-code",BASE,"--"],check=True)
        started = time.time()
        save(start,dict(metadata,started=started))
        env = {k:v for k,v in os.environ.items() if not k.startswith("FT_")} | settings
        print("START",arm,repeat,limit,flush=True)
        with report.with_suffix(".log").open("x") as log:
            process = subprocess.run(cmd,env=env,stdout=log,stderr=subprocess.STDOUT)
        save(stop,dict(returncode=process.returncode,wall_seconds=time.time()-started,ended=time.time()))
        process.check_returncode()
    observed = read(start)
    assert all(observed[k] == v for k,v in metadata.items())
    assert read(stop)["returncode"] == 0 and all(sha(ROOT/p) == h for p,h in sources.items())
    summary = validate(report,limit,ref,trace,arm)
    if not verify:
        save(report.with_suffix(".validated.json"),summary)
    else:
        assert read(report.with_suffix(".validated.json")) == summary
    print("VERIFIED",arm,repeat,summary["iterations"],"pivots",summary["lower"],summary["maintenance"],summary["seconds"],flush=True)
    return summary,observed["started"],read(stop)["ended"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify",action="store_true")
    args = parser.parse_args()
    inputs_checked = inputs(not args.verify)
    results = {}
    last = 0
    for arm,repeat in PLAN:
        row,start,end = run(arm,repeat,args.verify,*inputs_checked)
        assert last < start < end
        last = end
        if repeat:
            results.setdefault(str(repeat),{})[arm] = row
    for runs in results.values():
        r,c = runs["reference"],runs["index"]
        runs["changes"] = {k:dict(seconds=c[k]-r[k],percent=100*(c[k]/r[k]-1))
                           for k in ("solve","lower","follow","combined","seconds")}
    assert results["1"]["index"]["timing"]["visits"] == results["2"]["index"]["timing"]["visits"]
    output = SUITE/"results"/"summary.json"
    if args.verify:
        assert read(output) == results
    else:
        save(output,results)
    print("VERIFIED both pairs",flush=True)


if __name__ == "__main__":
    main()
