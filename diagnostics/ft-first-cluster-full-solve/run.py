"""Run complete direct FT solves on fixed cores and persist restartable receipts."""
import fcntl
import json
import os
from pathlib import Path
import resource
import runpy
import signal
import subprocess
import sys
import time

suite = Path(__file__).resolve().parent
root = suite.parents[1]
results = suite/"results"
design = root/"diagnostics/current-direct-ft.json"
ref = json.loads(design.read_text())
integrated = root/ref["suite"]
validator = runpy.run_path(str(integrated/"reproduce/audit.py"))
sha, save, toml = (validator[k] for k in ("sha","save","toml"))
models = {
    "runtime": integrated/"inputs/runtime.mps",
    "medium": root/"diagnostics/medium-equality-sparsification/inputs/medium.mps",
    "net12": root/"diagnostics/ft-local-incidence-large-miplib/inputs/net12.mps",
    "bab5": root/"diagnostics/ft-local-incidence-large-miplib/inputs/bab5.mps",
}
baseline_project = root/ref["working_project"]
candidate_project = root/"diagnostics/ft-inner-fill/snapshot"
interval = 2560


def baseline_pins():
    assert validator["verify"]() == 615
    sources = {str(root/p):sha(root/p) for p in
               json.loads((integrated/"sources.json").read_text())}
    for d in (ref["entrypoint"], *ref["source_manifests"].values(),
              *ref["reusable_audits"].values(), *ref["runtime_interval_audits"].values()):
        assert sha(root/d["path"]) == d["sha256"]
        sources[str(root/d["path"])] = d["sha256"]
    return sources


def setup(model,arm,number,cpu):
    inp = models[model]
    stem = f"{model}-{arm}-{number}"
    out = results/f"{stem}.toml"
    env = dict(ref["plain_environment"],FT_REFACTOR_INTERVAL=str(interval),FT_MODEL_PATH=str(inp))
    project = baseline_project if arm=="reference" else candidate_project
    worker = suite/f"{arm}.jl"
    sources = baseline_pins()
    extra = [design,Path(__file__),worker,inp]
    if arm=="candidate":
        extra += [suite/"reference.jl",suite/"runtime-exceptions.tsv",
                  root/"diagnostics/ft-weighted-upper-links/worker.jl",
                  root/"diagnostics/ft-selective-fill/selective.jl",
                  root/"diagnostics/ft-selective-fill/worker.jl",
                  root/"diagnostics/ft-inner-fill/partition.jl",
                  root/"diagnostics/ft-update-fill/bounded.jl",
                  *sorted((candidate_project/"src").rglob("*.jl")),
                  candidate_project/"Project.toml",candidate_project/"Manifest.toml"]
    sources.update({str(p):sha(p) for p in extra})
    cmd = ["julia","--startup-file=no","--compiled-modules=existing","-O1","-g0",f"--project={project}",
           str(worker),arm,"plain",model,str(out),str(number)]
    return out,cmd,env,sources


def validate(out,model,arm):
    report = toml(out)
    assert report["status"] == "OPTIMAL" and report["original_primal_feasible"]
    assert report["original_certificate_last"] and report["original_certificate_true_calls"] > 0
    assert report["backend_fallbacks"] == 0 and report["mode_failures"] == 0
    assert report["julia_threads"] == report["blas_threads"] == 1
    assert report["input_sha256"] == sha(models[model])
    expected = dict(ref["runtime_interval_audits"]["640"]["core_options"],refactorization_interval=str(interval))
    assert report["core_options"] == expected and report["iterations"] > 0
    assert report["variant"] == arm and report["problem"] == model
    return report


def health():
    fields = {p[0].rstrip(":"):int(p[1]) for line in Path("/proc/meminfo").read_text().splitlines()
              if len(p:=line.split()) > 1}
    return fields["MemAvailable"] > 4*1024**2


def launch(model,arm,number,cpu):
    os.sched_setaffinity(0,{cpu})
    results.mkdir(exist_ok=True)
    out,cmd,env,pins = setup(model,arm,number,cpu)
    start,stop,log = (out.with_suffix(s) for s in (".started.json",".process.json",".log"))
    if stop.exists():
        receipt = json.loads(stop.read_text())
        prior = json.loads(start.read_text())
        assert receipt["returncode"] == 0 and not receipt["reason"], out
        assert prior["sources"] == pins and prior["environment"] == env and prior["cmd"] == cmd
        return validate(out,model,arm)
    assert not start.exists() and not log.exists() and not out.exists(), out
    assert health()
    clock = time.monotonic()
    save(start,dict(cmd=cmd,environment=env,sources=pins,cpu=cpu,started=time.time(),model=model,arm=arm,pair=number))
    clean = {k:v for k,v in os.environ.items() if not k.startswith("FT_")}
    print("START",out.stem,"CPU",cpu,flush=True)
    def limits():
        resource.setrlimit(resource.RLIMIT_AS,(8*1024**3,8*1024**3))
    reason = None
    with log.open("x") as stream, subprocess.Popen(cmd,cwd=root,env=clean|env,stdout=stream,
            stderr=subprocess.STDOUT,start_new_session=True,preexec_fn=limits) as process:
        try:
            last = 0
            while process.poll() is None:
                now = time.monotonic()-clock
                if now-last >= 60:
                    last = now
                    try:
                        stat = Path(f"/proc/{process.pid}/stat").read_text().split(") ",1)[1].split()
                        cpu_seconds = (int(stat[11])+int(stat[12]))/os.sysconf("SC_CLK_TCK")
                        mem = int(stat[21])*os.sysconf("SC_PAGE_SIZE")
                        save(out.with_suffix(".heartbeat.json"),dict(
                            wall_seconds=now,cpu_seconds=cpu_seconds,rss_bytes=mem,pid=process.pid))
                    except FileNotFoundError:
                        pass
                if not health():
                    reason = "memory guard"
                    break
                time.sleep(2)
        except KeyboardInterrupt:
            reason = "interrupted"
        finally:
            if process.poll() is None:
                os.killpg(process.pid,signal.SIGTERM)
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid,signal.SIGKILL)
                    process.wait()
            save(stop,dict(returncode=process.returncode,reason=reason,ended=time.time(),
                           wall_seconds=time.monotonic()-clock))
    assert process.returncode == 0 and reason is None, (out,reason,process.returncode)
    assert all(sha(p)==s for p,s in pins.items())
    report = validate(out,model,arm)
    print("FINISHED",out.stem,report["iterations"],report["seconds"],flush=True)
    return report


def main(args):
    cpu = int(args[0])
    results.mkdir(exist_ok=True)
    with (results/f"cpu-{cpu}.lock").open("a") as lease:
        fcntl.flock(lease,fcntl.LOCK_EX | fcntl.LOCK_NB)
        for job in args[1:]:
            model,arm,number = job.split(":")
            launch(model,arm,int(number),cpu)


if __name__ == "__main__":
    main(sys.argv[1:])
