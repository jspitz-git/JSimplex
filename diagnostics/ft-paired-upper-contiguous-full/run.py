"""Measure contiguous spans in two sequential reversed whole-medium FT/240 pairs."""
import fcntl
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tomllib

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
AUDIT = ROOT / "diagnostics/ft-paired-upper-swap-boundary-integrated/reproduce/audit.py"
MEASUREMENT = ROOT / "diagnostics/ft-paired-upper-diagonal-full/run.py"
SCREEN = ROOT / "diagnostics/ft-paired-upper-contiguous-screen"
MANIFEST = ROOT / "diagnostics/current-direct-ft.json"
OUT = SUITE / "results"
HEAD = "0e1dec2c5d659a78d0aa9f4581d31def66067f3b"
PAIRS = (("reference", "candidate"), ("candidate", "reference"))
audit = runpy.run_path(str(AUDIT))
base = runpy.run_path(str(MEASUREMENT))["run"].__globals__
sha, save = base["sha"], base["jsonfile"]
receipt = None


def read(path):
    return json.loads(path.read_text())


def pins():
    global receipt
    assert subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() == HEAD
    subprocess.run(["git", "diff", "--exit-code", HEAD, "--"], check=True)
    subprocess.run([sys.executable, "-B", AUDIT], check=True)
    subprocess.run(["julia", "--startup-file=no", SCREEN/"fixtures.jl"], check=True)
    manifest = read(MANIFEST)
    assert manifest["suite"] == "diagnostics/ft-paired-upper-swap-boundary-integrated"
    pins = (manifest["medium_entrypoint"], manifest["evidence"]["medium_certificate"],
            manifest["evidence"]["medium_pivot_trace"])
    for pin in pins:
        assert sha(ROOT / pin["path"]) == pin["sha256"]
    report, trace = (ROOT / pin["path"] for pin in pins[1:])
    receipt = report.with_suffix(".started.json")
    ref = tomllib.loads(report.read_text())
    assert sha(base["MODEL"]) == ref["input_sha256"]
    screen = SCREEN / "results/medium-full.toml"
    screen_summary = read(screen.with_suffix(".summary.json"))
    screen_start = read(screen.with_suffix(".started.json"))
    assert screen_summary["iterations"] == ref["iterations"] and screen_summary["paired"]["samples"] == 96
    assert sha(screen) == screen_summary["report_sha256"]
    assert sha(screen.with_suffix(".toml.trajectory.tsv")) == screen_summary["trace_sha256"] == sha(trace)
    assert screen_start["head"] == HEAD
    assert read(screen.with_suffix(".process.json"))["returncode"] == 0
    assert all(sha(ROOT/path) == digest for path,digest in screen_start["sources"].items())
    sources = (MANIFEST, AUDIT, MEASUREMENT, base["MODEL"], receipt,
               *(ROOT / pin["path"] for pin in pins),
               *(SCREEN/name for name in ("spans.jl","probe.jl","fixtures.jl")),
               screen, screen.with_suffix(".summary.json"), screen.with_suffix(".started.json"),
               screen.with_suffix(".process.json"), screen.with_suffix(".toml.trajectory.tsv"),
               *(SUITE/name for name in ("run.py","initial-run.py","worker.jl","timing.jl")))
    return ref, trace, {str(path): sha(path) for path in sources}


def setup(arm, pair, limit):
    saved = read(receipt)
    original_root = str(Path(saved["cmd"][9]).parents[2]) + "/"

    def local(value):
        return value.replace(original_root, str(ROOT) + "/")

    name = "smoke" if limit else "medium"
    report = OUT / f"{name}-{arm}-{pair}.toml"
    cmd = [local(item) for item in saved["cmd"]]
    cmd[9], cmd[-2], cmd[-1] = str(SUITE / "worker.jl"), str(report), str(pair)
    settings = {key: local(value) for key, value in saved["settings"].items()
                if not key.startswith("FT_SWAP_FULL_")}
    assert settings["FT_REFACTOR_INTERVAL"] == "240"
    assert settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
    settings.update(FT_CONTIGUOUS_FULL_ARM=arm, FT_CONTIGUOUS_FULL_LIMIT=str(limit))
    assert cmd[:3] == ["taskset", "-c", str(base["CPU"])]
    return report, cmd, settings


def validate(path, arm, limit, ref, trace):
    d = tomllib.loads(path.read_text())
    for key in ("paired_upper_swap_boundary", "paired_upper_output_fusion", "paired_upper_singleton_suffix",
                "paired_upper_singleton_cache", "paired_upper_single_diagonal_check"):
        assert d[key], key
    assert d["paired_upper_singleton_cache_elements"] == 343462 and d["paired_rhs_layout"]["interleaved"]
    assert d["input_sha256"] == ref["input_sha256"]
    assert d["mode_failures"] == d["backend_fallbacks"] == 0
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert all(d["ast_body_checks"].values())
    expected = trace.read_bytes()
    if limit:
        assert d["status"] == "ITERATION_LIMIT" and d["iterations"] == limit
        assert d["core_options"] == dict(ref["core_options"], iteration_limit=str(limit))
        old_limit = f', {ref["core_options"]["iteration_limit"]}, '
        assert ref["numerical_options"].count(old_limit) == 1
        assert d["numerical_options"] == ref["numerical_options"].replace(old_limit, f", {limit}, ")
        lines = expected.splitlines(keepends=True)
        expected = b"".join([lines[0], *(line for line in lines[1:] if int(line.split()[0]) <= limit)])
    else:
        audit["compare"](d, ref, audit["NUMERICAL_KEYS"] + ("btran_alarm_refactorizations",))
        assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
        assert audit["monitor"](d) == audit["monitor"](ref)
    actual = path.with_suffix(".toml.trajectory.tsv")
    assert actual.read_bytes() == expected
    assert d["fill_feasibility_trace"]["records"] == len(expected.splitlines()) - 1
    timing = d["paired_upper_contiguous_full"]
    assert timing["arm"] == arm
    prev = ref["paired_upper_swap_boundary_full"]
    assert timing["calls"] == (limit or prev["calls"])
    if limit:
        assert timing["columns"] == timing["calls"] * 343462
    assert 0 < timing["fused_calls"] <= timing["cache_hits"] <= timing["calls"]
    assert 0 < timing["fused_columns"] <= timing["columns"]
    if not limit:
        for key in ("calls","columns","cache_hits","fused_calls","fused_columns"):
            assert timing[key] == prev[key], key
    output_ns = timing["division_output_ns"] + timing["remaining_output_ns"]
    assert 0 < timing["division_output_ns"] <= output_ns < timing["upper_ns"] < d["seconds"] * 1e9
    span_ns = timing["maintenance_ns"] + timing["publication_ns"]
    if arm == "candidate":
        assert 0 < timing["maintenance_ns"] < timing["upper_ns"]
        assert timing["publication_ns"] > 0
        assert 0 < timing["rebuilds"] + timing["rotations"] <= timing["fused_calls"]
        assert 0 < timing["peak_spans"] * 24 <= timing["peak_capacity_bytes"]
        assert timing["smoke_checks"] == ((limit+96)//97 if limit else 0)
    else:
        assert all(timing[key] == 0 for key in ("maintenance_ns","publication_ns","rebuilds","rotations",
                    "peak_spans","peak_capacity_bytes","smoke_checks"))
    return {key: d[key] for key in ("seconds", "gc_seconds", "allocations", "allocated_bytes", "peak_rss_bytes",
                                   "warmup_seconds", "compile_seconds", "iterations", "refactorizations")} | {
        "timing": timing, "report_sha256": sha(path), "trace_sha256": sha(actual),
        "upper_seconds": timing["upper_ns"] / 1e9,
        "division_output_seconds": timing["division_output_ns"] / 1e9,
        "remaining_output_seconds": timing["remaining_output_ns"] / 1e9,
        "span_maintenance_seconds": span_ns / 1e9,
        "trace_records": d["fill_feasibility_trace"]["records"]}


def verified_run(arm, pair, limit, ref, trace, sources):
    report, cmd, settings = setup(arm,pair,limit)
    start, stop = (report.with_suffix(suffix) for suffix in (".started.json",".process.json"))
    if not stop.is_file() or read(start)["sources"] == sources:
        return base["run"](arm,pair,limit,ref,trace,sources)

    # Keep the original receipt and its exact runner for jobs that completed
    # before the verifier began accepting the archived partial-list count.
    original_sources = dict(sources)
    original_sources[str(SUITE/"run.py")] = original_sources.pop(str(SUITE/"initial-run.py"))
    original, done = read(start), read(stop)
    expected = dict(cmd=cmd,settings=settings,sources=original_sources,cpu=base["CPU"],head=HEAD)
    assert all(original[key] == value for key,value in expected.items()), start
    assert all(sha(Path(path)) == digest for path,digest in sources.items())
    assert done["returncode"] == 0
    row = validate(report,arm,limit,ref,trace)
    assert 0 < row["seconds"] <= done["wall_seconds"]
    save(report.with_suffix(".validated.json"),row)
    print(f"VERIFIED {report.stem} with its original receipt and archived column count, "
          f"{row['iterations']} iterations, solve {row['seconds']:.3f}s",flush=True)
    return row


def main():
    args = sys.argv[1:]
    assert args in ([], ["smoke"], ["verify"])
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT / "suite.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        ref, archive, sources = pins()
        base.update(SUITE=SUITE, OUT=OUT, BASE=HEAD, setup=setup, validate=validate)
        if args == ["smoke"]:
            for arm in PAIRS[0]:
                verified_run(arm, 1, 960, ref, archive, sources)
            return
        pairs = []
        last_end = 0
        for number, order in enumerate(PAIRS, 1):
            rows = {}
            for arm in order:
                path, _, _ = setup(arm, number, 0)
                if args == ["verify"]:
                    assert path.with_suffix(".process.json").is_file(), path
                rows[arm] = verified_run(arm, number, 0, ref, archive, sources)
                start, stop = (read(path.with_suffix(suffix)) for suffix in (".started.json",".process.json"))
                assert last_end <= start["started"] < stop["ended"]
                last_end = stop["ended"]
            baseline, candidate = (rows[arm] for arm in ("reference", "candidate"))
            for key in ("calls", "columns", "cache_hits", "fused_calls", "fused_columns"):
                assert baseline["timing"][key] == candidate["timing"][key], key
            changes = {key: dict(delta=candidate[key]-baseline[key], pct=100*(candidate[key]/baseline[key]-1))
                       for key in ("division_output_seconds", "remaining_output_seconds", "upper_seconds", "seconds")}
            changes["span_maintenance_seconds"] = dict(delta=candidate["span_maintenance_seconds"])
            pairs.append(dict(order=order, runs=rows, changes=changes))
            save(OUT / "summary.json", dict(complete=len(pairs) == 2, cpu=base["CPU"], head=HEAD, pairs=pairs))
            print(f"PAIR {number} {json.dumps(changes)}", flush=True)
        print("VERIFIED all four solves and both reversed pairs", flush=True)


if __name__ == "__main__":
    main()
