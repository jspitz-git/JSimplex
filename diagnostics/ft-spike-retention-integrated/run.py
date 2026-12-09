"""Audit the new entry points and compare the ordinary FT/240 solves."""
import json
from pathlib import Path
import runpy
import sys

suite = Path(__file__).resolve().parent
root = suite.parents[1]
audit = runpy.run_path(str(suite / "reproduce/audit.py"))
ref, previous, sha, toml, save = (audit[k] for k in ("REF", "PREVIOUS", "sha", "toml", "save"))
base = runpy.run_path(str(suite.with_name("ft-first-cluster-full-solve") / "run.py"))
results = suite / "results"
order = (("reference", "keep"), ("keep", "reference"))
audits = ("afiro-240-audit", "sc50a-240-audit", "runtime-240-audit", "runtime-640-audit")
monitors = ("runtime-640-passive", "runtime-640-refactor")
final_fields = audit["base"].FINAL
safety = ("status", "original_primal_feasible", "original_certificate_last",
          "mode_failures", "backend_fallbacks", "actual_factor_type")


def pinset():
    assert audit["verify"]() == 615
    return {str(root / p): h for f in ("sources.json", "references.json")
            for p, h in json.loads((suite / f).read_text()).items()} | {
        str(suite / f): sha(suite / f) for f in ("sources.json", "references.json")}


def setup(case, arm, repeat, cpu):
    model, interval, mode = case.split("-")
    assert cpu == 2 and (arm == "keep" or case == "runtime-240-plain")
    s = suite if arm == "keep" else previous
    name = "ft-monitor-worker.jl" if mode in ("passive", "refactor") else "worker.jl"
    worker = s / "reproduce" / name
    output = results / f"{case}-{arm}-{repeat}.toml"
    env = dict(ref["plain_environment"], FT_REFACTOR_INTERVAL=interval)
    if mode == "audit":
        env.update(audit["base"].role_flags("candidate", True), FT_SUPPORT_WORK="1",
                   FT_ADAPT_AUDIT="1", FT_ADAPT_WORK="1")
    if mode in ("passive", "refactor"):
        env["FT_BTRAN_MONITOR_MODE"] = mode
    cmd = ["julia", "--startup-file=no", "--compiled-modules=existing", "-O1", "-g0",
           f"--project={root / ref['working_project']}", str(worker), "candidate",
           "audit" if mode == "audit" else "plain", model, str(output), str(repeat)]
    return output, cmd, env, pinset()


def archive_for(model, interval):
    return (ref["runtime_interval_audits"][interval] if interval != "240" else
            ref["reusable_audits"][model])


def validate(path, case, arm):
    model, interval, mode = case.split("-")
    d = toml(path)
    pin = archive_for(model, interval)
    old = toml(root / pin["path"])
    assert sha(root / pin["path"]) == pin["sha256"]
    assert d["problem"] == model and d["variant"] == "candidate"
    assert sha(previous / "inputs" / f"{model}.mps") == d["input_sha256"] == old["input_sha256"]
    assert d["core_options"] == old["core_options"] and d["numerical_options"] == old["numerical_options"]
    assert (d["status"], d["original_primal_feasible"], d["original_certificate_last"]) == (
        "OPTIMAL", True, True)
    assert d["original_certificate_true_calls"] > 0
    assert all(d[k] == old[k] for k in safety)
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert d["spike"]["enabled"] and d["grouped_history"]["enabled"]
    assert d.get("spike_retention", False) == (arm == "keep")
    assert d["timed_audit"] == (mode == "audit")
    tol = float(d["core_options"]["dual_tolerance"])
    assert abs(d["objective"] - old["objective"]) <= tol * max(1, abs(old["objective"]))
    if arm == "reference":
        assert all(d[k] == old[k] for k in final_fields)
    if mode == "audit":
        assert d["unit_btran_oracle"]["checked"] > 0 and d["guard_counts"][0] > 0
        assert all(d[k] for k in audit["base"].TRACE)
        if model == "runtime":
            assert d["paired_ftran"]["counts"]["protected_spikes"] > 0
            assert d["spike"]["counts"]["oracle_borrow_equal"] > 0
    if mode in ("passive", "refactor"):
        assert d["btran_monitor"]["cycles"]
        assert ("btran_alarm_refactorizations" in d) == (mode == "refactor")
        if mode == "refactor":
            previous_candidate = toml(suite.with_name("ft-spike-retention-models") /
                                      "results/runtime-640-keep-1.toml")
            assert d["btran_alarm_refactorizations"] == previous_candidate["btran_alarm_refactorizations"]
            assert all(d[k] == previous_candidate[k] for k in final_fields)
    print(case, arm, d["iterations"], d["refactorizations"], d["seconds"], flush=True)
    return d


def verified(case, arm, repeat):
    p, cmd, env, pins = setup(case, arm, repeat, 2)
    a,b = [json.loads(p.with_suffix(ext).read_text()) for ext in (".started.json", ".process.json")]
    assert (a["cmd"], a["environment"], a["sources"]) == (cmd, env, pins)
    assert a["cpu"] == 2 and b["returncode"] == 0 and not b["reason"]
    d = validate(p, case, arm)
    assert d["seconds"] <= b["wall_seconds"]
    return a,b,d


def summarize():
    audited = {case: verified(case,"keep",1)[2] for case in audits}
    monitored = {case: verified(case,"keep",1)[2] for case in monitors}
    assert all(monitored["runtime-640-passive"][k] == audited["runtime-640-audit"][k]
               for k in final_fields)
    pairs = []
    ended = 0
    fields = (*final_fields, "seconds", "compile_seconds", "warmup_seconds", "gc_seconds",
              "allocated_bytes", "allocations", "peak_rss_bytes")
    for i, arms in enumerate(order, 1):
        readings = {}
        for arm in arms:
            a,b,d = verified("runtime-240-plain",arm,i)
            assert ended <= a["started"]
            ended = b["ended"]
            if arm == "keep":
                assert all(d[k] == audited["runtime-240-audit"][k] for k in final_fields)
            readings[arm] = {k:d[k] for k in fields}
        pairs.append(dict(order=arms, **readings))
    save(results/"summary.json", dict(
        passed=True, pairs=pairs, core=2,
        audits={k:{f:v[f] for f in (*final_fields, "spike", "paired_ftran", "unit_btran_oracle")}
                for k,v in audited.items()},
        monitors={k:{f:v[f] for f in (*final_fields, "btran_monitor")} for k,v in monitored.items()}))


if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["summarize"]:
        summarize()
    else:
        jobs = args or [*(f"{m}:keep:1" for m in audits[:2]), *(f"{m}:keep:1" for m in monitors),
                       *(f"{m}:keep:1" for m in audits[2:]),
                       *(f"runtime-240-plain:{arm}:{i}" for i, arms in enumerate(order, 1) for arm in arms)]
        base["main"].__globals__.update(setup=setup, validate=validate, results=results)
        base["main"](["2", *jobs])
