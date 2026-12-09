"""Run the pinned direct FT prototype with and without profiling."""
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
baseline = suite.parent / "ft-pair-layout-integrated"
driver = runpy.run_path(str(baseline / "reproduce/audit.py"))
root = driver["ROOT"]
ref = json.loads((suite.parent / "current-direct-ft.json").read_text())
assert root / ref["suite"] == baseline
locks = driver["acquire"]()
sha, save, toml = (driver[k] for k in ("sha", "save", "toml"))
pin = ref["reusable_audits"]["runtime"]
audit = toml(root / pin["path"])

def verify():
    assert driver["verify"]() == 615
    for p in (ref["entrypoint"], *ref["source_manifests"].values(),
              *ref["candidate_definition"], *ref["evidence"].values(),
              *ref["reusable_audits"].values()):
        assert sha(root / p["path"]) == p["sha256"], p["path"]
    assert sha(baseline / "inputs/runtime.mps") == pin["input_sha256"]
    assert all(audit[k] == pin[k] for k in ("numerical_options", "core_options",
               "iterations", "refactorizations", "objective_bits", "primal_sha256", "factory_counts"))

def memory_ok():
    mem = {k: int(n) for k, n in re.findall(r"^(\w+):\s+(\d+) kB", Path("/proc/meminfo").read_text(), re.M)}
    return mem["MemAvailable"] >= 6 * 1024**2 and mem["SwapTotal"] - mem["SwapFree"] <= 1024**2

def accept(report, candidate, model, mode):
    d = toml(report)
    saved = toml(root / ref["reusable_audits"][model]["path"])
    assert d["btran_stages"]["fused"] == candidate
    keys = ("status", "message", "iterations", "refactorizations", "objective_bits",
            "primal_sha256", "factory_counts", "mode_failures", "backend_fallbacks",
            "actual_factor_type", "numerical_options", "core_options", "input_sha256",
            "original_primal_feasible", "original_certificate_last",
            "original_certificate_calls", "original_certificate_true_calls")
    assert all(d[k] == saved[k] for k in keys), [k for k in keys if d[k] != saved[k]]
    assert d["paired_rhs_layout"]["interleaved"] and not d["paired_rhs_layout"]["simd"]
    if mode == "audit":
        for key in ("events_sha256", "guard_results_sha256", "sampled_states_sha256", "guard_counts"):
            assert d[key] == saved[key], key
    return d

def set_limit():
    resource.setrlimit(resource.RLIMIT_AS, (8 * 1024**3, 8 * 1024**3))

def run(label, candidate, model="runtime", mode="plain"):
    report = suite / "results" / (label + ".toml")
    result = report.with_suffix(".process.json")
    if result.exists():
        assert json.loads(result.read_text())["returncode"] == 0
        return accept(report, candidate, model, mode)
    worker = root / ref["entrypoint"]["path"]
    cmd = ["julia", "--startup-file=no", "--compiled-modules=existing", "-O1", "-g0",
           "--project=" + str(baseline / "snapshot"),
           str(suite / "worker.jl"),
           "candidate", mode, model, str(report), label[-1] if label[-1].isdigit() else "0"]
    flags = dict(ref["plain_environment"], FT_FUSED_CAPTURE="1" if candidate else "0")
    if mode == "audit":
        flags.update(driver["base"].role_flags("candidate", True))
        flags.update(OMP_NUM_THREADS="1", FT_SUPPORT_WORK="1", FT_ADAPT="1",
                     FT_ADAPT_AUDIT="1", FT_ADAPT_WORK="1", FT_L_PROOF_VERSION="arrays",
                     FT_PAIR_LAYOUT="interleaved")
    env = {**os.environ, **flags}
    assert memory_ok(), "memory guard before launch"
    started = time.monotonic_ns()
    paths = [suite / "run.py", suite / "worker.jl", worker]
    if candidate:
        paths.append(suite / "fused.jl")
    save(report.with_suffix(".started.json"), {
        "cmd": cmd, "environment": flags, "guest_cpu": cpu,
        "started_monotonic_ns": started, "sources": {str(p): sha(p) for p in paths},
    })
    print("START", label, flush=True)
    reason = None
    with report.with_suffix(".log").open("x") as log, subprocess.Popen(
        cmd, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT,
        pass_fds=tuple(f.fileno() for f in locks), start_new_session=True,
        preexec_fn=set_limit,
    ) as job:
        while job.poll() is None:
            if not memory_ok():
                reason = "memory guard"
                os.killpg(job.pid, signal.SIGTERM)
                try:
                    job.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(job.pid, signal.SIGKILL)
                break
            time.sleep(1)
    save(result, {"returncode": job.returncode, "stop_reason": reason,
                  "finished_monotonic_ns": time.monotonic_ns()})
    print("EXIT", label, job.returncode, flush=True)
    assert job.returncode == 0
    return accept(report, candidate, model, mode)

cpu = min(os.sched_getaffinity(0))
os.sched_setaffinity(0, {cpu})
verify()
if sys.argv[1:] == ["first"]:
    run("reference-1", False)
elif sys.argv[1:] == ["smoke"]:
    for model in ("afiro", "sc50a"):
        run(f"audit-{model}", True, model, "audit")
elif sys.argv[1:] == ["audit"]:
    run("audit-runtime", True, "runtime", "audit")
elif not sys.argv[1:]:
    for role, pair in (("reference", 1), ("candidate", 1), ("candidate", 2), ("reference", 2)):
        run(f"{role}-{pair}", role == "candidate")
    verify()
else:
    raise SystemExit("usage: run.py [first|smoke|audit]")
