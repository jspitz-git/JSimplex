"""Designate the verified adaptive paired U output as the current experimental direct FT."""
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
              "fusion_calls", "fusion_oracle_checks", "adaptive_spans")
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
    fields = ("seconds", "upper_with_publication", "division_output_seconds", "maintenance_seconds", "adaptive")
    for pair in measured["models"]["medium"]:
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
    check = MEASURED / "results/net12-check.toml"
    src = [*a["SOURCE_FILES"], Path(__file__).resolve(), SUITE/"reproduce/measured.py"]
    references = [archived, readme, comparison, verify, MEASURED/"README.md",
                  check, check.with_suffix(a["TRACE"])]
    for case in cases:
        report = SUITE / "results" / f"{case}.toml"
        references.extend(a["artifacts"](report))
        if case.startswith("medium-"):
            references.append(report.with_suffix(a["TRACE"]))
    for model, pairs in measured["models"].items():
        for index, pair in enumerate(pairs,1):
            for arm in pair["order"]:
                report = MEASURED / "results" / f"{model}-{arm}-{index}.toml"
                references.extend((*a["artifacts"](report),report.with_suffix(a["TRACE"]),
                                   report.with_suffix(".validated.json")))
                receipt = read(report.with_suffix(".started.json"))
                checkout = Path(receipt["cmd"][9]).parents[2]
                for name in receipt["sources"]:
                    path = ROOT / Path(name).relative_to(checkout)
                    if path != current:
                        (src if path.suffix in (".jl",".py") else references).append(path)
    manifest(SUITE / "sources.json", src)
    manifest(SUITE / "references.json", references)
    end = max(read(ROOT / case["process_receipt"]["path"])["ended"] for case in cases.values())
    result = dict(previous, designated_utc=datetime.fromtimestamp(end, timezone.utc).isoformat(),
        authorization="User requested integration of adaptive contiguous spans for the paired U solve",
        suite=str(SUITE.relative_to(ROOT)), entrypoint=pin(SUITE / "reproduce/direct-worker.jl"),
        monitor_entrypoint=pin(SUITE / "reproduce/ft-monitor-worker.jl"),
        medium_entrypoint=pin(SUITE / "reproduce/medium-worker.jl"),
        candidate_definition=[*previous["candidate_definition"], pin(SUITE/"reproduce/loader.jl"),
                              pin(SUITE/"reproduce/output.jl"), pin(MEASURED/"adaptive.jl"),
                              pin(diagnostics/"ft-paired-upper-contiguous-screen/spans.jl")],
        source_manifests={name: pin(SUITE / name) for name in ("sources.json", "references.json")},
        previous_prototype=pin(archived), previous_comparison=previous["last_comparison"],
        new_numerical_runs=len(cases),
        scope="Experimental Float64 direct FT with fused paired U division and output permutation, adaptive "
              "contiguous spans on the certified singleton prefix, the original fallback "
              "and FT/240 default.",
        adaptive_spans=dict(window=16, enable_at=4096, disable_below=2048, min_span=8),
        reusable_audits={k: cases[f"{k}-240-audit"] for k in ("afiro", "sc50a", "runtime")},
        runtime_interval_audits={"640": cases["runtime-640-audit"]},
        evidence={"verification": pin(verify), "medium_certificate": pin(medium), "medium_pivot_trace": pin(trace),
                  "whole_solve_comparison": pin(comparison), "medium_prefix": cases["medium-prefix"],
                  "matching_solve_transforms": pin(transforms), "interpretation": pin(readme),
                  "designator": pin(Path(__file__).resolve())},
        last_comparison={"scope": "Two reversed FT/240 pairs on each of medium, runtime, net12, bab5 and air04",
                         "whole_solve_timing_run": True, "evidence": pin(comparison),
                         "medium_pairs": list(comparison_rows(measured))})
    save(current, result)
    print("Designated", result["entrypoint"]["path"], flush=True)


if __name__ == "__main__":
    main()
