"""Independent paired statistics from the eight new raw reports only."""
from pathlib import Path
import csv,importlib.util,json,math,statistics as st
spec=importlib.util.spec_from_file_location('runner',Path(__file__).with_name('run.py'))
r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r)
def describe(xs):
 return {'mean':st.mean(xs),'median':st.median(xs),'stddev_sample':st.stdev(xs),'cv_percent':100*st.stdev(xs)/st.mean(xs),'min':min(xs),'max':max(xs),'range':max(xs)-min(xs)}
def interval(ratios):
 # Invert exact Student t(df=3) CDF, no external statistical dependency.
 lo=0.;hi=10.
 for _ in range(80):
  mid=(lo+hi)/2;u=mid/math.sqrt(3);cdf=.5+(math.atan(u)+u/(1+u*u))/math.pi
  if cdf<.975:lo=mid
  else:hi=mid
 critical=(lo+hi)/2; logs=list(map(math.log,ratios));mu=st.mean(logs);half=critical*st.stdev(logs)/2
 return {'df':3,'t_critical':critical,'conditional_95_percent_change':[100*math.expm1(mu-half),100*math.expm1(mu+half)],'assumptions':'independent approximately normal paired log ratios; four pairs cannot validate assumptions or exclude temporal drift'}
def main():
 r.verify();status=json.loads((r.R/'status.json').read_text());assert status['state']=='finished'
 raw={};resources=[];last_end=None
 for name,arm,rep in r.jobs():
  report=r.validate(name,write=False);assert report==json.loads((r.R/(name+'.comparison.json')).read_text())
  p=json.loads((r.R/(name+'.process.json')).read_text());assert p['returncode']==0
  if last_end is not None:assert p['start_monotonic']>=last_end
  last_end=p['end_monotonic'];d=r.valid(r.read(r.R/(name+'.toml')));raw[arm,rep]=d
  resources.append(dict(name=name,variant=arm,repeat=rep,**{k:d[k] for k in ('seconds','gc_seconds','compile_seconds','recompile_seconds','allocated_bytes','allocations','peak_rss_bytes','warmup_seconds','iterations','refactorizations')}))
 pairs=[]
 for n in range(1,5):
  a,b=raw['reference',n],raw['candidate',n];ratio=b['seconds']/a['seconds']
  pairs.append({'pair':n,'order':'R-C' if n%2 else 'C-R','reference_seconds':a['seconds'],'candidate_seconds':b['seconds'],'ratio':ratio,'change_percent':100*(ratio-1),
                'bytes_delta':b['allocated_bytes']-a['allocated_bytes'],'allocations_delta':b['allocations']-a['allocations']})
 ratios=[p['ratio'] for p in pairs];ref=[p['reference_seconds'] for p in pairs];cand=[p['candidate_seconds'] for p in pairs]
 stats={'pairs':pairs,'reference':describe(ref),'candidate':describe(cand),'ratio_of_means_change_percent':100*(sum(cand)/sum(ref)-1),
        'mean_paired_change_percent':100*(st.mean(ratios)-1),'median_paired_change_percent':100*(st.median(ratios)-1),
        'geometric_mean_change_percent':100*math.expm1(st.mean(map(math.log,ratios))),'conditional_interval':interval(ratios),
        'order_groups':{o:{'pairs':[p['pair'] for p in pairs if p['order']==o],'mean_paired_change_percent':st.mean([p['change_percent'] for p in pairs if p['order']==o])} for o in ('R-C','C-R')},
        'historical_timings_included':False,'resources':resources,'new_processes':8,'audit_comparisons_all_true':True,'timed_intermediate_states_recorded':False}
 r.save(r.R/'summary-statistics.json',stats)
 for name,rows in (('summary.csv',pairs),('resources.csv',resources)):
  with (r.R/name).open('w',newline='') as f:
   w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
 lines=['# Nové čtyři páry: původní a upravený řídký BTRAN','', '| Pár | Pořadí | Reference s | Kandidát s | Změna |','|---:|:---:|---:|---:|---:|']
 for p in pairs:lines.append(f"| {p['pair']} | {p['order']} | {p['reference_seconds']:.6f} | {p['candidate_seconds']:.6f} | {p['change_percent']:+.3f}% |")
 lines+=['',f"Poměr průměrných časů: {stats['ratio_of_means_change_percent']:+.3f}%. Průměr párových změn {stats['mean_paired_change_percent']:+.3f}%, medián {stats['median_paired_change_percent']:+.3f}%.",
         '', 'Všech osm nových běhů OPTIMAL, původní primální přípustnost i skutečná původní certifikace true; exact final proti odpovídajícímu úplnému auditu. Mezistavy časovaných běhů se nezaznamenávají. Historické časy nejsou v těchto statistikách.',
         '', 'GC a kompilace zahrnuty, neodečteny. Podrobné zdroje: resources.csv. Peak RSS zahrnuje warmup/JIT/heap, není retained memory adaptéru. Čtyři páry jednoho modelu a stroje mají omezenou průkaznost. Podmíněný t interval předpokládá nezávislé přibližně normální logaritmy poměrů; tyto předpoklady čtyři páry neověřují.']
 (r.R/'summary.md').write_text('\n'.join(lines)+'\n')
 print(json.dumps({k:v for k,v in stats.items() if k not in ('resources','pairs')},indent=2))
if __name__=='__main__':main()
