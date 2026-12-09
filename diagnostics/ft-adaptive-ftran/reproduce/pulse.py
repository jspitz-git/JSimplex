"""Short own-process non-LP pulse; no Julia or model solve."""
import ctypes,json,os,sys,time
from pathlib import Path
cpu=int(sys.argv[1]);seconds=float(sys.argv[2]);output=Path(sys.argv[3])
assert not output.exists();os.sched_setaffinity(0,{cpu})
root=Path(__file__).resolve().parents[3]
lib=ctypes.CDLL(str(root/'diagnostics/ft-support-order-diagnosis/results/probe.so'))
lib.fixed_loop.argtypes=[ctypes.c_uint64];lib.fixed_loop.restype=ctypes.c_uint64
libc=ctypes.CDLL(None);start=time.monotonic_ns();at=time.time_ns();n=0;first=libc.sched_getcpu()
while (time.monotonic_ns()-start)/1e9<seconds:assert lib.fixed_loop(100_000_000)==100_000_000;n+=1
last=libc.sched_getcpu();assert first==last==cpu and os.sched_getaffinity(0)=={cpu}
output.write_text(json.dumps({'cpu':cpu,'first_cpu':first,'last_cpu':last,'start_wall_ns':at,'end_wall_ns':time.time_ns(),'elapsed_seconds':(time.monotonic_ns()-start)/1e9,'calls':n,'no_Julia_or_LP_solve':True},indent=2)+'\n')
