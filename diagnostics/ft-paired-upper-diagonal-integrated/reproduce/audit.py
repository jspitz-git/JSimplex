"""Run the integrated direct FT audits and verify them from any checkout path."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import runpy
import sys
import time
import tomllib

SUITE = Path(__file__).resolve().parents[1]
ROOT = SUITE.parents[1]
PREVIOUS = ROOT / "diagnostics/ft-upper-refresh-buffer-integrated"
MEASURED = ROOT / "diagnostics/ft-paired-upper-diagonal-full"
SCREEN = ROOT / "diagnostics/ft-paired-upper-diagonal-screen"
RESULTS = Path(os.environ.get("FT_PAIRED_UPPER_AUDITS", SUITE/"results")).resolve()
GROUPS = (
    ("runtime-240-audit",),
    ("runtime-640-audit",),
    ("afiro-240-audit", "sc50a-240-audit", "runtime-640-passive", "runtime-640-refactor"),
    ("medium-loader-640-refactor", "medium-prefix"),
)
CASES = tuple(case for group in GROUPS for case in group)
BASE = "8f3466ecedd6c6472974cf8bb1e8c688d3719aa1"
NUMERICAL_KEYS = (
    "status", "iterations", "refactorizations", "objective_bits", "primal_sha256",
    "numerical_options", "core_options", "input_sha256", "factory_counts",
    "original_primal_feasible", "original_certificate_last", "original_certificate_calls",
    "original_certificate_true_calls", "backend_fallbacks", "mode_failures", "basis_update",
    "julia_threads", "blas_threads", "ast_body_checks", "sparse_elimination",
)
SOURCE_FILES = tuple(sorted(SUITE.joinpath("reproduce").glob("*.jl"))) + (Path(__file__).resolve(),)
ADOPTION = "paired_upper_single_diagonal_check"


# Historical runners import these helpers through the current prototype.
# Inherit the SHA function so their portable checkout adapter still applies.
previous = runpy.run_path(str(PREVIOUS/"reproduce/audit.py"))
sha, stamp, acquire, base, EXPORT = (previous[k] for k in ("sha", "stamp", "acquire", "base", "EXPORT"))


def read(path):
    return json.loads(path.read_text())


def toml(path):
    return tomllib.loads(path.read_text())


def save(path, data):
    temporary = path.with_suffix(path.suffix+".tmp")
    temporary.write_text(json.dumps(data, indent=2)+"\n")
    temporary.replace(path)


def source_pins():
    return {str(p.relative_to(ROOT)): sha(p) for p in SOURCE_FILES}


def monitor(d):
    samples = d["btran_monitor"]
    return dict(samples, cycles=[{k:v for k,v in c.items() if not k.startswith("sample_ns")}
                                 for c in samples["cycles"]])


def compare_report(report, prior, keys):
    for k in keys:
        assert report[k] == prior[k], k


def artifacts(path):
    return (path, path.with_suffix(".started.json"), path.with_suffix(".process.json"))


def verify_measured():
    summary = read(MEASURED / "results/summary.json")
    assert summary["head"] == BASE and summary["complete"] and summary["cpu"] == 2
    orders = (["reference","physical"], ["physical","reference"])
    assert [pair["order"] for pair in summary["pairs"]] == list(orders)
    old = read(PREVIOUS/"results/integration-verification.json")
    for key in ("reused_medium_certificate", "reused_medium_trace"):
        pin = old[key]
        assert sha(ROOT/pin["path"]) == pin["sha256"]
    expected = toml(ROOT/old["reused_medium_certificate"]["path"])
    trace = (ROOT/old["reused_medium_trace"]["path"]).read_bytes()
    model = ROOT/"diagnostics/medium-equality-sparsification/inputs/medium.mps"
    assert sha(model) == expected["input_sha256"]
    previous_end = 0
    for index,pair in enumerate(summary["pairs"],1):
        for arm in pair["order"]:
            report,start,stop = artifacts(MEASURED/"results"/f"medium-{arm}-{index}.toml")
            receipt,finished = read(start),read(stop)
            assert receipt["head"] == BASE
            cmd = receipt["cmd"]
            old_root = Path(cmd[9]).parents[2]
            assert Path(cmd[9]).relative_to(old_root) == MEASURED.relative_to(ROOT)/"worker.jl"
            assert cmd[:3] == ["taskset","-c","2"] and cmd[-5:-2] == ["candidate","plain","medium"]
            settings = receipt["settings"]
            assert settings["FT_PAIRED_UPPER_ARM"] == arm and settings["FT_PAIRED_UPPER_LIMIT"] == "0"
            assert settings["FT_PAIR_LAYOUT"] == "interleaved" and settings["FT_REFACTOR_INTERVAL"] == "240"
            for name,digest in receipt["sources"].items():
                assert sha(ROOT/Path(name).relative_to(old_root)) == digest, name
            assert previous_end <= receipt["started"] < finished["ended"] and finished["returncode"] == 0
            previous_end = finished["ended"]
            d = toml(report)
            compare_report(d,expected,NUMERICAL_KEYS)
            assert d["status"]=="OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
            assert monitor(d) == monitor(expected)
            assert d["btran_alarm_refactorizations"] == expected["btran_alarm_refactorizations"]
            assert d["paired_upper_live"]["arm"] == arm and d["paired_upper_live"]["calls"] == 172891
            assert d["paired_upper_live"]["columns"] == 59381488012
            assert d["fill_feasibility_trace"]["records"] == 2883
            measured_trace = report.with_suffix(".toml.trajectory.tsv")
            assert measured_trace.read_bytes() == trace
            saved = pair["runs"][arm]
            assert sha(report) == saved["report_sha256"] and sha(measured_trace) == saved["trace_sha256"]
            assert 0 < d["seconds"] == saved["seconds"] <= finished["wall_seconds"]
    return summary


def setup(case, cpu, checkout, out):
    if case == "medium-prefix":
        receipt = read(MEASURED/"results/medium-physical-2.started.json")
        old_root = str(Path(receipt["cmd"][9]).parents[2])
    else:
        receipt = read(PREVIOUS/"results"/f"{case}.started.json")
        old_root = receipt["checkout"]
    def relocate(value):
        return value.replace(old_root+"/", str(checkout)+"/")
    cmd = [relocate(arg) for arg in receipt["cmd"]]
    i = next(i for i,arg in enumerate(cmd) if arg.endswith("/worker.jl") or arg.endswith("-worker.jl"))
    name = "medium-prefix.jl" if case == "medium-prefix" else Path(cmd[i]).name
    cmd[i] = str(Path(checkout)/SUITE.relative_to(ROOT)/"reproduce"/name)
    cmd[2],cmd[-2] = str(cpu),str(out)
    assert cmd[:2] == ["taskset", "-c"]
    settings = {key:relocate(value) for key,value in receipt["settings"].items()
                if key not in ("FT_PAIRED_UPPER_ARM", "FT_PAIRED_UPPER_LIMIT")}
    settings["FT_UPPER_BUFFER_STATS"] = "1"
    return cmd,settings


def verify_run(case):
    path = RESULTS/f"{case}.toml"
    report,start_path,stop_path = artifacts(path)
    start,stop = read(start_path),read(stop_path)
    assert (start["cmd"],start["settings"]) == setup(case,start["cpu"],start["checkout"],start["output"])
    expected = source_pins()
    runner = str(Path(__file__).resolve().relative_to(ROOT))
    if start["sources"][runner] != expected[runner]:
        # Preserve the original receipts from the completed entry points.
        known = [sha(SUITE/"reproduce"/name/"audit.py")
                 for name in ("initial-harness", "prefix-harness")]
        assert start["sources"][runner] in known
        expected[runner] = start["sources"][runner]
    assert start["sources"] == expected
    d,prior = toml(report),toml(PREVIOUS/"results"/path.name)
    assert stop["returncode"] == 0 and 0 < d["seconds"] <= stop["wall_seconds"]
    assert d[ADOPTION] and d["paired_rhs_layout"]["interleaved"]
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert d["backend_fallbacks"] == d["mode_failures"] == 0
    if case == "medium-prefix":
        keys = ("status","iterations","refactorizations","core_options","input_sha256",
                "factory_counts","upper_refresh_buffer")
        compare_report(d,prior,keys)
        assert d["iterations"] == 2400 and d["status"] == "ITERATION_LIMIT"
    else:
        compare_report(d,prior,NUMERICAL_KEYS + ("upper_refresh_buffer", "fresh_upper", "diagonal_signs",
                                                 "support_refresh", "lazy_zeros_live"))
        assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
        if case.endswith("-audit"):
            compare_report(d,prior,("events_sha256", "guard_results_sha256", "sampled_states_sha256", "guard_counts"))
            for key in ("spike", "paired_ftran", "adaptive_ftran", "btran", "unit_btran_oracle", "sparse_route"):
                assert d[key]["counts"] == prior[key]["counts"], key
            assert d["paired_rhs_layout"]["audit_calls"] == prior["paired_rhs_layout"]["audit_calls"] > 0
        else:
            assert monitor(d) == monitor(prior)
            assert d.get("btran_alarm_refactorizations") == prior.get("btran_alarm_refactorizations")
    if case.startswith("medium-"):
        compare_report(d["fill_feasibility_trace"], prior["fill_feasibility_trace"], ("records","stride"))
        suffix = ".toml.trajectory.tsv"
        assert path.with_suffix(suffix).read_bytes() == (PREVIOUS/"results"/path.name).with_suffix(suffix).read_bytes()
    return d


def run(case,cpu):
    output = RESULTS/f"{case}.toml"
    if output.with_suffix(".process.json").exists():
        verify_run(case)
        return
    cmd,settings = setup(case,cpu,ROOT,output)
    assert not output.exists() and not output.with_suffix(".started.json").exists()
    started=time.time()
    save(output.with_suffix(".started.json"),dict(cmd=cmd, settings=settings, cpu=cpu,
        checkout=str(ROOT), output=str(output), started=started, sources=source_pins()))
    env = {k:v for k,v in os.environ.items() if not k.startswith("FT_")} | settings
    print("START",case,"CPU",cpu,flush=True)
    with output.with_suffix(".log").open("x") as log:
        process = subprocess.run(cmd,env=env,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT)
    ended=time.time()
    save(output.with_suffix(".process.json"),dict(returncode=process.returncode,wall_seconds=ended-started,ended=ended))
    process.check_returncode()
    d=verify_run(case)
    print("VERIFIED",case,d["status"],d["iterations"],d["refactorizations"],flush=True)


def run_group(group,cpu):
    for case in group:
        run(case,cpu)


def verify_inputs():
    subprocess.run([sys.executable,"-B",PREVIOUS/"reproduce/audit.py"],cwd=ROOT,check=True)
    subprocess.run(["julia","--startup-file=no",SUITE/"reproduce/compare-live.jl"],cwd=ROOT,check=True)
    return verify_measured()


def verify():
    inherited = previous["verify"]()
    for name in ("sources.json","references.json"):
        for path,digest in read(SUITE/name).items():
            assert sha(ROOT/path)==digest,path
    return inherited


def main():
    assert sys.argv[1:] in ([],["--run"])
    verify_inputs()
    if sys.argv[1:]:
        RESULTS.mkdir(parents=True,exist_ok=True)
        with ThreadPoolExecutor(max_workers=len(GROUPS)) as pool:
            jobs=[pool.submit(run_group,group,cpu) for cpu,group in enumerate(GROUPS,2)]
            for job in jobs:
                job.result()
    else:
        for name in ("sources.json","references.json"):
            for path,digest in read(SUITE/name).items():
                assert sha(ROOT/path)==digest,path
    for case in CASES:
        d=verify_run(case)
        print(case,d["status"],d["iterations"],d["refactorizations"],flush=True)
    print("Verified the integrated paired U, inherited audits and the measured medium certificate.",flush=True)


if __name__=="__main__":
    main()
