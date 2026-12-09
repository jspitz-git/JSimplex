"""Run fresh original/integrated pairs and candidate numerical verification."""
from pathlib import Path
import json
import os
import re
import resource
import runpy
import signal
import subprocess
import sys
import time

suite = Path(__file__).resolve().parent
root = suite.parents[1]
old = json.loads((suite / "reproduce/reference.json").read_text())
baseline = root / old["suite"]
driver = runpy.run_path(str(baseline / "reproduce/audit.py"))
locks = driver["acquire"]()
sha, save, toml = (driver[k] for k in ("sha", "save", "toml"))
experiment = suite.parent / "ft-btran-fused-capture"
results = suite / "results"
cpu = min(os.sched_getaffinity(0))
os.sched_setaffinity(0, {cpu})


def verify_base():
    assert driver["verify"]() == 615
    for pin in (old["entrypoint"], *old["source_manifests"].values(),
                *old["candidate_definition"], *old["evidence"].values(), *old["reusable_audits"].values()):
        assert sha(root / pin["path"]) == pin["sha256"]


def verify_owned():
    for manifest in ("sources.json", "references.json"):
        for name, digest in json.loads((suite / manifest).read_text()).items():
            assert sha(root / name) == digest, name


def flags_for(audit):
    env = dict(old["plain_environment"])
    if audit:
        env.update(driver["base"].role_flags("candidate", True))
        env.update(FT_SUPPORT_WORK="1", FT_ADAPT_AUDIT="1", FT_ADAPT_WORK="1")
    return env


def healthy_memory():
    values = {name: int(n) for name, n in re.findall(r"^(\w+):\s+(\d+) kB",
                                                   Path("/proc/meminfo").read_text(), re.M)}
    return values["MemAvailable"] >= 6 * 1024**2 and values["SwapTotal"] - values["SwapFree"] <= 1024**2


def limit_memory():
    resource.setrlimit(resource.RLIMIT_AS, (8 * 1024**3, 8 * 1024**3))


def run(name, checkout, worker_args, audit=False):
    p = results / f"{name}.toml"
    event = p.with_suffix(".process.json")
    if event.exists():
        assert json.loads(event.read_text())["returncode"] == 0
        return toml(p)
    if checkout == suite:
        verify_owned()
    flags = flags_for(audit)
    cmd = ["julia", "--startup-file=no", "--compiled-modules=existing", "-O1", "-g0",
           "--project=" + str(checkout / "snapshot"), *worker_args[:]]
    assert healthy_memory()
    pinned = [checkout / "reproduce/worker.jl", suite / "run.py"]
    if checkout == suite:
        pinned += [suite / "sources.json", suite / "references.json"]
    started = time.monotonic_ns()
    save(p.with_suffix(".started.json"), {
        "cmd": cmd, "environment": flags, "guest_cpu": cpu, "started_monotonic_ns": started,
        "sources": {str(path): sha(path) for path in pinned}})
    print("START", name, flush=True)
    reason = None
    with p.with_suffix(".log").open("x") as out, subprocess.Popen(
            cmd, cwd=root, env={**os.environ, **flags}, stdout=out, stderr=subprocess.STDOUT,
            start_new_session=True, preexec_fn=limit_memory, pass_fds=tuple(f.fileno() for f in locks)) as child:
        while child.poll() is None:
            if not healthy_memory():
                reason = "memory guard"
                os.killpg(child.pid, signal.SIGTERM)
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(child.pid, signal.SIGKILL)
                    child.wait()
                break
            time.sleep(1)
    save(event, {"returncode": child.returncode, "stop_reason": reason,
                 "finished_monotonic_ns": time.monotonic_ns()})
    print("EXIT", name, child.returncode, flush=True)
    assert child.returncode == 0 and reason is None
    return toml(p)


def solve(name, checkout, model, mode):
    target = experiment / "results" / f"audit-{model}.toml" if mode == "audit" else root / old["reusable_audits"][model]["path"]
    expected = toml(target)
    p = results / f"{name}.toml"
    d = run(name, checkout, [str(checkout / "reproduce/worker.jl"), "candidate", mode,
                            model, str(p), name[-1] if name[-1].isdigit() else "0"], audit=mode=="audit")
    keys = driver["base"].FINAL + (driver["base"].TRACE if mode == "audit" else ())
    assert all(d[k] == expected[k] for k in keys), [k for k in keys if d[k] != expected[k]]
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"]
    assert d["original_certificate_last"] and d["original_certificate_true_calls"] > 0
    assert d["paired_rhs_layout"]["interleaved"] and not d["paired_rhs_layout"]["simd"]
    if checkout == suite:
        assert d["capture_permutation"]["enabled"]
    if mode == "audit":
        for key in ("btran", "sparse_route", "unit_btran_oracle", "adaptive_ftran", "paired_ftran"):
            a, b = d[key], expected[key]
            if key == "unit_btran_oracle":
                assert a["checked"] == b["checked"] > 0
                assert a["counts"] == b["counts"]
            else:
                assert a["counts"] == b["counts"], key
        proof = toml(experiment / "results" / f"audit-{model}.toml.fusion.toml")
        assert {k: d["capture_permutation"][k] for k in ("calls", "entries")} == proof
    return d


def stored():
    p = results / "stored-check.toml"
    script = suite / "reproduce/capture-check.jl"
    d = run("stored-check", suite, [str(script), str(p), str(driver["EXPORT"])], audit=True)
    assert d["passed"] and d["states"] == 14


verify_base()
mode = sys.argv[1:]
if mode == ["first"]:
    solve("reference-1", baseline, "runtime", "plain")
elif mode == ["check"]:
    stored()
elif mode == ["audit"]:
    for model in ("afiro", "sc50a", "runtime"):
        solve(f"audit-{model}", suite, model, "audit")
elif not mode:
    for name, checkout in (("reference-1", baseline), ("candidate-1", suite),
                           ("candidate-2", suite), ("reference-2", baseline)):
        solve(name, checkout, "runtime", "plain")
else:
    raise SystemExit("usage: run.py [first|check|audit]")
