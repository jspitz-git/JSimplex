"""Compare the published singleton boundary with a swap-aware rotation."""
import os
from pathlib import Path
import runpy
import statistics
import subprocess
import sys
import time

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
OUT = SUITE / "results"
BASE = "ff8e3958338d06b4ab68705bb4a88729458077b9"
MANIFEST = ROOT / "diagnostics/current-direct-ft.json"
AUDIT = ROOT / "diagnostics/ft-paired-upper-rotation-boundary-integrated/reproduce/audit.py"
audit = runpy.run_path(str(AUDIT))
sha, read, save, toml, pin = (audit[k] for k in ("sha","read","save","toml","pinned_path"))


def inputs():
    assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip() == BASE
    subprocess.run(["git","diff","--exit-code",BASE,"--"],check=True)
    subprocess.run([sys.executable,"-B",AUDIT],check=True)
    current = read(MANIFEST)
    assert current["suite"] == "diagnostics/ft-paired-upper-rotation-boundary-integrated"
    candidate = pin(current["medium_entrypoint"])
    model = ROOT / "diagnostics/medium-equality-sparsification/inputs/medium.mps"
    report = pin(current["evidence"]["medium_certificate"])
    ref = toml(report)
    assert sha(model) == ref["input_sha256"]
    trace = pin(current["evidence"]["medium_pivot_trace"])
    receipt = report.with_suffix(".started.json")
    files = (MANIFEST,AUDIT,model,candidate,report,trace,receipt,
             *(SUITE/n for n in ("run.py","worker.jl","probe.jl")))
    return ref,trace,receipt,{str(p.relative_to(ROOT)):sha(p) for p in files}


def summarize(probe):
    samples = probe["samples"]
    assert len(samples) >= 40
    assert all(x["reference_bytes"] == x["candidate_bytes"] == 0 for x in samples)
    rows = []
    repeats = probe["repeats"] * len(samples)
    for i, order in enumerate((("reference","candidate"),("candidate","reference"))):
        ref = [x["reference_ns"][i] for x in samples]
        cand = [x["candidate_ns"][i] for x in samples]
        ratios = [100 * (c/r-1) for r,c in zip(ref,cand,strict=True)]
        rows.append(dict(order=order,reference_ms=sum(ref)/repeats/1e6,
                         candidate_ms=sum(cand)/repeats/1e6,
                         delta_pct=100*(sum(cand)/sum(ref)-1),
                         median_delta_pct=statistics.median(ratios),
                         faster_states=sum(r < 0 for r in ratios)))
    counts = ("calls","cache_hits","columns","reference_columns","candidate_columns",
              "swaps","reference_growth","candidate_growth")
    sample_keys = ("columns","reference_prefix","candidate_prefix","exact_prefix","contiguous_slots")
    return dict(pairs=rows,samples=len(samples), **{k:probe[k] for k in counts},
                **{f"sample_{k}": sum(x[k] for x in samples) for k in sample_keys})


def validate(path,arm,limit,ref,trace):
    d = toml(path)
    assert d["paired_upper_output_fusion"]
    assert d["paired_upper_singleton_suffix"] and d["paired_upper_singleton_cache"]
    assert d["paired_upper_single_diagonal_check"] and d["paired_rhs_layout"]["interleaved"]
    assert d["status"] == "ITERATION_LIMIT" and d["iterations"] == limit
    assert d["input_sha256"] == ref["input_sha256"]
    assert d["core_options"] == dict(ref["core_options"], iteration_limit=str(limit))
    old_limit = f', {ref["core_options"]["iteration_limit"]}, '
    assert d["numerical_options"] == ref["numerical_options"].replace(old_limit,f", {limit}, ",1)
    assert d["backend_fallbacks"] == d["mode_failures"] == 0
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert all(d["ast_body_checks"].values())
    lines = trace.read_bytes().splitlines(keepends=True)
    expected = b"".join([lines[0],*(line for line in lines[1:] if int(line.split()[0]) <= limit)])
    got = path.with_suffix(".toml.trajectory.tsv")
    assert got.read_bytes() == expected
    probe = d["paired_upper_swap_boundary"]
    assert probe["calls"] == limit
    assert 0 < probe["cache_hits"] <= probe["calls"]
    assert 0 < probe["reference_columns"] <= probe["candidate_columns"] <= probe["columns"]
    assert probe["swaps"] > 0
    measured = summarize(probe) if arm == "screen" else {}
    return dict(arm=arm,iterations=limit,refactorizations=d["refactorizations"],
                records=d["fill_feasibility_trace"]["records"],
                wall_solve_seconds=d["seconds"],
                report_sha256=sha(path),trace_sha256=sha(got),**measured)


def main():
    args = sys.argv[1:]
    verify = len(args) == 2 and args[0] == "verify"
    assert len(args) == (2 if verify else 1)
    arm = args[-1]
    assert arm == "screen"
    limit = 12000 if arm == "screen" else 2400
    ref,trace,receipt,sources = inputs()
    OUT.mkdir(parents=True,exist_ok=True)
    report = OUT / f"medium-{arm}.toml"
    start,stop = (report.with_suffix(s) for s in (".started.json",".process.json"))
    old = read(receipt)
    old_root = str(Path(old["cmd"][9]).parents[2]) + "/"
    def locate(v):
        return v.replace(old_root,str(ROOT)+"/")
    cmd = [locate(v) for v in old["cmd"]]
    cmd[9],cmd[-2],cmd[-1] = str(SUITE/"worker.jl"),str(report),"1"
    assert cmd[:3] == ["taskset","-c","2"]
    settings = {k:locate(v) for k,v in old["settings"].items() if not k.startswith("FT_BOUNDARY_FULL_")}
    assert settings["FT_REFACTOR_INTERVAL"] == "240" and settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
    settings.update(FT_SWAP_BOUNDARY_LIMIT=str(limit))
    metadata = dict(head=BASE,sources=sources,cmd=cmd,settings=settings)
    if not verify:
        assert not start.exists()
        started = time.time()
        save(start,dict(metadata,started=started))
        env = {k:v for k,v in os.environ.items() if not k.startswith("FT_")} | settings
        print("START",arm,limit,flush=True)
        with report.with_suffix(".log").open("x") as log:
            process = subprocess.run(cmd,env=env,stdout=log,stderr=subprocess.STDOUT)
        save(stop,dict(returncode=process.returncode,wall_seconds=time.time()-started))
        process.check_returncode()
    observed = read(start)
    assert all(observed[k] == v for k,v in metadata.items())
    assert read(stop)["returncode"] == 0 and all(sha(ROOT/p) == h for p,h in sources.items())
    summary = validate(report,arm,limit,ref,trace)
    save(report.with_suffix(".summary.json"),summary)
    print("VERIFIED",arm,summary,flush=True)


if __name__ == "__main__":
    main()
