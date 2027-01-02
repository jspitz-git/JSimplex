"""Sensitivity to single long observations, without deleting any raw timing."""
from analyze import S, NAMES, read, st, json
from collections import Counter
import sys
data=read(S/'results/medium.toml.samples.tsv',False)
assert len(data)==706
def evaluate(group,a,b,metric):
    def stats(r,fn):
        return (fn(x[a][metric] for x in r['arms'])-fn(x[b][metric] for x in r['arms']))/1000
    raw=[stats(r,st.mean) for r in group]
    med=[stats(r,st.median) for r in group]
    total=sum(r['weight'] for r in group)
    def average(xs):return sum(r['weight']*x for r,x in zip(group,xs))/total
    detail=[]
    for i in [raw.index(min(raw)),raw.index(max(raw))]:
        s=group[i]
        detail.append(dict(pivot=s['pivot'],call=s['call'],delta_us=raw[i],
                           times_a_ns=[x[a][metric] for x in s['arms']],times_b_ns=[x[b][metric] for x in s['arms']]))
    return dict(mean_us=average(raw),mean_of_medians_us=average(med),median_delta_us=st.median(raw),extremes=detail)
out={}
for name,rows in [('all',data),('hit',[s for s in data if s['prefix']]),('fallback',[s for s in data if not s['prefix']])]:
    print(name,len(rows))
    table={}
    for a,b in [(0,2),(0,8),(2,8),(0,3),(0,4),(0,5),(0,6),(0,7)]:
        row={key:evaluate(rows,a,b,metric) for key,metric in [('u','upper_output_ns'),('f','forward_ns')]}
        table[NAMES[a]+'->'+NAMES[b]]=row
        print(a,b,*(round(entry[k],3) for entry in row.values() for k in ('mean_us','mean_of_medians_us')))
    out[name]=table
out['original_pivots']=dict(Counter(str(s['pivot']) for s in data if s['n']==586972))
p=S/'results/robust.json'
if '--write' in sys.argv and not p.exists():p.write_text(json.dumps(out,indent=2)+'\n')
assert json.loads(p.read_text())==out
