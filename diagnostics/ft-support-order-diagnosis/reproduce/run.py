from pathlib import Path
import datetime as dt,fcntl,hashlib,importlib.util,json,os,subprocess,threading,time,traceback
from telemetry import PMU,sample
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1];OLD=ROOT/'diagnostics/ft-support-four-pairs'
sp=importlib.util.spec_from_file_location('prior_runner',OLD/'reproduce/run.py');old=importlib.util.module_from_spec(sp);sp.loader.exec_module(old)
stamp=old.stamp;save=old.save;sha=old.sha
HOST_ADOPTED=False
def host_records():
 raw=(R/'host.jsonl').read_text();lines=raw.splitlines()
 if not raw.endswith('\n'):lines=lines[:-1]
 return [json.loads(line) for line in lines]
def valid_host(x):
 return (x.get('kind')=='sample' and isinstance(x.get('cpu'),list) and len(x['cpu'])>=18
         and all(isinstance(v.get('ProcessorFrequency'),(int,float)) for v in x['cpu'])
         and isinstance(x.get('processes'),list) and bool(x['processes'])
         and isinstance(x.get('memory'),dict) and isinstance(x['memory'].get('AvailableMBytes'),(int,float))
         and isinstance(x.get('power'),dict) and x['power'].get('PowerStatusAvailable') is True)
def host_ns(x,key):return int(dt.datetime.fromisoformat(x[key]).timestamp()*1e9)
def fresh_host(records,now):
 rows=[x for x in records if valid_host(x)]
 assert len(rows)>=2 and host_ns(rows[-1],'end')>host_ns(rows[-2],'end'),'Host samples must advance'
 assert 0<=now-host_ns(rows[-1],'end')<15e9,'Host telemetry stale'
 return rows
def host_coverage(records,start,end):
 rows=[x for x in records if valid_host(x) and host_ns(x,'end')>=start-15e9 and host_ns(x,'at')<=end+15e9]
 times=[host_ns(x,'end') for x in rows]
 gaps=[(times[i]-times[i-1])/1e9 for i in range(1,len(times))]
 out={'samples':len(rows),'first_end_ns':min(times) if times else None,'last_end_ns':max(times) if times else None,'max_gap_seconds':max(gaps,default=None),'solve_start_ns':start,'solve_end_ns':end}
 out['passed']=bool(len(rows)>=10 and times[0]<=start+15e9 and times[-1]>=end-15e9 and max(gaps,default=1e99)<=15)
 return out
def start_pmu(pid,errors):
 try:
  pmu=PMU(pid)
  if pmu.errors:errors.append('PMU counters unavailable: '+str(pmu.errors))
  return pmu
 except Exception as e:errors.append('PMU initialization: '+str(e));return None
def collect_sample(pid,pmu,errors):
 try:return sample(pid,pmu)
 except Exception as e:
  errors.append('Linux sample: '+str(e));return {'wall_ns':time.time_ns(),'monotonic_ns':time.monotonic_ns(),'unavailable':str(e)}
def verify():
 old.verify()
 for kind in ('sources','references'):
  for p,h in json.loads((S/(kind+'.json')).read_text()).items():assert sha(p)==h,p
def validate(path):
 d=old.valid(old.read(path));a=old.read(old.AUDITS['reference'])
 assert d['variant']=='reference'
 checks={k:d[k]==a[k] for k in old.FINAL};assert all(checks.values()),checks
 save(path.with_suffix('.comparison.json'),{'passed':True,'target':str(old.AUDITS['reference']),'checks':checks,'new_timed_intermediates_recorded':False})
 return d
def main():
 global HOST_ADOPTED
 handles=[]
 for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);handles.append(h)
 fds=tuple(h.fileno() for h in handles);verify()
 assert len(fds)==165
 host=R/'host.jsonl';assert host.exists();fresh_host(host_records(),time.time_ns())
 assert not (R/'host.stop').exists()
 HOST_ADOPTED=True
 assert all(v['retired_instruction_calibration_passed'] for v in json.loads((R/'pmu-calibration.json').read_text()))
 save(R/'plan.json',{'jobs':4,'arm':'same reference all four','locks':len(fds),'flags':old.role_flags('reference'),'no_retry':True,'solver_affinity':'unchanged','power_policy':'unchanged','diagnostic_not_new_pair_performance':True})
 with (R/'runner.log').open('x') as runner:
  for rep in range(1,5):
   verify();fresh_host(host_records(),time.time_ns());name=f'diagnostic-reference-{rep}';path=R/(name+'.toml');start=R/(name+'.started.json');proc=R/(name+'.process.json')
   old.assert_fresh(start,proc);assert not path.exists()
   cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(OLD/'snapshot'),str(OLD/'reproduce/worker.jl'),'reference','plain','runtime',str(path),str(rep)]
   flags=old.role_flags('reference');before=stamp();begin=time.monotonic_ns()
   save(start,{'at':before,'command':cmd,'role_flags':flags,'inherited_locks':len(fds),'solver_affinity_changed':False})
   runner.write(before+' START '+name+'\n');runner.flush()
   events=[];errors=[]
   with (R/(name+'.log')).open('x') as log,(R/(name+'.linux.jsonl')).open('x') as tele:
    child=subprocess.Popen(cmd,cwd=ROOT,env={**os.environ,**flags},stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,bufsize=1,pass_fds=fds)
    pmu=start_pmu(child.pid,errors)
    save(R/(name+'.pmu.json'),{'errors':pmu.errors if pmu else errors,'domains':pmu.pmus if pmu else {},'main_thread_only':True,'exclude_kernel_hypervisor':True})
    def reader():
     try:
      for line in child.stdout:
       at={'wall_ns':time.time_ns(),'monotonic_ns':time.monotonic_ns(),'line':line.rstrip()};events.append(at)
       log.write(line);log.flush()
     except Exception as e:errors.append(str(e))
    reader_thread=threading.Thread(target=reader);reader_thread.start();next_sample=time.monotonic();last_status=0
    try:
     while child.poll() is None:
      out=collect_sample(child.pid,pmu,errors)
      out['solve_start_seen']=any(e['line'].startswith('START ') for e in events)
      tele.write(json.dumps(out)+'\n');tele.flush()
      now=time.monotonic()
      if now-last_status>=10:
       save(R/'status.json',{'state':'running','job':name,'job_index':rep-1,'job_count':4,'updated':stamp(),'elapsed_seconds':(time.monotonic_ns()-begin)/1e9,'pid_namespace_local':child.pid});last_status=now
      next_sample+=1;time.sleep(max(0,next_sample-time.monotonic()))
    finally:
     if pmu is not None:pmu.close()
    reader_thread.join()
   save(proc,{'returncode':child.returncode,'start_at':before,'end_at':stamp(),'start_monotonic_ns':begin,'end_monotonic_ns':time.monotonic_ns(),'elapsed_seconds':(time.monotonic_ns()-begin)/1e9})
   save(R/(name+'.phases.json'),{'events':events,'reader_errors':errors,'solve_window':'START externally observed plus raw seconds; not an internal timer/callback; one-second endpoint sampling uncertainty'})
   runner.write(stamp()+f' EXIT {name} {child.returncode}\n');runner.flush()
   assert child.returncode==0,f'{name} failed; preserve, no retry'
   assert len([e for e in events if e['line'].startswith('START ')])==1
   d=validate(path);phase=next(e for e in events if e['line'].startswith('START '))
   coverage=host_coverage(host_records(),phase['wall_ns'],phase['wall_ns']+int(d['seconds']*1e9))
   save(R/(name+'.host-coverage.json'),coverage)
   assert not errors and coverage['passed'],f'{name} numeric outcome preserved; incomplete telemetry; stop queue without retry'
  verify();save(R/'status.json',{'state':'finished','updated':stamp(),'jobs_completed':4})
if __name__=='__main__':
 try:main()
 except Exception as e:
  save(R/'status.json',{'state':'failed','at':stamp(),'error':str(e),'traceback':traceback.format_exc()});raise
 finally:
  if HOST_ADOPTED:(R/'host.stop').write_text(stamp()+'\n')
