"""Designate the verified paired U boundary after row swaps as the current experimental direct FT."""
from datetime import datetime, timezone
from pathlib import Path
import runpy

SUITE = Path(__file__).resolve().parent
ROOT = SUITE.parents[1]
a = runpy.run_path(str(SUITE / "reproduce/audit.py"))
sha, read, save = (a[k] for k in ("sha", "read", "save"))
MEASURED = a["MEASURED"]


def pin(path):
    return {"path": str(path.relative_to(ROOT)), "sha256": sha(path)}


def manifest(path, paths):
    save(path, {str(p.relative_to(ROOT)): sha(p) for p in sorted(set(paths))})


def record(case, d):
    report = SUITE / "results" / f"{case}.toml"
    start, stop = (report.with_suffix(ext) for ext in (".started.json", ".process.json"))
    fields = ("status", "input_sha256", "numerical_options", "core_options", "iterations", "refactorizations",
              "objective_bits", "primal_sha256", "factory_counts", "original_certificate_last",
              "original_primal_feasible", "diagonal_signs", "support_refresh", "lazy_zeros_live",
              "fresh_upper", "upper_refresh_buffer", "paired_upper_single_diagonal_check",
              "paired_upper_singleton_cache", "paired_upper_singleton_cache_elements",
              "paired_upper_singleton_suffix", "paired_upper_output_fusion", "paired_upper_swap_boundary",
              "fusion_calls", "fusion_oracle_checks")
    entry = pin(report) | {k: d[k] for k in fields if k in d} | {
        "start_receipt": pin(start), "process_receipt": pin(stop),
        "recorded_variant": d["variant"], "cpu": read(start)["cpu"]}
    if "unit_btran_oracle" in d:
        entry["exact_unit_btran_checks"] = d["unit_btran_oracle"]["checked"]
        entry["audited_paired_solves"] = d["paired_rhs_layout"]["audit_calls"]
    if "fill_feasibility_trace" in d:
        entry["trajectory"] = pin(report.with_suffix(a["TRACE"])) | {"records": d["fill_feasibility_trace"]["records"]}
    return entry


def comparison_rows(measured):
    fields = ("seconds", "upper_seconds", "maintenance_seconds", "boundary_seconds", "fused_column_share")
    for pair in measured["pairs"]:
        row = dict(order=pair["order"])
        for arm, prefix in (("reference", "reference"), ("candidate", "candidate")):
            row.update({f"{prefix}_{name}": pair["runs"][arm][name] for name in fields})
        yield row


def main():
    current = ROOT / "diagnostics/current-direct-ft.json"
    archived = a["ARCHIVED"]
    previous = read(archived)
    assert current.read_bytes() == archived.read_bytes() or read(current)["suite"] == str(SUITE.relative_to(ROOT))
    for path in previous["candidate_definition"]:
        a["pinned_path"](path)
    measured = a["verify_inputs"]()
    cases = {case: record(case, a["verify_case"](case)) for case in a["CASES"]}
    comparison = MEASURED / "results/summary.json"
    medium = MEASURED / "results/medium-candidate-2.toml"
    trace = medium.with_suffix(a["TRACE"])
    verify = SUITE / "results/integration-verification.json"
    transforms = SUITE / "reproduce/compare-live.jl"
    readme = SUITE / "README.md"
    save(verify, dict(passed=True, reports=cases, comparison=pin(comparison),
                      reused_medium_certificate=pin(medium), reused_medium_trace=pin(trace),
                      matching_solve_transforms=pin(transforms), previous_prototype=pin(archived)))
    diagnostics = ROOT / "diagnostics"
    screen = diagnostics / "ft-paired-upper-swap-boundary-screen"
    src = (*a["SOURCE_FILES"], Path(__file__).resolve(),
           *(MEASURED / name for name in ("run.py", "worker.jl", "timing.jl")),
           *(screen / name for name in ("run.py", "worker.jl", "probe.jl")))
    screen_report = screen / "results/medium-screen.toml"
    references = [archived, readme, comparison, verify, MEASURED / "README.md", screen / "README.md",
                  diagnostics / "ft-paired-upper-output-order-screen/results/medium-screen.summary.json",
                  *a["artifacts"](screen_report), screen_report.with_suffix(a["TRACE"]),
                  screen_report.with_suffix(".summary.json")]
    for case in cases:
        report = SUITE / "results" / f"{case}.toml"
        references.extend(a["artifacts"](report))
        if case.startswith("medium-"):
            references.append(report.with_suffix(a["TRACE"]))
    for index, pair in enumerate(measured["pairs"], 1):
        for arm in pair["order"]:
            report = MEASURED / "results" / f"medium-{arm}-{index}.toml"
            references.extend((*a["artifacts"](report), report.with_suffix(a["TRACE"])))
    manifest(SUITE / "sources.json", src)
    manifest(SUITE / "references.json", references)
    end = max(read(ROOT / case["process_receipt"]["path"])["ended"] for case in cases.values())
    result = dict(previous, designated_utc=datetime.fromtimestamp(end, timezone.utc).isoformat(),
        authorization="User requested integration of the measured boundary retention after certified FT row swaps",
        suite=str(SUITE.relative_to(ROOT)), entrypoint=pin(SUITE / "reproduce/direct-worker.jl"),
        monitor_entrypoint=pin(SUITE / "reproduce/ft-monitor-worker.jl"),
        medium_entrypoint=pin(SUITE / "reproduce/medium-worker.jl"),
        candidate_definition=[*previous["candidate_definition"], pin(SUITE / "reproduce/swap-boundary-loader.jl")],
        source_manifests={name: pin(SUITE / name) for name in ("sources.json", "references.json")},
        previous_prototype=pin(archived), previous_comparison=previous["last_comparison"],
        new_numerical_runs=len(cases),
        scope="Experimental Float64 direct FT with fused paired U division and output permutation, a certified "
              "singleton boundary retained across certified rotations with working-row swaps, the original fallback "
              "and FT/240 default.",
        reusable_audits={k: cases[f"{k}-240-audit"] for k in ("afiro", "sc50a", "runtime")},
        runtime_interval_audits={"640": cases["runtime-640-audit"]},
        evidence={"verification": pin(verify), "medium_certificate": pin(medium), "medium_pivot_trace": pin(trace),
                  "whole_solve_comparison": pin(comparison), "medium_prefix": cases["medium-prefix"],
                  "matching_solve_transforms": pin(transforms), "interpretation": pin(readme),
                  "designator": pin(Path(__file__).resolve())},
        last_comparison={"scope": "Two sequential reversed whole-solve medium FT/240 pairs",
                         "whole_solve_timing_run": True, "evidence": pin(comparison),
                         "medium_pairs": list(comparison_rows(measured))})
    save(current, result)
    print("Designated", result["entrypoint"]["path"], flush=True)


if __name__ == "__main__":
    main()
