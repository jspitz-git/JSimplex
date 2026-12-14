"""Measure paired U and output fusion on full medium.mps in two reversed pairs."""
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
PREVIOUS = ROOT / "diagnostics/ft-paired-upper-diagonal-full/run.py"
LIVE = ROOT / "diagnostics/ft-paired-upper-rotation-boundary-screen"
MANIFEST = ROOT / "diagnostics/current-direct-ft.json"
AUDIT = ROOT / "diagnostics/ft-paired-upper-singleton-suffix-integrated/reproduce/audit.py"
audit = runpy.run_path(str(AUDIT))
base = runpy.run_path(str(PREVIOUS))["run"].__globals__
OUT = SUITE / "results"
HEAD = "35f1e0c52635ec09d6837a0f1c97d575d162af4a"
PAIRS = (("reference", "fused"), ("fused", "reference"))
sha = base["sha"]
save = base["jsonfile"]
receipt = None


def pins():
    global receipt
    assert subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() == HEAD
    subprocess.run(["git", "diff", "--exit-code", HEAD, "--"], check=True)
    subprocess.run([sys.executable, "-B", AUDIT], check=True)
    manifest = json.loads(MANIFEST.read_text())
    assert manifest["suite"] == "diagnostics/ft-paired-upper-singleton-suffix-integrated"
    pins = (manifest["medium_entrypoint"], manifest["evidence"]["medium_certificate"],
            manifest["evidence"]["medium_pivot_trace"])
    for pin in pins:
        assert sha(ROOT / pin["path"]) == pin["sha256"]
    report, trace = (ROOT / pin["path"] for pin in pins[1:])
    receipt = report.with_suffix(".started.json")
    ref = tomllib.loads(report.read_text())
    assert sha(base["MODEL"]) == ref["input_sha256"]
    live = LIVE / "results/medium-screen.toml"
    live_summary = json.loads(live.with_suffix(".summary.json").read_text())
    live_start = json.loads(live.with_suffix(".started.json").read_text())
    assert live_summary["arm"] == "screen" and live_summary["iterations"] == 12000
    assert sha(live) == live_summary["report_sha256"]
    assert sha(live.with_suffix(".toml.trajectory.tsv")) == live_summary["trace_sha256"]
    assert live_start["head"] == HEAD
    screen_sources = (LIVE / "boundary.jl", LIVE / "probe.jl",
                      LIVE.parent / "ft-paired-upper-traversal-screen/traversal.jl",
                      LIVE.parent / "ft-paired-upper-materialization-screen/materialize.jl")
    for path in screen_sources:
        assert live_start["sources"][str(path.relative_to(ROOT))] == sha(path)
    files = (MANIFEST, AUDIT, base["MODEL"], PREVIOUS, base["OLD_RECEIPT"], receipt,
             *(ROOT / pin["path"] for pin in pins), *screen_sources, live,
             live.with_suffix(".summary.json"), live.with_suffix(".started.json"),
             live.with_suffix(".process.json"), live.with_suffix(".toml.trajectory.tsv"),
             *(SUITE / name for name in ("run.py", "worker.jl", "timing.jl")))
    return ref, trace, {str(path): sha(path) for path in files}


def setup(arm, pair, limit):
    saved = json.loads(receipt.read_text())
    original_root = str(Path(saved["cmd"][9]).parents[2]) + "/"

    def local(value):
        return value.replace(original_root, str(ROOT) + "/")

    name = "smoke" if limit else "medium"
    report = OUT / f"{name}-{arm}-{pair}.toml"
    cmd = [local(item) for item in saved["cmd"]]
    cmd[9], cmd[-2], cmd[-1] = str(SUITE / "worker.jl"), str(report), str(pair)
    settings = {key: local(value) for key, value in saved["settings"].items()
                if not key.startswith("FT_PAIRED_UPPER_")}
    assert settings["FT_REFACTOR_INTERVAL"] == "240"
    assert settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
    settings.update(FT_BOUNDARY_FULL_ARM=arm, FT_BOUNDARY_FULL_LIMIT=str(limit))
    assert cmd[:3] == ["taskset", "-c", str(base["CPU"])]
    return report, cmd, settings


def validate(path, arm, limit, ref, trace):
    d = tomllib.loads(path.read_text())
    assert d["paired_upper_singleton_suffix"] and d["paired_upper_singleton_cache"]
    assert d["paired_upper_singleton_cache_elements"] == 343462
    assert d["paired_upper_single_diagonal_check"] and d["paired_rhs_layout"]["interleaved"]
    assert d["input_sha256"] == ref["input_sha256"]
    assert d["mode_failures"] == d["backend_fallbacks"] == 0
    assert d["julia_threads"] == d["blas_threads"] == 1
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
        audit["compare"](d, ref, audit["NUMERICAL_KEYS"])
        assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
        assert d["btran_alarm_refactorizations"] == ref["btran_alarm_refactorizations"]
        assert audit["monitor"](d) == audit["monitor"](ref)
    actual = path.with_suffix(".toml.trajectory.tsv")
    assert actual.read_bytes() == expected
    assert d["fill_feasibility_trace"]["records"] == len(expected.splitlines()) - 1
    timing = d["paired_upper_fusion_live"]
    assert timing["arm"] == arm and timing["fixtures"] == 48
    assert timing["calls"] == (limit if limit else ref["diagonal_maintenance"]["calls"])
    assert 0 < timing["cache_hits"] <= timing["calls"]
    if not limit:
        assert timing["columns"] == 59381488012
    maintenance_ns = sum(timing[key] for key in ("prepare_ns", "support_ns", "suffix_ns"))
    assert 0 < timing["prepare_ns"] <= maintenance_ns < timing["upper_ns"] < d["seconds"] * 1e9
    if arm == "fused":
        assert 0 < timing["fused_calls"] <= timing["cache_hits"]
        assert 0 < timing["fused_columns"] <= timing["columns"]
        assert 0 < timing["boundary_ns"] <= timing["support_ns"] + timing["suffix_ns"]
        updates = timing["rotation_updates"] + timing["swap_limited_updates"]
        assert 0 < timing["growth_checks"] <= 64 * updates and timing["full_rebuilds"] > 0
    else:
        for key in ("boundary_ns","fused_calls","fused_columns","growth_checks","rotation_updates",
                    "swap_limited_updates","full_rebuilds"):
            assert timing[key] == 0, key
    return {key: d[key] for key in ("seconds", "gc_seconds", "allocations", "allocated_bytes", "peak_rss_bytes",
                                   "warmup_seconds", "compile_seconds", "iterations", "refactorizations")} | {
        "timing": timing, "report_sha256": sha(path), "trace_sha256": sha(actual),
        "upper_seconds": timing["upper_ns"] / 1e9,
        "maintenance_seconds": maintenance_ns / 1e9,
        "boundary_seconds": timing["boundary_ns"] / 1e9,
        "fused_column_share": timing["fused_columns"] / timing["columns"],
        "trace_records": d["fill_feasibility_trace"]["records"]}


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
                base["run"](arm, 1, 2400, ref, archive, sources)
            return
        pairs = []
        for number, order in enumerate(PAIRS, 1):
            if args == ["verify"]:
                for arm in order:
                    path, _, _ = setup(arm, number, 0)
                    assert path.with_suffix(".process.json").is_file(), path
            rows = {arm: base["run"](arm, number, 0, ref, archive, sources) for arm in order}
            baseline, candidate = (rows[arm] for arm in ("reference", "fused"))
            for key in ("calls", "columns", "cache_hits"):
                assert baseline["timing"][key] == candidate["timing"][key], key
            changes = {key: dict(delta=candidate[key] - baseline[key], pct=100 * (candidate[key] / baseline[key] - 1))
                       for key in ("maintenance_seconds", "upper_seconds", "seconds")}
            pairs.append(dict(order=order, runs=rows, changes=changes))
            save(OUT / "summary.json", dict(complete=len(pairs) == 2, cpu=base["CPU"], head=HEAD, pairs=pairs))
            print(f"PAIR {number} {json.dumps(changes)}", flush=True)
        print("VERIFIED all four solves and both reversed pairs", flush=True)


if __name__ == "__main__":
    main()
