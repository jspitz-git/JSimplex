"""Verify the integrated support refresh on the current FT entry points."""
from functools import lru_cache
import json
from pathlib import Path
import runpy
import sys

suite = Path(__file__).resolve().parent
root = suite.parents[1]
results = suite / "results"
common = runpy.run_path(str(suite.with_name("ft-first-cluster-full-solve") / "run.py"))
base = common
sha, toml, save = (common[k] for k in ("sha", "toml", "save"))
cases = json.loads((suite / "cases.json").read_text())
cpu = 2


def support_evidence(d):
    generation = d.get("support_refresh", {})
    assert generation.get("enabled") is True, "the FT entry point did not load support refresh"
    return generation


@lru_cache(maxsize=1)
def pins():
    checker = runpy.run_path(str(suite / "reproduce/audit.py"))
    assert checker["verify"]() == 615
    p = {}
    for filename in ("sources.json", "references.json"):
        path = suite / filename
        p[str(path)] = sha(path)
        p.update({str(root / name): digest for name, digest in json.loads(path.read_text()).items()})
    return p


def setup(case, arm, num, core):
    assert case in cases and arm == "integrated" and num == 1 and core == cpu
    old = root / cases[case]
    start = json.loads(old.with_suffix(".started.json").read_text())
    out = results / f"{case}-{arm}-{num}.toml"
    cmd, env = list(start["cmd"]), dict(start["environment"])
    loader = ("medium-worker.jl" if case.startswith("medium") else
              "direct-worker.jl" if case.endswith("-audit") else "ft-monitor-worker.jl")
    cmd[6], cmd[-2], cmd[-1] = str(suite / "reproduce" / loader), str(out), str(num)
    if not case.endswith("-audit"):
        env["FT_SUPPORT_REFRESH_STATS"] = "1"
    return out, cmd, env, pins()


def monitor_signature(d):
    samples = d["btran_monitor"]
    return dict(samples, cycles=[{k: v for k, v in cycle.items() if not k.startswith("sample_ns")}
                                  for cycle in samples["cycles"]])


def validate(path, case, arm):
    assert arm == "integrated"
    d = toml(path)
    ref = toml(root / cases[case])
    generation = support_evidence(d)
    common_fields = ("input_sha256", "numerical_options", "core_options", "iterations",
                     "refactorizations", "objective_bits", "primal_sha256", "factory_counts",
                     "original_primal_feasible", "original_certificate_last", "original_certificate_true_calls",
                     "backend_fallbacks", "mode_failures", "status", "sparse_elimination", "diagonal_signs")
    for k in common_fields:
        assert d[k] == ref[k], k
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert d["core_options"]["zero_tolerance"] == "1.0e-12"
    assert d["core_options"]["primal_tolerance"] == d["core_options"]["dual_tolerance"] == "1.0e-7"
    if case.endswith("-audit"):
        for key in ("events_sha256", "guard_results_sha256", "sampled_states_sha256", "guard_counts"):
            assert d[key] == ref[key], key
        for key in ("spike", "paired_ftran", "adaptive_ftran", "btran", "unit_btran_oracle"):
            assert d[key]["counts"] == ref[key]["counts"], key
        assert d["unit_btran_oracle"]["checked"] == ref["unit_btran_oracle"]["checked"] > 0
        assert generation["audited"] and generation["audits"] == generation["calls"]
    else:
        assert not generation["audited"]
        assert monitor_signature(d) == monitor_signature(ref)
        assert d.get("btran_alarm_refactorizations") == ref.get("btran_alarm_refactorizations")
        if case.startswith("medium"):
            trace = "fill_feasibility_trace"
            assert d[trace]["records"] == ref[trace]["records"] == 2883
            assert Path(d[trace]["path"]).read_bytes() == Path(ref[trace]["path"]).read_bytes()
    assert generation["checks"] >= generation["calls"]
    if case.startswith("medium"):
        assert generation["calls"] == 165143 and generation["checks"] == 5323307
    return d


def verified(case):
    out, cmd, env, sources = setup(case, "integrated", 1, cpu)
    start, stop = [
        json.loads(out.with_suffix(name).read_text()) for name in (".started.json", ".process.json")
    ]
    assert (start["cmd"], start["environment"], start["sources"], start["cpu"]) == (cmd, env, sources, cpu)
    assert all(sha(path) == digest for path, digest in sources.items())
    assert stop["returncode"] == 0 and stop["reason"] is None
    d = validate(out, case, "integrated")
    assert 0 < d["seconds"] <= stop["wall_seconds"]
    return start, stop, d


base["main"].__globals__.update(setup=setup, validate=validate, results=results)

if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["verify"]:
        for case in cases:
            _, _, d = verified(case)
            print(case, d["status"], d["iterations"], d["refactorizations"], d["support_refresh"], flush=True)
    else:
        base["main"]([str(cpu), *(args or (f"{c}:integrated:1" for c in cases))])
