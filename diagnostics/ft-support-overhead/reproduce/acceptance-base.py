"""Fresh exclusive comparison. Exact unchanged role-specific kernels; no retries."""
from pathlib import Path
import datetime as dt,fcntl,hashlib,json,math,os,subprocess,time,tomllib
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
LINEAGES={'reference':ROOT/'diagnostics/ft-refactor-representations','candidate':ROOT/'diagnostics/ft-btran-reuse-overhead'}
FINAL=('status','message','iterations','refactorizations','objective_bits','primal_sha256','original_primal_feasible','input_sha256','numerical_options','core_options','factory_counts','backend_fallbacks','mode_failures','actual_factor_type','julia_threads','blas_threads','julia','architecture','blas','production_edits','original_certificate_calls','original_certificate_true_calls','original_certificate_last','ast_body_checks','order_unboxed','order_source_checks','row_source_inverses','cache_exact_build')
TRACE=('events_sha256','guard_results_sha256','sampled_states_sha256','guard_counts')
def stamp():return dt.datetime.now(dt.timezone.utc).isoformat()
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def save(p,d):
 t=p.with_suffix(p.suffix+'.tmp');t.write_text(json.dumps(d,indent=2)+'\n');os.replace(t,p)
def read(p):return tomllib.loads(Path(p).read_text())
def role_flags(arm,audit):
 assert arm in LINEAGES
 candidate=arm=='candidate'
 return {'JULIA_NUM_THREADS':'1','OPENBLAS_NUM_THREADS':'1','FT_ROW_CANDIDATE':'1','FT_ROW_ALLOC':'1','FT_ORDER_UNBOX':'1','FT_ROW_ORACLE':'1' if audit else '0','FT_AUDIT_WORK':'1' if audit and candidate else '0','FT_PAIR':'1','FT_PAIR_AUDIT':'1' if audit else '0','FT_PAIR_CAPTURE':'0','FT_LIGHT':'1','FT_PAIR_SEQUENTIAL':'0','FT_SPIKE':'1','FT_SPIKE_AUDIT':'1' if audit else '0','FT_FUSED_BUILD':'1','FT_BTRAN_EXACT':'1' if candidate else '0','FT_BTRAN_SLIM':'1' if candidate else '0','FT_BTRAN_ROW_CERT':'0'}
def verify_lineages():
 for arm,prior in LINEAGES.items():
  owned=S/('kernel-'+arm)
  expected={p.name:sha(p) for p in (prior/'reproduce').glob('*.jl')}
  actual={p.name:sha(p) for p in owned.glob('*.jl')}
  assert actual==expected,(arm,'kernel differs')
 for name in ('snapshot','inputs'):
  prior=LINEAGES['candidate']/name
  expected={str(p.relative_to(prior)):sha(p) for p in prior.rglob('*') if p.is_file() and '__pycache__' not in p.parts}
  actual={str(p.relative_to(S/name)):sha(p) for p in (S/name).rglob('*') if p.is_file() and '__pycache__' not in p.parts}
  assert actual==expected,name
 # Production snapshots and target inputs are exactly common to both lineages.
 for name in ('snapshot','inputs'):
  for p in (S/name).rglob('*'):
   if p.is_file() and '__pycache__' not in p.parts:assert sha(p)==sha(LINEAGES['reference']/name/p.relative_to(S/name))
def verify():
 for name in ('sources','references'):
  for p,h in json.loads((S/(name+'.json')).read_text()).items():assert sha(p)==h,(name,p)
 b=json.loads((R/'production-baseline.json').read_text());assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()==b['head']
 assert subprocess.check_output(['git','diff'],cwd=ROOT,text=True)==b['diff']
 for p,h in b['sources'].items():assert sha(ROOT/p)==sha(S/'snapshot'/p)==h
 verify_lineages()
def valid(d):
 arm=d['variant'];candidate=arm=='candidate';audit=d['mode']=='audit';assert arm in LINEAGES and d['mode'] in ('audit','plain')
 assert d['status']=='OPTIMAL' and d['original_primal_feasible'] and d['original_certificate_last'] and d['original_certificate_true_calls']>0
 assert d['mode_failures']==d['backend_fallbacks']==0 and d['julia_threads']==d['blas_threads']==1 and d['factory_counts'][0]>0
 assert d['kernel_lineage']=='kernel-'+arm and d['btran_overlay_loaded']==d['slim_overlay_loaded']==candidate
 assert d['prototype_sources_loaded'] and not d['production_edits'] and d['order_unboxed'] and d['cache_exact_build'] and d['light_handoff']
 for key in ('ast_body_checks','row_source_inverses','order_source_checks','pair_source_checks','spike_source_checks','fused_source_checks'):assert d[key] and all(d[key].values())
 for key in ('seconds','compile_seconds','gc_seconds','warmup_seconds','allocated_bytes','allocations','peak_rss_bytes'):assert math.isfinite(d[key]) and d[key]>=0,key
 for key,flag in (('paired_ftran','oracle'),('spike','audit'),('fused_build','audit')):
  assert d[key]['enabled'] and d[key][flag]==audit
  if not audit:assert not d[key]['counts']
 h=d['btran'];slim=d['reuse_slim'];assert h['enabled']==slim['enabled']==candidate and h['audit']==slim['audit']==audit
 if candidate:
  assert len(h['source_checks'])==4 and all(h['source_checks'].values())
  assert len(slim['source_checks'])>=6 and all(slim['source_checks'].values()) and not slim['row_certificate']
 else:assert not h['counts'] and not slim['counts'] and not h['source_checks'] and not slim['source_checks'] and not slim['samples'] and not d['joint_work']
 if audit:
  assert d['oracle_active'] and d['oracle_reads']>0 and not d['fallback_rows'] and not d['invalidations']
  pc=d['paired_ftran']['counts'];assert pc['pairs_computed']==pc['pairs_consumed']==pc['oracle_equal']>0
  sc=d['spike']['counts'];assert sc['borrow_hits']==sc['oracle_borrow_equal']>0
  if candidate:
   c=h['counts'];assert c['oracle_update_equal']==sc['borrow_hits']+sc.get('reconstructions',0)
   assert c['oracle_reuse_equal']==c['reason_accepted']>0 and c['oracle_canonical_checks']>0
   assert d['joint_work']['quality_oracle_checks']==d['joint_work']['quality_checks']==c['quality_accepted']
   assert len(slim['samples'])==2*d['refactorizations'] and slim['counts'].get('scratch_reused',0)==d['refactorizations'] and not slim['counts'].get('scratch_replaced',0)
  else:assert d['btran_memory']['joint_capacity_bytes']==d['btran_memory']['joint_logical_payload_bytes']==0
 else:
  assert not d['oracle_active'] and not d['timed_audit'] and not d['joint_work'] and not h['counts'] and not slim['counts'] and not slim['samples']
  assert not d['paired_ftran']['samples'] and not d['fused_build']['samples'] and not h.get('audit_oracle_factors',0)
  assert 'cost_profile' not in d
 return d
def jobs():
 q=[]
 for problem in ('afiro','sc50a','runtime'):
  for arm in ('reference','candidate'):
   name=f'{problem}-{arm}-audit';q.append((name,arm,'audit',problem,0))
 for rep,arms in ((1,('reference','candidate')),(2,('candidate','reference'))):
  for arm in arms:q.append((f'runtime-{arm}-plain-repeat{rep}',arm,'plain','runtime',rep))
 return q
def validate(name):
 job=next(x for x in jobs() if x[0]==name);_,arm,mode,problem,rep=job;d=valid(read(R/(name+'.toml')))
 assert [d['variant'],d['mode'],d['problem'],d['repeat']]==[arm,mode,problem,rep]
 targets=[]
 if mode=='audit':
  targets.append(LINEAGES[arm]/'results'/f'{problem}-candidate-audit.toml')
  if arm=='candidate':targets.append(R/f'{problem}-reference-audit.toml')
 else:targets.append(R/f'runtime-{arm}-audit.toml')
 comparisons=[]
 for target in targets:
  b=read(target);keys=FINAL+(TRACE if mode=='audit' else ())
  checks={k:k in d and k in b and d[k]==b[k] for k in keys}
  record={'target':str(target),'checks':checks,'passed':all(checks.values()),'different':{k:[b.get(k),d.get(k)] for k,v in checks.items() if not v}};comparisons.append(record)
 report={'passed':all(x['passed'] for x in comparisons),'comparisons':comparisons,'intermediates_recorded':mode=='audit'}
 save(R/(name+'.comparison.json'),report);assert report['passed'],report
 if mode=='audit' and arm=='candidate':
  b=read(targets[0]);assert d['btran']['counts']==b['btran']['counts'] and d['joint_work']==b['joint_work']
  b=read(targets[1]);assert d['paired_ftran']['counts']==b['paired_ftran']['counts'] and d['spike']['counts']==b['spike']['counts'] and d['fused_build']['counts']==b['fused_build']['counts']
def main():
 for prior in LINEAGES.values():assert json.loads((prior/'results/status.json').read_text())['state']=='finished'
 handles=[]
 for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);handles.append(h)
 fds=tuple(h.fileno() for h in handles);q=jobs()
 save(R/'plan.json',{'jobs':[x[0] for x in q],'locks':len(fds),'automatic_retry':False,'plain_order':['R1','C1','C2','R2'],'reference':'exact owned best no-BTRAN-reuse ft-refactor-representations candidate','candidate':'exact owned ft-btran-reuse-overhead optimized candidate, ROW_CERT0','whole_solve':True,'same_trajectory_required':True,'configuration':'Float64 dual/directFT/steepest_edge/native240 legacy presolve scalingauto 1Julia/BLAS Inf/maxInt relaxtrue'})
 for i,(name,arm,mode,problem,rep) in enumerate(q):
  started=R/(name+'.started.json');process=R/(name+'.process.json')
  if process.exists():assert json.loads(process.read_text())['returncode']==0;validate(name);continue
  assert not started.exists(),f'No retry: {name}';verify()
  flags=role_flags(arm,mode=='audit');cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(S/'snapshot'),str(S/'reproduce/worker.jl'),arm,mode,problem,str(R/(name+'.toml')),str(rep)]
  save(started,{'at':stamp(),'command':cmd,'inherited_locks':len(fds),'role_flags':flags})
  begin=time.monotonic()
  with (R/(name+'.log')).open('w') as log:
   child=subprocess.Popen(cmd,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,env={**os.environ,**flags},pass_fds=fds)
   while child.poll() is None:
    save(R/'status.json',{'state':'running','job':name,'job_index':i,'job_count':len(q),'updated':stamp(),'elapsed_seconds':time.monotonic()-begin,'pid_namespace_local':child.pid});time.sleep(10)
  save(process,{'returncode':child.returncode,'at':stamp(),'elapsed_seconds':time.monotonic()-begin})
  assert child.returncode==0,f'{name} exit{child.returncode}; no retry; preserve all';validate(name)
 verify();save(R/'status.json',{'state':'finished','updated':stamp(),'jobs_completed':len(q)})
if __name__=='__main__':
 try:main()
 except Exception as error:save(R/'status.json',{'state':'failed','updated':stamp(),'error':str(error)});raise
