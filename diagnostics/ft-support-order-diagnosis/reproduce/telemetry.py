"""External own-child Linux sampler. No writes to solver or OS configuration."""
from pathlib import Path
import ctypes,errno,json,os,struct,time
HZ=os.sysconf('SC_CLK_TCK');LIB=ctypes.CDLL(None,use_errno=True)
class PMU:
 def __init__(self,pid):
  self.fds={};self.errors={}
  self.pmus={}
  for p in sorted(Path('/sys/bus/event_source/devices').glob('armv8_pmuv3_*')):
   events={label:int((p/'events'/file).read_text().strip().split('=')[1],0) for label,file in (('cycles','cpu_cycles'),('instructions','inst_retired'),('l1d_refill','l1d_cache_refill'),('backend_stalls','stall_backend'))}
   self.pmus[p.name]={'type':int((p/'type').read_text()),'cpus':(p/'cpus').read_text().strip(),'events':events}
  for name,kind,config in [(p+'_'+event,v['type'],code) for p,v in self.pmus.items() for event,code in v['events'].items()]:
   # aarch64 perf_event_open; own main thread, include user only, enabled by default.
   a=bytearray(128);struct.pack_into('IIQQQQQ',a,0,kind,128,config,0,0,3,(1<<5)|(1<<6))
   buf=(ctypes.c_char*len(a)).from_buffer(a)
   fd=LIB.syscall(241,ctypes.byref(buf),pid,-1,-1,8)
   if fd<0:self.errors[name]={'errno':ctypes.get_errno(),'message':os.strerror(ctypes.get_errno())}
   else:self.fds[name]=fd
 def read(self):
  out={}
  for name,fd in self.fds.items():
   try:
    v=struct.unpack('QQQ',os.read(fd,24));out[name]=dict(zip(('count','time_enabled_ns','time_running_ns'),v))
   except OSError as e:out[name]={'unavailable':str(e)}
  return out
 def close(self):
  for fd in self.fds.values():os.close(fd)
def procstat(text):
 vals=text[text.rindex(')')+2:].split()
 return {'state':vals[0],'minflt':int(vals[7]),'majflt':int(vals[9]),'user_ticks':int(vals[11]),'system_ticks':int(vals[12]),'threads':int(vals[17]),'rss_pages':int(vals[21]),'processor':int(vals[36])}
def text(path):
 try:return Path(path).read_text()
 except OSError as e:return {'unavailable':str(e)}
def sample(pid,pmu):
 out={'wall_ns':time.time_ns(),'monotonic_ns':time.monotonic_ns(),'pmu':{} if pmu is None else pmu.read()}
 for name in ('stat','status','schedstat','io','sched'):
  v=text(f'/proc/{pid}/{name}');out[name]=procstat(v) if name=='stat' and isinstance(v,str) else v
 for name in ('vmstat','meminfo','loadavg','stat','pressure/cpu','pressure/memory','pressure/io'):
  out['system_'+name]=text('/proc/'+name)
 out['cgroup_cpu_stat']=text('/sys/fs/cgroup/init.scope/cpu.stat')
 return out
