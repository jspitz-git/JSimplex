"""Publish the verified combined first upper refresh as the current experimental FT."""
from datetime import datetime, timezone
import json
from pathlib import Path
import runpy
import subprocess

suite = Path(__file__).resolve().parent
verifier = runpy.run_path(str(suite / "verify-entrypoints.py"))
root, results, sha, save = (verifier[k] for k in ("root", "results", "sha", "save"))
current = root / "diagnostics/current-direct-ft.json"
archive = suite / "previous-prototype.json"
previous = json.loads(archive.read_text())
trials = suite.with_name("ft-upper-fresh-refresh") / "results"
comparison = trials / "summary.json"
medium = trials / "medium-fused-2.toml"
source_check = suite / "reproduce/compare-live.jl"
branch_check = suite / "reproduce/branch-check.jl"


def pin(path):
    return {"path": str(path.relative_to(root)), "sha256": sha(path)}


def record(bundle):
    start, _, d = bundle
    path = Path(start["cmd"][-2])
    keys = ("input_sha256", "numerical_options", "core_options", "iterations",
            "refactorizations", "objective_bits", "primal_sha256", "factory_counts",
            "original_certificate_last", "original_primal_feasible", "diagonal_signs", "support_refresh", "lazy_zeros_live", "fresh_upper")
    report = pin(path) | {k: d[k] for k in keys} | {
        "recorded_variant": d["variant"],
        "start_receipt": pin(path.with_suffix(".started.json")),
        "process_receipt": pin(path.with_suffix(".process.json")),
        "cpu": start["cpu"],
    }
    if "unit_btran_oracle" in d:
        report["exact_unit_btran_checks"] = d["unit_btran_oracle"]["checked"]
    if "fill_feasibility_trace" in d:
        trace = d["fill_feasibility_trace"]
        report["trajectory"] = pin(Path(trace["path"])) | {"records": trace["records"]}
    return report


def main():
    verifier["pins"]()
    subprocess.run(["julia", "--startup-file=no", str(source_check)], check=True)
    subprocess.run(["julia", "--startup-file=no", str(branch_check), "candidate", "plain"], check=True)
    measured = json.loads(comparison.read_text())
    assert measured["complete"] and len(measured["pairs"]) == 2
    new = {case: verifier["verified"](case) for case in verifier["cases"]}
    reports = {case: record(bundle) for case, bundle in new.items()}
    end = max(stop["ended"] for _, stop, _ in new.values())
    verification = results / "integration-verification.json"
    medium_start = json.loads(medium.with_suffix(".started.json").read_text())
    assert medium_start["cmd"][-4:-2] == ["plain", "medium"]
    assert medium_start["environment"]["FT_FRESH_REFRESH_ARM"] == "fused"
    assert "FT_FRESH_REFRESH_LIMIT" not in medium_start["environment"]
    assert measured["pairs"][1]["runs"]["fused"]["report_sha256"] == sha(medium)
    medium_report = verifier["toml"](medium)
    medium_trace = Path(medium_report["fill_feasibility_trace"]["path"])
    assert medium_report["status"] == "OPTIMAL"
    assert medium_report["original_certificate_last"] and medium_report["original_primal_feasible"]
    assert medium_report["lazy_zeros_live"]["installed"] and not medium_report["lazy_zeros_live"]["counted"]
    assert medium_report["fresh_upper"]["uses"] == 672
    assert medium_report["fill_feasibility_trace"]["records"] == 2883
    assert (medium_report["iterations"], medium_report["refactorizations"]) == (172925, 744)
    save(verification, dict(passed=True, reports=reports, comparison=pin(comparison),
                            reused_medium_certificate=pin(medium),
                            reused_medium_trace=pin(medium_trace),
                            matching_solve_transforms=pin(source_check),
                            branch_check=pin(branch_check)))
    manifest = dict(previous, designated_utc=datetime.fromtimestamp(end, timezone.utc).isoformat(),
        authorization="User requested integration of the verified combined first upper refresh",
        suite=str(suite.relative_to(root)),
        entrypoint=pin(suite / "reproduce/direct-worker.jl"),
        monitor_entrypoint=pin(suite / "reproduce/ft-monitor-worker.jl"),
        medium_entrypoint=pin(suite / "reproduce/medium-worker.jl"),
        source_manifests={k: pin(suite / k) for k in ("sources.json", "references.json")},
        candidate_definition=[*previous["candidate_definition"], pin(suite / "reproduce/fresh-refresh.jl")],
        reusable_audits={k: reports[f"{k}-240-audit"] for k in ("afiro", "sc50a", "runtime")},
        runtime_interval_audits={"640": reports["runtime-640-audit"]},
        previous_prototype=pin(archive), previous_comparison=previous["last_comparison"],
        new_numerical_runs=len(new),
        scope="Experimental direct FT with a combined first refresh for the active U list and "
              "diagonal signs after refactorization. The sign template becomes usable at its "
              "original first use. Includes lazy signed zeros, support-based U refresh, "
              "sparse elimination and retained spike in paired dual steepest edge. Legacy, native "
              "refactorization, presolve and scaling auto. FT/240 default. Full medium numerical "
              "evidence reused from the matching timed candidate with first-alarm BTRAN refactorization.",
        last_comparison={"scope": "Two sequential reversed whole-solve medium FT/240 pairs",
                         "whole_solve_timing_run": True,
                         "medium_pairs": [dict(order=q["order"],
                                               reference_seconds=q["runs"]["reference"]["seconds"],
                                               candidate_seconds=q["runs"]["fused"]["seconds"],
                                               reference_refresh_seconds=q["runs"]["reference"]["refresh_seconds"],
                                               candidate_refresh_seconds=q["runs"]["fused"]["refresh_seconds"])
                                          for q in measured["pairs"]],
                         "evidence": pin(comparison)},
        evidence={"verification": pin(verification),
                  "medium_certificate": pin(medium),
                  "medium_pivot_trace": pin(medium_trace),
                  "whole_solve_comparison": pin(comparison),
                  "matching_solve_transforms": pin(source_check),
                  "branch_check": pin(branch_check),
                  "interpretation": pin(suite / "README.md"),
                  "designator": pin(Path(__file__).resolve())})
    assert current.read_bytes() == archive.read_bytes() or json.loads(current.read_text()) == manifest
    save(current, manifest)
    print("Designated", manifest["entrypoint"]["path"], flush=True)


if __name__ == "__main__":
    main()
