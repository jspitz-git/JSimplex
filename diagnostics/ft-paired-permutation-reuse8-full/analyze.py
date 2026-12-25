"""Recompute the two reversed comparisons. All times in seconds except per-call figures."""
import json,sys,tomllib
from pathlib import Path
from statistics import mean
r=Path(__file__).resolve().parent/'results'
def record(label):
    src=r/('medium-'+label)
    d=tomllib.loads(src.with_suffix('.toml').read_text())
    receipt=json.loads(src.with_suffix('.started.json').read_text())
    proc=json.loads(src.with_suffix('.process.json').read_text())
    p=d['perm_time']
    elapsed=d['seconds']
    perm=p['permutation_ns']/1e9
    pair=p['paired_ns']/1e9
    n=p['calls']
    assert 0<perm<pair<elapsed<proc['wall_seconds']
    assert p['arm']==label.split('-')[0] and receipt['cmd'][-1]==label[-1]
    return dict(label=label,started=receipt['started'],wall=proc['wall_seconds'],warmup=d['warmup_seconds'],
                n=n,iterations=d['iterations'],refactors=d['refactorizations'],applied=p['applied'],reuse8_calls=p['reuse8_calls'],
                gc=d['gc_seconds'],allocated_bytes=d['allocated_bytes'],allocations=d['allocations'],
                objective=d['objective'],permutation=perm,paired=pair,other_paired=pair-perm,
                outside=elapsed-pair,solution=elapsed,permutation_us=perm*1e6/n,paired_us=pair*1e6/n,
                perm_windows=[t/1e9 for t in p['permutation_windows_ns']],
                pair_windows=[t/1e9 for t in p['paired_windows_ns']],
                other_windows=[(t-pm)/1e9 for t,pm in zip(p['paired_windows_ns'],p['permutation_windows_ns'],strict=True)])
runs=[record(k) for k in ('reference-1','reuse8-1','reuse8-2','reference-2')]
for a,b in zip(runs,runs[1:]):
    assert a['started']+a['wall']<=b['started']
    for k in ['n','iterations','refactors','objective']:
        assert a[k]==b[k]
def delta(a,b):
    return dict(reference=a,reuse8=b,change=b-a,pct=100*(b-a)/a)
res=dict(runs=runs)
for k in ('permutation','paired','solution','other_paired','outside','permutation_us','paired_us'):
    a,b,c,d=[run[k] for run in runs]
    res[k]=dict(first=delta(a,b),second=delta(d,c),average=delta(mean((a,d)),mean((b,c))))
    print(k,*(tuple(round(t,4) for t in v.values()) for v in res[k].values()))
for key in ('perm_windows','pair_windows','other_windows'):
    res[key]=[[delta(x,y) for x,y in zip(runs[i][key],runs[j][key])] for i,j in [(0,1),(3,2)]]
text=json.dumps(res,indent=2)+'\n'
if '--verify' in sys.argv:
    assert text==(r/'summary.json').read_text()
else:
    (r/'summary.json').write_text(text)
