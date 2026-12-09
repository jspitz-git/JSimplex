from pathlib import Path
import csv,datetime as dt,json,os,statistics as st,tomllib
S=Path(__file__).resolve().parents[1];R=S/'results';O=S.parent/'ft-support-four-pairs/results';HZ=os.sysconf('SC_CLK_TCK')
rows=[];full=[]
for p in sorted(O.glob('*.system.json'),key=lambda p:json.loads(p.read_text())['before']['at']):
 s=json.loads(p.read_text());b,a=s['before'],s['after'];elapsed=(dt.datetime.fromisoformat(a['at'])-dt.datetime.fromisoformat(b['at'])).total_seconds()
 def stat(s):return {v[0]:list(map(int,v[1:])) for line in s.splitlines() if (v:=line.split()) and v[0].startswith('cpu')}
 bs,as_=stat(b['stat']),stat(a['stat']);d=[y-x for x,y in zip(bs['cpu'],as_['cpu'])]
 def mem(s):return {l.split(':')[0]:int(l.split()[1]) for l in s.splitlines()}
 bm,am=mem(b['meminfo']),mem(a['meminfo']);name=p.name.removesuffix('.system.json');r=tomllib.loads((O/(name+'.toml')).read_text())
 row={'run':name,'arm':r['variant'],'repeat':r['repeat'],'solve_s':r['seconds'],'gc_s':r['gc_seconds'],'non_gc_s':r['seconds']-r['gc_seconds'],'compile_s':r['compile_seconds'],
      'whole_process_s':elapsed,'whole_process_linux_busy_cpu_s':sum(d[i] for i in (0,1,2,5,6))/HZ,'whole_process_iowait_cpu_s':d[4]/HZ,'whole_process_steal_cpu_s':d[7]/HZ,
      'available_MiB_before':bm['MemAvailable']/1024,'available_MiB_after':am['MemAvailable']/1024,'swap_used_KiB_before':bm['SwapTotal']-bm['SwapFree'],'swap_used_KiB_after':am['SwapTotal']-am['SwapFree']}
 dist={k:sum(as_[k][i]-bs[k][i] for i in (0,1,2,5,6))/HZ for k in bs if k!='cpu'}
 row['busiest_virtual_cpu']=max(dist,key=dist.get);row['busiest_virtual_cpu_busy_s']=max(dist.values());rows.append(row);full.append(dict(row,virtual_cpu_distribution_s=dist,load_before=b['loadavg'],load_after=a['loadavg']))
pairs=[]
for n in range(1,5):
 a=next(x for x in rows if x['arm']=='reference' and x['repeat']==n);b=next(x for x in rows if x['arm']=='candidate' and x['repeat']==n)
 pairs.append({'pair':n,'wall_delta_s':b['solve_s']-a['solve_s'],'gc_delta_s':b['gc_s']-a['gc_s'],'remaining_non_gc_delta_s':b['non_gc_s']-a['non_gc_s']})
(R/'historical-analysis.json').write_text(json.dumps({'rows':full,'pairs':pairs,'gc_mean_delta_s':st.mean(x['gc_delta_s'] for x in pairs),'wall_mean_delta_s':st.mean(x['wall_delta_s'] for x in pairs),
 'limits':'Linux whole-process endpoints include JIT/warmup/solve; no Windows historic load/clock/swap timeline; virtual CPU identities not mapped to physical Windows CPU sets; do not assert phase-specific historic residency.'},indent=2)+'\n')
with (R/'historical-analysis.csv').open('w',newline='') as f:w=csv.DictWriter(f,fieldnames=rows[0]);w.writeheader();w.writerows(rows)
print(json.dumps(pairs,indent=2))
