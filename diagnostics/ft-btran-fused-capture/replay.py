from pathlib import Path
import json
import os
import runpy
import subprocess

suite = Path(__file__).resolve().parent
baseline = suite.parent / "ft-pair-layout-integrated"
driver = runpy.run_path(str(baseline / "reproduce/audit.py"))
locks = driver["acquire"]()
assert driver["verify"]() == 615
cpu = min(os.sched_getaffinity(0))
os.sched_setaffinity(0, {cpu})
export = suite.parent / "ft-support-routing/results/export.toml"
script = suite / "replay.jl"
for order in ("RC", "CR"):
    out = suite / "results" / f"replay-{order}.toml"
    cmd = ["julia", "--startup-file=no", "-O1", "-g0", str(script), str(export), str(out), order]
    flags = dict(JULIA_NUM_THREADS="1", OPENBLAS_NUM_THREADS="1", FT_SUPPORT_WORK="0")
    marker = dict(cmd=cmd, flags=flags, cpu=cpu, sources={
        str(p): driver["sha"](p) for p in (script, suite / "fused.jl", export)
    })
    driver["save"](out.with_suffix(".started.json"), marker)
    with out.with_suffix(".log").open("x") as log:
        r = subprocess.run(cmd, env={**os.environ, **flags}, stdout=log, stderr=subprocess.STDOUT,
                           pass_fds=tuple(f.fileno() for f in locks))
    driver["save"](out.with_suffix(".process.json"), {"returncode": r.returncode})
    assert r.returncode == 0
