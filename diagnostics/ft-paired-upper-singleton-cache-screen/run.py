"""Run an audit-checked FT/240 prefix and compare same-state singleton replays."""
import hashlib
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import time
import tomllib

ROOT=Path.cwd()
SUITE=Path(__file__).resolve().parent
LIMIT=12000
OUT=Path(os.environ.get("FT_SINGLETON_RESULTS",SUITE/"results")).resolve()
BASE="25edc99c2d071fe7ae8ee8d7438ad60fddd12a32"
MANIFEST=ROOT/"diagnostics/current-direct-ft.json"
MODEL=ROOT/"diagnostics/medium-equality-sparsification/inputs/medium.mps"
AUDIT=ROOT/"diagnostics/ft-paired-upper-diagonal-integrated/reproduce/audit.py"


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream,"sha256").hexdigest()


def read(path):
    return json.loads(path.read_text())


def save(path,data):
    temp=path.with_suffix(path.suffix+".tmp")
    temp.write_text(json.dumps(data,indent=2)+"\n")
    temp.replace(path)


def pins():
    assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()==BASE
    subprocess.run(["git","diff","--exit-code",BASE,"--"],check=True)
    subprocess.run([sys.executable,"-B",AUDIT],check=True)
    d=read(MANIFEST)
    assert d["suite"]=="diagnostics/ft-paired-upper-diagonal-integrated"
    pins=[d["medium_entrypoint"], d["evidence"]["medium_certificate"], d["evidence"]["medium_pivot_trace"]]
    for pin in pins:
        assert sha(ROOT/pin["path"])==pin["sha256"]
    report,trace=(ROOT/pin["path"] for pin in pins[1:])
    ref=tomllib.loads(report.read_text())
    assert ref["input_sha256"]==sha(MODEL)
    receipt=report.with_suffix(".started.json")
    files=(MANIFEST,MODEL,AUDIT,*(ROOT/pin["path"] for pin in pins),receipt,
           *(SUITE/n for n in ("run.py","worker.jl","cache-probe.jl")))
    return ref,trace,receipt,{str(p):sha(p) for p in files}


def summarize(data,probe):
    samples=probe["samples"]
    assert probe["fixtures"]==12 and probe["calls"]==LIMIT
    assert 0<probe["cache_hits"]<=probe["calls"] and len(samples)>=40
    assert all(x["reference_allocated_bytes"]==x["cached_allocated_bytes"]==0 for x in samples)
    assert len({x["age"] for x in samples})==len(samples)
    pairs=[]
    for i in range(2):
        ref=sum(x["reference_ns"][i] for x in samples)
        cand=sum(x["cached_ns"][i] for x in samples)
        reps=sum(x["repeats"] for x in samples)
        ratios=[100*(x["cached_ns"][i]/x["reference_ns"][i]-1) for x in samples]
        pairs.append(dict(
            order=["reference","cached"] if i==0 else ["cached","reference"],
            reference_ms=ref/reps/1e6,cached_ms=cand/reps/1e6,
            delta_pct=100*(cand/ref-1),median_pct=statistics.median(ratios),
            faster=sum(r<0 for r in ratios)))
    return dict(pairs=pairs, probe=probe, samples=len(samples),iterations=data["iterations"],
                refactorizations=data["refactorizations"],records=data["fill_feasibility_trace"]["records"])


def validate(report,ref,trace):
    d=tomllib.loads(report.read_text())
    assert d["paired_upper_single_diagonal_check"] and d["paired_rhs_layout"]["interleaved"]
    assert d["status"]=="ITERATION_LIMIT" and d["iterations"]==LIMIT
    assert d["input_sha256"]==ref["input_sha256"]
    assert d["numerical_options"]==ref["numerical_options"].replace(
        "9223372036854775807",str(LIMIT),1)
    assert d["core_options"]==dict(ref["core_options"],iteration_limit=str(LIMIT))
    assert d["backend_fallbacks"]==d["mode_failures"]==0
    assert d["julia_threads"]==d["blas_threads"]==1
    known=trace.read_bytes().splitlines(keepends=True)
    expected=b"".join([known[0],*(line for line in known[1:] if int(line.split()[0])<=LIMIT)])
    got=report.with_suffix(".toml.trajectory.tsv")
    assert got.read_bytes()==expected
    assert d["fill_feasibility_trace"]["records"]==len(expected.splitlines())-1
    return summarize(d,d["singleton_upper_probe"]) | {
        "report_sha256":sha(report),"trace_sha256":sha(got)}


def main():
    ref,trace,receipt,sources=pins()
    OUT.mkdir(parents=True,exist_ok=True)
    report=OUT/"medium-prefix.toml"
    start=report.with_suffix(".started.json")
    stop=report.with_suffix(".process.json")
    if len(sys.argv)==1:
        assert not start.exists()
        saved=read(receipt)
        old_root=str(Path(saved["cmd"][9]).parents[2])+"/"
        def relocate(x):
            return x.replace(old_root,str(ROOT)+"/")
        cmd=[relocate(x) for x in saved["cmd"]]
        cmd[9],cmd[-2],cmd[-1]=str(SUITE/"worker.jl"),str(report),"1"
        settings={k:relocate(v) for k,v in saved["settings"].items()
                  if k not in ("FT_PAIRED_UPPER_ARM","FT_PAIRED_UPPER_LIMIT")}
        settings["FT_SINGLETON_PROBE_LIMIT"]=str(LIMIT)
        assert cmd[:3]==["taskset","-c","2"]
        env={k:v for k,v in os.environ.items() if not k.startswith("FT_")} | settings
        started=time.time()
        save(start,dict(cmd=cmd,settings=settings,sources=sources,head=BASE,started=started))
        with report.with_suffix(".log").open("x") as log:
            process=subprocess.run(cmd,env=env,stdout=log,stderr=subprocess.STDOUT)
        save(stop,dict(returncode=process.returncode,wall_seconds=time.time()-started))
        process.check_returncode()
    else:
        assert sys.argv[1:]==["verify"]
    assert read(start)["head"]==BASE and read(stop)["returncode"]==0
    assert all(sha(Path(p))==h for p,h in sources.items())
    summary=validate(report,ref,trace)
    save(OUT/"summary.json",summary)
    print("VERIFIED",summary["iterations"],summary["refactorizations"],summary["records"],summary["samples"],flush=True)


if __name__=="__main__":
    main()
