"""Time two reversed full-medium pairs with original or cached paired U."""
import fcntl
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tomllib

SUITE=Path(__file__).resolve().parent
ROOT=Path.cwd()
PREVIOUS=ROOT/"diagnostics/ft-paired-upper-diagonal-full"
SCREEN=ROOT/"diagnostics/ft-paired-upper-singleton-cache-screen"
MANIFEST=ROOT/"diagnostics/current-direct-ft.json"
AUDIT=ROOT/"diagnostics/ft-paired-upper-diagonal-integrated/reproduce/audit.py"
spec=importlib.util.spec_from_file_location("paired_upper_runner",PREVIOUS/"run.py")
base=importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
base.SUITE=SUITE
base.OUT=Path(os.environ.get("FT_PAIRED_UPPER_RESULTS",SUITE/"results")).resolve()
base.BASE="25edc99c2d071fe7ae8ee8d7438ad60fddd12a32"
PAIRS=(("reference","cached"),("cached","reference"))
KERNEL_SHA="96da1c3f030b4ee903e8726db7871bbcf7baa23b8197c779a65e71dba51e3224"
original_validate=base.validate

def pins():
    assert subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()==base.BASE
    subprocess.run(["git","diff","--exit-code",base.BASE,"--"],check=True)
    subprocess.run([sys.executable,"-B",AUDIT],check=True)
    from json import loads
    d=loads(MANIFEST.read_text())
    assert d["suite"]=="diagnostics/ft-paired-upper-diagonal-integrated"
    pins=[d["medium_entrypoint"],d["evidence"]["medium_certificate"],d["evidence"]["medium_pivot_trace"]]
    for pin in pins:
        assert base.sha(ROOT/pin["path"])==pin["sha256"]
    report,trace=(ROOT/pin["path"] for pin in pins[1:])
    ref=tomllib.loads(report.read_text())
    assert ref["input_sha256"]==base.sha(base.MODEL)
    assert base.sha(SCREEN/"cache-probe.jl")==KERNEL_SHA
    files=(MANIFEST,AUDIT,base.MODEL,base.OLD_RECEIPT,report,trace,
        PREVIOUS/"run.py",SCREEN/"cache-probe.jl",SCREEN/"results/live-summary.json",
        SUITE/"worker.jl",SUITE/"run.py",*(ROOT/pin["path"] for pin in pins))
    return ref,trace,{str(path):base.sha(path) for path in files}


def validate(path,arm,limit,ref,trace):
    row=original_validate(path,arm,limit,ref,trace)
    timing=row["timing"]
    d=tomllib.loads(path.read_text())
    assert d["paired_upper_single_diagonal_check"] and d["paired_rhs_layout"]["interleaved"]
    assert timing["cache_hits"]+timing["fallback_calls"]==timing["calls"]
    assert 0<=timing["build_ns"]<=timing["prepare_ns"]
    overhead=sum(timing[k] for k in ("prepare_ns","update_ns","dirty_gate_ns"))/1e9
    if arm=="cached":
        assert timing["cache_hits"]>0 and timing["builds"]>0 and timing["incremental_updates"]>0
        assert timing["peak_bytes"]>0 and timing["columns_rebuilt"]>0
        assert timing["columns_updated"]>=timing["incremental_updates"]
        assert overhead>0
    else:
        assert timing["cache_hits"]==timing["builds"]==timing["incremental_updates"]==timing["peak_bytes"]==overhead==0
    assert row["upper_seconds"]+overhead<row["seconds"]
    return row | {"maintenance_seconds":overhead,"upper_and_maintenance_seconds":row["upper_seconds"]+overhead}

base.pins=pins
base.validate=validate

def main():
    base.OUT.mkdir(parents=True,exist_ok=True)
    with (base.OUT/"suite.lock").open("w") as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        ref,trace,sources=pins()
        if sys.argv[1:]==["smoke"]:
            for arm in PAIRS[0]:
                base.run(arm,1,960,ref,trace,sources)
            return
        assert sys.argv[1:]==[]
        pairs=[]
        for number,order in enumerate(PAIRS,1):
            runs={arm: base.run(arm,number,0,ref,trace,sources) for arm in order}
            baseline,candidate=(runs[arm] for arm in ("reference","cached"))
            for k in ("calls","columns"):
                assert baseline["timing"][k]==candidate["timing"][k],k
            changes={k:dict(delta_seconds=candidate[k]-baseline[k],
                pct=100*(candidate[k]/baseline[k]-1))
                for k in ("seconds","upper_seconds","upper_and_maintenance_seconds")}
            pairs.append(dict(order=order,runs=runs,changes=changes))
            base.jsonfile(base.OUT/"summary.json",dict(complete=len(pairs)==2,cpu=base.CPU,head=base.BASE,pairs=pairs))
        print("VERIFIED both complete reversed pairs",flush=True)


if __name__=="__main__":
    main()
