"""One paired observation per sampled call, weighted by original stratum size."""
import csv,sys,random,json,statistics as st
from collections import defaultdict
from pathlib import Path
NAMES=("span16x4","hint32","block4","unit4","zero4","direct16","direct32","block_sparse","block32")
S=Path(__file__).resolve().parent
def read(path,smoke):
    with path.open() as f:
        rows=[{k:int(v) for k,v in row.items()} for row in csv.DictReader(f,delimiter='\t')]
    data=[]
    for i in range(len(rows)//36):
        batch=rows[36*i:36*i+36]
        s=batch[0].copy()
        s['weight']=1 if smoke else min(64,45131-64*i)
        s['arms']=[{x['candidate']:x for x in batch[j:j+9]} for j in range(0,36,9)]
        data.append(s)
    return data

def ci(data):
    # Approximate within-process uncertainty by resampling blocks of four strata.
    # This leaves timing repetitions of a single RHS together.
    blocks=[(sum(w*d for w,d in data[i:i+4]),sum(w for w,d in data[i:i+4])) for i in range(0,len(data),4)]
    draws=[]
    rng=random.Random(240)
    for _ in range(3000):
        b=rng.choices(blocks,k=len(blocks))
        draws.append(sum(x for x,_ in b)/sum(w for _,w in b))
    draws.sort()
    return [draws[75],draws[2924]]

def compare(rows,a,b,metric,bootstrap):
    wt=sum(s['weight'] for s in rows)
    base=diff=prior=post=0
    deltas=[]
    both=0
    for s in rows:
        w=s['weight']
        runs=s['arms']
        base+=w*sum(row[a][metric] for row in runs)/4000
        xs=[(row[b][metric]-row[a][metric])/1000 for row in runs]
        d=sum(xs)/4
        diff+=w*d
        deltas.append((w,d))
        if a!=b:
            ab=sum(x for x,row in zip(xs,runs) if row[a]['position']<row[b]['position'])/2
            ba=2*d-ab
            prior+=w*ab
            post+=w*ba
            both+=int(ab<0 and ba<0)
    return dict(reference_us=base/wt,variant_us=(base+diff)/wt,delta_us=diff/wt,pct=100*diff/base,
                ab_us=prior/wt,ba_us=post/wt,wins=sum(d<0 for _,d in deltas),both=both,
                median_us=st.median(d for _,d in deltas),ci_us=ci(deltas) if bootstrap and a!=b else [])

def analyze(data,partial):
    groups=defaultdict(list)
    for s in data:
        groups['all'].append(s)
        groups['hit' if s['prefix'] else 'fallback'].append(s)
        groups['reduced' if s['n']==343462 else 'original'].append(s)
        if s['prefix']:
            groups['span_ready' if s['spans'] else 'no_spans'].append(s)
            groups['age'+str(s['age']//60)].append(s)
            groups['window'+str(s['pivot']//24000)].append(s)
    result={}
    for label,rows in groups.items():
        wt=sum(s['weight'] for s in rows)
        x=dict(samples=len(rows),weight=wt,pivots=len({s['pivot'] for s in rows}),ready=sum(s['spans'] for s in rows),
               dirty=sum(s['dirty'] for s in rows),sparse=sum(s['sparse'] for s in rows),direct=sum(s['direct'] for s in rows))
        x['means']={key:sum(s[key]*s['weight'] for s in rows)/wt for key in ('tail','nonzero','terms','prefix')}
        x['stats']={}
        for i,name in enumerate(NAMES):
            x['stats'][name]={k:compare(rows,0,i,m,not partial and label in ('all','hit','fallback'))
                          for k,m in [('u','upper_output_ns'),('f','forward_ns')]}
        if label in ('all','hit'):
            x['marginal']={}
            for a,b in [(2,3),(2,4),(5,6),(2,7),(5,7),(7,8),(2,8),(1,8)]:
                x['marginal'][NAMES[a]+'->'+NAMES[b]]={k:compare(rows,a,b,m,not partial)
                            for k,m in [('u','upper_output_ns'),('f','forward_ns')]}
        result[label]=x
    return result

if __name__=='__main__':
    folder=S/'results'
    if '--folder' in sys.argv:folder=Path(sys.argv[sys.argv.index('--folder')+1])
    smoke='--smoke' in sys.argv
    partial='--partial' in sys.argv or smoke
    data=read(folder/('smoke.toml.samples.tsv' if smoke else 'medium.toml.samples.tsv'),smoke)
    if not partial:assert len(data)==706
    result=analyze(data,partial)
    for key in ('all','hit','fallback'):
        if key not in result:continue
        r=result[key]
        print(key,r['samples'],r['ready'],{k:round(v) for k,v in r['means'].items()})
        for name,stats in r['stats'].items():
            print(name,*(f"{x['variant_us']:.2f} ({x['pct']:+.2f}%)" for x in stats.values()))
    if not partial:
        dest=folder/'summary.json'
        if '--write' in sys.argv and not dest.exists():dest.write_text(json.dumps(result,indent=2)+'\n')
        assert json.loads(dest.read_text())==result
