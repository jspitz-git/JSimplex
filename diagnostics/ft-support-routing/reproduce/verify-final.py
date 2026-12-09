from pathlib import Path
import json,tomllib,hashlib,fcntl,contextlib,subprocess,datetime,csv,ast,math
R=Path(__file__).resolve().parents[3];S=Path(__file__).resolve().parents[1];O=S/'results'
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def j(n):return json.loads((O/n).read_text())
def t(n):return tomllib.loads((O/n).read_text())
def verify(pins):
 for p,h in pins.items():assert sha(p)==h,p
 return len(pins)
with contextlib.ExitStack() as st:
 locks=[]
 for p in sorted((R/'diagnostics').glob('**/suite.lock')):
  f=st.enter_context(p.open('a+'));fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB);locks.append(str(p))
 source_count=verify(j('sources.json'));reference_count=verify(j('references.json'))
 measurement_sources_count=verify(j('measurement-sources.json'))
 baseline=j('baseline.json');production_count=verify(baseline['pins'])
 assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=R,text=True).strip()==baseline['head']
 assert subprocess.check_output(['git','diff'],cwd=R,text=True)==baseline['diff']
 for p in (S/'reproduce').glob('*.py'):ast.parse(p.read_text(),filename=str(p))
 archives={}
 for m in O.glob('*/manifest.json'):
  data=json.loads(m.read_text())
  for name,h in data.items():assert sha(m.parent/name)==h,(m,name)
  archives[str(m.parent.relative_to(O))]=len(data)
 expected={'export':0,'screen':0,'route-red':0,'route-red-corrected':1,'route-green':1,'route-green-corrected':0,'unit-full':1,'unit-full-corrected':0,'validate':1,'validate-corrected':0,'benchmark':0,'lifecycle':0,'first-use':0}
 process={}
 intervals=[]
 for label,expected_exit in expected.items():
  d=j(label+'.process.json');assert d['exit']==expected_exit and d['locks']==len(locks) and not d['changed_sources'],label
  process[label]=d['exit'];intervals.append((d['start'],d['end'],label))
 intervals.sort()
 assert all(a[1]<=b[0] for a,b in zip(intervals,intervals[1:]))
 assert len(list(O.glob('*.process.json')))==len(expected)
 exports=t('export.toml');assert exports['passed'] and exports['no_lp_solve'] and len(exports['states'])==14
 for e in exports['states']:
  assert sha(e['canonical'])==e['sha'] and sha(e['source'])==e['source_sha'] and e['unit_recovered_exact']
 assert len(t('screen.toml')['states'])==14 and t('screen.toml')['passed']
 assert t('unit-full.toml')['passed'] and t('unit-full.toml')['assertions']==735
 assert t('lifecycle.toml')['passed'] and t('lifecycle.toml')['assertions']==133
 v=t('validation.toml');assert v['passed'] and v['assertions']==294 and len(v['states'])==14 and all(v['source_checks'].values())
 assert all(x['passed'] and x['u_quality_available'] and x['u_quality_reliable'] and not x['full_original_B_available'] for x in v['states'])
 b=t('benchmark.toml');fr=t('first-use.toml');assert b['passed'] and fr['passed'] and b['weak_entries_after_gc']==0
 assert b['no_lp_solve'] and fr['no_lp_solve'] and not b['work_counters'] and not fr['work_counters']
 records=b['records']+fr['records'];assert len(records)==168
 assert len({(x['state'],x['scope'],x['repeat'],x['arm']) for x in records})==168
 stats={}
 for scope in ('resident','cold_metadata','fresh_metadata'):
  totals={}
  for repeat in (1,2):
   rows=[x for x in records if x['scope']==scope and x['repeat']==repeat]
   expected_order=[(state,arm) for state in (range(1,15) if repeat==1 else range(14,0,-1)) for arm in (('reference','candidate') if repeat==1 else ('candidate','reference'))]
   assert [(x['state'],x['arm']) for x in rows]==expected_order
   totals[repeat]={arm:sum(x['seconds']/x['calls'] for x in rows if x['arm']==arm) for arm in ('reference','candidate')}
  stats[scope]=[100*(totals[i]['candidate']/totals[i]['reference']-1) for i in (1,2)]
 for x in records:
  assert x['exact_output'] and x['factor_unchanged'] and x['mode_native_direct']
  assert math.isfinite(x['seconds']) and x['seconds']>0 and x['compile_seconds']==x['recompile_seconds']==0
  assert x['gc_seconds']==0
  if x['scope']=='resident' or x['arm']=='reference':assert x['allocations']==x['bytes']==0
 for scope,deltas in stats.items():assert j('summary-statistics.json')[scope]['change_pct']==deltas
 csvrows=list(csv.DictReader((O/'resources.csv').open()));assert len(csvrows)==168
 summary=list(csv.DictReader((O/'summary.csv').open()));assert len(summary)==42
 for row in summary:
  rs=[x for x in records if x['state']==int(row['state']) and x['scope']==row['scope']]
  for repeat in (1,2):
   vals={x['arm']:x['seconds']/x['calls']*1000 for x in rs if x['repeat']==repeat}
   for arm,tm in vals.items():assert float(row[f'{arm}_{repeat}_ms'])==tm
   assert float(row[f'change_{repeat}_pct'])==100*(vals['candidate']/vals['reference']-1)
 report={'passed':True,'verified_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'head':baseline['head'],'scope':'stored states only; no LP solve; isolated Float64 unit BTRAN prototype','source_pins':source_count,'measurement_source_pins_unchanged':measurement_sources_count,'reference_pins':reference_count,'root_source_test_pins_unchanged':production_count,'root_tracked_diff_unchanged':True,'all_suite_locks_free':len(locks),'sequential_processes':process,'archived_corrections_verified':archives,'original_state_hashes_unchanged':14,'canonical_unit_rows_exact':14,'unit_assertions':735,'stored_state_assertions':294,'continuous_lifecycle_assertions':133,'measured_records':168,'original_primitive_outputs_capture_U_quality_and_scratch_exact':True,'full_original_B_in_actual_records':False,'full_solve_trajectory_or_certification_claimed':False,'all_measured_compile_recompile_zero':True,'resident_allocations_bytes_zero_both_arms':True,'all_measured_gc_seconds_zero':True,'resident_equal_state_change_pct':stats['resident'],'cold_metadata_retained_queues_change_pct':stats['cold_metadata'],'fresh_all_metadata_change_pct':stats['fresh_metadata'],'metadata_owned_capacity_bytes_range':[min(x['memory']['owned_capacity_bytes'] for x in v['states'] if x['memory']['owned_capacity_bytes']),max(x['memory']['owned_capacity_bytes'] for x in v['states'])],'weak_entries_after_gc':b['weak_entries_after_gc'],'performance_review':'Unnecessary contexts before environment/short-suffix gates removed. No new basis solves/numeric Float64 vectors; O(n) masks/queues and O(nnz(L)+n) reverse metadata plus per-call discovery and full scans remain. Measured regressions retained. Not production-ready or whole-solver speedup.','production_modified':False,'integration_commit_push':False,'limits':['14 early/mid DSE states only; no real BFRT/late Devex/postsolve or solve weights','Two repeated short blocks; small deltas weakly evidenced','cold_metadata retains context masks/queues; fresh_metadata separately includes their first allocation','LU/factor construction not timed; only new metadata plus full BTRAN, refactor native body unchanged','peak RSS includes compilation/warmup and reconstructed factors; reachable shared L is not added retained memory','Full original B residual audit only synthetic continuous test; actual U residual outcomes exact','Preliminary fixture/launcher failures preserved, no nonoptimal LP retry']}
 report['artifacts']={str(p.relative_to(S)):sha(p) for p in O.rglob('*') if p.is_file() and p.name not in ('final-verification.json','status.json','suite.lock')}
 (O/'final-verification.json').write_text(json.dumps(report,indent=2)+'\n')
 (O/'status.json').write_text(json.dumps({'state':'finished','scope':'stored_state_experiment','full_lp_solve_run':False,'verified':True,'updated':report['verified_utc']},indent=2)+'\n')
 print(json.dumps({k:report[k] for k in ('passed','source_pins','reference_pins','root_source_test_pins_unchanged','all_suite_locks_free','unit_assertions','stored_state_assertions','continuous_lifecycle_assertions','measured_records','resident_equal_state_change_pct','cold_metadata_retained_queues_change_pct','fresh_all_metadata_change_pct')},indent=2))
