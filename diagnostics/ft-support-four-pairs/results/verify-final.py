"""Final read-only numerical checks, statistics cross-check, and artifact seal."""
from pathlib import Path
import datetime,fcntl,hashlib,importlib.util,json,math,statistics,subprocess,tomllib
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
spec=importlib.util.spec_from_file_location('runner',S/'reproduce/run.py')
r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r)
def main():
 r.verify();assert json.loads((R/'status.json').read_text())['state']=='finished'
 locks=[]
 for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);locks.append(h)
 assert len(locks)==json.loads((R/'plan.json').read_text())['locks']==164
 assert len(list(R.glob('*.started.json')))==len(list(R.glob('*.process.json')))==len(list(R.glob('*.toml')))==8
 assert not list(R.glob('*.exception*')) and not list(R.glob('*.partial*'))
 ds={};last=None;checks=0
 for name,arm,rep in r.jobs():
  d=r.read(R/(name+'.toml'));r.valid(d);ds[arm,rep]=d
  st=json.loads((R/(name+'.started.json')).read_text());p=json.loads((R/(name+'.process.json')).read_text())
  assert st['inherited_locks']==164 and st['role_flags']==r.role_flags(arm) and p['returncode']==0
  assert st['command'][-5:]==[arm,'plain','runtime',str(R/(name+'.toml')),str(rep)]
  assert all(x not in st['command'] for x in ('--threads=auto','--check-bounds=no'))
  if last is not None:assert p['start_monotonic']>=last
  last=p['end_monotonic'];audit=r.read(r.AUDITS[arm])
  assert d['status']==audit['status']=='OPTIMAL'
  assert d['original_primal_feasible'] is True and audit['original_primal_feasible'] is True
  assert d['original_certificate_last'] is True and d['original_certificate_true_calls']>0
  assert d['iterations']==29944 and d['refactorizations']==130
  assert d['factory_counts']==[2,130,0] and d['mode_failures']==d['backend_fallbacks']==0
  assert all(d[k]==audit[k] for k in r.FINAL);checks+=len(r.FINAL)
  comp=json.loads((R/(name+'.comparison.json')).read_text());assert comp==r.validate(name,write=False)
  assert all(v is True for v in comp['checks'].values()) and comp['passed'] is True and comp['intermediates_recorded'] is False
 # Reference/candidate complete recorded trajectory agrees in the pinned audits.
 a,b=(r.read(r.AUDITS[x]) for x in ('reference','candidate'))
 assert all(a[k]==b[k] for k in r.FINAL+r.base.TRACE)
 assert a['guard_counts']==[31426,770,29698,16]
 # Independently recompute statistics from raw files.
 out=json.loads((R/'summary-statistics.json').read_text())
 ratios=[];aa=[];bb=[]
 for rep in range(1,5):
  a,b=ds['reference',rep],ds['candidate',rep];ratio=b['seconds']/a['seconds'];ratios.append(ratio);aa.append(a['seconds']);bb.append(b['seconds'])
  row=out['pairs'][rep-1]
  assert row['pair']==rep and row['order']==('R-C' if rep%2 else 'C-R')
  assert row['reference_seconds']==a['seconds'] and row['candidate_seconds']==b['seconds']
  assert math.isclose(row['change_percent'],100*(ratio-1),abs_tol=1e-12)
  assert row['bytes_delta']==b['allocated_bytes']-a['allocated_bytes'] and row['allocations_delta']==b['allocations']-a['allocations']
 assert math.isclose(out['ratio_of_means_change_percent'],100*(sum(bb)/sum(aa)-1),abs_tol=1e-12)
 assert math.isclose(out['median_paired_change_percent'],100*(statistics.median(ratios)-1),abs_tol=1e-12)
 assert out['historical_timings_included'] is False and out['new_processes']==8
 for arm,values in (('reference',aa),('candidate',bb)):
  assert out[arm]['mean']==statistics.mean(values) and out[arm]['stddev_sample']==statistics.stdev(values)
 iv=out['conditional_interval'];assert math.isclose(iv['t_critical'],3.182446305284,abs_tol=1e-10)
 # Previously measured context size is contextual only, not a new memory sample.
 original=r.read(r.AUDITS['reference']);optimized=r.read(r.AUDITS['candidate'])
 sizes={arm:r.read(r.AUDITS[arm])['unit_btran_oracle']['max_one_context_owned_bytes'] for arm in ('reference','candidate')}
 result={'passed':True,'verified_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),
  'source_pins':len(json.loads((S/'sources.json').read_text())),'reference_pins':len(json.loads((S/'references.json').read_text())),
  'root_source_test_pins_unchanged':len(json.loads((R/'production-baseline.json').read_text())['sources']),
  'all_suite_locks_free':len(locks),'new_processes_exit0':8,'sequential':True,'order':['R1','C1','C2','R2','R3','C3','C4','R4'],
  'comparisons_all_true':8,'final_comparison_checks':checks,'whole_solves_optimal_original_feasibility_and_certificate_true':True,
  'iterations':29944,'refactorizations':130,'factory_counts':[2,130,0],'no_fallback':True,
  'pinned_original_and_optimized_audits_recorded_events_guards_states_exact':True,
  'timed_final_exact_corresponding_audit':True,'timed_intermediates_recorded':False,
  'kernels_worker_snapshot_input_byteexact_prior':True,'no_new_numerical_code':True,'production_edits':False,
  'new_retry':False,'historical_timing_included':False,'compile_included_not_subtracted':True,
  'compile_seconds':[ds[a,n]['compile_seconds'] for _,a,n in r.jobs()],
  'paired_statistics_independently_recomputed':True,'ratio_of_means_change_percent':out['ratio_of_means_change_percent'],
  'pinned_prior_context_owned_bytes_not_new_samples':sizes,
  'memory_limits':'PeakRSS includes full process warmup/JIT/native heap/GC; prior context payload is not total retained memory.',
  'interpretation_limits':'Four pairs, one model/machine; conditional t interval assumptions not empirically established; timed trajectories not instrumented.'}
 r.save(R/'final-verification.json',result)
 # Seal after result generation; later review/interpretation additions require resealing.
 sealed={str(p):r.sha(p) for p in S.rglob('*') if p.is_file() and '__pycache__' not in p.parts and p.name not in ('suite.lock','artifact-seal.json') and not p.name.endswith('.tmp')}
 r.save(R/'artifact-seal.json',{'sha256':sealed,'count':len(sealed)})
 print(json.dumps(result,indent=2))
if __name__=='__main__':main()
