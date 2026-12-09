"""Measure the live combined refresh in two reversed medium FT/240 pairs."""
from functools import lru_cache
import json
from pathlib import Path
import runpy
import sys

suite = Path(__file__).resolve().parent
prior = runpy.run_path(str(suite.with_name("ft-upper-preparation-census") / "run.py"))
base, sha, toml, save, cpu, archive = (
    prior[k] for k in ("base", "sha", "toml", "save", "cpu", "archive")
)
results = suite / "results"
orders = (("reference", "fused"), ("fused", "reference"))
jobs = ("medium:audit:1", *(f"medium:{arm}:{i}" for i, arms in enumerate(orders, 1) for arm in arms))
limit = 2400


@lru_cache(maxsize=1)
def pins():
    paths = (suite / "worker.jl", Path(__file__).resolve())
    return prior["pins"]() | {str(p): sha(p) for p in paths}


def setup(model, arm, num, core):
    assert (model, core) == ("medium", cpu)
    assert (arm in orders[0] and num in (1, 2)) or (arm == "audit" and num == 1)
    start = prior["template"]()
    out = results / f"medium-{arm}-{num}.toml"
    cmd, env = list(start["cmd"]), dict(start["environment"])
    cmd[6], cmd[-2], cmd[-1] = str(suite / "worker.jl"), str(out), str(num)
    env["FT_FRESH_REFRESH_ARM"] = "reference" if arm == "reference" else "fused"
    if arm == "audit":
        env.update(FT_FRESH_REFRESH_LIMIT=str(limit), FT_FRESH_REFRESH_AUDIT="1")
    return out, cmd, env, pins()


def monitor_signature(d):
    samples = d["btran_monitor"]
    return dict(samples, cycles=[{k: v for k, v in cycle.items() if not k.startswith("sample_ns")}
                                  for cycle in samples["cycles"]])


def validate(path, model, arm):
    assert model == "medium"
    d = toml(path)
    ref = toml(archive)
    assert d["input_sha256"] == ref["input_sha256"] == sha(Path(prior["template"]()["environment"]["FT_MODEL_PATH"]))
    assert d["mode_failures"] == d["backend_fallbacks"] == 0
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert d["lazy_zeros_live"]["installed"]
    read = lambda report: Path(report["fill_feasibility_trace"]["path"]).read_bytes()
    archived = read(ref)
    if arm == "audit":
        assert d["status"] == "ITERATION_LIMIT" and d["iterations"] == limit
        assert d["core_options"] == dict(ref["core_options"], iteration_limit=str(limit))
        lines = archived.splitlines(keepends=True)
        archived = b"".join([lines[0], *(line for line in lines[1:] if int(line.split()[0]) <= limit)])
    else:
        fields = ("status", "iterations", "refactorizations", "objective_bits", "primal_sha256",
                  "original_primal_feasible", "original_certificate_last",
                  "original_certificate_true_calls", "core_options", "numerical_options",
                  "factory_counts", "btran_alarm_refactorizations")
        for key in fields:
            assert d[key] == ref[key], key
        assert d["status"] == "OPTIMAL" and d["original_certificate_last"] and d["original_primal_feasible"]
        assert monitor_signature(d) == monitor_signature(ref)
    assert read(d) == archived
    r = d["fresh_upper"]
    assert r["arm"] == ("reference" if arm == "reference" else "fused")
    assert 0 < r["first_calls"] <= r["index_calls"]
    assert 0 < r["first_ns"] <= r["index_ns"]
    assert 0 < r["index_ns"] + r["sign_ns"] < d["seconds"] * 1e9
    if arm == "reference":
        assert 0 < r["first_sign_calls"] <= r["first_calls"]
        assert 0 < r["first_sign_ns"] <= r["sign_ns"]
        assert r["uses"] == r["redo"] == r["audits"] == 0
    else:
        assert 0 < r["uses"] <= r["first_calls"]
        assert r["first_sign_calls"] == r["first_sign_ns"] == 0
        assert r["audits"] == (r["first_calls"] - r["redo"] if arm == "audit" else 0)
    return d


def verified(arm, number):
    out, cmd, env, sources = setup("medium", arm, number, cpu)
    start, stop = (json.loads(out.with_suffix(s).read_text()) for s in (".started.json", ".process.json"))
    assert (start["cmd"], start["environment"], start["sources"], start["cpu"]) == (cmd, env, sources, cpu)
    assert all(sha(p) == h for p, h in sources.items())
    assert stop["returncode"] == 0 and stop["reason"] is None
    d = validate(out, "medium", arm)
    assert 0 < d["seconds"] <= stop["wall_seconds"]
    return d, start, stop, sha(out)


def metrics(d):
    keys = ("status", "iterations", "refactorizations", "seconds", "gc_seconds", "allocations",
            "allocated_bytes", "peak_rss_bytes", "warmup_seconds", "compile_seconds",
            "original_certificate_last", "objective_bits", "primal_sha256")
    r = d["fresh_upper"]
    return {k:d[k] for k in keys} | dict(
        refresh_seconds=(r["index_ns"] + r["sign_ns"]) / 1e9,
        first_refresh_seconds=(r["first_ns"] + r["first_sign_ns"]) / 1e9,
        fresh_upper=r, trace_records=d["fill_feasibility_trace"]["records"])


def summarize():
    audit, _, stop, digest = verified("audit", 1)
    end = stop["ended"]
    pairs = []
    for i, order in enumerate(orders, 1):
        runs = {}
        for arm in order:
            path = setup("medium", arm, i, cpu)[0]
            if not path.with_suffix(".process.json").exists():
                break
            d, start, stop, checksum = verified(arm, i)
            assert end <= start["started"] <= stop["ended"]
            end = stop["ended"]
            runs[arm] = metrics(d) | dict(report_sha256=checksum, started=start["started"], ended=end)
        if len(runs) != 2:
            break
        ref, fused = (runs[k] for k in orders[0])
        r, f = ref["fresh_upper"], fused["fresh_upper"]
        assert r["index_calls"] == f["index_calls"] and r["first_calls"] == f["first_calls"]
        assert r["sign_calls"] == f["sign_calls"] + f["uses"] and r["first_sign_calls"] == f["uses"]
        changes = {key:dict(delta_seconds=fused[key] - ref[key], pct=100*(fused[key]/ref[key]-1))
                   for key in ("first_refresh_seconds", "refresh_seconds", "seconds")}
        pairs.append(dict(order=order, runs=runs, changes=changes,
                          gap_seconds=runs[order[1]]["started"]-runs[order[0]]["ended"]))
    save(results / "summary.json", dict(complete=len(pairs) == 2, cpu=cpu, pairs=pairs,
        audit=audit["fresh_upper"] | dict(report_sha256=digest, pivots=audit["iterations"],
                                           trace_records=audit["fill_feasibility_trace"]["records"])))


base["main"].__globals__.update(setup=setup, validate=validate, results=results)

if __name__ == "__main__":
    args = tuple(sys.argv[1:])
    if args != ("summarize",):
        base["main"]([str(cpu), *(args or jobs)])
    if not args or args == ("summarize",):
        summarize()
