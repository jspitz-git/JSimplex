"""Check the ordinary and monitored loaders for the verified sign cache."""
from functools import lru_cache
import json
from pathlib import Path
import runpy
import sys

suite = Path(__file__).resolve().parent
root = suite.parents[1]
results = suite / "results"
trial = runpy.run_path(str(suite / "run.py"))
baseline = trial["baseline"]
base, sha, toml, save = (trial[k] for k in ("base", "sha", "toml", "save"))
audits = ("afiro-240-audit", "sc50a-240-audit", "runtime-240-audit")
monitors = ("runtime-640-passive", "runtime-640-refactor")
cases = (*audits, *monitors)


@lru_cache(maxsize=None)
def expected(case):
    if case in audits:
        return baseline["verified"](case, core=3)
    assert case in monitors
    return baseline["prior"]["verified"](case, "shortcut", 1)


@lru_cache(maxsize=1)
def pins():
    previous = baseline["pinset"]()
    files = previous.copy()
    for name in ("sources.json", "references.json"):
        path = suite / name
        files[str(path)] = sha(path)
        files.update({str(root / p): h for p, h in json.loads(path.read_text()).items()})
    assert all(sha(p) == h for p, h in files.items())
    return files


def setup(case, arm, num, core):
    assert case in cases and arm == "integrated"
    start, _, _ = expected(case)
    out = results / f"{case}-{arm}-{num}.toml"
    name = "direct-worker.jl" if case in audits else "ft-monitor-worker.jl"
    cmd = list(start["cmd"])
    cmd[6], cmd[-2], cmd[-1] = str(suite / "reproduce" / name), str(out), str(num)
    return out, cmd, start["environment"], pins()


def monitor_signature(d):
    samples = d["btran_monitor"]
    return dict(samples, cycles=[{k: v for k, v in cycle.items() if not k.startswith("sample_ns")}
                                  for cycle in samples["cycles"]])


def validate(path, case, arm):
    assert arm == "integrated"
    d = toml(path)
    _, _, ref = expected(case)
    assert "diagonal_signs" in d, "the current entry point did not load the sign cache"
    fields = baseline["prior"]["final_fields"]
    for k in (*fields, "input_sha256", "numerical_options", "core_options", "original_primal_feasible",
              "original_certificate_last", "backend_fallbacks", "mode_failures", "status"):
        assert d[k] == ref[k], k
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert d["sparse_elimination"] == ref["sparse_elimination"]
    if case in audits:
        for key in ("events_sha256", "guard_results_sha256", "sampled_states_sha256", "guard_counts"):
            assert d[key] == ref[key], key
        for key in ("spike", "paired_ftran", "adaptive_ftran", "btran", "unit_btran_oracle"):
            assert d[key]["counts"] == ref[key]["counts"], key
        assert d["unit_btran_oracle"]["checked"] == ref["unit_btran_oracle"]["checked"] > 0
        counts = d["diagonal_signs"]
        assert counts["audited"]
        if case.startswith("runtime-"):
            assert counts["uses"] > 0 and counts["dirty_refreshes"] > 0
            assert counts["rebuilds"] >= counts["reused_buffers"] > 0
            assert counts["invalidations"] > 0 and counts["checked_diagonals"] > 0
    else:
        assert not d["diagonal_signs"]["audited"]
        assert monitor_signature(d) == monitor_signature(ref)
        assert d.get("btran_alarm_refactorizations") == ref.get("btran_alarm_refactorizations")
    return d


def verified(case, num=1):
    path = results / f"{case}-integrated-{num}.toml"
    start, stop = [json.loads(path.with_suffix(s).read_text()) for s in (".started.json", ".process.json")]
    _, cmd, env, inputs = setup(case, "integrated", num, start["cpu"])
    assert (start["cmd"], start["environment"], start["sources"]) == (cmd, env, inputs)
    assert stop["returncode"] == 0 and stop["reason"] is None
    d = validate(path, case, "integrated")
    assert 0 < d["seconds"] <= stop["wall_seconds"]
    return start, stop, d


base["main"].__globals__.update(setup=setup, validate=validate, results=results)

if __name__ == "__main__":
    base["main"](sys.argv[1:])
