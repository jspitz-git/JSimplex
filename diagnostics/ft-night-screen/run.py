"""Pin and run candidate screens and sequential reversed full comparisons."""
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
results = suite / "results"
ref = json.loads((suite / "reference.json").read_text())
prototype = root / ref["suite"]
driver = runpy.run_path(str(prototype / "reproduce/audit.py"))
sha, save, toml = (driver[k] for k in ("sha", "save", "toml"))
source_worker = root / ref["entrypoint"]["path"]
expected_checks = {"reference": [], "forward": ["forward_pair", "forward_single"],
    "forward-single": ["forward_single"], "forward-pair": ["forward_pair"],
    "row-floor": ["row_floor"], "direction-tail": ["direction_tail"],
    "residuals": ["direction_tail", "row_floor"], "finite-bits": ["finite_bits"]}


def verify():
    assert driver["verify"]() == 615
    pins = (ref["entrypoint"], ref["previous_prototype"], *ref["source_manifests"].values(),
            *ref["candidate_definition"], *ref["evidence"].values(),
            *ref["reusable_audits"].values(), *ref["runtime_interval_audits"].values())
    for p in pins:
        assert sha(root / p["path"]) == p["sha256"], p["path"]
    paths = [suite / name for name in ("reference.json", "run.py", "worker.jl", "probes.jl")]
    return {str(p):sha(p) for p in paths + [root/p["path"] for p in pins]}


def memory_ok():
    info = {k:int(n) for k,n in re.findall(r"^(\w+):\s+(\d+) kB", Path("/proc/meminfo").read_text(), re.M)}
    return info["MemAvailable"] >= 6 * 1024**2 and info["SwapTotal"] - info["SwapFree"] <= 1024**2


def limit():
    resource.setrlimit(resource.RLIMIT_AS, (8 * 1024**3, 8 * 1024**3))


def compare(d,model,interval,iterations,audit):
    input_pin=ref["reusable_audits"][model]["input_sha256"]
    assert d["input_sha256"] == input_pin
    if iterations:
        assert d["status"] == "ITERATION_LIMIT" and d["iterations"] == iterations
        assert d["prefix_events"] > 0 and d["core_options"]["iteration_limit"] == str(iterations)
        return
    pin=ref["runtime_interval_audits"]["640"] if interval==640 else ref["reusable_audits"][model]
    a=toml(root/pin["path"])
    keys=driver["base"].FINAL + (driver["base"].TRACE if audit else ())
    if audit:
        assert d["unit_btran_oracle"]["checked"] == a["unit_btran_oracle"]["checked"]
    assert all(d[k]==a[k] for k in keys), [k for k in keys if d[k]!=a[k]]


def run(label,arm,cpu,locks,sources,*,model="runtime",interval=640,iterations=0,audit=False):
    p=results/f"{label}.toml"
    marker=p.with_suffix(".process.json")
    started=p.with_suffix(".started.json")
    mode="audit" if audit else "plain"
    env=dict(ref["plain_environment"], FT_REFACTOR_INTERVAL=str(interval), FT_NIGHT_LIMIT=str(iterations),
             FT_NIGHT_ARM=arm,FT_NIGHT_WORKER=str(source_worker))
    if audit:
        env.update(driver["base"].role_flags("candidate",True))
        env.update(FT_SUPPORT_WORK="1",FT_ADAPT_AUDIT="1",FT_ADAPT_WORK="1")
    cmd=["julia","--startup-file=no","--compiled-modules=existing","-O1","-g0",
         "--project="+str(root/ref["working_project"]),str(suite/"worker.jl"),
         "candidate",mode,model,str(p),"0"]
    if marker.exists():
        old=json.loads(marker.read_text())
        launch=json.loads(started.read_text())
        assert old["returncode"]==0 and old["reason"] is None and launch["environment"]==env
        assert all(sha(path)==value for path,value in launch["sources"].items())
    else:
        assert not p.exists() and not started.exists() and memory_ok()
        save(started,dict(cmd=cmd,environment=env,cpu=cpu,start=time.monotonic_ns(),sources=sources))
        print("START",label,flush=True)
        reason=None
        base_env={k:v for k,v in os.environ.items() if not k.startswith("FT_")}
        with p.with_suffix(".log").open("x") as log, subprocess.Popen(cmd,cwd=root,
                env={**base_env,**env},stdout=log,stderr=subprocess.STDOUT,preexec_fn=limit,
                start_new_session=True,pass_fds=tuple(f.fileno() for f in locks)) as job:
            while job.poll() is None:
                if not memory_ok():
                    reason="memory guard"
                    os.killpg(job.pid,signal.SIGTERM)
                    try:
                        job.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        os.killpg(job.pid,signal.SIGKILL)
                        job.wait()
                    break
                time.sleep(1)
        save(marker,dict(returncode=job.returncode,reason=reason,end=time.monotonic_ns()))
        assert job.returncode==0 and reason is None, label
    d=toml(p)
    assert d["night_arm"]==arm and d["night_checks"]==expected_checks[arm]
    compare(d,model,interval,iterations,audit)
    print(f"PASS {label}: {d['status']} iter={d['iterations']} solve={d['seconds']:.6f}s",flush=True)
    return d


def main(args):
    (results/"suite.lock").touch(exist_ok=True)
    locks=driver["acquire"]()
    sources=verify()
    cpu=min(os.sched_getaffinity(0))
    os.sched_setaffinity(0,{cpu})
    def launch(label,arm,**kw):
        return run(label,arm,cpu,locks,sources,**kw)
    if args[0]=="verify":
        print("615 production pins and prototype evidence verified",flush=True)
    elif args[0]=="smoke":
        for arm in args[1:]:
            launch(f"smoke-{arm}",arm,model="sc50a",interval=240)
    elif args[0]=="screen":
        arms=tuple(args[1:])
        runs={}
        for i,order in ((1,("reference",*arms)),(2,(*reversed(arms),"reference"))):
            for arm in order:
                label=f"screen-{i}-{arm}"
                runs[label]=launch(label,arm,iterations=7200)
        keys=("status","message","iterations","refactorizations","factory_counts","core_options",
              "prefix_events","prefix_primal_sha256","prefix_route_sha256")
        anchor=runs["screen-1-reference"]
        for name,d in runs.items():
            assert all(d[k]==anchor[k] for k in keys), (name,[k for k in keys if d[k]!=anchor[k]])
        for arm in arms:
            print(arm, [100*(runs[f"screen-{i}-{arm}"]["seconds"]/runs[f"screen-{i}-reference"]["seconds"]-1)
                        for i in (1,2)],flush=True)
    elif args[0]=="full":
        interval=int(args[1]);arm=args[2]
        base=f"full-{interval}-{arm}"
        for label,v in (("ref-1","reference"),("alt-1",arm),("alt-2",arm),("ref-2","reference")):
            launch(f"{base}-{label}",v,interval=interval)
    elif args[0]=="audit":
        for arm in args[1:]:
            launch(f"audit-640-{arm}",arm,audit=True)
    else:
        raise SystemExit("usage: run.py verify|smoke ARMS|screen ARMS|full INTERVAL ARM|audit ARMS")
    assert verify()==sources

if __name__=="__main__":
    main(sys.argv[1:])
