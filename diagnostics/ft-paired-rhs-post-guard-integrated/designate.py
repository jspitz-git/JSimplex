"""Designate the verified post_guard preparation in paired FTRAN as the current experimental direct FT."""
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
              "fusion_calls", "fusion_oracle_checks", "adaptive_spans", "paired_upper_direct_tail", "paired_upper_lookahead", "paired_lower_index", "paired_lower_checks",
              "paired_rhs_bits", "paired_rhs_checks", "paired_rhs_simd", "paired_rhs_simd_checks",
              "paired_rhs_fixed", "paired_rhs_fixed_checks", "paired_rhs_post_guard",
              "paired_rhs_post_guard_checks", "paired_rhs_post_guard_prefix_uses")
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
    for index, pair in measured.items():
        order = ["reference", "post_guard"]
        if index == "2":
            order.reverse()
        row = dict(order=order)
        for arm, prefix in (("reference", "reference"), ("post_guard", "candidate")):
            row.update({f"{prefix}_{name}": pair[arm][name] for name in ("seconds", "preparation", "rest", "us_per_pair")})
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
    medium = MEASURED / "results/medium-post_guard-2.toml"
    trace = medium.with_suffix(a["TRACE"])
    verify = SUITE / "results/integration-verification.json"
    transforms = SUITE / "reproduce/compare-live.jl"
    readme = SUITE / "README.md"
    save(verify, dict(passed=True, reports=cases, comparison=pin(comparison),
                      reused_medium_certificate=pin(medium), reused_medium_trace=pin(trace),
                      matching_solve_transforms=pin(transforms), previous_prototype=pin(archived)))
    src = [SUITE/"cost.jl", *a["SOURCE_FILES"], Path(__file__).resolve(), *MEASURED.glob("*.jl"), MEASURED/"run.py"]
    references = [SUITE/"results/cost.txt", archived, readme, comparison, verify, MEASURED/"README.md"]
    for case in cases:
        report = SUITE / "results" / f"{case}.toml"
        references.extend(a["artifacts"](report))
        if case.startswith("medium-"):
            references.append(report.with_suffix(a["TRACE"]))
    for arm, index in runpy.run_path(str(MEASURED / "run.py"))["PLAN"]:
        report = MEASURED / "results" / f"medium-{arm}-{index}.toml"
        references.extend((*a["artifacts"](report),report.with_suffix(a["TRACE"]),
                           report.with_suffix(".validated.json")))
        for name in read(report.with_suffix(".started.json"))["sources"]:
            path = MEASURED / name[6:] if name.startswith("suite:") else ROOT / name
            if path != current:
                (src if path.suffix in (".jl",".py") else references).append(path)
    manifest(SUITE / "sources.json", src)
    manifest(SUITE / "references.json", references)
    end = max(read(ROOT / case["process_receipt"]["path"])["ended"] for case in cases.values())
    result = dict(previous, designated_utc=datetime.fromtimestamp(end, timezone.utc).isoformat(),
        authorization="User requested integration of post_guard in paired FTRAN input preparation",
        suite=str(SUITE.relative_to(ROOT)), entrypoint=pin(SUITE / "reproduce/direct-worker.jl"),
        monitor_entrypoint=pin(SUITE / "reproduce/ft-monitor-worker.jl"),
        medium_entrypoint=pin(SUITE / "reproduce/medium-worker.jl"),
        candidate_definition=[*previous["candidate_definition"], pin(SUITE/"reproduce/loader.jl"),
                              pin(SUITE/"reproduce/post-guard.jl")],
        source_manifests={name: pin(SUITE / name) for name in ("sources.json", "references.json")},
        previous_prototype=pin(archived), previous_comparison=previous["last_comparison"],
        new_numerical_runs=len(cases),
        scope="Experimental Float64 direct FT with fused paired U division and output permutation, adaptive "
              "contiguous spans, indexed sparse paired L, ARM64 SIMD with post-scaling zero-pair checks and fixed pointers on paired inputs, four-term loads with a 16-column ARM64 prefetch, the original fallback "
              "and FT/240 default.",
        paired_lower_index=True, paired_rhs_bits=True, paired_rhs_simd=True, paired_rhs_fixed=True, paired_rhs_post_guard=True,
        reusable_audits={k: cases[f"{k}-240-audit"] for k in ("afiro", "sc50a", "runtime")},
        runtime_interval_audits={"640": cases["runtime-640-audit"]},
        evidence={"verification": pin(verify), "medium_certificate": pin(medium), "medium_pivot_trace": pin(trace),
                  "whole_solve_comparison": pin(comparison), "medium_prefix": cases["medium-prefix"],
                  "matching_solve_transforms": pin(transforms), "interpretation": pin(readme),
                  "designator": pin(Path(__file__).resolve())},
        last_comparison={"scope": "Two reversed FT/240 pairs on medium.mps with the post_guard preparation in paired FTRAN on ARM64",
                         "whole_solve_timing_run": True, "evidence": pin(comparison),
                         "medium_pairs": list(comparison_rows(measured))})
    save(current, result)
    print("Designated", result["entrypoint"]["path"], flush=True)


if __name__ == "__main__":
    main()
