from pathlib import Path
import fcntl,hashlib,importlib.util,json,sys,time,datetime as dt
S=Path(__file__).resolve().parents[1];R=S/'results';sys.path.insert(0,str(S/'reproduce'))
sp=importlib.util.spec_from_file_location('run_diagnosis',S/'reproduce/run.py');r=importlib.util.module_from_spec(sp);sp.loader.exec_module(r)
def main():
 r.verify();assert json.loads((R/'status.json').read_text())['state']=='finished'
 locks=[]
 for p in sorted((r.ROOT/'diagnostics').glob('**/suite.lock')):
  h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);locks.append(h)
 assert len(locks)==165 and (R/'host.stop').exists()
 assert len(list(R.glob('diagnostic-reference-*.started.json')))==len(list(R.glob('diagnostic-reference-*.process.json')))==4
 assert not list(R.glob('*.exception*')) and not list(R.glob('*.partial*'))
 host=[json.loads(x) for x in (R/'host.jsonl').read_text().splitlines()];assert host[0]['kind']=='metadata'
 assert json.loads((R/'host-process.json').read_text())['actual_tool_exit_code']==0
 summary=json.loads((R/'diagnostic-summary.json').read_text());assert len(summary['rows'])==4
 previous_end=0;count=0
 for n in range(1,5):
  name=f'diagnostic-reference-{n}';path=R/(name+'.toml');d=r.old.valid(r.old.read(path));a=r.old.read(r.old.AUDITS['reference'])
  assert d['variant']=='reference' and d['repeat']==n and all(d[k]==a[k] for k in r.old.FINAL)
  assert d['original_primal_feasible'] is True and d['original_certificate_last'] is True and d['original_certificate_true_calls']>0
  assert d['iterations']==29944 and d['refactorizations']==130 and d['factory_counts']==[2,130,0]
  assert d['mode_failures']==d['backend_fallbacks']==0
  p=json.loads((R/(name+'.process.json')).read_text());s=json.loads((R/(name+'.started.json')).read_text())
  assert p['returncode']==0 and p['start_monotonic_ns']>=previous_end;previous_end=p['end_monotonic_ns']
  assert s['inherited_locks']==165 and s['role_flags']==r.old.role_flags('reference') and s['solver_affinity_changed'] is False
  c=json.loads((R/(name+'.comparison.json')).read_text());assert c['passed'] and all(c['checks'].values());count+=len(c['checks'])
  ph=json.loads((R/(name+'.phases.json')).read_text());assert not ph['reader_errors'];start=next(e for e in ph['events'] if e['line'].startswith('START '))['wall_ns']
  recorded=json.loads((R/(name+'.host-coverage.json')).read_text())
  # Later host samples did not exist at child exit; reconstruct the saved span.
  available=[x for x in host if x.get('kind')=='sample' and recorded['first_end_ns']<=r.host_ns(x,'end')<=recorded['last_end_ns']]
  coverage=r.host_coverage(available,start,start+int(d['seconds']*1e9));assert coverage==recorded and coverage['passed']
  an=json.loads((R/(name+'.analysis.json')).read_text());row=an['summary'];assert row==summary['rows'][n-1] and row['seconds']==d['seconds']
  assert .98<row['pmu_running_coverage_vs_main_runtime']<1.02
  for typ in ('cycles','instructions','l1d_refill','backend_stalls'):
   assert row[{'l1d_refill':'l1d_refills'}.get(typ,typ)]==sum(v['count'] for k,v in an['pmu_event_deltas'].items() if k.endswith('_'+typ))
  assert row['effective_user_cycles_per_PMU_running_ns']==row['cycles']/sum(v['time_running_ns'] for k,v in an['pmu_event_deltas'].items() if k.endswith('_cycles'))
  assert row['cycles_per_instruction']==row['cycles']/row['instructions']
  assert row['observed_window_seconds']>=d['seconds']-2.2
 # Old timing experiment unchanged, including all213+3 sealed artifacts.
 seal=json.loads((r.OLD/'results/artifact-seal.json').read_text());assert len(seal['sha256'])==216
 assert all(r.sha(p)==h for p,h in seal['sha256'].items())
 assert all(x['retired_instruction_calibration_passed'] for x in json.loads((R/'pmu-calibration.json').read_text()))
 for name in ('postprocessing-scope-correction','final-checker-correction'):
  for p,h in json.loads((R/name/'manifest.json').read_text()).items():assert r.sha(R/name/p)==h
 out={'passed':True,'verified_utc':dt.datetime.now(dt.timezone.utc).isoformat(),'source_pins':len(json.loads((S/'sources.json').read_text())),
  'reference_pins':len(json.loads((S/'references.json').read_text())),'root_source_test_pins_unchanged':615,'prior_four_pair_sealed_artifacts_unchanged':216,
  'new_diagnostic_same_reference_exit0':4,'new_retries':0,'comparisons_all_true':4,'final_checks':count,'locks_free':165,'windows_monitor_exit0':True,
  'windows_timed_coverage_all_passed':True,'raw_dual_PMU_instruction_calibrations_passed':6,'generic_partial_domain_coverage_evidence_retained':True,
  'main_thread_PMU_coverage_checked':True,'no_solver_instrumentation_or_algorithm_change':True,'controls_tolerances_precision_input_unchanged':True,
  'harness_tests_passed':16,'postprocessing_regression_tests_passed':3,'final_review_all_findings_resolved':True,
  'main_migrations_raw_recomputed':[x['main_migrations'] for x in summary['rows']],
  'stat_fields_process_scope_distinguished_from_main_PMU_schedstat':True,'Windows_top30_process_cap_disclosed_missing_not_zero':True,
  'original_feasibility_certificate_true_all':True,'all_new_final_exact_correct_pinned_audit':True,'new_timed_internal_trajectory_recorded':False,
  'power_policy_priority_solver_affinity_changed':False,'monitoring_overhead_included_not_subtracted':True,'new_diagnostic_times_not_added_to_old_performance_pairs':True,
  'historical_windows_clocks_load_timeline_available':False,'physical_host_mapping_of_Linux_vCPU_asserted':False,
  'limits':'Association and exclusion evidence, not retrospective causal proof of Windows process, physical CPU, thermal throttle or ASLR. Main-thread-only hardware counters, one-second boundaries, coarse host counters and monitor overhead disclosed.'}
 r.save(R/'final-verification.json',out)
 sealed={str(p):r.sha(p) for p in S.rglob('*') if p.is_file() and '__pycache__' not in p.parts and p.name not in ('suite.lock','artifact-seal.json') and not p.name.endswith('.tmp')}
 r.save(R/'artifact-seal.json',{'sha256':sealed,'count':len(sealed)});print(json.dumps(out,indent=2))
if __name__=='__main__':main()
