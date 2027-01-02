"""Verify block4 in single FTRAN and its inherited audits."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time

SUITE = Path(__file__).resolve().parents[1]
ROOT = SUITE.parents[1]
PREVIOUS = ROOT / "diagnostics/ft-single-upper-tail-integrated"
MEASURED = ROOT / "diagnostics/ft-single-upper-block-full"
ARCHIVED = SUITE / "previous-prototype.json"
RESULTS = Path(os.environ.get("FT_SINGLE_BLOCK_AUDITS", SUITE / "results")).resolve()
BASE = "4062e89d050f699fe4f028d5ddeb3f4787cbd951"
prior = runpy.run_path(str(PREVIOUS / "reproduce/audit.py"))
sha, read, save, toml, artifacts, compare, monitor = (
    prior[k] for k in ("sha", "read", "save", "toml", "artifacts", "compare", "monitor")
)
NUMERICAL_KEYS = prior["NUMERICAL_KEYS"]
PLAIN = "runtime-240-plain"
GROUPS = prior["GROUPS"]
CASES = prior["CASES"]
SOURCE_FILES = tuple(SUITE / "reproduce" / name for name in (
    "direct-worker.jl", "medium-worker.jl", "medium-prefix.jl", "ft-monitor-worker.jl",
    "loader.jl", "block4.jl", "audit.py"
)) + (PREVIOUS/"reproduce/loader.jl", PREVIOUS/"reproduce/span16x4.jl")
TRACE = ".toml.trajectory.tsv"


def pinned_path(pin):
    path = ROOT / pin["path"]
    assert sha(path) == pin["sha256"], path
    return path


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
    d = toml(report)
    baseline = toml(PREVIOUS / "results" / report.name)
    assert d["single_upper_block4"] and d["single_upper_span16x4"]
    if case == "medium-prefix":
        assert 0 < d["single_upper_span_uses"] <= d["single_upper_prefix_uses"]
    else:
        assert d["single_upper_span_uses"] == 0
    assert d["single_upper_output_fusion"] and d["single_upper_diagonal"]
    compare(d, baseline, ("single_upper_checks","single_upper_prefix_uses","single_upper_span_uses"))
    if case == "medium-prefix":
        assert 0 < d["single_upper_prefix_uses"] < d["single_upper_checks"]
    else:
        assert d["single_upper_checks"] == d["single_upper_prefix_uses"] == 0
    assert d["paired_lower_index"] and d["lower_proof_version"] == "arrays"
    assert d["paired_rhs_bits"] and d["paired_rhs_checks"] == (2400 if case == "medium-prefix" else 0)
    assert d["paired_rhs_simd"] and d["paired_rhs_simd_checks"] == (2400 if case == "medium-prefix" else 0)
    assert d["paired_rhs_fixed"] and d["paired_rhs_fixed_checks"] == (2400 if case == "medium-prefix" else 0)
    assert d["paired_rhs_post_guard"] and d["paired_rhs_post_guard_checks"] == (2400 if case == "medium-prefix" else 0)
    if case == "medium-prefix":
        assert 0 < d["paired_rhs_post_guard_prefix_uses"] < 2400
    else:
        assert d["paired_rhs_post_guard_prefix_uses"] == 0
    assert d["paired_lower_checks"] == (2400 if case == "medium-prefix" else 0)
    assert d["paired_permutation_fused"] and d["paired_permutation_fixed"]
    assert d["paired_permutation_reuse8"]
    assert d["paired_permutation_reuse8_prefix_uses"] == (2400 if case == "medium-prefix" else 0)
    assert d["paired_permutation_fused_checks"] == (2400 if case == "medium-prefix" else 0)
    assert d["paired_permutation_fused_prefix_uses"] == (2400 if case == "medium-prefix" else 0)
    assert all(d["lower_proof_source_checks"].values())
    assert d["paired_upper_direct_tail"] and d["paired_upper_lookahead"]
    assert d["mode_failures"] == d["backend_fallbacks"] == 0
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert done["returncode"] == 0 and 0 < d["seconds"] <= done["wall_seconds"]
    assert d["paired_upper_swap_boundary"] and d["paired_upper_output_fusion"]
    assert d["paired_upper_singleton_suffix"] and d["paired_upper_singleton_cache"]
    assert d["paired_upper_single_diagonal_check"] and d["paired_rhs_layout"]["interleaved"]
    a = d["adaptive_spans"]
    assert (a["window"], a["on_mean"], a["off_mean"], a["window_bytes"]) == (16,4096,2048,128)
    assert a["on"] - a["off"] == int(a["enabled"])
    if case == "medium-prefix":
        assert a["on"] == 1 and a["enabled"]
    if case.endswith("-audit"):
        assert a["on"] == a["off"] == 0
    if case == PLAIN:
        compare(d, baseline, NUMERICAL_KEYS)
        compare(a, baseline["adaptive_spans"], tuple(a))
        # Also compare every numerical result against the direct entry audit.
        audited = toml(PREVIOUS / "results/runtime-240-audit.toml")
        compare(d, audited, tuple(k for k in NUMERICAL_KEYS if k != "sparse_elimination"))
        assert d["status"] == "OPTIMAL" and d["mode"] == "plain" and a["on"] > 0
        return d
    assert a == baseline["adaptive_spans"]
    keys = NUMERICAL_KEYS
    if case == "medium-prefix":
        # The iteration-limit report has no final solution or primal certificate.
        final_solution = ("objective_bits", "primal_sha256", "original_primal_feasible")
        keys = tuple(key for key in keys if key not in final_solution)
    compare(d, baseline, keys + ("paired_upper_singleton_cache_elements", "upper_refresh_buffer"))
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
    for settings in ({}, {"FT_ADAPT_AUDIT": "1"}, {"FT_ADAPT_WORK": "1"}):
        env = {k:v for k,v in os.environ.items() if not k.startswith("FT_")} | settings
        subprocess.run(["julia", "--startup-file=no", "--check-bounds=yes",
                        "--compiled-modules=existing", "-O1", "-g0",
                        "--project=diagnostics/ft-ftran-history-integrated/snapshot",
                        SUITE / "reproduce/fixtures.jl"],
                       env=env, cwd=ROOT, check=True)
    previous = read(ARCHIVED)
    for pin in previous["source_manifests"].values():
        pinned_path(pin)
    for pin in previous["candidate_definition"]:
        pinned_path(pin)
    return runpy.run_path(str(SUITE / "reproduce/measured.py"))["verify"](globals())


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
    print("Verified single U block4, inherited audits and measured full solves.", flush=True)


if __name__ == "__main__":
    main()
