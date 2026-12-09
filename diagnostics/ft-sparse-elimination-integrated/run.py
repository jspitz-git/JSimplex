"""Certify the integrated entry points and time fresh reversed FT/640 pairs."""
from functools import lru_cache
import json
from pathlib import Path
import runpy
import sys

suite = Path(__file__).resolve().parent
root = suite.parents[1]
results = suite / "results"
audit = runpy.run_path(str(suite / "reproduce/audit.py"))
old, sha, toml, save = (audit[k] for k in ("REF", "sha", "toml", "save"))
previous = root / old["suite"]
base = runpy.run_path(str(suite.with_name("ft-first-cluster-full-solve") / "run.py"))
prior = runpy.run_path(str(previous / "run.py"))
archived_medium = suite.with_name("ft-medium-spike-reference") / "results/medium.toml"
audits = ("sc50a-240-audit", "afiro-240-audit", "runtime-240-audit", "runtime-640-audit")
passive = "runtime-640-passive"
active = "runtime-640-refactor"
medium = "medium-2560-refactor"
orders = (("reference", "skip"), ("skip", "reference"))
cpu = 2
final_fields = (*prior["final_fields"], *prior["safety"], "original_certificate_true_calls",
                "original_certificate_calls", "numerical_options", "input_sha256", "objective")


@lru_cache(maxsize=1)
def pinset():
    assert audit["verify"]() == 615
    pinned = {}
    for name in ("sources.json", "references.json"):
        path = suite / name
        pinned[str(path)] = sha(path)
        pinned.update({str(root / p): h for p, h in json.loads(path.read_text()).items()})
    return pinned


def setup(case, arm, repeat, core):
    model, interval, mode = case.split("-")
    assert core == cpu and (arm == "skip" or case == active)
    assert case in (*audits, passive, active, medium)
    directory = (suite if arm == "skip" else previous) / "reproduce"
    worker = directory / ("worker.jl" if mode == "audit" else "ft-monitor-worker.jl")
    env = dict(old["plain_environment"], FT_REFACTOR_INTERVAL=interval)
    if mode == "audit":
        env.update(audit["base"].role_flags("candidate", True), FT_SUPPORT_WORK="1",
                   FT_ADAPT_AUDIT="1", FT_ADAPT_WORK="1")
    else:
        env["FT_BTRAN_MONITOR_MODE"] = mode
    if model == "sc50a":
        worker = directory / "guard-check.jl"
    if case == medium:
        worker = directory / "medium-check.jl"
        env.update(FT_MONITOR_ENTRYPOINT=str(root / old["monitor_entrypoint"]["path"]),
                   FT_MODEL_PATH=str(suite.with_name("medium-equality-sparsification") / "inputs/medium.mps"))
    out = results / f"{case}-{arm}-{repeat}.toml"
    cmd = ["julia", "--startup-file=no", "--compiled-modules=existing", "-O1", "-g0",
           f"--project={root / old['working_project']}", str(worker), "candidate",
           "audit" if mode == "audit" else "plain", model, str(out), str(repeat)]
    return out, cmd, env, pinset()


def expected(case):
    if case == medium:
        return toml(archived_medium)
    return toml(previous / "results" / f"{case}-keep-1.toml")


def validate(path, case, arm):
    d, a = toml(path), expected(case)
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    for name in (*final_fields, "core_options", "problem", "timed_audit", "julia_threads", "blas_threads"):
        assert d[name] == a[name], name
    assert d["spike_retention"] and d["grouped_history"]["enabled"]
    assert ("sparse_elimination" in d) == (arm == "skip")
    if case in audits:
        for key in (*audit["base"].TRACE, "guard_counts"):
            assert d[key] == a[key], key
        for key in ("unit_btran_oracle", "spike", "paired_ftran", "adaptive_ftran", "btran"):
            assert d[key]["counts"] == a[key]["counts"], key
        assert d["unit_btran_oracle"]["checked"] == a["unit_btran_oracle"]["checked"] > 0
        assert d["sparse_elimination"]["audited"]
        if case.startswith("runtime"):
            m = d["sparse_elimination"]
            assert m["prefix_rows"] > m["support_entries"] > 0 and m["empty_rows"] > 0
        if case.startswith("sc50a"):
            assert "Previously validated FT diagonals" in path.with_suffix(".log").read_text()
    else:
        old_cycles, cycles = (report["btran_monitor"]["cycles"] for report in (a, d))
        non_timing = [k for k in old_cycles[0] if k not in ("sample_ns", "sample_ns_before_alarm")]
        assert [[p[k] for k in non_timing] for p in cycles] == [[p[k] for k in non_timing] for p in old_cycles]
        assert d.get("btran_alarm_refactorizations") == a.get("btran_alarm_refactorizations")
        if case == medium:
            trace = Path(d["fill_feasibility_trace"]["path"])
            expected_trace = Path(a["fill_feasibility_trace"]["path"])
            assert sha(trace) == sha(expected_trace)
    return d


def verified(case, arm, repeat):
    path, cmd, env, pins = setup(case, arm, repeat, cpu)
    start, stop = (json.loads(path.with_suffix(s).read_text()) for s in (".started.json", ".process.json"))
    assert (start["cmd"], start["environment"]) == (cmd, env)
    if start["sources"] != pins:
        # The first launches used the same Julia sources and command. The first
        # validation pass misclassified sample_ns_before_alarm as a work count.
        v1 = suite / "launch-validation-v1"
        original_sources = json.loads((v1 / "sources.json").read_text())
        expected = {str(root / p): h for p, h in original_sources.items()}
        expected.update({str(root / p): h for p, h in json.loads((suite / "references.json").read_text()).items()})
        expected[str(suite / "sources.json")] = sha(v1 / "sources.json")
        expected[str(suite / "references.json")] = sha(suite / "references.json")
        assert start["sources"] == expected
        archived_runner = str(suite / "run.py")
        assert expected[archived_runner] == sha(v1 / "run.py")
        assert all(pins[k] == h for k, h in expected.items() if k not in (archived_runner, str(suite / "sources.json")))
    assert start["cpu"] == cpu and stop["returncode"] == 0 and stop["reason"] is None
    report = validate(path, case, arm)
    assert 0 < report["seconds"] <= stop["wall_seconds"]
    return start, stop, report


def metrics(d):
    fields = (*final_fields, "core_options", "seconds", "allocated_bytes", "allocations", "peak_rss_bytes")
    return {k: d[k] for k in fields} | {k: d[k] for k in ("sparse_elimination", "guard_counts") if k in d}


def summarize(require_medium=True):
    reports = {k: metrics(verified(k, "skip", 1)[2]) for k in (*audits, passive)}
    end = 0
    pairs = []
    for repeat, order in enumerate(orders, 1):
        readings = {}
        for arm in order:
            start, stop, d = verified(active, arm, repeat)
            assert end <= start["started"]
            end = stop["ended"]
            readings[arm] = metrics(d)
        pairs.append(dict(order=order, **readings))
    included_medium = (results / f"{medium}-skip-1.process.json").exists()
    assert included_medium or not require_medium
    if included_medium:
        reports[medium] = metrics(verified(medium, "skip", 1)[2])
    summary = dict(passed=included_medium, cpu=cpu, reports=reports, pairs=pairs)
    save(results / "summary.json", summary)
    return summary


base["main"].__globals__.update(setup=setup, validate=validate, results=results)

if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["summarize"]:
        summarize()
    elif args:
        base["main"]([str(cpu), *args])
    else:
        base["main"]([str(cpu), *(f"{m}:skip:1" for m in (*audits, passive)),
                      *(f"{active}:{arm}:{n}" for n, arms in enumerate(orders, 1) for arm in arms)])
        summarize(require_medium=False)
        base["main"]([str(cpu), f"{medium}:skip:1"])
        summarize()
