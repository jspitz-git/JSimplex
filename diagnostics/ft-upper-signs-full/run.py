"""Live cache audit and serial end-to-end trials of the U transpose signs."""
from functools import lru_cache
import json
from pathlib import Path
import runpy
import sys

suite = Path(__file__).resolve().parent
root = suite.parents[1]
results = suite / "results"
baseline = runpy.run_path(str(suite.with_name("ft-upper-gaps-integrated") / "run.py"))
base, sha, toml, save, cpu = (baseline[k] for k in ("base", "sha", "toml", "save", "cpu"))
cases = dict(medium=baseline["medium"], runtime="runtime-640-audit")
orders = (("reference", "signs"), ("signs", "reference"))


@lru_cache(maxsize=None)
def evidence(model):
    case = cases[model]
    start, stop, d = baseline["verified"](case, core=cpu if model == "medium" else 3)
    path = Path(start["cmd"][-2])
    artifacts = [path, path.with_suffix(".started.json"), path.with_suffix(".process.json")]
    if model == "medium":
        artifacts.append(Path(d["fill_feasibility_trace"]["path"]))
    pins = start["sources"] | {str(p): sha(p) for p in artifacts}
    return start, d, pins


@lru_cache(maxsize=None)
def sources(model, arm):
    pins = dict(evidence(model)[2])
    pins[str(Path(__file__).resolve())] = sha(Path(__file__).resolve())
    if arm == "signs":
        for path in (suite / "reproduce/cache.jl", suite / "reproduce/worker.jl",
                     suite.with_name("ft-upper-signs-search") / "signs.jl"):
            pins[str(path)] = sha(path)
    return pins


def setup(model, arm, num, core):
    assert core == cpu and ((model == "medium" and arm in orders[0]) or
                            (model, arm) == ("runtime", "signs"))
    ref, _, _ = evidence(model)
    cmd = list(ref["cmd"])
    out = results / f"{model}-{arm}-{num}.toml"
    if arm == "signs":
        cmd[6] = str(suite / "reproduce/worker.jl")
    cmd[-2:] = [str(out), str(num)]
    return out, cmd, ref["environment"], sources(model, arm)


def validate(path, model, arm):
    d = toml(path)
    _, expected, _ = evidence(model)
    fields = (*baseline["prior"]["final_fields"], "input_sha256", "numerical_options",
              "core_options", "original_primal_feasible", "original_certificate_last",
              "backend_fallbacks", "mode_failures", "status")
    assert all(d[k] == expected[k] for k in fields)
    if model == "medium":
        baseline["validate"](path, cases[model], "gaps")
    else:
        for key in ("events_sha256", "guard_results_sha256", "sampled_states_sha256", "guard_counts",
                    "sparse_elimination"):
            assert d[key] == expected[key], key
        for key in ("enabled", "audit", "source_checks", "counts"):
            assert d["btran"][key] == expected["btran"][key], key
        oracle, prior_oracle = (r["unit_btran_oracle"] for r in (d, expected))
        for key in ("checked", "counts", "oracle_work_excluded_from_route_counts"):
            assert oracle[key] == prior_oracle[key], key
        old, new = ([(v["dimension"], v["owned_capacity_bytes"], v["context_reachable_bytes"])
                     for v in m["samples"] if v["kind"] == "post_refactor"] for m in (prior_oracle, oracle))
        assert len(old) == len(new) > 0
        for (n, owned_before, reach_before), (dim, owned_after, reach_after) in zip(old, new):
            assert n == dim and 0 <= owned_after - owned_before <= n
            # Any increase beyond the buffer must be bookkeeping only.
            assert 0 <= (reach_after - reach_before) - (owned_after - owned_before) <= 128
    assert ("diagonal_signs" in d) == (arm == "signs")
    if model == "runtime":
        audit = d["diagonal_signs"]
        assert audit["audited"] and audit["uses"] > 0 and audit["dirty_refreshes"] > 0
        assert audit["rebuilds"] > audit["reused_buffers"] > 0
        assert audit["invalidations"] > 0 and audit["checked_diagonals"] > 0
    return d


def verified(model, arm, num):
    path, cmd, env, pins = setup(model, arm, num, cpu)
    start, stop = [json.loads(path.with_suffix(s).read_text()) for s in (".started.json", ".process.json")]
    assert (start["cmd"], start["environment"], start["cpu"]) == (cmd, env, cpu)
    assert all(sha(p) == h for p, h in pins.items())
    if start["sources"] != pins:
        # The first audit used a validator that compared instrumentation memory.
        # Its numerical worker and all inputs must still match byte for byte.
        assert (model, arm, num) == ("runtime", "signs", 1)
        launcher = Path(__file__).resolve()
        archived = suite / "reproduce/audit-launch-v1.py"
        assert start["sources"] == pins | {str(launcher): sha(archived)}
    assert stop["returncode"] == 0 and stop["reason"] is None
    d = validate(path, model, arm)
    assert 0 < d["seconds"] <= stop["wall_seconds"]
    return start, stop, d


def metrics(d):
    keys = ("status", "iterations", "refactorizations", "seconds", "warmup_seconds",
            "compile_seconds", "gc_seconds", "allocations", "allocated_bytes", "peak_rss_bytes",
            "objective_bits", "primal_sha256", "original_certificate_last")
    r = {k: d[k] for k in keys}
    if "diagonal_signs" in d:
        r["diagonal_signs"] = d["diagonal_signs"]
    return r


def summarize():
    pairs = []
    audit = metrics(verified("runtime", "signs", 1)[2])
    ended = 0
    for i, arms in enumerate(orders, 1):
        collected = {}
        for arm in arms:
            path = setup("medium", arm, i, cpu)[0]
            if not path.with_suffix(".process.json").exists():
                break
            start, stop, d = verified("medium", arm, i)
            assert ended <= start["started"] <= stop["ended"]
            ended = stop["ended"]
            collected[arm] = metrics(d) | {"sha256": sha(Path(start["cmd"][-2])),
                                          "wall_seconds": stop["wall_seconds"]}
        if len(collected) != len(arms):
            break
        a, b = [collected[k]["seconds"] for k in ("reference", "signs")]
        pairs.append(dict(order=arms, runs=collected, delta_s=b-a, delta_percent=100*(b/a-1)))
    data = dict(complete=len(pairs) == len(orders), cpu=cpu, lifecycle_audit=audit, pairs=pairs)
    save(results / "summary.json", data)
    return data


base["main"].__globals__.update(setup=setup, validate=validate, results=results)

if __name__ == "__main__":
    if sys.argv[1:] == ["summarize"]:
        summarize()
    else:
        jobs = sys.argv[1:] or [f"medium:{arm}:{i}" for i, arms in enumerate(orders, 1) for arm in arms]
        base["main"]([str(cpu), *jobs])
