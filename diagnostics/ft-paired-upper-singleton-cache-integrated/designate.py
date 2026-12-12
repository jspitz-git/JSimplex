"""Designate the verified singleton diagonal cache as the current experimental FT."""
from datetime import datetime, timezone
from pathlib import Path
import runpy

SUITE = Path(__file__).resolve().parent
ROOT = SUITE.parents[1]
a = runpy.run_path(str(SUITE/"reproduce/audit.py"))
sha, read, save = (a[k] for k in ("sha","read","save"))


def pin(path):
    return {"path":str(path.relative_to(ROOT)), "sha256":sha(path)}


def manifest(path, paths):
    save(path,{str(p.relative_to(ROOT)):sha(p) for p in sorted(set(paths))})


def record(case, d):
    report=SUITE/"results"/f"{case}.toml"
    start,stop=(report.with_suffix(ext) for ext in (".started.json",".process.json"))
    fields=("status","input_sha256","numerical_options","core_options","iterations","refactorizations",
            "objective_bits","primal_sha256","factory_counts","original_certificate_last",
            "original_primal_feasible","diagonal_signs","support_refresh","lazy_zeros_live",
            "fresh_upper","upper_refresh_buffer","paired_upper_single_diagonal_check",
            "paired_upper_singleton_cache","paired_upper_singleton_cache_elements")
    entry=pin(report) | {k:d[k] for k in fields if k in d} | {
        "start_receipt":pin(start), "process_receipt":pin(stop),
        "recorded_variant":d["variant"], "cpu":read(start)["cpu"]}
    if "unit_btran_oracle" in d:
        entry["exact_unit_btran_checks"]=d["unit_btran_oracle"]["checked"]
        entry["audited_paired_solves"]=d["paired_rhs_layout"]["audit_calls"]
    if "fill_feasibility_trace" in d:
        entry["trajectory"]=pin(report.with_suffix(".toml.trajectory.tsv")) | {
            "records":d["fill_feasibility_trace"]["records"]}
    return entry


def main():
    current=ROOT/"diagnostics/current-direct-ft.json"
    archived=SUITE/"previous-prototype.json"
    assert current.read_bytes()==archived.read_bytes()
    previous=read(archived)
    for source in previous["candidate_definition"]:
        assert sha(ROOT/source["path"]) == source["sha256"]
    measured=a["verify_inputs"]()
    cases={case:record(case,a["verify_run"](case)) for case in a["CASES"]}
    comparison=a["MEASURED"]/"results/summary.json"
    medium=a["MEASURED"]/"results/medium-cached-2.toml"
    trace=medium.with_suffix(".toml.trajectory.tsv")
    verify=SUITE/"results/integration-verification.json"
    save(verify,dict(passed=True, reports=cases, comparison=pin(comparison),
                     reused_medium_certificate=pin(medium), reused_medium_trace=pin(trace),
                     matching_solve_transforms=pin(SUITE/"reproduce/compare-live.jl"),
                     previous_prototype=pin(archived)))
    src=[*a["SOURCE_FILES"], Path(__file__).resolve(), a["MEASURED"]/"run.py",
         a["MEASURED"]/"worker.jl", a["SCREEN"]/"cache-probe.jl",
         SUITE/"reproduce/initial-harness/audit.py"]
    references=[archived, SUITE/"README.md", comparison, verify, a["SCREEN"]/"results/live-summary.json"]
    for case in cases:
        report=SUITE/"results"/f"{case}.toml"
        references.extend(a["artifacts"](report))
        if case.startswith("medium-"):
            references.append(report.with_suffix(".toml.trajectory.tsv"))
    for number,pair in enumerate(measured["pairs"],1):
        for arm in pair["order"]:
            report=a["MEASURED"]/"results"/f"medium-{arm}-{number}.toml"
            references.extend((*a["artifacts"](report),report.with_suffix(".toml.trajectory.tsv")))
    manifest(SUITE/"sources.json",src)
    manifest(SUITE/"references.json",references)
    end=max(read(ROOT/x["process_receipt"]["path"])["ended"] for x in cases.values())
    result=dict(previous,designated_utc=datetime.fromtimestamp(end,timezone.utc).isoformat(),
        authorization="User requested integration of the measured flat singleton diagonal cache in paired upper substitution",
        suite=str(SUITE.relative_to(ROOT)),entrypoint=pin(SUITE/"reproduce/direct-worker.jl"),
        monitor_entrypoint=pin(SUITE/"reproduce/ft-monitor-worker.jl"),
        medium_entrypoint=pin(SUITE/"reproduce/medium-worker.jl"),
        candidate_definition=[*previous["candidate_definition"],pin(SUITE/"reproduce/cache.jl"),
                              pin(SUITE/"reproduce/singleton-cache.jl")],
        source_manifests={name:pin(SUITE/name) for name in ("sources.json","references.json")},
        previous_prototype=pin(archived),previous_comparison=previous["last_comparison"],
        new_numerical_runs=sum(c["status"]=="OPTIMAL" for c in cases.values()),
        scope="Experimental Float64 direct FT with a reusable flat cache for certified singleton diagonals in "
              "paired upper substitution, the original fallback and FT/240 default.",
        reusable_audits={k:cases[f"{k}-240-audit"] for k in ("afiro","sc50a","runtime")},
        runtime_interval_audits={"640":cases["runtime-640-audit"]},
        evidence={"verification":pin(verify),"medium_certificate":pin(medium),"medium_pivot_trace":pin(trace),
                  "whole_solve_comparison":pin(comparison),"medium_prefix":cases["medium-prefix"],
                  "matching_solve_transforms":pin(SUITE/"reproduce/compare-live.jl"),
                  "interpretation":pin(SUITE/"README.md"),"designator":pin(Path(__file__).resolve())},
        last_comparison={"scope":"Two sequential reversed whole-solve medium FT/240 pairs",
                         "whole_solve_timing_run":True,"evidence":pin(comparison),
                         "medium_pairs":[dict(order=p["order"],reference_seconds=p["runs"]["reference"]["seconds"],
                            candidate_seconds=p["runs"]["cached"]["seconds"],
                            reference_upper_seconds=p["runs"]["reference"]["upper_seconds"],
                            candidate_upper_seconds=p["runs"]["cached"]["upper_seconds"],
                            candidate_maintenance_seconds=p["runs"]["cached"]["maintenance_seconds"]) for p in measured["pairs"]]})
    save(current,result)
    print("Designated",result["entrypoint"]["path"],flush=True)


if __name__=="__main__":
    main()
