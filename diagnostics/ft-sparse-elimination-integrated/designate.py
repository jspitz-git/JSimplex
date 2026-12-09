"""Publish the verified overlay without rewriting the previous prototype."""
from datetime import datetime, timezone
import json
from pathlib import Path
import runpy

suite = Path(__file__).resolve().parent
run = runpy.run_path(str(suite / "run.py"))
root, results, old, sha, save = (run[k] for k in ("root", "results", "old", "sha", "save"))
current = root / "diagnostics/current-direct-ft.json"
archive = suite / "previous-prototype.json"


def pin(p):
    return {"path": str(p.relative_to(root)), "sha256": sha(p)}


def main():
    summary = run["summarize"]()
    assert summary["passed"]
    assert all(sha(path) == digest for path, digest in run["pinset"]().items())

    def audited(model, interval):
        case = f"{model}-{interval}-audit"
        report = summary["reports"][case]
        fields = ("input_sha256", "numerical_options", "core_options", "iterations",
                  "refactorizations", "objective_bits", "primal_sha256", "factory_counts")
        return pin(results / f"{case}-skip-1.toml") | {"recorded_variant": "candidate"} | {
            key: report[key] for key in fields}

    pairs = [dict(order=p["order"], reference_seconds=p["reference"]["seconds"],
                  candidate_seconds=p["skip"]["seconds"]) for p in summary["pairs"]]
    end = max(json.loads(p.read_text())["ended"] for p in results.glob("*.process.json"))
    manifest = dict(old, designated_utc=datetime.fromtimestamp(end, timezone.utc).isoformat(),
        authorization="User endorsed integration of the guarded sparse elimination experiment",
        suite=str(suite.relative_to(root)), entrypoint=pin(suite / "reproduce/worker.jl"),
        monitor_entrypoint=pin(suite / "reproduce/ft-monitor-worker.jl"),
        source_manifests={k: pin(suite / k) for k in ("sources.json", "references.json")},
        candidate_definition=[*old["candidate_definition"], pin(suite / "reproduce/sparse-elimination.jl")],
        reusable_audits={k: audited(k, 240) for k in ("afiro", "sc50a", "runtime")},
        runtime_interval_audits={"640": audited("runtime", 640)},
        previous_prototype=pin(archive), previous_comparison=old["last_comparison"],
        new_numerical_runs=10,
        scope="Experimental direct FT with guarded Float64 elimination skips and retained spike in paired "
              "dual steepest edge. Legacy, native refactorization, presolve and scaling auto. FT/240 default. "
              "FT/640 and medium FT/2560 with the active BTRAN monitor verified.",
        last_comparison={"scope": "Two sequential reversed whole-solve FT/640 runtime pairs with first-alarm refactorization",
                         "whole_solve_timing_run": True, "runtime_pairs": pairs,
                         "evidence": pin(results / "summary.json")},
        evidence={k: pin(p) for k, p in {
            "verification": results / "summary.json",
            "diagonal_guard_checks": results / "sc50a-240-audit-skip-1.log",
            "medium_certificate": results / "medium-2560-refactor-skip-1.toml",
            "interpretation": suite / "README.md",
            "designator": Path(__file__).resolve(),
        }.items()})
    assert current.read_bytes() == archive.read_bytes() or json.loads(current.read_text()) == manifest
    save(current, manifest)
    print("Designated", manifest["entrypoint"]["path"], flush=True)


if __name__ == "__main__":
    main()
