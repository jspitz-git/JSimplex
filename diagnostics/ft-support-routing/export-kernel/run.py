"""Exclusive sequential experiment, started markers, no automatic retry."""
from pathlib import Path
import datetime as dt,fcntl,hashlib,json,math,os,subprocess,time,tomllib
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
PRIOR=ROOT/'diagnostics/ft-upper-order-unbox/results'
FINAL=('status','message','iterations','refactorizations','objective_bits','primal_sha256',
 'original_primal_feasible','input_sha256','numerical_options','core_options','factory_counts','backend_fallbacks',
 'mode_failures','actual_factor_type','julia_threads','blas_threads','julia','architecture','blas','production_edits',
 'original_certificate_calls','original_certificate_true_calls','original_certificate_last','ast_body_checks','order_unboxed','order_source_checks')
TRACE=('events_sha256','guard_results_sha256','sampled_states_sha256','guard_counts')
def stamp():return dt.datetime.now(dt.timezone.utc).isoformat()
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def persist(p,d):
 tmp=p.with_suffix(p.suffix+'.tmp');tmp.write_text(json.dumps(d,indent=2)+'\n');os.replace(tmp,p)
def read(p):return tomllib.loads(p.read_text())
def verify():
 for manifest in ('sources.json','references.json'):
  for path,h in json.loads((S/manifest).read_text()).items():assert sha(path)==h,(manifest,path)
 b=json.loads((R/'production-baseline.json').read_text())
 assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()==b['head']
 assert subprocess.check_output(['git','diff'],cwd=ROOT,text=True)==b['diff']
 for path,h in b['sources'].items():assert sha(ROOT/path)==sha(S/'snapshot'/path)==h

def valid(d):
 assert d['status']=='OPTIMAL' and d['original_primal_feasible']
 assert d['original_certificate_last'] and d['original_certificate_true_calls']>0
 assert d['backend_fallbacks']==d['mode_failures']==0
 assert d['julia_threads']==d['blas_threads']==1 and d['factory_counts'][0]>0
 assert all(d['ast_body_checks'].values()) and all(d['order_source_checks'].values())
 assert d['cache_exact_build'] and d['order_unboxed'] and d['prototype_sources_loaded'] and not d['production_edits']
 assert all(d['row_source_inverses'].values())
 for k in ('seconds','compile_seconds','gc_seconds','warmup_seconds','allocations','allocated_bytes','peak_rss_bytes'):
  assert math.isfinite(d[k]) and d[k]>=0,k
 p=d['paired_ftran'];audit=d['mode']=='audit';candidate=d['variant']=='candidate'
 assert p['enabled']==candidate and p['oracle']==audit and d['oracle_active']==audit
 assert (len(d['pair_source_checks'])==2 and all(d['pair_source_checks'].values())) if candidate else not d['pair_source_checks']
 if audit:
  assert d['oracle_reads']>0 and d['fallback_rows']==0 and not d['invalidations']
  if candidate:
   c=p['counts'];assert c.get('pairs_computed',0)>=c.get('pairs_consumed',0)>0
   assert c['oracle_equal']>=c['pairs_consumed']
 else:assert not p['counts'] and not p['samples']
 return d

def jobs():
 q=[('unit-cache','unit.jl',[],True),('unit-pair','pair-unit.jl',[],False)]
 for problem in ('afiro','sc50a','runtime'):
  for variant in ('reference','candidate'):
   name=f'{problem}-{variant}-audit';q.append((name,'worker.jl',[variant,'audit',problem,str(R/(name+'.toml')),'0'],True))
 q.append(('replay','replay.jl',[],False))
 for rep,arms in ((1,('reference','candidate')),(2,('candidate','reference'))):
  for arm in arms:
   name=f'runtime-{arm}-plain-repeat{rep}';q.append((name,'worker.jl',[arm,'plain','runtime',str(R/(name+'.toml')),str(rep)],False))
 return q

def validate(name):
 if name in ('unit-cache','unit-pair','replay'):
  path={'unit-cache':'unit.toml','unit-pair':'pair-unit.toml','replay':'replay.toml'}[name]
  d=read(R/path);assert d['passed'];return
 d=valid(read(R/(name+'.toml')));job=next(j for j in jobs() if j[0]==name)
 _,_,args,audit=job
 assert [d['variant'],d['mode'],d['problem'],d['repeat']]==[args[0],args[1],args[2],int(args[4])]
 target=R/f"{d['problem']}-reference-audit.toml" if audit else R/f"{d['problem']}-{d['variant']}-audit.toml"
 if d['variant']=='reference' and audit:target=PRIOR/f"{d['problem']}-candidate-audit.toml"
 b=read(target);keys=FINAL+(TRACE if audit else ())
 checks={k:k in b and k in d and b[k]==d[k] for k in keys}
 checks['feasibility_and_actual_certificate']=True
 report={'passed':all(checks.values()),'checks':checks,'target':str(target),
  'different':{k:[b.get(k),d.get(k)] for k,v in checks.items() if not v},'intermediate_states_recorded':audit}
 persist(R/(name+'.comparison.json'),report);assert report['passed'],report

def main():
 handles=[]
 for path in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=path.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);handles.append(h)
 fds=tuple(h.fileno() for h in handles);q=jobs()
 persist(R/'plan.json',{'jobs':[j[0] for j in q],'locks':len(fds),'automatic_retry':False,'plain_order':['R1','C1','C2','R2'],
  'configuration':'Float64 dual/directFT/steepest_edge/native240 legacy presolve scalingauto 1thread',
  'reference':'unboxed exact-size U values cache','candidate':'paired FTRAN entering+DSE, all speculation/copies/lookup included',
  'same_trajectory_required':True,'whole_solve_after_numerical_checks':True})
 for i,(name,script,args,audit) in enumerate(q):
  process=R/(name+'.process.json');started=R/(name+'.started.json')
  if process.exists():
   assert json.loads(process.read_text())['returncode']==0;validate(name);continue
  assert not started.exists(),f'No retry {name}'
  verify()
  cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(S/'snapshot'),str(S/'reproduce'/script),*args]
  candidate='-candidate-' in name or name in ('unit-pair','replay')
  env={**os.environ,'JULIA_NUM_THREADS':'1','OPENBLAS_NUM_THREADS':'1','FT_ROW_CANDIDATE':'1','FT_ROW_ALLOC':'1','FT_ORDER_UNBOX':'1',
   'FT_ROW_ORACLE':'1' if audit else '0','FT_AUDIT_WORK':'0','FT_PAIR':'1' if candidate else '0',
   'FT_PAIR_AUDIT':'1' if audit or name=='unit-pair' else '0','FT_PAIR_CAPTURE':'1' if name=='runtime-candidate-audit' else '0'}
  persist(started,{'at':stamp(),'command':cmd,'inherited_locks':len(fds),'pair':env['FT_PAIR'],'oracle':audit,'pid_namespace_local':os.getpid()})
  begin=time.monotonic()
  with (R/(name+'.log')).open('w') as log:
   child=subprocess.Popen(cmd,stdout=log,stderr=subprocess.STDOUT,cwd=ROOT,pass_fds=fds,env=env)
   while child.poll() is None:
    persist(R/'status.json',{'state':'running','job':name,'job_index':i,'job_count':len(q),'updated':stamp(),'pid_namespace_local':child.pid,'elapsed_seconds':time.monotonic()-begin})
    time.sleep(10)
  persist(process,{'returncode':child.returncode,'at':stamp(),'elapsed_seconds':time.monotonic()-begin})
  assert child.returncode==0,f'{name} exit{child.returncode}; preserve/no retry'
  validate(name)
 verify();persist(R/'status.json',{'state':'finished','updated':stamp(),'jobs_completed':len(q)})
if __name__=='__main__':
 try:main()
 except Exception as error:
  persist(R/'status.json',{'state':'failed','updated':stamp(),'error':str(error)});raise
