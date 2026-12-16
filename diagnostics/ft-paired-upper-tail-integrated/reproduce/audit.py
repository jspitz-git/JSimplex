"""Verify the direct tail of the paired U solve and its inherited audits."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time

SUITE = Path(__file__).resolve().parents[1]
ROOT = SUITE.parents[1]
PREVIOUS = ROOT / "diagnostics/ft-paired-upper-adaptive-spans-integrated"
MEASURED = ROOT / "diagnostics/ft-paired-upper-tail-full"
ARCHIVED = SUITE / "previous-prototype.json"
RESULTS = Path(os.environ.get("FT_UPPER_TAIL_AUDITS", SUITE / "results")).resolve()
BASE = "9311b09e5ac10997eb9b3edc7c013fed3f472738"
prior = runpy.run_path(str(PREVIOUS / "reproduce/audit.py"))
sha, read, save, toml, artifacts, compare, monitor = (
    prior[k] for k in ("sha", "read", "save", "toml", "artifacts", "compare", "monitor")
)
NUMERICAL_KEYS = prior["NUMERICAL_KEYS"]
PLAIN = "runtime-240-plain"
GROUPS = (*prior["GROUPS"], (PLAIN,))
CASES = (*prior["CASES"], PLAIN)
SOURCE_FILES = (*sorted(SUITE.joinpath("reproduce").glob("*.jl")), Path(__file__).resolve(),
                SUITE/"reproduce/measured.py", PREVIOUS/"reproduce/loader.jl", PREVIOUS/"reproduce/output.jl")
TRACE = ".toml.trajectory.tsv"


def pinned_path(pin):
    path = ROOT / pin["path"]
    assert sha(path) == pin["sha256"], path
    return path


def source_pins():
    return {str(p.relative_to(ROOT)): sha(p) for p in SOURCE_FILES}


def setup(case, cpu, checkout, out):
    key = "runtime-240-audit" if case == PLAIN else case
    cmd, settings = prior["setup"](key, cpu, checkout, out)
    if case == PLAIN:
        assert cmd[11] == "audit"
        cmd[11] = "plain"
        settings = read(ARCHIVED)["plain_environment"]
    cmd[9] = str(Path(checkout) / SUITE.relative_to(ROOT) / "reproduce" / Path(cmd[9]).name)
    return cmd, settings


def verify_case(case):
    report, start, stop = artifacts(RESULTS / f"{case}.toml")
    receipt, done = read(start), read(stop)
    assert (receipt["cmd"], receipt["settings"]) == setup(case, receipt["cpu"], receipt["checkout"], receipt["output"])
    assert receipt["sources"] == source_pins()
    d = toml(report)
    if case == PLAIN:
        # Sparse elimination counters are collected only in audit mode.
        # The previous timing pairs also have a verified plain FT/240 report.
        evidence = read(ARCHIVED)["evidence"]
        summary = pinned_path(evidence["whole_solve_comparison"])
        reference = summary.parent / "runtime-candidate-2.toml"
        row = read(summary)["models"]["runtime"][1]["runs"]["candidate"]
        assert sha(reference) == row["report_sha256"]
        baseline = toml(reference)
        assert baseline["mode"] == "plain" and not baseline["sparse_elimination"]["audited"]
        assert not baseline["btran_alarm_refactorizations"]
    else:
        baseline = toml(PREVIOUS / "results" / report.name)
    assert d["paired_upper_direct_tail"]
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
    subprocess.run(["julia", "--startup-file=no", SUITE / "reproduce/fixtures.jl"], cwd=ROOT, check=True)
    for pin in read(ARCHIVED)["candidate_definition"]:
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
    print("Verified integrated direct tail, inherited audits and measured full solves.", flush=True)


if __name__ == "__main__":
    main()
