"""Validate the owned integration and audit only the changed prototype."""
from pathlib import Path
import datetime as dt
import fcntl
import hashlib
import importlib.util
import json
import os
import subprocess
import time
import tomllib

S = Path(__file__).resolve().parents[1]
R = S / "results"
ROOT = S.parents[1]
REF = json.loads((S / "reproduce/reference.json").read_text())
PREVIOUS = ROOT / REF["suite"]
REPLAY = ROOT / "diagnostics/ft-pair-simd"
EXPORT = ROOT / "diagnostics/ft-support-routing/results/export.toml"
BASE = ROOT / "diagnostics/ft-support-four-pairs/reproduce/acceptance-base.py"
spec = importlib.util.spec_from_file_location("acceptance", BASE)
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

def sha(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

def stamp():
    return dt.datetime.now(dt.timezone.utc).isoformat()

def save(path, value):
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(value, indent=2) + "\n")
    tmp.replace(path)

def acquire():
    handles = []
    for path in sorted(ROOT.glob("diagnostics/**/suite.lock")):
        f = path.open("rb")
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        handles.append(f)
    return handles

def toml(path):
    return tomllib.loads(path.read_text())

def verify():
    for name in ("sources.json", "references.json"):
        for path,want in json.loads((S / name).read_text()).items():
            assert sha(path) == want, path
    for pin in (*REF["source_manifests"].values(), REF["entrypoint"],
                *REF["candidate_definition"], *REF["evidence"].values(),
                *REF["reusable_audits"].values()):
        assert sha(ROOT/pin["path"]) == pin["sha256"], pin["path"]
    for model,pin in REF["reusable_audits"].items():
        assert sha(S/"inputs"/(model+".mps")) == pin["input_sha256"]
        report = toml(ROOT/pin["path"])
        assert report["numerical_options"] == pin["numerical_options"]
        assert report["core_options"] == pin["core_options"]
        assert report["original_primal_feasible"] and report["original_certificate_last"]
    for name in ("fused-build.jl","light.jl","reuse-slim.jl","btran-exact.jl"):
        assert sha(S/"kernel"/name)==sha(PREVIOUS/"kernel"/name)
    baseline=json.loads((PREVIOUS/"results/production-baseline.json").read_text())
    assert subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip()==baseline["head"]
    assert all(sha(p)==h for p,h in baseline["sources"].items())
    return len(baseline["sources"])

def compare(p, model):
    d=toml(p)
    target=ROOT/REF["reusable_audits"][model]["path"]
    a=toml(target)
    base.valid(dict(d,variant="candidate",kernel_lineage="kernel-candidate"))
    checks={k:d[k]==a[k] for k in base.FINAL+base.TRACE}
    for k in ("lower_proof_version","lower_proof_source_checks","pair_source_checks"):
        checks[k]=d[k]==a[k]
    checks["old_adaptive_counts_and_oracles"] = all(
        d["adaptive_ftran"][key]==a["adaptive_ftran"][key] for key in ("counts","stage_counts","source_checks"))
    checks["pair_counts"] = d["paired_ftran"]["counts"]==a["paired_ftran"]["counts"]
    layout=d["paired_rhs_layout"]
    checks["interleaved_scalar"] = layout["interleaved"] and not layout["simd"]
    checks["runtime_all_pairs_use_layout"] = model!="runtime" or (
        layout["audit_calls"]==a["paired_ftran"]["counts"]["pairs_computed"]>0 and layout["audit_fallbacks"]==0)
    save(p.with_suffix(".comparison.json"),{"target":str(target),"passed":all(checks.values()),"checks":checks})
    assert all(checks.values()),{k:v for k,v in checks.items() if not v}
    return d

def main():
    (R/"suite.lock").touch(exist_ok=True)
    locks=acquire()
    fds=tuple(f.fileno() for f in locks)
    verify()
    for model in ("stored","afiro","sc50a","runtime"):
        name="stored-check" if model=="stored" else model+"-candidate-audit"
        p=R/(name+".toml")
        marker=p.with_suffix(".started.json")
        assert not p.exists() and not marker.exists()
        env=base.role_flags("candidate",True)
        env.update(OMP_NUM_THREADS="1",FT_SUPPORT_WORK="1",FT_ADAPT="1",
                   FT_ADAPT_AUDIT="1",FT_ADAPT_WORK="1",FT_L_PROOF_VERSION="arrays",
                   FT_PAIR_LAYOUT="interleaved")
        cmd=["julia","--startup-file=no","--compiled-modules=existing","-O1","-g0",
             "--project="+str(S/"snapshot")]
        if model=="stored":
            cmd.extend([str(S/"reproduce/check.jl"),str(p),str(EXPORT)])
        else:
            cmd.extend([str(S/"reproduce/worker.jl"),"candidate","audit",model,str(p),"0"])
        save(marker,{"at":stamp(),"command":cmd,"environment":env,"inherited_locks":len(locks)})
        started=time.monotonic_ns()
        with p.with_suffix(".log").open("x") as log, subprocess.Popen(
            cmd,cwd=ROOT,env={**os.environ,**env},stdout=log,stderr=subprocess.STDOUT,pass_fds=fds
        ) as child:
            while child.poll() is None:
                save(R/"status.json",{"state":"auditing","job":name,"at":stamp(),
                    "elapsed_seconds":(time.monotonic_ns()-started)/1e9})
                time.sleep(5)
        save(p.with_suffix(".process.json"),{"returncode":child.returncode,"finished_at":stamp(),
            "start_monotonic_ns":started,"end_monotonic_ns":time.monotonic_ns()})
        assert child.returncode==0,name
        if model=="stored":
            assert toml(p)["passed"]
        else:
            compare(p,model)
        verify()
    save(R/"status.json",{"state":"finished","at":stamp()})

if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        save(R/"status.json",{"state":"failed","at":stamp(),"error":str(error)})
        raise
