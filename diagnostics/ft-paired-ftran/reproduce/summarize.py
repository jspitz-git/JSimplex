from pathlib import Path
import json,tomllib,csv,statistics as st
S=Path(__file__).resolve().parents[1];R=S/'results'
def read(n):return tomllib.loads((R/n).read_text())
def write(name,rows):
 with (R/name).open('w') as f:w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
def main():
 metrics=('seconds','gc_seconds','compile_seconds','allocations','allocated_bytes','peak_rss_bytes')
 rows=[];pairs=[];memory={}
 for v in ('reference','candidate'):
  audit=read(f'runtime-{v}-audit.toml');samples=audit['cache_memory_samples'];memory[v]={'samples':len(samples),'max_cache_reachable_bytes':max(x['cache_julia_reachable_bytes'] for x in samples),'max_capacity_items':max(x['capacity_items'] for x in samples),'end':samples[-1],'factor_memory':audit['memory']}
  for rep in (1,2):
   d=read(f'runtime-{v}-plain-repeat{rep}.toml');assert d['status']=='OPTIMAL' and d['original_primal_feasible'] and d['original_certificate_last'] and d['original_certificate_true_calls']>0
   rows.append({'variant':v,'repeat':rep,**{k:d[k] for k in metrics},'iterations':d['iterations'],'refactorizations':d['refactorizations']})
 means={v:{k:st.mean(x[k] for x in rows if x['variant']==v) for k in metrics} for v in ('reference','candidate')}
 for rep in (1,2):
  a=read(f'runtime-reference-plain-repeat{rep}.toml');b=read(f'runtime-candidate-plain-repeat{rep}.toml')
  pairs.append({'repeat':rep,'reference_seconds':a['seconds'],'candidate_seconds':b['seconds'],'change_percent':100*(b['seconds']/a['seconds']-1)})
 delta={k:100*(means['candidate'][k]/means['reference'][k]-1) if means['reference'][k] else None for k in metrics}
 summary={'pairs':pairs,'runs':rows,'means':means,'mean_changes_percent':delta,'arithmetic_mean_pair_change_percent':st.mean(x['change_percent'] for x in pairs),'spread':{v:{'min_seconds':min(x['seconds'] for x in rows if x['variant']==v),'max_seconds':max(x['seconds'] for x in rows if x['variant']==v),'range_over_mean_percent':100*(max(x['seconds'] for x in rows if x['variant']==v)-min(x['seconds'] for x in rows if x['variant']==v))/means[v]['seconds']} for v in ('reference','candidate')},'memory':memory,'two_repeats_one_model_limited':True,'whole_solve_includes_maintenance_recovery_postsolve':True,'same_numerical_trajectory_required':True}
 write('summary.csv',pairs);write('resources.csv',rows)
 (R/'summary.json').write_text(json.dumps(summary,indent=2)+'\n')
 (R/'summary.md').write_text('# UpperRowOrder: whole runtime.mps\n\n| Repeat | Reference s | Candidate s | Change |\n|---|---:|---:|---:|\n'+''.join(f"| {p['repeat']} | {p['reference_seconds']:.6f} | {p['candidate_seconds']:.6f} | {p['change_percent']:+.3f}% |\n" for p in pairs)+f"\nRatio of mean times: {delta['seconds']:+.3f}%. Two repeats one model; GC/compile included.\n")
if __name__=='__main__':main()
