from pathlib import Path
import datetime as dt,fcntl,hashlib,importlib.util,json,math,os,subprocess,time,tomllib
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
sp=importlib.util.spec_from_file_location('base',ROOT/'diagnostics/ft-support-four-pairs/reproduce/acceptance-base.py');base=importlib.util.module_from_spec(sp);sp.loader.exec_module(base)
FINAL=base.FINAL;TRACE=base.TRACE
HISTORY=ROOT/'diagnostics/ft-adaptive-ftran/results/runtime-candidate-audit.toml'
AUDITS={arm:R/f'runtime-{arm}-audit.toml' for arm in ('reference','candidate')}
def stamp():return dt.datetime.now(dt.timezone.utc).isoformat()
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def save(p,d):
 tmp=p.with_suffix(p.suffix+'.tmp');tmp.write_text(json.dumps(d,indent=2)+'\n');os.replace(tmp,p)
def read(p):return tomllib.loads(Path(p).read_text())
def flags(arm,audit=False):
 d=base.role_flags('candidate',audit)
 d.update(OMP_NUM_THREADS='1',FT_SUPPORT_WORK='1' if audit else '0',FT_ADAPT='1',FT_L_PROOF_VERSION='arrays' if arm=='candidate' else 'wrapper',FT_ADAPT_AUDIT='1' if audit else '0',FT_ADAPT_WORK='1' if audit else '0')
 return d
role_flags=flags
def assert_fresh(started,process):
 assert not started.exists() and not process.exists(),'No automatic retry'
def verify():
 b=json.loads((R/'production-baseline.json').read_text())
 assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()==b['head']
 assert subprocess.check_output(['git','diff'],cwd=ROOT,text=True)==b['diff']
 for p,h in b['sources'].items():assert sha(p)==h,p
 for kind in ('sources','references'):
  p=S/(kind+'.json')
  if p.exists():
   for f,h in json.loads(p.read_text()).items():assert sha(f)==h,f
def valid(d):
 assert d['variant'] in ('reference','candidate')
 # Both arms use the latest optimized BTRAN route and common kernel.
 base.valid(dict(d,variant='candidate',kernel_lineage='kernel-candidate'))
 assert d['sparse_route']['enabled'] and d['sparse_route']['version']=='candidate'
 a=d['adaptive_ftran'];assert a['enabled']
 assert d['lower_proof_version']==('arrays' if d['variant']=='candidate' else 'wrapper')
 assert all(d['lower_proof_source_checks'].values())
 assert a['audit']==(d['mode']=='audit') and a['work_instrumented']==(d['mode']=='audit')
 assert all(a['source_checks'].values()) and a['plain_numeric_scratch_bytes']==0
 if d['mode']=='plain':assert not a['counts'] and not a['stage_counts'] and a['audit_scratch_bytes']==0
 return d
def compare(path,target,trace=False):
 d=valid(read(path));a=read(target);keys=FINAL+(TRACE if trace else ())
 checks={k:d[k]==a[k] for k in keys}
 assert a['status']=='OPTIMAL' and a['original_primal_feasible'] and a['original_certificate_last'] and a['original_certificate_true_calls']>0
 save(path.with_suffix('.comparison.json'),{'target':str(target),'checks':checks,'passed':all(checks.values()),'intermediates_recorded':trace})
 assert all(checks.values()),checks;return d
def jobs():
 return [(f'runtime-{arm}-plain-repeat{rep}',arm,rep) for rep in (1,2) for arm in (('reference','candidate') if rep==1 else ('candidate','reference'))]
def command(arm,mode,problem,path,rep=0):
 return ['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(S/'snapshot'),str(S/'reproduce/worker.jl'),arm,mode,problem,str(path),str(rep)]
def acquire():
 hs=[]
 for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);hs.append(h)
 return hs
def preflight():
 hs=acquire();fds=tuple(h.fileno() for h in hs);verify()
 assert not (R/'preflight-started.json').exists();save(R/'preflight-started.json',{'at':stamp(),'locks':len(hs)})
 for problem in ('afiro','sc50a','runtime'):
  for arm in ('reference','candidate'):
   name=f'{problem}-{arm}-audit';p=R/(name+'.toml');marker=p.with_suffix('.started.json')
   assert not marker.exists() and not p.exists()
   cmd=command(arm,'audit',problem,p);save(marker,{'at':stamp(),'command':cmd,'inherited_locks':len(hs),'role_flags':flags(arm,True)})
   start=time.monotonic_ns()
   with p.with_suffix('.log').open('x') as log:
    child=subprocess.Popen(cmd,cwd=ROOT,env={**os.environ,**flags(arm,True)},stdout=log,stderr=subprocess.STDOUT,pass_fds=fds)
    while child.poll() is None:
     save(R/'status.json',{'state':'auditing','job':name,'updated':stamp(),'elapsed_seconds':(time.monotonic_ns()-start)/1e9});time.sleep(10)
   save(p.with_suffix('.process.json'),{'returncode':child.returncode,'start_monotonic_ns':start,'end_monotonic_ns':time.monotonic_ns(),'at':stamp()})
   assert child.returncode==0,'No retry; preserve numeric outcome/log'
   d=valid(read(p))
   target=HISTORY if problem=='runtime' and arm=='reference' else R/(f'{problem}-reference-audit.toml')
   if target!=p:compare(p,target,True)
   if arm=='candidate':assert d['adaptive_ftran']['counts'].get('lower_exact_rhs',0)>0 and d['adaptive_ftran']['counts'].get('upper_exact_rhs',0)>0
   verify()
 save(R/'preflight-completed.json',{'passed':True,'at':stamp(),'audit_jobs':6})
 save(R/'status.json',{'state':'audits_passed_waiting_for_physical_measurement','updated':stamp()})
if __name__=='__main__':
 try:preflight()
 except Exception as e:
  import traceback
  save(R/'status.json',{'state':'failed','updated':stamp(),'error':str(e),'traceback':traceback.format_exc()});raise
