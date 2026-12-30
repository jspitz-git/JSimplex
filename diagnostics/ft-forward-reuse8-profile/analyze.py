"""Recompute the nonoverlapping FTRAN breakdown from the raw ns counters."""
import csv, io, json, math, sys, tomllib
from pathlib import Path
here=Path(__file__).resolve().parent
r=here/'results'
with (r/'medium-forward.toml').open('rb') as f:
    d=tomllib.load(f)
s=json.loads((r/'medium-forward.summary.json').read_text())
p=d['forward_profile']['phases']
c=d['forward_profile']['counts']
layout=[
    ('Příprava slotu spike','spike_begin'),
    ('Velikost párových bufferů','buffers'),
    ('Vstupní permutace, škálování, hustota','input'),
    ('Kontroly pro L','lower_checks'),
    ('Substituce L','lower'),
    ('Synchronizace historie','history_sync'),
    ('Přehrání historie','history'),
    ('Permutace před U včetně zápisu spike','upper_input spike_save'),
    ('Aktivní sloupce U včetně případné obnovy','upper_index'),
    ('Příprava pole diagonál','diagonals'),
    ('Údržba souvislých úseků','span_maintenance'),
    ('Substituce U mimo odložený začátek','upper'),
    ('Dělení a výstup na začátku U','prefix'),
    ('Ostatní výstupní zápisy','output'),
    ('Kontrola konečnosti a zveřejnění spike','spike_finish'),
]
routes=('single','pair')
assert p['single_logical_upper'][0]==p['single_backend_lower_fallback'][0]==p['pair_fallback'][0]==0
def values(q):
    keys=[q+'_'+k for _,cols in layout for k in cols.split() if q+'_'+k in p]
    assert len(set(keys))==len(keys)
    assert all(v[0]==0 or k==q+'_total' or k in keys for k,v in p.items() if k.startswith(q+'_'))
    rows=[sum(p.get(q+'_'+k,[0,0,0])[1] for k in cols.split()) for _,cols in layout]
    n,ns,_=p[q+'_total']
    assert math.isclose(ns*1e-9,s['routes'][q]['seconds'])
    rest=ns-sum(rows)
    assert rest>=0 and math.isclose(rest/1e9,s['routes'][q]['other_seconds'])
    return rows+[rest,ns]
tot=sum(p[q+'_total'][1] for q in routes)
assert math.isclose(tot/1e9,s['forward_seconds'])
text=io.StringIO()
writer=csv.writer(text,lineterminator='\n')
writer.writerow(['fáze','samostatný_s','párový_s','celkem_s','procent_FTRAN','procent_řešení','samostatný_us_na_volání','párový_us_na_pár'])
for name,a,b in zip([row[0] for row in layout]+['Zbývající čas','Celkem'],*(values(q) for q in routes),strict=True):
    us=[x/1000/p[q+'_total'][0] for q,x in zip(routes,(a,b))]
    vals=[a/1e9,b/1e9,(a+b)/1e9,100*(a+b)/tot,(a+b)/1e7/d['seconds'],*us]
    writer.writerow([name]+[f'{x:.8f}' for x in vals])
    print('|',name,'|',' | '.join(f'{x:.2f}'.replace('.',',') for x in vals),'|')
groups=d['forward_profile']['single_groups']
for k,g in groups.items():
    n,t,rows=g['phases']['single_total']
    if not n:continue
    print(k,n,t/1e9,'ms',t/n/1e6,'hits',g['cache_hits'],'U',g['phases']['single_upper'][1]/1e9,'index',g['phases']['single_upper_index'][1]/1e9)
for key in ('cache_hits','upper_dirty','cached_prefix_columns'):
    assert sum(g[key] for g in groups.values())==c['single_'+key]
assert sum(g['positive_prefix'] for g in groups.values())==c['single_cache_positive']
assert sum(g['upper_sparse'] for g in groups.values())==c['single_sparse']
assert sum(g['hit_ns'] for g in groups.values())==d['forward_profile']['single_cache_hit_upper_ns']
assert p['pair_upper'][2]+p['pair_prefix'][2]==p['pair_diagonals'][2]
assert s['counts']==c
file=r/'phases.csv'
if '--write' in sys.argv:file.write_text(text.getvalue())
else:assert file.read_text()==text.getvalue()
