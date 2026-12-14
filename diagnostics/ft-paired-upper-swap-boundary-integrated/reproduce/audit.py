"""Verify the paired U boundary after certified FT row swaps and its inherited audits."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time

SUITE = Path(__file__).resolve().parents[1]
ROOT = SUITE.parents[1]
PREVIOUS = ROOT / "diagnostics/ft-paired-upper-rotation-boundary-integrated"
MEASURED = ROOT / "diagnostics/ft-paired-upper-swap-boundary-full"
ARCHIVED = SUITE / "previous-prototype.json"
RESULTS = Path(os.environ.get("FT_UPPER_SWAP_BOUNDARY_AUDITS", SUITE / "results")).resolve()
BASE = "ff8e3958338d06b4ab68705bb4a88729458077b9"
prior = runpy.run_path(str(PREVIOUS / "reproduce/audit.py"))
sha, read, save, toml, artifacts, compare, monitor = (
    prior[k] for k in ("sha", "read", "save", "toml", "artifacts", "compare", "monitor")
)
NUMERICAL_KEYS = prior["NUMERICAL_KEYS"]
GROUPS = prior["GROUPS"]
CASES = prior["CASES"]
SOURCE_FILES = (*sorted(SUITE.joinpath("reproduce").glob("*.jl")), Path(__file__).resolve())
TRACE = ".toml.trajectory.tsv"


def pinned_path(pin):
    path = ROOT / pin["path"]
    assert sha(path) == pin["sha256"], path
    return path


def verify_measured():
    summary = read(MEASURED / "results/summary.json")
    assert summary["head"] == BASE and summary["complete"] and summary["cpu"] == 2
    orders = (["reference", "candidate"], ["candidate", "reference"])
    assert [pair["order"] for pair in summary["pairs"]] == list(orders)
    evidence = read(ARCHIVED)["evidence"]
    precedent = pinned_path(evidence["medium_certificate"])
    expected = toml(precedent)
    trace = pinned_path(evidence["medium_pivot_trace"]).read_bytes()
    model = ROOT / "diagnostics/medium-equality-sparsification/inputs/medium.mps"
    assert sha(model) == expected["input_sha256"]
    settings_ref = read(precedent.with_suffix(".started.json"))
    settings_root = str(Path(settings_ref["cmd"][9]).parents[2])
    previous_end = 0
    for index, pair in enumerate(summary["pairs"], 1):
        for arm in pair["order"]:
            report, start, stop = artifacts(MEASURED / "results" / f"medium-{arm}-{index}.toml")
            receipt, done = read(start), read(stop)
            cmd = receipt["cmd"]
            old_root = Path(cmd[9]).parents[2]
            assert receipt["head"] == BASE and receipt["cpu"] == 2
            assert Path(cmd[9]).relative_to(old_root) == MEASURED.relative_to(ROOT) / "worker.jl"
            assert cmd[:3] == ["taskset", "-c", "2"] and cmd[-5:-2] == ["candidate", "plain", "medium"]
            settings = {k: v.replace(settings_root + "/", str(old_root) + "/")
                        for k, v in settings_ref["settings"].items() if not k.startswith("FT_BOUNDARY_FULL_")}
            assert receipt["settings"] == dict(settings, FT_SWAP_FULL_ARM=arm, FT_SWAP_FULL_LIMIT="0")
            for name, digest in receipt["sources"].items():
                relative = Path(name).relative_to(old_root)
                local = ARCHIVED if relative == Path("diagnostics/current-direct-ft.json") else ROOT / relative
                assert sha(local) == digest, name
            assert previous_end <= receipt["started"] < done["ended"] and done["returncode"] == 0
            previous_end = done["ended"]
            d = toml(report)
            compare(d, expected, NUMERICAL_KEYS + ("btran_alarm_refactorizations",))
            assert monitor(d) == monitor(expected)
            assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
            assert d["paired_upper_singleton_cache"] and d["paired_upper_singleton_cache_elements"] == 343462
            saved = pair["runs"][arm]
            saved_trace = report.with_suffix(TRACE)
            assert saved_trace.read_bytes() == trace
            assert sha(report) == saved["report_sha256"] and sha(saved_trace) == saved["trace_sha256"]
            assert d["fill_feasibility_trace"]["records"] == saved["trace_records"] == 2883
            assert 0 < d["seconds"] == saved["seconds"] <= done["wall_seconds"]
            assert d["paired_upper_singleton_suffix"] and d["paired_upper_single_diagonal_check"]
            assert d["paired_upper_output_fusion"]
            m = d["paired_upper_swap_boundary_full"]
            assert m == saved["timing"] and m["calls"] == 172891 and m["arm"] == arm
            assert m["columns"] == 59381488012 and m["cache_hits"] == 172517
            assert m["fused_calls"] == m["cache_hits"]
            assert m["fused_calls"] <= m["fused_columns"] <= m["columns"]
            assert 0 < m["boundary_ns"] <= m["support_ns"] + m["suffix_ns"]
            assert 0 < m["swap_updates"] <= m["boundary_updates"]
            assert 0 < m["growth_checks"] <= 64 * m["boundary_updates"]
            if arm == "candidate":
                assert m["growth_checks"] == m["boundary_updates"]
            assert saved["fused_column_share"] == m["fused_columns"] / m["columns"]
            assert saved["maintenance_seconds"] == sum(m[k] for k in ("prepare_ns", "support_ns", "suffix_ns")) / 1e9
            assert saved["upper_seconds"] == m["upper_ns"] / 1e9
            assert saved["boundary_seconds"] == m["boundary_ns"] / 1e9
        for key, change in pair["changes"].items():
            reference, candidate = (pair["runs"][arm][key] for arm in ("reference", "candidate"))
            assert change == dict(delta=candidate - reference, pct=100 * (candidate / reference - 1)), key
    return summary


def source_pins():
    return {str(p.relative_to(ROOT)): sha(p) for p in SOURCE_FILES}


def setup(case, cpu, checkout, out):
    cmd, settings = prior["setup"](case, cpu, checkout, out)
    cmd[9] = str(Path(checkout) / SUITE.relative_to(ROOT) / "reproduce" / Path(cmd[9]).name)
    return cmd, settings


def verify_case(case):
    report, start, stop = artifacts(RESULTS / f"{case}.toml")
    receipt, done = read(start), read(stop)
    assert (receipt["cmd"], receipt["settings"]) == setup(case, receipt["cpu"], receipt["checkout"], receipt["output"])
    assert receipt["sources"] == source_pins()
    d, baseline = toml(report), toml(PREVIOUS / "results" / report.name)
    assert done["returncode"] == 0 and 0 < d["seconds"] <= done["wall_seconds"]
    assert d["paired_upper_swap_boundary"] and d["paired_upper_output_fusion"]
    assert d["paired_upper_singleton_suffix"] and d["paired_upper_singleton_cache"]
    assert d["paired_upper_single_diagonal_check"] and d["paired_rhs_layout"]["interleaved"]
    keys = NUMERICAL_KEYS
    if case == "medium-prefix":
        # The iteration-limit report has no final solution or primal certificate.
        final_solution = ("objective_bits", "primal_sha256", "original_primal_feasible")
        keys = tuple(key for key in keys if key not in final_solution)
    compare(d, baseline, keys + ("paired_upper_singleton_cache_elements", "upper_refresh_buffer"))
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert d["mode_failures"] == d["backend_fallbacks"] == 0
    if case == "medium-prefix":
        assert d["status"] == "ITERATION_LIMIT" and d["iterations"] == 2400
        assert d["paired_upper_singleton_cache_elements"] == 343462
        assert d["fusion_calls"] == 2400 and d["fusion_oracle_checks"] == 25
    else:
        compare(d, baseline, ("fresh_upper", "diagonal_signs", "support_refresh", "lazy_zeros_live"))
        assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
        if case.endswith("-audit"):
            compare(d, baseline, ("events_sha256", "guard_results_sha256", "sampled_states_sha256", "guard_counts"))
            for key in ("spike", "paired_ftran", "adaptive_ftran", "btran", "unit_btran_oracle", "sparse_route"):
                assert d[key]["counts"] == baseline[key]["counts"], key
            assert d["paired_rhs_layout"]["audit_calls"] == baseline["paired_rhs_layout"]["audit_calls"] > 0
        else:
            assert monitor(d) == monitor(baseline)
            assert d.get("btran_alarm_refactorizations") == baseline.get("btran_alarm_refactorizations")
    if case.startswith("medium-"):
        compare(d["fill_feasibility_trace"], baseline["fill_feasibility_trace"], ("records", "stride"))
        assert report.with_suffix(TRACE).read_bytes() == (PREVIOUS / "results" / report.name).with_suffix(TRACE).read_bytes()
    return d


def run_group(group, cpu):
    for case in group:
        report, start, stop = artifacts(RESULTS / f"{case}.toml")
        if stop.exists():
            verify_case(case)
            continue
        assert not start.exists() and not report.exists()
        cmd, settings = setup(case, cpu, ROOT, report)
        started = time.time()
        save(start, dict(cmd=cmd, settings=settings, cpu=cpu, checkout=str(ROOT),
                         output=str(report), started=started, sources=source_pins()))
        env = {k: v for k, v in os.environ.items() if not k.startswith("FT_")} | settings
        print("START", case, "CPU", cpu, flush=True)
        with report.with_suffix(".log").open("x") as log:
            process = subprocess.run(cmd, env=env, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
        ended = time.time()
        save(stop, dict(returncode=process.returncode, wall_seconds=ended - started, ended=ended))
        process.check_returncode()
        verify_case(case)


def verify_inputs():
    subprocess.run([sys.executable, "-B", PREVIOUS / "reproduce/audit.py"], cwd=ROOT, check=True)
    subprocess.run(["julia", "--startup-file=no", SUITE / "reproduce/compare-live.jl"], cwd=ROOT, check=True)
    return verify_measured()


def main():
    args = sys.argv[1:]
    assert args in ([], ["--run"])
    verify_inputs()
    if args:
        RESULTS.mkdir(parents=True, exist_ok=True)
        with ThreadPoolExecutor(max_workers=len(GROUPS)) as pool:
            jobs = [pool.submit(run_group, group, cpu) for cpu, group in enumerate(GROUPS, 2)]
            for job in jobs:
                job.result()
    else:
        for name in ("sources.json", "references.json"):
            for path, digest in read(SUITE / name).items():
                assert sha(ROOT / path) == digest, path
    for case in CASES:
        d = verify_case(case)
        print(case, d["status"], d["iterations"], d["refactorizations"], flush=True)
    print("Verified the integrated boundary after row swaps, inherited audits and the measured medium certificate.", flush=True)


if __name__ == "__main__":
    main()
