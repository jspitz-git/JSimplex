"""Measure the paired FTRAN input preparation in reversed full medium FT/240 runs."""
import argparse
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
BASE = "3ebc46b89d675657f115573514fb17c255b68263"
MANIFEST = ROOT / "diagnostics/current-direct-ft.json"
AUDIT = ROOT / "diagnostics/ft-paired-rhs-fixed-integrated/reproduce/audit.py"
audit = runpy.run_path(str(AUDIT))
sha, read, save, toml, pin = (audit[k] for k in ("sha","read","save","toml","pinned_path"))
TRACE = ".toml.trajectory.tsv"
PLAN = (("post_guard",0),("reference",1),("post_guard",1),("post_guard",2),("reference",2))


def inputs(check):
    assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip() == BASE
    subprocess.run(["git","diff","--exit-code",BASE,"--"],check=True)
    if check:
        subprocess.run([sys.executable,"-B",ROOT/"diagnostics/ft-paired-rhs-fixed-next-screen/verify.py"],check=True)
        for arm,mode in [("post_guard","0"),("reference","0"),("post_guard","1")]:
            env = {k:v for k,v in os.environ.items() if not k.startswith("FT_")}
            env.update(FT_ADAPT_AUDIT=mode, FT_RHS_ARM=arm)
            log = SUITE/"results"/f"fixtures-{arm}-{mode}.log"
            log.parent.mkdir(exist_ok=True)
            with log.open("w") as file:
                subprocess.run(["julia","--startup-file=no","-O1","-g0","--check-bounds=yes",SUITE/"fixtures.jl"],
                               env=env,check=True,stdout=file,stderr=subprocess.STDOUT)
            print("Checked",arm,mode,flush=True)
    screened = ROOT/"diagnostics/ft-paired-rhs-fixed-next-screen/kernel.jl"
    assert sha(screened) == "c4a158b104192502ae1a560d163d78cfebc1b305d05776aff112f7f3c764d46f"
    assert (SUITE/"kernel.jl").read_bytes() == screened.read_bytes()
    current = read(MANIFEST)
    assert current["suite"] == "diagnostics/ft-paired-rhs-fixed-integrated"
    for name in ("sources","references"):
        for path, digest in read(ROOT/current["suite"]/(name+".json")).items():
            assert sha(ROOT/path) == digest, path
    candidate = pin(current["medium_entrypoint"])
    for item in list(current["source_manifests"].values()) + current["candidate_definition"]:
        pin(item)
    model = ROOT / "diagnostics/medium-equality-sparsification/inputs/medium.mps"
    report = pin(current["evidence"]["medium_certificate"])
    ref = toml(report)
    assert sha(model) == ref["input_sha256"]
    assert ref["status"] == "OPTIMAL" and ref["original_primal_feasible"] and ref["original_certificate_last"]
    assert ref["core_options"]["refactorization_interval"] == "240"
    assert ref["core_options"]["pricing"] == ":steepest_edge"
    trace = pin(current["evidence"]["medium_pivot_trace"])
    receipt = report.with_suffix(".started.json")
    files = (MANIFEST,AUDIT,model,candidate,report,trace,receipt,
             *(SUITE/n for n in ("run.py","worker.jl","timing.jl","kernel.jl","fixtures.jl")))
    files += tuple(ROOT/"diagnostics"/p for p in (
        "ft-paired-rhs-fixed-integrated/reproduce/loader.jl",
        "ft-paired-rhs-fixed-integrated/reproduce/fixed.jl",
        "ft-paired-rhs-integrated/reproduce/loader.jl",
        "ft-paired-rhs-integrated/reproduce/rhs.jl",
        "ft-paired-upper-rotation-boundary-integrated/reproduce/fusion.jl",
        "ft-ftran-history-integrated/reproduce/paired.jl",
        "ft-ftran-history-integrated/reproduce/adaptive.jl",
        "ft-ftran-history-integrated/reproduce/stages.jl"))
    return ref,trace,receipt,{str(p.relative_to(ROOT)):sha(p) for p in files[:7]+files[12:]+(screened,)} | {
        "suite:"+p.name:sha(p) for p in files[7:12]}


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
    assert d["paired_lower_index"] and d["paired_lower_checks"] == 0
    assert d["paired_rhs_bits"] and d["paired_rhs_checks"] == 0
    assert d["paired_rhs_simd"] and d["paired_rhs_simd_checks"] == 0
    assert d["paired_rhs_fixed"] and d["paired_rhs_fixed_checks"]==0
    t = d["rhs_time"]
    assert t["arm"] == arm and 0 < t["total_ns"] < d["seconds"]*1e9
    assert t["calls"] > 0 and t["rows"] == t["calls"]*343462
    assert t["divides"] == 0
    if arm=="post_guard":
        assert 0 < t["applied"] < t["calls"]
    else:
        assert t["applied"] == 0
    assert t["width"] == 24000 and sum(t["window_ns"]) == t["total_ns"]
    if limit:
        assert t["checks"] == t["calls"] == limit
    else:
        assert t["checks"] == 0 and t["calls"] == ref["rhs_time"]["calls"]
        assert d["adaptive_spans"] == ref["adaptive_spans"]
        assert all(x>0 for x in t["window_ns"])
    keys = ("iterations","refactorizations","status","seconds","warmup_seconds","compile_seconds",
            "gc_seconds","allocated_bytes","allocations","peak_rss_bytes","objective_bits","primal_sha256")
    return dict(**{k:d[k] for k in keys if k in d},timing=t,
                records=d["fill_feasibility_trace"]["records"],report_sha256=sha(path),trace_sha256=sha(actual),
                preparation=t["total_ns"]/1e9,us_per_pair=t["total_ns"]/1e3/t["calls"],
                rest=d["seconds"]-t["total_ns"]/1e9)


def run(arm,repeat,verify,ref,trace,receipt,sources):
    limit = 960 if repeat==0 else 0
    out = SUITE/"results"
    out.mkdir(exist_ok=True)
    report = out/f"medium-{arm}-{repeat}.toml"
    start,stop = (report.with_suffix(s) for s in (".started.json",".process.json"))
    old = read(receipt)
    old_root = str(Path(old["cmd"][8].split("=",1)[1]).parents[2]) + "/"

    def relocate(value):
        return value.replace(old_root,str(ROOT)+"/")

    cmd = [relocate(v) for v in old["cmd"]]
    cmd[9],cmd[-2],cmd[-1] = str(SUITE/"worker.jl"),str(report),str(repeat or 1)
    assert cmd[8] == "--project="+str(ROOT/read(MANIFEST)["working_project"])
    assert cmd[:3] == ["taskset","-c","2"]
    settings = {k:relocate(v) for k,v in old["settings"].items() if not k.startswith("FT_RHS_")}
    assert settings["FT_REFACTOR_INTERVAL"] == "240" and settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
    settings.update(FT_RHS_LIMIT=str(limit),FT_RHS_ARM=arm)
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
    prior_suite = str(Path(observed["cmd"][9]).parent)+"/"
    prior_root = str(Path(observed["cmd"][8].split("=",1)[1]).parents[2])+"/"
    def local(value):
        if value.startswith(prior_suite):
            return str(SUITE)+"/"+value[len(prior_suite):]
        return value.replace(prior_root,str(ROOT)+"/")
    assert [local(x) for x in observed["cmd"]] == cmd
    assert {k:local(v) for k,v in observed["settings"].items()} == settings
    assert observed["head"] == BASE and observed["sources"] == sources
    assert read(stop)["returncode"] == 0 and all(sha(SUITE/p[6:] if p.startswith("suite:") else ROOT/p) == h for p,h in sources.items())
    summary = validate(report,limit,ref,trace,arm)
    assert 0 < summary["seconds"] <= read(stop)["wall_seconds"]
    if not verify:
        save(report.with_suffix(".validated.json"),summary)
    else:
        assert read(report.with_suffix(".validated.json")) == summary
    print("VERIFIED",arm,repeat,summary["iterations"],"pivots",summary["preparation"],summary["seconds"],flush=True)
    return summary,observed["started"],read(stop)["ended"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify",action="store_true")
    parser.add_argument("--prechecked",action="store_true")
    args = parser.parse_args()
    inputs_checked = inputs(not (args.verify or args.prechecked))
    results = {}
    last = 0
    for arm,repeat in PLAN:
        row,start,end = run(arm,repeat,args.verify,*inputs_checked)
        assert last < start < end
        last = end
        if repeat:
            results.setdefault(str(repeat),{})[arm] = row
    for runs in results.values():
        r,c = runs["reference"],runs["post_guard"]
        runs["changes"] = {k:dict(seconds=c[k]-r[k],percent=100*(c[k]/r[k]-1))
                           for k in ("preparation","rest","seconds")}
    assert results["1"]["post_guard"]["timing"]["calls"] == results["2"]["post_guard"]["timing"]["calls"]
    assert len({row["timing"]["divides"] for pair in results.values()
                for key,row in pair.items() if key!="changes"}) == 1
    assert results["1"]["post_guard"]["timing"]["applied"] == results["2"]["post_guard"]["timing"]["applied"]
    output = SUITE/"results"/"summary.json"
    if args.verify:
        assert read(output) == results
    else:
        save(output,results)
    print("VERIFIED both pairs",flush=True)


if __name__ == "__main__":
    main()
