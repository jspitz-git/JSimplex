"""Verify the integrated fresh upper refresh on the current FT entry points."""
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


def lazy_evidence(d):
    stats = d.get("lazy_zeros_live", {})
    assert stats.get("installed") is True, "the FT entry point did not load lazy signed zeros"
    assert stats["counted"] and 0 <= stats["calls"] <= stats["reached"]
    return stats


def fresh_evidence(d):
    stats = d.get("fresh_upper", {})
    assert stats.get("enabled") is True, "the FT entry point did not load fresh upper refresh"
    assert stats["counted"] and 0 <= stats["uses"] <= stats["builds"] and stats["redo"] >= 0
    return stats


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
    if case.startswith("medium-loader"):
        cmd[-3] = "medium"
        env["FT_MODEL_PATH"] = str(root / "diagnostics/ft-btran-history-integrated/inputs/runtime.mps")
        env["FT_MONITOR_ENTRYPOINT"] = str(root / "diagnostics/ft-spike-retention-integrated/reproduce/ft-monitor-worker.jl")
    env["FT_LAZY_LIVE_STATS"] = "1"
    env["FT_FRESH_REFRESH_STATS"] = "1"
    return out, cmd, env, pins()


def monitor_signature(d):
    samples = d["btran_monitor"]
    return dict(samples, cycles=[{k: v for k, v in cycle.items() if not k.startswith("sample_ns")}
                                  for cycle in samples["cycles"]])


def validate(path, case, arm):
    assert arm == "integrated"
    d = toml(path)
    ref = toml(root / cases[case])
    fresh = fresh_evidence(d)
    stats = lazy_evidence(d)
    if "runtime" in case or "medium-loader" in case:
        assert stats["calls"] > 0
    generation = support_evidence(d)
    common_fields = ("input_sha256", "numerical_options", "core_options", "iterations",
                     "refactorizations", "objective_bits", "primal_sha256", "factory_counts",
                     "original_primal_feasible", "original_certificate_last", "original_certificate_true_calls",
                     "backend_fallbacks", "mode_failures", "status", "sparse_elimination")
    for k in common_fields:
        assert d[k] == ref[k], k
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert d["julia_threads"] == d["blas_threads"] == 1
    assert d["core_options"]["zero_tolerance"] == "1.0e-12"
    assert d["core_options"]["primal_tolerance"] == d["core_options"]["dual_tolerance"] == "1.0e-7"
    signs, old_signs = d["diagonal_signs"], ref["diagonal_signs"]
    if case.endswith("-audit"):
        for key in old_signs:
            avoided = fresh["uses"] if key in ("rebuilds", "reused_buffers") else 0
            assert signs[key] + avoided == old_signs[key], key
        assert fresh["audits"] == fresh["builds"]
        for key in ("events_sha256", "guard_results_sha256", "sampled_states_sha256", "guard_counts"):
            assert d[key] == ref[key], key
        for key in ("spike", "paired_ftran", "adaptive_ftran", "btran", "unit_btran_oracle"):
            assert d[key]["counts"] == ref[key]["counts"], key
        assert d["unit_btran_oracle"]["checked"] == ref["unit_btran_oracle"]["checked"] > 0
        assert generation["audited"] and generation["audits"] == generation["calls"]
    else:
        assert signs == old_signs
        assert fresh["audits"] == 0
        assert not generation["audited"]
        assert monitor_signature(d) == monitor_signature(ref)
        assert d.get("btran_alarm_refactorizations") == ref.get("btran_alarm_refactorizations")
    if case.startswith("medium-loader"):
        assert d["fill_feasibility_trace"]["records"] > 0
    if "runtime" in case or "medium-loader" in case:
        assert fresh["uses"] > 0
    assert generation == ref["support_refresh"]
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
            print(case, d["status"], d["iterations"], d["refactorizations"], d["fresh_upper"], flush=True)
    else:
        base["main"]([str(cpu), *(args or (f"{c}:integrated:1" for c in cases))])
