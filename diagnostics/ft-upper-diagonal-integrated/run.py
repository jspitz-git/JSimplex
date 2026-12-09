"""Certify the U transpose shortcut through the normal direct FT entry points."""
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
prior = runpy.run_path(str(previous / "run.py"))
base = prior["base"]
audits, passive, active, cpu = (prior[k] for k in ("audits", "passive", "active", "cpu"))
medium = "medium-240-refactor"
archive = suite.with_name("ft-upper-diagonal-shortcut") / "results"
orders = (("reference", "shortcut"), ("shortcut", "reference"))
final_fields = (*prior["final_fields"], "core_options", "spike_retention", "julia_threads", "blas_threads")


@lru_cache(maxsize=1)
def pinset():
    assert audit["verify"]() == 615
    pins = {}
    for name in ("sources.json", "references.json"):
        path = suite / name
        pins[str(path)] = sha(path)
        pins.update({str(root / p): h for p, h in json.loads(path.read_text()).items()})
    return pins


def setup(case, arm, repeat, core):
    assert core == cpu and (arm == "shortcut" or case == active)
    before = prior["medium"] if case == medium else case
    _, cmd, env, _ = prior["setup"](before, "skip", repeat, core)
    cmd = list(cmd)
    env = dict(env)
    if case == medium:
        env["FT_REFACTOR_INTERVAL"] = "240"
    out = results / f"{case}-{arm}-{repeat}.toml"
    directory = (suite if arm == "shortcut" else previous) / "reproduce"
    cmd[6], cmd[-2] = str(directory / Path(cmd[6]).name), str(out)
    return out, cmd, env, pinset()


@lru_cache(maxsize=None)
def expected(case):
    if case != medium:
        return prior["verified"](case, "skip", 1)[2]
    p = archive / "medium-shortcut-1.toml"
    s = json.loads((archive / "summary.json").read_text())
    assert s["complete"] and s["pairs"][0]["runs"]["shortcut"]["sha256"] == sha(p)
    d = toml(p)
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    return d


def validate(path, case, arm):
    d, a = toml(path), expected(case)
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert all(d[k] == a[k] for k in final_fields)
    assert d["sparse_elimination"] == a["sparse_elimination"]
    if case == medium:
        assert d["btran_alarm_refactorizations"] == a["btran_alarm_refactorizations"]
        assert d["fill_feasibility_trace"]["records"] > 0
    else:
        # Both new arms include the prior sparse-elimination integration.
        prior["validate"](path, case, "skip")
    if case in audits:
        assert all(d[k] == a[k] for k in (*audit["base"].TRACE, "guard_counts"))
        assert d["sparse_route"]["counts"] == a["sparse_route"]["counts"]
        if case.startswith("sc50a"):
            assert "Upper transpose diagonal certificate and zero stores" in path.with_suffix(".log").read_text()
    else:
        keys = ("cycle", "pivots", "first_alarm_pivot", "first_alarm_age", "corrected_pivots", "correction_solves")
        assert [[p[k] for k in keys] for p in d["btran_monitor"]["cycles"]] == [
                [p[k] for k in keys] for p in a["btran_monitor"]["cycles"]]
    assert ("upper_diagonal_shortcut" in d) == (arm == "shortcut")
    if arm == "shortcut":
        x = d["upper_diagonal_shortcut"]
        assert x["audited"] == (case in audits)
        if case.startswith("runtime") and case in audits:
            assert x["checked_diagonals"] > x["negative_stores_kept"] > 0 and x["positive_stores_omitted"] > 0
    return d


def verified(case, arm, repeat):
    path, cmd, env, pins = setup(case, arm, repeat, cpu)
    a, b = [json.loads(path.with_suffix(s).read_text()) for s in (".started.json", ".process.json")]
    assert (a["cmd"], a["environment"], a["sources"], a["cpu"]) == (cmd, env, pins, cpu)
    assert b["returncode"] == 0 and b["reason"] is None
    d = validate(path, case, arm)
    assert 0 < d["seconds"] <= b["wall_seconds"]
    return a, b, d


def metrics(d):
    return prior["metrics"](d) | {k: d[k] for k in ("upper_diagonal_shortcut", "btran_alarm_refactorizations") if k in d}


def summarize(require_medium=True):
    reports = {k: metrics(verified(k, "shortcut", 1)[2]) for k in (*audits, passive)}
    ended = 0
    pairs = []
    for i, arms in enumerate(orders, 1):
        readings = {}
        for arm in arms:
            a, b, d = verified(active, arm, i)
            assert ended <= a["started"]
            ended = b["ended"]
            readings[arm] = metrics(d)
        pairs.append(dict(order=arms, **readings))
    included = (results / f"{medium}-shortcut-1.process.json").exists()
    assert included or not require_medium
    if included:
        reports[medium] = metrics(verified(medium, "shortcut", 1)[2])
    result = dict(passed=included, reports=reports, pairs=pairs, cpu=cpu)
    save(results / "summary.json", result)
    return result


base["main"].__globals__.update(setup=setup, validate=validate, results=results)

if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["summarize"]:
        summarize()
    elif args:
        base["main"]([str(cpu), *args])
    else:
        base["main"]([str(cpu), *(f"{case}:shortcut:1" for case in (*audits, passive)),
                      *(f"{active}:{arm}:{i}" for i, arms in enumerate(orders, 1) for arm in arms)])
        summarize(require_medium=False)
        base["main"]([str(cpu), f"{medium}:shortcut:1"])
        summarize()
