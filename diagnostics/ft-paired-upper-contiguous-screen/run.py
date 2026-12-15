"""Replay paired FT upper solves on the same live medium states."""
import argparse
import os
from pathlib import Path
import runpy
import statistics
import subprocess
import sys
import time

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
BASE = "0e1dec2c5d659a78d0aa9f4581d31def66067f3b"
MANIFEST = ROOT / "diagnostics/current-direct-ft.json"
AUDIT = ROOT / "diagnostics/ft-paired-upper-swap-boundary-integrated/reproduce/audit.py"
audit = runpy.run_path(str(AUDIT))
sha, read, save, toml, pin = (audit[k] for k in ("sha","read","save","toml","pinned_path"))
TRACE = ".toml.trajectory.tsv"
PHASES = ("division_output","remaining_substitution","remaining_output","total")


def inputs(check):
    assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip() == BASE
    subprocess.run(["git","diff","--exit-code",BASE,"--"],check=True)
    if check:
        subprocess.run([sys.executable,"-B",AUDIT],check=True)
        subprocess.run(["julia","--startup-file=no",SUITE/"fixtures.jl"],check=True)
    current = read(MANIFEST)
    assert current["suite"] == "diagnostics/ft-paired-upper-swap-boundary-integrated"
    candidate = pin(current["medium_entrypoint"])
    model = ROOT / "diagnostics/medium-equality-sparsification/inputs/medium.mps"
    report = pin(current["evidence"]["medium_certificate"])
    ref = toml(report)
    assert sha(model) == ref["input_sha256"]
    trace = pin(current["evidence"]["medium_pivot_trace"])
    receipt = report.with_suffix(".started.json")
    files = (MANIFEST,AUDIT,model,candidate,report,trace,receipt,
             *(SUITE/n for n in ("run.py","worker.jl","probe.jl","spans.jl","fixtures.jl")))
    return ref,trace,receipt,{str(p.relative_to(ROOT)):sha(p) for p in files}


def summarize(samples,repeats):
    if not samples:
        return None
    rows = []
    calls = len(samples) * repeats
    for i, order in enumerate((("reference","candidate"),("candidate","reference"))):
        ref, cand = zip(*(x["pairs_ns"][i] for x in samples),strict=True)
        phases = {}
        for j, phase in enumerate(PHASES):
            r = [sum(k) if j==3 else k[j] for k in ref]
            c = [sum(k) if j==3 else k[j] for k in cand]
            durations = (sum(r)/calls/1e6,sum(c)/calls/1e6)
            pct = None if not sum(r) else 100*(sum(c)/sum(r)-1)
            per_state = [100*(t/s-1) for s,t in zip(r,c,strict=True) if s]
            phases[phase] = dict(reference_ms=durations[0],candidate_ms=durations[1],delta_pct=pct,
                median_delta_pct=statistics.median(per_state) if per_state else None,
                faster_states=sum(r < 0 for r in per_state))
        rows.append(dict(order=order,phases=phases))
    prefix = sum(x["prefix"] for x in samples)
    contiguous = sum(x["contiguous_slots"] for x in samples)
    return dict(pairs=rows,samples=len(samples),first_call=samples[0]["call"],last_call=samples[-1]["call"],
                prefix=prefix,contiguous_slots=contiguous,columns=sum(x["columns"] for x in samples),
                max_reference_bytes=max(x["reference_bytes"] for x in samples),
                max_candidate_bytes=max(x["candidate_bytes"] for x in samples))


def validate(path,limit,ref,trace):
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
    probe = d["paired_upper_contiguous_screen"]
    samples = probe["samples"]
    repeats = probe["repeats"]
    width = probe["window_width"]
    assert samples and repeats == 8
    for sample in samples:
        assert 0 <= sample["contiguous_slots"] <= sample["prefix"] <= sample["columns"]
        assert sample["spans"] > 0
    assert sum(w["calls"] for w in probe["windows"]) == (limit or ref["paired_upper_swap_boundary_full"]["calls"])
    assert all(w["ready"] == w["reuses"]+w["rebuilds"]+w["rotations"] for w in probe["windows"])
    windows = []
    for i,stats in enumerate(probe["windows"]):
        own = [x for x in samples if i*width < x["call"] <= (i+1)*width]
        if stats["calls"]:
            assert own
            windows.append(dict(**stats,paired=summarize(own,repeats)))
    if not limit:
        assert len(windows) == 8 and all(w["paired"]["samples"] >= 9 for w in windows)
    return dict(iterations=d["iterations"],refactorizations=d["refactorizations"],
                records=d["fill_feasibility_trace"]["records"],report_sha256=sha(path),trace_sha256=sha(actual),
                window_width=width,windows=windows,paired=summarize(samples,repeats))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arm",choices=("smoke","full"))
    parser.add_argument("--verify",action="store_true")
    args = parser.parse_args()
    limit = 960 if args.arm == "smoke" else 0
    ref,trace,receipt,sources = inputs(not args.verify)
    out = SUITE/"results"
    out.mkdir(exist_ok=True)
    report = out/f"medium-{args.arm}.toml"
    start,stop = (report.with_suffix(s) for s in (".started.json",".process.json"))
    old = read(receipt)
    old_root = str(Path(old["cmd"][9]).parents[2]) + "/"

    def relocate(value):
        return value.replace(old_root,str(ROOT)+"/")

    cmd = [relocate(v) for v in old["cmd"]]
    cmd[9],cmd[-2],cmd[-1] = str(SUITE/"worker.jl"),str(report),"1"
    assert cmd[:3] == ["taskset","-c","2"]
    settings = {k:relocate(v) for k,v in old["settings"].items() if not k.startswith("FT_SWAP_FULL_")}
    assert settings["FT_REFACTOR_INTERVAL"] == "240" and settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
    settings.update(FT_CONTIGUOUS_LIMIT=str(limit))
    metadata = dict(head=BASE,sources=sources,cmd=cmd,settings=settings)
    if not args.verify:
        assert not start.exists()
        started = time.time()
        save(start,dict(metadata,started=started))
        env = {k:v for k,v in os.environ.items() if not k.startswith("FT_")} | settings
        print("START",args.arm,limit,flush=True)
        with report.with_suffix(".log").open("x") as log:
            process = subprocess.run(cmd,env=env,stdout=log,stderr=subprocess.STDOUT)
        save(stop,dict(returncode=process.returncode,wall_seconds=time.time()-started,ended=time.time()))
        process.check_returncode()
    observed = read(start)
    assert all(observed[k] == v for k,v in metadata.items())
    assert read(stop)["returncode"] == 0 and all(sha(ROOT/p) == h for p,h in sources.items())
    summary = validate(report,limit,ref,trace)
    save(report.with_suffix(".summary.json"),summary)
    print("VERIFIED",args.arm,summary["iterations"],"pivots",summary["paired"]["samples"],"samples",flush=True)


if __name__ == "__main__":
    main()
