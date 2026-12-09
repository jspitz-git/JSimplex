"""Validate the ordinary integrated worker and run candidate-only audits."""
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

s = Path(__file__).resolve().parent
m = runpy.run_path(str(s/"reproduce/audit.py"))
root, r, previous = (m[k] for k in ("ROOT","R","PREVIOUS"))
sha, save, toml = (m[k] for k in ("sha","save","toml"))
locks = m["acquire"]()
assert m["verify"]() == 615
cpu = min(os.sched_getaffinity(0))
os.sched_setaffinity(0,{cpu})


def healthy():
    mem = {k:int(n) for k,n in re.findall(r"^(\w+):\s+(\d+) kB",Path("/proc/meminfo").read_text(),re.M)}
    return mem["MemAvailable"] >= 6*1024**2 and mem["SwapTotal"]-mem["SwapFree"] <= 1024**2


def limit():
    resource.setrlimit(resource.RLIMIT_AS,(8*1024**3,8*1024**3))


def execute(label, checkout, args, env, sources):
    p = r/f"{label}.toml"
    marker = p.with_suffix(".process.json")
    if marker.exists():
        old = json.loads(marker.read_text())
        assert old["returncode"] == 0 and old["stop_reason"] is None, label
        assert all(sha(f)==v for f,v in json.loads(p.with_suffix(".started.json").read_text())["hashes"].items())
        return toml(p) if p.exists() else None
    cmd = ["julia","--startup-file=no","--compiled-modules=existing","-O1","-g0",
           "--project="+str(checkout/"snapshot"),*args]
    assert healthy()
    start = time.monotonic_ns()
    save(p.with_suffix(".started.json"),dict(cmd=cmd,environment=env,cpu=cpu,start=start,
         hashes={str(f):sha(f) for f in (s/"sources.json",s/"references.json",s/"run.py",*sources)}))
    print("START",label,flush=True)
    reason = None
    with p.with_suffix(".log").open("x") as out, subprocess.Popen(
            cmd,cwd=root,env={**{k:v for k,v in os.environ.items() if not k.startswith("FT_")},**env},stdout=out,stderr=subprocess.STDOUT,
            preexec_fn=limit,start_new_session=True,pass_fds=tuple(x.fileno() for x in locks)) as job:
        while job.poll() is None:
            if not healthy():
                reason = "memory guard"
                os.killpg(job.pid,signal.SIGTERM)
                try:
                    job.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(job.pid,signal.SIGKILL)
                    job.wait()
                break
            time.sleep(1)
    save(marker,dict(returncode=job.returncode,stop_reason=reason,end=time.monotonic_ns()))
    print("EXIT",label,job.returncode,flush=True)
    assert job.returncode == 0 and reason is None, label
    return toml(p) if p.exists() else None


def environment(interval,audit):
    env = dict(m["REF"]["plain_environment"],FT_REFACTOR_INTERVAL=str(interval))
    if audit:
        env.update(m["base"].role_flags("candidate",True))
        env.update(FT_SUPPORT_WORK="1",FT_ADAPT_AUDIT="1",FT_ADAPT_WORK="1")
    return env


def solve(model, interval, audit=True):
    label = f"audit-{model}-{interval}" if audit else f"plain-{model}-{interval}"
    script = s/"reproduce/worker.jl"
    p = r/f"{label}.toml"
    execute(label, s, [str(script),"candidate","audit" if audit else "plain",
                       model,str(p),"0"], environment(interval,audit), [script])
    m["compare"](p,model,interval,audit)


def focused_checks():
    script = s/"reproduce/forward-history-test.jl"
    execute("kernel-check",s,[str(script)],environment(240,True),[script])
    script = s/"reproduce/check.jl"
    p = r/"stored-pair-check.toml"
    d = execute("stored-pair-check",s,[str(script),str(p),str(m["EXPORT"])],
                environment(240,True),[script,m["EXPORT"]])
    assert d["passed"] and d["stored_states"] == 14


if sys.argv[1:] == ["first"]:
    solve("runtime",240)
elif sys.argv[1:] == ["checks"]:
    focused_checks()
    solve("runtime",240,False)
elif sys.argv[1:] == ["audits"]:
    for model,interval in (("runtime",240),("afiro",240),("sc50a",240),("runtime",640)):
        solve(model,interval)
elif sys.argv[1:] == ["verify"]:
    print("Verified source and artifact pins", flush=True)
else:
    raise SystemExit("usage: run.py first|checks|audits|verify")
