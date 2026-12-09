"""Certify the integrated U transpose gap sweep with the original FT controls."""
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
audits, medium, active, cpu = (prior[k] for k in ("audits", "medium", "active", "cpu"))


@lru_cache(maxsize=1)
def pinset():
    assert audit["verify"]() == 615
    pins = prior["pinset"]().copy()
    for name in ("sources.json", "references.json"):
        path = suite / name
        pins[str(path)] = sha(path)
        pins.update({str(root / p): h for p, h in json.loads(path.read_text()).items()})
    return pins


def setup(case, arm, repeat, core):
    assert case in (*audits, medium) and arm == "gaps"
    assert repeat > 0 and core in (cpu, 3)
    start, _, _ = prior["verified"](case, "shortcut", 1)
    out = results / f"{case}-{arm}-{repeat}.toml"
    cmd, env = list(start["cmd"]), dict(start["environment"])
    cmd[6], cmd[-2], cmd[-1] = str(suite / "reproduce" / Path(cmd[6]).name), str(out), str(repeat)
    return out, cmd, env, pinset()


def validate(path, case, arm):
    assert arm == "gaps"
    d = prior["validate"](path, case, "shortcut")
    _, _, a = prior["verified"](case, "shortcut", 1)
    if case in audits:
        for key in ("upper_diagonal_shortcut", "events_sha256", "guard_results_sha256",
                    "sampled_states_sha256", "guard_counts"):
            assert d[key] == a[key], key
    else:
        trace = "fill_feasibility_trace"
        assert sha(d[trace]["path"]) == sha(a[trace]["path"])
    return d


def verified(case, core=cpu, repeat=1):
    path, cmd, env, pins = setup(case, "gaps", repeat, core)
    a, b = [json.loads(path.with_suffix(s).read_text()) for s in (".started.json", ".process.json")]
    assert (a["cmd"], a["environment"], a["sources"], a["cpu"]) == (cmd, env, pins, core)
    assert b["returncode"] == 0 and b["reason"] is None
    d = validate(path, case, "gaps")
    assert 0 < d["seconds"] <= b["wall_seconds"]
    return a, b, d


base["main"].__globals__.update(setup=setup, validate=validate, results=results)

if __name__ == "__main__":
    base["main"](sys.argv[1:])
