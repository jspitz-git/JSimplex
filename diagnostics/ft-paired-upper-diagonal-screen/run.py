"""Profile direct FT FTRAN on medium on core 2 and verify the archived trajectory."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import tomllib

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
OUT = Path(os.environ.get("FT_FORWARD_PROFILE_RESULTS", SUITE / "results")).resolve()
BASE = "8f3466ecedd6c6472974cf8bb1e8c688d3719aa1"
INTEGRATED = ROOT / "diagnostics/ft-upper-refresh-buffer-integrated"
ARCHIVE = INTEGRATED / "results/integration-verification.json"
OLD_RECEIPT = ROOT / "diagnostics/ft-upper-refresh-buffer-full/results/medium-bulk-2.started.json"
MODEL = ROOT / "diagnostics/medium-equality-sparsification/inputs/medium.mps"


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write_json(path, value):
    pending = path.with_suffix(path.suffix + ".tmp")
    pending.write_text(json.dumps(value, indent=2) + "\n")
    pending.replace(path)


def check_source():
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    assert head == BASE
    subprocess.run(["git", "diff", "--exit-code", BASE, "--"], check=True)


def pins():
    check_source()
    record = json.loads(ARCHIVE.read_text())
    roles = tuple(record[name] for name in
                  ("reused_medium_certificate", "reused_medium_trace", "matching_solve_transforms"))
    for pin in roles:
        assert sha(ROOT / pin["path"]) == pin["sha256"]
    ref = tomllib.loads((ROOT / roles[0]["path"]).read_text())
    assert ref["input_sha256"] == sha(MODEL)
    checks = subprocess.check_output([sys.executable, "-B", INTEGRATED / "reproduce/audit.py"], text=True)
    assert checks.count(" OPTIMAL ") == 14
    pinned = (MODEL, ARCHIVE, OLD_RECEIPT, SUITE/"profile.jl", SUITE/"upper.jl", SUITE/"run.py",
              ROOT/"diagnostics/ft-forward-phase-profile/profile.jl",
              *(ROOT / role["path"] for role in roles))
    return ref, ROOT / roles[1]["path"], {str(path): sha(path) for path in pinned}


def monitor(report):
    data = report["btran_monitor"]
    return dict(data, cycles=[{k: v for k, v in cycle.items() if not k.startswith("sample_ns")}
                              for cycle in data["cycles"]])


def summarize(report):
    phases = report["forward_profile"]["phases"]
    rows = {}
    total_ns = 0
    for route in ("single", "pair"):
        total = phases[route + "_total"][1]
        total_ns += total
        stage_rows = {}
        other = total
        for key, (calls, elapsed, work) in phases.items():
            parent, name = key.split("_", 1)
            if parent != route or name in ("total", "fallback"):
                continue
            assert elapsed >= 0 and work >= 0
            other -= elapsed
            stage_rows[name] = dict(calls=calls, seconds=elapsed/1e9, work_proxy=work,
                                    pct_of_route=100*elapsed/total,
                                    us_per_call=elapsed/calls/1e3 if calls else None)
        assert other >= 0
        calls = phases[route+"_total"][0]
        rows[route] = dict(calls=calls, seconds=total/1e9, pct_of_solve=100*(total/1e9)/report["seconds"],
                           us_per_call=total/calls/1e3, other_seconds=other/1e9, stages=stage_rows)
    fallback, fallback_ns, _ = phases["pair_fallback"]
    total_ns += fallback_ns
    return dict(solve_seconds=report["seconds"], warmup_seconds=report["warmup_seconds"],
                compile_seconds=report["compile_seconds"], gc_seconds=report["gc_seconds"],
                allocations=report["allocations"], allocated_bytes=report["allocated_bytes"],
                iterations=report["iterations"], refactorizations=report["refactorizations"],
                forward_seconds=total_ns/1e9, forward_pct=100*(total_ns/1e9)/report["seconds"],
                pair_fallback_calls=fallback, pair_fallback_seconds=fallback_ns/1e9, routes=rows)


def validate(path, limit, ref, archive_path):
    d = tomllib.loads(path.read_text())
    assert d["input_sha256"] == ref["input_sha256"]
    assert d["mode_failures"] == d["backend_fallbacks"] == 0
    assert d["julia_threads"] == d["blas_threads"] == 1
    archive_trace = archive_path.read_bytes()
    if limit:
        assert d["status"] == "ITERATION_LIMIT" and d["iterations"] == limit
        assert d["core_options"] == dict(ref["core_options"], iteration_limit=str(limit))
        lines = archive_trace.splitlines(keepends=True)
        archive_trace = b"".join([lines[0], *(line for line in lines[1:] if int(line.split()[0]) <= limit)])
    else:
        for key in ("status", "iterations", "refactorizations", "objective_bits", "primal_sha256",
                    "factory_counts", "core_options", "numerical_options", "original_certificate_calls",
                    "original_certificate_true_calls", "original_primal_feasible", "original_certificate_last",
                    "btran_alarm_refactorizations", "sparse_elimination", "ast_body_checks"):
            assert d[key] == ref[key], key
        assert d["status"] == "OPTIMAL" and d["original_certificate_last"] and d["original_primal_feasible"]
        assert monitor(d) == monitor(ref)
    trace = path.with_suffix(".toml.trajectory.tsv")
    assert trace.read_bytes() == archive_trace
    assert d["fill_feasibility_trace"]["records"] == len(archive_trace.splitlines()) - 1
    summary = summarize(d)
    screen = d["forward_profile"]["upper_screen"]
    assert screen["fixtures"] == 12
    assert screen["paired_calls"] == summary["routes"]["pair"]["calls"]
    assert len(screen["samples"]) >= 40
    summary["upper_screen"] = screen
    assert 0 < summary["forward_seconds"] < d["seconds"]
    for route in ("single","pair"):
        stages = summary["routes"][route]["stages"]
        assert stages["history"]["calls"] == summary["routes"][route]["calls"]
        assert stages["upper"]["calls"] > 0
        assert stages["output"]["calls"] == summary["routes"][route]["calls"]
    return summary | dict(report_sha256=sha(path), trace_sha256=sha(trace),
                          trace_records=d["fill_feasibility_trace"]["records"])


def main():
    args = sys.argv[1:]
    assert args in ([], ["smoke"], ["verify"])
    limit = 12000 if args == ["smoke"] else 0
    ref, archive, sources = pins()
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT/"suite.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        path = OUT / ("smoke-forward.toml" if limit else "medium-forward.toml")
        receipt = path.with_suffix(".started.json")
        process = path.with_suffix(".process.json")
        if args != ["verify"]:
            assert not receipt.exists()
            saved = json.loads(OLD_RECEIPT.read_text())
            prefix = str(Path(saved["cmd"][9]).parents[2]) + "/"
            def relocate(s):
                return s.replace(prefix, str(ROOT) + "/")
            cmd = [relocate(arg) for arg in saved["cmd"]]
            cmd[9], cmd[-2], cmd[-1] = str(SUITE/"profile.jl"), str(path), "1"
            settings = {k: relocate(v) for k,v in saved["settings"].items() if k not in
                        ("FT_PREP_SCREEN", "FT_PREP_LIMIT", "FT_UPPER_SMOKE_LIMIT")}
            settings["FT_FORWARD_PROFILE_LIMIT"] = str(limit)
            assert cmd[:3] == ["taskset", "-c", "2"]
            env = {k:v for k,v in os.environ.items() if not k.startswith("FT_")} | settings
            started = time.time()
            write_json(receipt, dict(cmd=cmd, settings=settings, sources=sources, head=BASE, started=started))
            print("START", path.stem, flush=True)
            with path.with_suffix(".log").open("x") as log:
                run = subprocess.run(cmd, env=env, stdout=log, stderr=subprocess.STDOUT)
            write_json(process, dict(returncode=run.returncode, wall_seconds=time.time()-started))
            run.check_returncode()
        assert json.loads(receipt.read_text())["head"] == BASE
        check_source()
        assert all(sha(Path(path)) == digest for path, digest in sources.items())
        wall = json.loads(process.read_text())
        result = validate(path, limit, ref, archive)
        assert wall["returncode"] == 0 and 0 < result["solve_seconds"] < wall["wall_seconds"]
        write_json(path.with_suffix(".summary.json"), result)
        print("VERIFIED", path.stem, result["iterations"], result["refactorizations"], result["trace_records"], flush=True)


if __name__ == "__main__":
    main()
