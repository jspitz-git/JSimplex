"""Calibrate PMU meaning with 3 retired instructions per fixed-loop iteration."""
from pathlib import Path
import ctypes,json,os,time
from telemetry import PMU
R=Path(__file__).resolve().parents[1]/'results'
lib=ctypes.CDLL(str(R/'probe.so'));lib.fixed_loop.argtypes=[ctypes.c_uint64];lib.fixed_loop.restype=ctypes.c_uint64
orig=os.sched_getaffinity(0);rows=[]
try:
 for cpu in (2,10,6,12,2,12):
  os.sched_setaffinity(0,{cpu});pmu=PMU(0);a=pmu.read();t=time.monotonic_ns();value=lib.fixed_loop(100_000_000);end=time.monotonic_ns();b=pmu.read();pmu.close()
  row={'cpu':cpu,'iterations':100_000_000,'result':value,'elapsed_ns':end-t,'before':a,'after':b,'errors':pmu.errors,'pmus':pmu.pmus}
  assert value==100_000_000
  if a:
   ins=sum(b[k]['count']-v['count'] for k,v in a.items() if k.endswith('_instructions'));row['instructions_per_loop']=ins/100_000_000
   row['retired_instruction_calibration_passed']=abs(ins/100_000_000-3)<.01
  rows.append(row)
finally:os.sched_setaffinity(0,orig)
(R/'pmu-calibration.json').write_text(json.dumps(rows,indent=2)+'\n');print(json.dumps(rows,indent=2))
assert all(x['retired_instruction_calibration_passed'] for x in rows)
