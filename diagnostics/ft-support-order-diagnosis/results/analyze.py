"""Align external solve windows and retain raw telemetry/coverage limitations."""
from pathlib import Path
import csv,datetime as dt,json,math,os,statistics as st,tomllib
R=Path(__file__).resolve().parent;HZ=os.sysconf('SC_CLK_TCK')
def ns(s):return int(dt.datetime.fromisoformat(s).timestamp()*1e9)
def values(s):
 return {x.split(':',1)[0].strip():x.split(':',1)[1].strip() for x in s.splitlines() if ':' in x} if isinstance(s,str) else {}
def vm(s):return {x.split()[0]:int(x.split()[1]) for x in s.splitlines()} if isinstance(s,str) else {}
def sched(s):return list(map(int,s.split())) if isinstance(s,str) else None
def pressure(s):
 return {v[0]:{t.split('=')[0]:float(t.split('=')[1]) for t in v[1:]} for l in s.splitlines() if(v:=l.split())} if isinstance(s,str) else {}
def avg(xs):return st.mean(xs) if xs else None
def is_monitor(s):return s.lower().startswith(('powershell','wmiprvse'))
def analyze_one(rep,host,meta):
 name=f'diagnostic-reference-{rep}';d=tomllib.loads((R/(name+'.toml')).read_text());phase=json.loads((R/(name+'.phases.json')).read_text())
 start=next(e for e in phase['events'] if e['line'].startswith('START '))['wall_ns'];end=start+int(d['seconds']*1e9)
 allrows=[json.loads(l) for l in (R/(name+'.linux.jsonl')).read_text().splitlines()];rows=[x for x in allrows if start<=x['wall_ns']<=end and isinstance(x.get('stat'),dict)]
 assert len(rows)>50;a,b=rows[0],rows[-1];elapsed=(b['monotonic_ns']-a['monotonic_ns'])/1e9
 events={k:{v:b['pmu'][k][v]-a['pmu'][k][v] for v in ('count','time_enabled_ns','time_running_ns')} for k in a['pmu']}
 totals={typ:sum(v['count'] for k,v in events.items() if k.endswith('_'+typ)) for typ in ('cycles','instructions','l1d_refill','backend_stalls')}
 rt={typ:sum(v['time_running_ns'] for k,v in events.items() if k.endswith('_'+typ)) for typ in totals}
 ar,br=sched(a['schedstat']),sched(b['schedstat']);runtime=(br[0]-ar[0])/1e9;wait=(br[1]-ar[1])/1e9
 cpu_s=sum(b['stat'][k]-a['stat'][k] for k in ('user_ticks','system_ticks'))/HZ
 user_s=(b['stat']['user_ticks']-a['stat']['user_ticks'])/HZ
 av,bv=vm(a['system_vmstat']),vm(b['system_vmstat']);scha,schb=values(a['sched']),values(b['sched'])
 migrations=None
 for k in ('se.nr_migrations','nr_migrations'):
  if k in scha and k in schb:migrations=int(schb[k])-int(scha[k])
 def mem_kib(x,k):return float(values(x['system_meminfo'])[k].split()[0])
 pm_delta={kind:{p:events[p+'_'+kind]['count'] for p in meta['pmu_domains']} for kind in totals}
 hostrows=[x for x in host if x.get('kind')=='sample' and ns(x['at'])>=start and ns(x['end'])<=end and isinstance(x.get('cpu'),list)]
 cpuclasses={int(x['LogicalCPU']):x['EfficiencyClass'] for x in meta['host_meta']['cpu_sets']}
 hoststats=[];proc_cpu={}
 for h in hostrows:
  cpus=[x for x in h['cpu'] if x['Name'].startswith('0,') and x['Name']!='0,_Total']
  busy=sum(x['PercentProcessorTime'] for x in cpus)
  weighted_freq=sum(x['ProcessorFrequency']*x['PercentProcessorTime'] for x in cpus)/busy if busy else None
  weighted_perf=sum(x['PercentProcessorPerformance']*x['PercentProcessorTime'] for x in cpus)/busy if busy else None
  procs=h.get('processes',[])
  for p in procs:proc_cpu.setdefault(p['Name'],[]).append(p['PercentProcessorTime'])
  hoststats.append({'at':h['at'],'cpu_percent_system':busy/18,'busy_weighted_reported_frequency_MHz':weighted_freq,
   'busy_weighted_reported_performance':weighted_perf,'class0_busy_one_core_percent':sum(x['PercentProcessorTime'] for x in cpus if cpuclasses[int(x['Name'].split(',')[1])]==0),
   'class1_busy_one_core_percent':sum(x['PercentProcessorTime'] for x in cpus if cpuclasses[int(x['Name'].split(',')[1])]==1),
   'vmmem_one_core_percent':sum(x['PercentProcessorTime'] for x in procs if 'vmmem' in x['Name'].lower()),
   'monitor_one_core_percent':sum(x['PercentProcessorTime'] for x in procs if is_monitor(x['Name'])),
   'other_user_process_one_core_percent':sum(x['PercentProcessorTime'] for x in procs if not is_monitor(x['Name']) and 'vmmem' not in x['Name'].lower() and x['Name']!='System'),
   'system_process_one_core_percent':sum(x['PercentProcessorTime'] for x in procs if x['Name']=='System'),
   'available_MB':h['memory']['AvailableMBytes'],'pages_input_per_s':h['memory']['PagesInputPersec'],'page_reads_per_s':h['memory']['PageReadsPersec'],
   'pages_output_per_s':h['memory']['PagesOutputPersec'],'collection_ms':h['collection_ms'],'ac':h['power']['AC'],'battery_saver':h['power']['BatterySaver'],'scheme':h['power']['Scheme']})
 assert hoststats
 row={'run':rep,'seconds':d['seconds'],'gc_seconds':d['gc_seconds'],'compile_seconds':d['compile_seconds'],'allocations':d['allocations'],'allocated_bytes':d['allocated_bytes'],'peak_rss_bytes':d['peak_rss_bytes'],
      'observed_window_seconds':elapsed,'main_runtime_seconds':runtime,'process_cpu_ticks_seconds':cpu_s,'process_user_seconds':user_s,'main_runqueue_wait_seconds':wait,
      'main_runtime_wall_ratio':runtime/elapsed,'process_minflt':b['stat']['minflt']-a['stat']['minflt'],'process_majflt':b['stat']['majflt']-a['stat']['majflt'],'main_migrations':migrations,
      'sampled_virtual_cpu_count':len({x['stat']['processor'] for x in rows}),'cycles':totals['cycles'],'instructions':totals['instructions'],
      'cycles_per_instruction':totals['cycles']/totals['instructions'],'effective_user_cycles_per_PMU_running_ns':totals['cycles']/rt['cycles'],
      'pmu_running_coverage_vs_main_runtime':rt['cycles']/1e9/runtime,'l1d_refills':totals['l1d_refill'],'l1d_refills_per_1000_instructions':1000*totals['l1d_refill']/totals['instructions'],
      'backend_stalls':totals['backend_stalls'],'backend_stall_cycles_ratio':totals['backend_stalls']/totals['cycles'],
      'linux_available_min_MiB':min(mem_kib(x,'MemAvailable') for x in rows)/1024,
      'linux_swap_used_max_KiB':max(mem_kib(x,'SwapTotal')-mem_kib(x,'SwapFree') for x in rows),
      'linux_pswpin_delta':bv['pswpin']-av['pswpin'],'linux_pswpout_delta':bv['pswpout']-av['pswpout'],
      'linux_memory_full_stall_us':pressure(b['system_pressure/memory'])['full']['total']-pressure(a['system_pressure/memory'])['full']['total'],
      'host_samples_wholly_inside_solve':len(hoststats),'host_cpu_mean_percent':avg([x['cpu_percent_system'] for x in hoststats]),
      'host_recorded_other_process_mean_one_core_percent':avg([x['other_user_process_one_core_percent'] for x in hoststats]),
      'host_monitor_mean_one_core_percent':avg([x['monitor_one_core_percent'] for x in hoststats]),
      'host_system_process_mean_one_core_percent':avg([x['system_process_one_core_percent'] for x in hoststats]),
      'host_vmmem_mean_one_core_percent':avg([x['vmmem_one_core_percent'] for x in hoststats]),
      'host_class0_busy_mean_one_core_percent':avg([x['class0_busy_one_core_percent'] for x in hoststats]),
      'host_class1_busy_mean_one_core_percent':avg([x['class1_busy_one_core_percent'] for x in hoststats]),
      'host_reported_busy_weighted_freq_MHz_mean':avg([x['busy_weighted_reported_frequency_MHz'] for x in hoststats if x['busy_weighted_reported_frequency_MHz'] is not None]),
      'host_available_min_MB':min(x['available_MB'] for x in hoststats),'host_page_reads_per_s_max':max(x['page_reads_per_s'] for x in hoststats),
      'host_pages_input_per_s_max':max(x['pages_input_per_s'] for x in hoststats),'host_pages_output_per_s_max':max(x['pages_output_per_s'] for x in hoststats),
      'host_collection_mean_ms':avg([x['collection_ms'] for x in hoststats]),
      'host_process_list_cap_hits':sum(len(x.get('processes',[]))>=30 for x in hostrows)}
 intervals=[]
 for aa,bb in zip(rows,rows[1:]):
  elapsed_i=(bb['monotonic_ns']-aa['monotonic_ns'])/1e9
  cs=sum(bb['pmu'][k]['count']-v['count'] for k,v in aa['pmu'].items() if k.endswith('_cycles'))
  ins=sum(bb['pmu'][k]['count']-v['count'] for k,v in aa['pmu'].items() if k.endswith('_instructions'))
  run_ns=sum(bb['pmu'][k]['time_running_ns']-v['time_running_ns'] for k,v in aa['pmu'].items() if k.endswith('_cycles'))
  rta,rtb=sched(aa['schedstat']),sched(bb['schedstat'])
  intervals.append({'t':(aa['wall_ns']-start)/1e9,'seconds':elapsed_i,'virtual_cpu_start':aa['stat']['processor'],'virtual_cpu_end':bb['stat']['processor'],'cycles':cs,'instructions':ins,
   'pmu_running_ns':run_ns,'effective_user_cycles_per_running_ns':cs/run_ns if run_ns else None,'cpi':cs/ins if ins else None,'runtime_s':(rtb[0]-rta[0])/1e9,'wait_s':(rtb[1]-rta[1])/1e9})
 detailed={'summary':row,'pmu_event_deltas':events,'pmu_counts_by_domain':pm_delta,'host_samples':hoststats,'intervals':intervals,
           'host_recorded_process_contribution_mean_one_core_percent':sorted([(k,sum(v)/len(hoststats)) for k,v in proc_cpu.items()],key=lambda x:-x[1]),
           'power_states':sorted({(x['ac'],x['battery_saver'],x['scheme']) for x in hoststats}),
           'limits':'schedstat/PMU are main-thread; PID stat cpu/faults are process aggregate. Outer one-second endpoints omit <2s. PMU cycles/running includes kernel-time denominator. Windows top30 list is truncated: contributions of recorded entries are lower bounds, missing processes are not measured zero. Reported busy-weighted clocks include all processes and cannot identify Julia physical core. No causal assignment to prior unmonitored runs.'}
 (R/(name+'.analysis.json')).write_text(json.dumps(detailed,indent=2)+'\n')
 return row
def main():
 assert json.loads((R/'status.json').read_text())['state']=='finished'
 host=[json.loads(l) for l in (R/'host.jsonl').read_text().splitlines()];meta={'host_meta':host[0],'pmu_domains':json.loads((R/'diagnostic-reference-1.pmu.json').read_text())['domains']}
 rows=[analyze_one(i,host,meta) for i in range(1,5)]
 with (R/'diagnostic-summary.csv').open('w',newline='') as f:w=csv.DictWriter(f,fieldnames=rows[0]);w.writeheader();w.writerows(rows)
 (R/'diagnostic-summary.json').write_text(json.dumps({'rows':rows,'historical_timing_replaced':False,'diagnostic_monitoring_overhead_included':True},indent=2)+'\n')
 print(json.dumps(rows,indent=2))
if __name__=='__main__':main()
