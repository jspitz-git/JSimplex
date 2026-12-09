from pathlib import Path
import datetime as dt,fcntl,hashlib,json,math,os,subprocess,time,tomllib,importlib.util
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
PRIOR=ROOT/'diagnostics/ft-support-full-solve'
spec=importlib.util.spec_from_file_location('acceptance_base',S/'reproduce/acceptance-base.py');base=importlib.util.module_from_spec(spec);spec.loader.exec_module(base)
FINAL=base.FINAL
TRACE=base.TRACE

def stamp():return dt.datetime.now(dt.timezone.utc).isoformat()
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def save(p,d):
 t=p.with_suffix(p.suffix+'.tmp');t.write_text(json.dumps(d,indent=2)+'\n');os.replace(t,p)
def read(p):return tomllib.loads(Path(p).read_text())
def role_flags(arm,audit):
 assert arm in ('reference','candidate')
 flags=base.role_flags('candidate',audit)
 flags['FT_SUPPORT_WORK']='1' if audit else '0'
 return flags

def valid(d):
 # Both arms use all previously verified optimized BTRAN overlays.
 assert d['variant'] in ('reference','candidate') and d['kernel_lineage']=='kernel'
 base.valid(dict(d,variant='candidate',kernel_lineage='kernel-candidate'))
 audit=d['mode']=='audit';route=d['sparse_route']
 assert route['enabled'] and route['version']==d['variant'] and route['work_instrumented']==audit
 if d['variant']=='candidate':assert route['source_checks'] and all(route['source_checks'].values())
 if audit:
  assert route['counts'];oracle=d['unit_btran_oracle'];assert oracle['checked']>0
  assert len(oracle['samples'])>=2*d['refactorizations']+1
  assert all(x['holds_current_lower'] and x['column_capacity_within_current_bound'] for x in oracle['samples'])
  if d['problem']=='runtime' and d['variant']=='candidate':
   assert route['counts'].get('upper_sparse',0)>0 and route['counts'].get('lower_sparse',0)>0
   assert oracle['max_one_context_owned_bytes']>0
 else:
  assert not route['counts'] and 'unit_btran_oracle' not in d
 return d

def jobs():
 q=[]
 for problem in ('afiro','sc50a','runtime'):
  for arm in ('reference','candidate'):
   if (problem,arm)!=('runtime','reference'):q.append((f'{problem}-{arm}-audit',arm,'audit',problem,0))
 for rep,arms in ((1,('reference','candidate')),(2,('candidate','reference'))):
  for arm in arms:q.append((f'runtime-{arm}-plain-repeat{rep}',arm,'plain','runtime',rep))
 return q

def verify():
 for name in ('sources','references'):
  for p,h in json.loads((S/(name+'.json')).read_text()).items():assert sha(p)==h,(name,p)
 b=json.loads((R/'production-baseline.json').read_text());assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()==b['head']
 assert subprocess.check_output(['git','diff'],cwd=ROOT,text=True)==b['diff']
 for p,h in b['sources'].items():assert sha(p)==h,p
 for p in (S/'kernel').glob('*.jl'):assert sha(p)==sha(ROOT/'diagnostics/ft-support-routing/kernel'/p.name)
 assert sha(S/'reproduce/reference-route.jl')==sha(PRIOR/'reproduce/route.jl')
 for directory in ('snapshot','inputs'):
  for p in (S/directory).rglob('*'):
   if p.is_file():assert sha(p)==sha(PRIOR/directory/p.relative_to(S/directory))

def validate(name):
 _,arm,mode,problem,rep=next(x for x in jobs() if x[0]==name)
 d=valid(read(R/(name+'.toml')));assert [d['variant'],d['mode'],d['problem'],d['repeat']]==[arm,mode,problem,rep]
 targets=[PRIOR/'results'/f'{problem}-candidate-audit.toml'] if mode=='audit' else ([PRIOR/'results/runtime-candidate-audit.toml'] if arm=='reference' else [R/'runtime-candidate-audit.toml'])
 if mode=='audit' and arm=='candidate' and problem!='runtime':targets.append(R/f'{problem}-reference-audit.toml')
 comparisons=[]
 for path in targets:
  b=read(path);keys=FINAL+(TRACE if mode=='audit' else ())
  checks={k:k in d and k in b and d[k]==b[k] for k in keys}
  if mode=='audit':
   for k in ('btran','joint_work','paired_ftran','spike','fused_build'):
    checks[k+'_counts']=d[k]['counts']==b[k]['counts'] if k!='joint_work' else d[k]==b[k]
  comparisons.append({'target':str(path),'checks':checks,'passed':all(checks.values()),'different':{k:[b.get(k),d.get(k)] for k,v in checks.items() if not v}})
 report={'passed':all(c['passed'] for c in comparisons),'comparisons':comparisons,'intermediates_recorded':mode=='audit'}
 save(R/(name+'.comparison.json'),report);assert report['passed'],report

def main():
 assert json.loads((PRIOR/'results/status.json').read_text())['state']=='finished'
 handles=[]
 for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);handles.append(h)
 fds=tuple(h.fileno() for h in handles);q=jobs()
 save(R/'plan.json',{'jobs':[x[0] for x in q],'locks':len(fds),'automatic_retry':False,'plain_order':['R1','C1','C2','R2'],'whole_solve':True,'same_trajectory_required':True,'configuration':'Float64 dual/directFT/steepest_edge/native240 legacy presolve scalingauto 1Julia/BLAS Inf/maxInt relaxtrue','interrupted_reference_not_retried':str(R/'runtime-reference-audit.process.json'),'reference_audit_evidence':str(PRIOR/'results/runtime-candidate-audit.toml'),'reference':'previous SparseRoute enabled','candidate':'optimized support/cap-bounded L index enabled'})
 with (R/'runner.log').open('a') as runner:
  for i,(name,arm,mode,problem,rep) in enumerate(q):
   started=R/(name+'.started.json');process=R/(name+'.process.json')
   if process.exists():assert json.loads(process.read_text())['returncode']==0;validate(name);continue
   assert not started.exists(),f'No retry: {name}';verify()
   flags=role_flags(arm,mode=='audit');cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(S/'snapshot'),str(S/'reproduce/worker.jl'),arm,mode,problem,str(R/(name+'.toml')),str(rep)]
   save(started,{'at':stamp(),'command':cmd,'inherited_locks':len(fds),'role_flags':flags});begin=time.monotonic();runner.write(stamp()+' START '+name+'\n');runner.flush()
   with (R/(name+'.log')).open('x') as log:
    child=subprocess.Popen(cmd,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,env={**os.environ,**flags},pass_fds=fds)
    while child.poll() is None:
     save(R/'status.json',{'state':'running','job':name,'job_index':i,'job_count':len(q),'updated':stamp(),'elapsed_seconds':time.monotonic()-begin,'pid_namespace_local':child.pid});time.sleep(10)
   save(process,{'returncode':child.returncode,'at':stamp(),'start_monotonic':begin,'end_monotonic':time.monotonic(),'elapsed_seconds':time.monotonic()-begin});runner.write(stamp()+f' EXIT {name} {child.returncode}\n');runner.flush()
   assert child.returncode==0,f'{name} exit{child.returncode}; no retry; preserve all';validate(name)
  verify();save(R/'status.json',{'state':'finished','updated':stamp(),'jobs_completed':len(q)})
if __name__=='__main__':
 try:main()
 except Exception as error:save(R/'status.json',{'state':'failed','updated':stamp(),'error':str(error)});raise
