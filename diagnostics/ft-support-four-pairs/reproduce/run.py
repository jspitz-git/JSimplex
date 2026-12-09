"""Eight fresh sequential whole solves of unchanged SparseRoute variants."""
from pathlib import Path
import datetime as dt, fcntl, hashlib, json, math, os, subprocess, time, tomllib, importlib.util
S=Path(__file__).resolve().parents[1]; R=S/'results'; ROOT=S.parents[1]
PRIOR=ROOT/'diagnostics/ft-support-overhead'
AUDITS={'reference':ROOT/'diagnostics/ft-support-full-solve/results/runtime-candidate-audit.toml',
        'candidate':PRIOR/'results/runtime-candidate-audit.toml'}
spec=importlib.util.spec_from_file_location('acceptance_base',S/'reproduce/acceptance-base.py')
base=importlib.util.module_from_spec(spec); spec.loader.exec_module(base)
FINAL=base.FINAL
def stamp(): return dt.datetime.now(dt.timezone.utc).isoformat()
def sha(p): return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def save(p,d):
 t=p.with_suffix(p.suffix+'.tmp'); t.write_text(json.dumps(d,indent=2)+'\n'); os.replace(t,p)
def read(p): return tomllib.loads(Path(p).read_text())
def role_flags(arm):
 assert arm in AUDITS
 return dict(base.role_flags('candidate',False),FT_SUPPORT_WORK='0',OMP_NUM_THREADS='1')
def jobs():
 return [(f'runtime-{arm}-plain-repeat{rep}',arm,rep)
         for rep in range(1,5)
         for arm in (('reference','candidate') if rep%2 else ('candidate','reference'))]
def valid(d):
 assert d['variant'] in AUDITS and d['mode']=='plain' and d['problem']=='runtime'
 assert type(d['repeat']) is int and 1<=d['repeat']<=4 and d['kernel_lineage']=='kernel'
 base.valid(dict(d,variant='candidate',kernel_lineage='kernel-candidate'))
 assert math.isfinite(d['recompile_seconds']) and d['recompile_seconds']>=0
 route=d['sparse_route']
 assert route['enabled'] and route['version']==d['variant']
 assert not route['work_instrumented'] and not route['counts']
 assert 'unit_btran_oracle' not in d and 'cost_profile' not in d
 if d['variant']=='candidate': assert route['source_checks'] and all(route['source_checks'].values())
 return d
def verify():
 for name in ('sources','references'):
  for p,h in json.loads((S/(name+'.json')).read_text()).items(): assert sha(p)==h,(name,p)
 b=json.loads((R/'production-baseline.json').read_text())
 assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()==b['head']
 assert subprocess.check_output(['git','diff'],cwd=ROOT,text=True)==b['diff']
 for p,h in b['sources'].items(): assert sha(p)==h,p
 for directory in ('kernel','snapshot','inputs'):
  for p in (S/directory).rglob('*'):
   if p.is_file(): assert sha(p)==sha(PRIOR/directory/p.relative_to(S/directory)),p
 for name in ('worker.jl','route.jl','reference-route.jl','acceptance-base.py'):
  assert sha(S/'reproduce'/name)==sha(PRIOR/'reproduce'/name),name
def validate(name,write=True):
 _,arm,rep=next(x for x in jobs() if x[0]==name)
 d=valid(read(R/(name+'.toml')))
 assert [d['variant'],d['repeat']]==[arm,rep]
 b=read(AUDITS[arm]); checks={k:k in d and k in b and d[k]==b[k] for k in FINAL}
 # Audit evidence must independently certify feasibility, not merely match false.
 assert b['status']=='OPTIMAL' and b['original_primal_feasible'] and b['original_certificate_last'] and b['original_certificate_true_calls']>0
 report={'passed':all(checks.values()),'target':str(AUDITS[arm]),'checks':checks,
         'intermediates_recorded':False,'different':{k:[b.get(k),d.get(k)] for k,v in checks.items() if not v}}
 if write: save(R/(name+'.comparison.json'),report)
 assert report['passed'],report
 return report
def system_snapshot():
 # Untimed coarse Linux snapshots; not a Windows load monitor or timed-phase profile.
 out={'at':stamp()}
 for name in ('loadavg','meminfo','stat'):
  try: out[name]=Path('/proc',name).read_text()
  except OSError as e: out[name]={'unavailable':str(e)}
 return out
def assert_fresh(started,process):
 assert not started.exists() and not process.exists(),f'No retry: {started.name}'
def main():
 assert json.loads((PRIOR/'results/status.json').read_text())['state']=='finished'
 handles=[]
 for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+'); fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB); handles.append(h)
 fds=tuple(h.fileno() for h in handles); q=jobs()
 verify()
 save(R/'plan.json',{'jobs':[x[0] for x in q],'locks':len(fds),'automatic_retry':False,
      'plain_order':['R1','C1','C2','R2','R3','C3','C4','R4'],'whole_solve':True,
      'same_trajectory_required':True,'configuration':'Float64 dual/directFT/steepest_edge/native240 legacy presolve scalingauto 1Julia/BLAS Inf/maxInt relaxtrue',
      'audit_evidence':{k:str(v) for k,v in AUDITS.items()},'historical_times_included':False})
 with (R/'runner.log').open('a') as runner:
  for i,(name,arm,rep) in enumerate(q):
   started=R/(name+'.started.json'); process=R/(name+'.process.json')
   # No automatic resume, even completed jobs require explicit external decision.
   assert_fresh(started,process); verify()
   flags=role_flags(arm)
   cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0',
        '--project='+str(S/'snapshot'),str(S/'reproduce/worker.jl'),arm,'plain','runtime',str(R/(name+'.toml')),str(rep)]
   before=system_snapshot(); begin=time.monotonic(); at=stamp()
   save(started,{'at':at,'command':cmd,'inherited_locks':len(fds),'role_flags':flags})
   runner.write(at+' START '+name+'\n'); runner.flush()
   with (R/(name+'.log')).open('x') as log:
    child=subprocess.Popen(cmd,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,env={**os.environ,**flags},pass_fds=fds)
    while child.poll() is None:
     save(R/'status.json',{'state':'running','job':name,'job_index':i,'job_count':len(q),'updated':stamp(),'elapsed_seconds':time.monotonic()-begin,'pid_namespace_local':child.pid}); time.sleep(10)
   save(process,{'returncode':child.returncode,'start_at':at,'end_at':stamp(),'start_monotonic':begin,'end_monotonic':time.monotonic(),'elapsed_seconds':time.monotonic()-begin})
   save(R/(name+'.system.json'),{'before':before,'after':system_snapshot()})
   runner.write(stamp()+f' EXIT {name} {child.returncode}\n'); runner.flush()
   assert child.returncode==0,f'{name} exit{child.returncode}; preserve all, no retry'
   validate(name)
  verify(); save(R/'status.json',{'state':'finished','updated':stamp(),'jobs_completed':len(q)})
if __name__=='__main__':
 try: main()
 except Exception as error:
  save(R/'status.json',{'state':'failed','updated':stamp(),'error':str(error)}); raise
