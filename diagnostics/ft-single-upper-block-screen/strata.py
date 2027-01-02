"""Inspect paired differences within original and reduced problems."""
from analyze import S, NAMES, read, compare
import json,sys
data=read(S/'results/medium.toml.samples.tsv',False)
assert len(data)==706
def select(cond):
    return [s for s in data if cond(s)]
groups={
    'hit': select(lambda s:s['prefix']>0),
    'uncached_sparse': select(lambda s:not s['prefix'] and s['sparse'] and s['direct']),
    'uncached_dense': select(lambda s:not s['prefix'] and not s['sparse'] and s['direct']),
    'original':select(lambda s:s['n']==586972),
    'reduced_miss':select(lambda s:s['n']==343462 and not s['prefix']),
    'miss_no_direct':select(lambda s:not s['prefix'] and not s['direct'])
}
result={}
for key,rows in groups.items():
    pairs=[(0,2),(0,5),(0,6),(0,7),(0,8),(2,7),(5,6),(2,8)]
    if not rows:continue
    print(key,len(rows))
    group={'samples':len(rows),'weight':sum(r['weight'] for r in rows),'stats':{}}
    for a,b in pairs:
        comp={k:compare(rows,a,b,m,len(rows)>=20) for k,m in [('u','upper_output_ns'),('f','forward_ns')]}
        group['stats'][NAMES[a]+'->'+NAMES[b]]=comp
        print(a,b,*(round(entry['delta_us'],2) for entry in comp.values()),[round(v,1) for v in comp['u']['ci_us']])
    result[key]=group
out=S/'results/strata.json'
if '--write' in sys.argv and not out.exists():out.write_text(json.dumps(result,indent=2)+'\n')
assert result==json.loads(out.read_text())
