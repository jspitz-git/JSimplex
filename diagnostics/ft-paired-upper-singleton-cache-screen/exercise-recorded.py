"""Exercise the already measured cache on the live path and validate exact trajectory."""
from pathlib import Path
import runpy
import subprocess
import sys
import time

SUITE=Path(__file__).resolve().parent
r=runpy.run_path(str(SUITE/"run.py"))
ref,trace,_,sources=r["pins"]()
out=r["OUT"]
before=r["read"](out/"medium-prefix.started.json")
for file in ("exercise-worker.jl","exercise.py"):
    sources[str(SUITE/file)]=r["sha"](SUITE/file)
report=out/"medium-live.toml"
started=report.with_suffix(".started.json")
process_receipt=report.with_suffix(".process.json")
if sys.argv[1:]!=["verify"]:
    assert sys.argv[1:]==[] and not started.exists()
    cmd=list(before["cmd"])
    cmd[9],cmd[-2]=str(SUITE/"exercise-worker.jl"),str(report)
    settings=before["settings"]
    env={k:v for k,v in r["os"].environ.items() if not k.startswith("FT_")} | settings
    begin=time.time()
    r["save"](started,dict(cmd=cmd,settings=settings,sources=sources,head=r["BASE"],started=begin))
    with report.with_suffix(".log").open("x") as log:
        proc=subprocess.run(cmd,env=env,stdout=log,stderr=subprocess.STDOUT)
    r["save"](process_receipt,dict(returncode=proc.returncode,wall_seconds=time.time()-begin))
    proc.check_returncode()
assert r["read"](started)["head"]==r["BASE"] and r["read"](process_receipt)["returncode"]==0
row=r["validate"](report,ref,trace)
probe=row["probe"]
assert probe["live_executions"]==probe["cache_hits"]==probe["calls"]==r["LIMIT"]
prior=r["read"](out/"summary.json")
assert row["trace_sha256"]==prior["trace_sha256"]
for k in ("iterations","refactorizations","records","samples"):
    assert row[k]==prior[k]
for k in ("builds","columns_rebuilt","incremental_updates","columns_updated"):
    assert probe[k]==prior["probe"][k]
r["save"](out/"live-summary.json",row)
print("VERIFIED LIVE",probe["live_executions"],row["iterations"],row["refactorizations"],row["records"],flush=True)
