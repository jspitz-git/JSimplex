"""Own all suite locks: prove Windows binding, then eight unchanged whole solves."""
from pathlib import Path
import csv,datetime as dt,fcntl,importlib.util,json,os,resource,subprocess,sys,threading,time,traceback
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1];OLD=S
sp=importlib.util.spec_from_file_location('prior_runner',S/'reproduce/harness.py');old=importlib.util.module_from_spec(sp);sp.loader.exec_module(old)
sp=importlib.util.spec_from_file_location('external_telemetry',ROOT/'diagnostics/ft-support-order-diagnosis/reproduce/telemetry.py');telemetry=importlib.util.module_from_spec(sp);sp.loader.exec_module(telemetry)
save=old.save;stamp=old.stamp;GUEST=2;CORE=12;OWNER=False;sequence=0;ready=None;ACTIVE_CHILD=None
def heartbeat(state,**kwargs):save(R/'status.json',dict(state=state,updated=stamp(),**kwargs))
def request(action,**kwargs):
 global sequence
 sequence+=1;save(R/'request.json',dict(token=ready['token'],seq=sequence,action=action,**kwargs));p=R/f'response-{sequence}.json';start=time.monotonic()
 while not p.exists():
  if (R/'guardian-error.json').exists() or (R/'guardian-finished.json').exists():raise RuntimeError('Windows guardian ended before response')
  if time.monotonic()-start>30:raise RuntimeError('Windows control response missing; no LP timeout/retry')
  time.sleep(.1)
 d=json.loads(p.read_text());assert d['seq']==sequence and d['token']==ready['token'];return d['body']
def good_trace(x):
 assert x['ConsumerAlive'] and x['ProcessTraceResult']==0 and x['DecodeErrors']==x['EventsLost']==x['RealTimeBuffersLost']==0
 if x['Target']:assert x['TargetOffCoreSwitches']==0
def good_binding(x):
 assert x['Passed'] and x['Alive'] and x['Process']==ready['vm_process'] and x['Group']==0 and x['Mask']==1<<CORE
def snapshot():
 d=request('snapshot');good_trace(d['trace'])
 if d.get('binding'):good_binding(d['binding'])
 return d
def pulse(name,seconds=12):
 p=R/(name+'.json');assert not p.exists()
 cmd=[sys.executable,str(S/'reproduce/pulse.py'),str(GUEST),str(seconds),str(p)]
 x=subprocess.run(cmd,pass_fds=lockfds,capture_output=True,text=True);assert x.returncode==0,(x.stdout,x.stderr)
 d=json.loads(p.read_text());assert d['cpu']==d['first_cpu']==d['last_cpu']==GUEST
 time.sleep(2);return d
def dominant(before,after,seconds):
 a={x['Thread']:x for x in before['times']};deltas=[]
 for b in after['times']:
  if b['Thread'] not in a:continue
  p=a[b['Thread']];assert b['Creation']==p['Creation']
  d=(b['Kernel100ns']+b['User100ns']-p['Kernel100ns']-p['User100ns'])/1e7
  deltas.append(dict(thread=b['Thread'],creation=b['Creation'],cpu_seconds=d))
 deltas.sort(key=lambda x:-x['cpu_seconds']);assert len(deltas)>=2
 assert deltas[0]['cpu_seconds']>=.65*seconds and deltas[1]['cpu_seconds']<.2*seconds,('ambiguous pulse mapping',deltas[:5])
 return deltas
def verify():
 old.verify()
 for kind in ('sources','references'):
  for p,h in json.loads((S/(kind+'.json')).read_text()).items():assert old.sha(p)==h,p
def validate(path,arm,rep):
 d=old.valid(old.read(path));assert d['variant']==arm and d['repeat']==rep
 a=old.read(old.AUDITS[arm]);checks={k:d[k]==a[k] for k in old.FINAL}
 assert a['original_primal_feasible'] is True and a['original_certificate_last'] is True
 save(path.with_suffix('.comparison.json'),{'passed':all(checks.values()),'target':str(old.AUDITS[arm]),'checks':checks,'timed_intermediates_recorded':False})
 assert all(checks.values()),checks;return d
def windows_rows():
 p=R/'windows-binding.jsonl';s=p.read_text();lines=s.splitlines()
 if not s.endswith('\n'):lines=lines[:-1]
 return [json.loads(x) for x in lines]
def utc_ns(text):return int(dt.datetime.fromisoformat(text).timestamp()*1e9)
def fresh_windows():
 rows=windows_rows();assert rows and time.time_ns()-utc_ns(rows[-1]['at'])<5e9
 good_binding(rows[-1]['binding']);good_trace(rows[-1]['trace']);return rows[-1]
def pin_proof_before():
 b=snapshot();good_binding(b['binding']);assert sum(x['Switches'] for x in b['trace']['ThreadCpuSwitches'] if x['Cpu']==CORE)>0;return b
def main():
 global lockfds,OWNER,ready,ACTIVE_CHILD
 handles=[]
 for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);handles.append(h)
 lockfds=tuple(h.fileno() for h in handles);assert len(handles)==167
 assert not (R/'owner-started.json').exists();save(R/'owner-started.json',{'at':stamp(),'locks':len(handles),'automatic_retry':False});OWNER=True
 ready=json.loads((R/'guardian-ready.json').read_text());assert ready['selected_core']==CORE and ready['marker']['Passed'] and ready['marker']['ActualCpu']==CORE and ready['marker']['ActualGroup']==0
 good_trace(ready['trace']);assert json.loads((R/'preflight-completed.json').read_text())['passed']
 good_trace(ready['trace']);old.verify();os.sched_setaffinity(0,os.sched_getaffinity(0)-{GUEST})
 heartbeat('mapping_windows_vp_thread')
 mappings=[]
 for i in (1,2):
  before=snapshot();p=pulse(f'mapping-pulse-{i}');after=snapshot();d=dominant(before,after,p['elapsed_seconds']);mappings.append({'pulse':p,'before':before,'after':after,'deltas':d})
  heartbeat('mapping_windows_vp_thread',pulses=i)
 assert mappings[0]['deltas'][0]['thread']==mappings[1]['deltas'][0]['thread']
 assert mappings[0]['deltas'][0]['creation']==mappings[1]['deltas'][0]['creation']
 winner=mappings[0]['deltas'][0];binding=request('pin',thread=winner['thread'],creation=winner['creation']);good_binding(binding)
 before=snapshot();p=pulse('pinned-proof-pulse',12);after=snapshot();good_binding(after['binding'])
 pinned_deltas=dominant(before,after,p['elapsed_seconds'])
 assert pinned_deltas[0]['thread']==winner['thread'] and pinned_deltas[0]['creation']==winner['creation'],'Pinned pulse no longer maps to selected VP'
 assert sum(x['Switches'] for x in after['trace']['ThreadCpuSwitches'] if x['Cpu']==CORE)>0
 # Positive actual Windows dispatch proof follows pin, not guest affinity alone.
 save(R/'mapping.json',{'guest_cpu':GUEST,'windows_core':CORE,'windows_thread':winner['thread'],'creation':winner['creation'],'mappings':mappings,'binding':binding,'post_pin_proof':{'before':before,'pulse':p,'after':after,'deltas':pinned_deltas},'passed':True})
 while not (R/'launch-benchmarks.json').exists():
  heartbeat('binding_proven_waiting_for_source_freeze');fresh_windows();time.sleep(1)
 verify();save(R/'plan.json',{'jobs':[x[0] for x in old.jobs()],'order':['R1','C1','C2','R2'],'same_windows_core':CORE,'same_guest_cpu':GUEST,'same_windows_vp_thread':winner['thread'],'locks':len(handles),'automatic_retry':False,'whole_solve':True,'historical_timings_included':False})
 with (R/'runner.log').open('x') as runner:
  for index,(name,arm,rep) in enumerate(old.jobs()):
   verify();fresh_windows();physical_before=pin_proof_before();path=R/(name+'.toml');started=path.with_suffix('.started.json');proc=path.with_suffix('.process.json');old.assert_fresh(started,proc);assert not path.exists()
   flags=old.role_flags(arm);cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(OLD/'snapshot'),str(OLD/'reproduce/worker.jl'),arm,'plain','runtime',str(path),str(rep)]
   save(started,{'at':stamp(),'command':cmd,'role_flags':flags,'guest_affinity':[GUEST],'inherited_locks':len(handles),'physical_before':physical_before})
   start=time.monotonic_ns();at=stamp();runner.write(at+' START '+name+'\n');runner.flush();events=[];errors=[];resource_before=resource.getrusage(resource.RUSAGE_SELF)
   with path.with_suffix('.log').open('x') as log,path.with_suffix('.linux.jsonl').open('x') as samples:
    child=subprocess.Popen(cmd,cwd=ROOT,env={**os.environ,**flags},stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,bufsize=1,pass_fds=lockfds,preexec_fn=lambda:os.sched_setaffinity(0,{GUEST}))
    ACTIVE_CHILD=child
    pmu=None
    try:
     pmu=telemetry.PMU(child.pid)
     if pmu.errors:errors.append('PMU errors: '+str(pmu.errors))
    except Exception as e:errors.append('PMU initialization: '+str(e))
    def reader():
     try:
      for line in child.stdout:
       events.append({'line':line.rstrip(),'wall_ns':time.time_ns(),'monotonic_ns':time.monotonic_ns()})
       try:log.write(line);log.flush()
       except Exception as e:errors.append('log write: '+str(e))
     except Exception as e:errors.append('reader: '+str(e))
    thread=threading.Thread(target=reader);thread.start();next_sample=time.monotonic();last_beat=0
    while child.poll() is None:
     try:
      x=telemetry.sample(child.pid,pmu)
      x['tasks_affinity']={t.name:sorted(os.sched_getaffinity(int(t.name))) for t in Path(f'/proc/{child.pid}/task').iterdir()}
      if isinstance(x['stat'],dict):assert x['stat']['processor']==GUEST
      assert all(v==[GUEST] for v in x['tasks_affinity'].values())
     except Exception as e:
      if child.poll() is not None:break
      errors.append('Linux collection/binding: '+str(e));x={'error':str(e),'wall_ns':time.time_ns()}
     samples.write(json.dumps(x)+'\n');samples.flush();now=time.monotonic()
     if now-last_beat>=10:heartbeat('running',job=name,job_index=index,job_count=4,elapsed_seconds=(time.monotonic_ns()-start)/1e9);last_beat=now
     next_sample+=1;time.sleep(max(0,next_sample-time.monotonic()))
    thread.join()
    if pmu is not None:pmu.close()
   ACTIVE_CHILD=None
   end=time.monotonic_ns();usage=resource.getrusage(resource.RUSAGE_SELF)
   save(proc,{'returncode':child.returncode,'start_at':at,'end_at':stamp(),'start_monotonic_ns':start,'end_monotonic_ns':end,'parent_cpu_seconds':usage.ru_utime+usage.ru_stime-resource_before.ru_utime-resource_before.ru_stime})
   save(path.with_suffix('.phases.json'),{'events':events,'errors':errors});runner.write(stamp()+f' EXIT {name} {child.returncode}\n');runner.flush()
   assert child.returncode==0,'Preserve numerical outcome; no retry'
   d=validate(path,arm,rep);assert not errors,errors
   time.sleep(2) # Untimed: permit realtime ETW buffer delivery before final evidence.
   physical_after=snapshot();good_binding(physical_after['binding']);fresh_windows()
   phase=next(e for e in events if e['line'].startswith('START '));start_ns=phase['wall_ns'];end_ns=start_ns+int(d['seconds']*1e9)
   rows=[w for w in windows_rows() if start_ns<=utc_ns(w['at'])<=end_ns]
   assert len(rows)>50 and utc_ns(rows[0]['at'])-start_ns<2e9 and end_ns-utc_ns(rows[-1]['at'])<2e9
   for w in rows:good_binding(w['binding']);good_trace(w['trace'])
   assert max(utc_ns(b['at'])-utc_ns(a['at']) for a,b in zip(rows,rows[1:]))<3e9
   first=rows[0]['trace'];last=rows[-1]['trace'];assert last['AllSwitches']>first['AllSwitches']
   selected_before=sum(t['Switches'] for t in first['ThreadCpuSwitches'] if t['Cpu']==CORE);selected_after=sum(t['Switches'] for t in last['ThreadCpuSwitches'] if t['Cpu']==CORE)
   runtime=(rows[-1]['binding']['Kernel100ns']+rows[-1]['binding']['User100ns']-rows[0]['binding']['Kernel100ns']-rows[0]['binding']['User100ns'])/1e7
   assert runtime>0,'Windows VP has no runtime in solve'
   save(path.with_suffix('.binding.json'),{'passed':True,'windows_core':CORE,'windows_thread':winner['thread'],'guest_cpu':GUEST,'samples':len(rows),'target_switches_during_inner_window':selected_after-selected_before,'vp_runtime_during_inner_window_seconds':runtime,'positive_dispatch_before_solve':True,'all_masks_fixed_and_no_offcore_dispatches':True,'start_ns':start_ns,'end_ns':end_ns,'before':physical_before,'after':physical_after,'kernel_trace_complete_pending_guardian_drain':True})
  verify();heartbeat('finished',jobs_completed=4)
if __name__=='__main__':
 try:main()
 except Exception as e:heartbeat('failed',error=str(e),traceback=traceback.format_exc());raise
 finally:
  if OWNER:
   if ACTIVE_CHILD is not None and ACTIVE_CHILD.poll() is None:
    # A harness error is never authority to abandon/stop/relaunch its solve.
    ACTIVE_CHILD.wait()
    save(R/'unexpected-harness-child-exit.json',{'returncode':ACTIVE_CHILD.returncode,'at':stamp(),'not_retried':True})
   (R/'guardian.stop').write_text(stamp()+'\n')
