"""One observation per sampled call. Weight by size of stratum, not by runtime."""
import csv,random,statistics as st,sys,json
from pathlib import Path
from collections import defaultdict
S=Path(__file__).resolve().parent
def read(path):
    with open(path) as f:
        rows=[list(map(int,r.values())) for r in csv.DictReader(f,delimiter='\t')]
    states=[]
    for j in range(len(rows)//8):
        batch=rows[8*j:8*j+8]
        s,call,pivot,n,age,prep,dirty,p,sparse=batch[0][:9]
        arm=lambda val:[r for r in batch if r[10]==val]
        order=lambda val,first:[r for r in arm(val) if ((r[9]%2==1)==first)]
        def avg(rr):
            u=st.mean(r[11] for r in rr)
            t=st.mean(r[12] for r in rr)
            return [u/1e3,t/1e3,(t-u)/1e3]
        values=[avg(arm(0)),avg(arm(1)),avg(order(0,True)),avg(order(1,False)),avg(order(0,False)),avg(order(1,True))]
        states.append((min(64,45131-64*j),p,age,pivot,n,dirty,sparse,values))
    return states
def interval(data):
    # Resample blocks of four consecutive strata (up to 256 original calls).
    rng=random.Random(240)
    blocks=[(sum(w*d for w,d in data[i:i+4]),sum(w for w,d in data[i:i+4])) for i in range(0,len(data),4)]
    draws=[]
    for _ in range(3000):
        b=rng.choices(blocks,k=len(blocks))
        draws.append(sum(x for x,_ in b)/sum(w for _,w in b))
    return [sorted(draws)[i] for i in (75,2924)]
def summary(states,boot):
    w=sum(x[0] for x in states)
    result=dict(count=len(states),weight=w,hits=sum(x[1]>0 for x in states),dirty=sum(x[5] for x in states),
                age=[min(x[2] for x in states),max(x[2] for x in states)],sparse=sum(x[6] for x in states))
    for k,label in enumerate(('upper_output','forward','other')):
        a,b,first,second,late,early=[sum(x[0]*x[-1][i][k] for x in states)/w for i in range(6)]
        diffs=[(x[0],x[-1][1][k]-x[-1][0][k]) for x in states]
        result[label]=dict(reference_us=a,candidate_us=b,change_pct=100*(b-a)/a,delta_us=b-a,
                        order_ab_us=second-first,order_ba_us=early-late,
                        wins=sum(d<0 for _,d in diffs),median_delta_us=st.median(d for _,d in diffs),
                        ci_us=interval(diffs) if boot else [])
    return result
def analyze(states,boot):
    groups=defaultdict(list)
    for x in states:
        w,p,age,pivot,n,dirty,sparse,_=x
        groups['all'].append(x)
        groups['hit' if p else 'fallback'].append(x)
        groups['reduced' if n==343462 else 'original'].append(x)
        if p:groups['age'+str(age//60)].append(x)
        groups['window'+str(pivot//24000)].append(x)
    return {k:summary(v,boot and k in ('all','hit','fallback')) for k,v in groups.items()}
if __name__=='__main__':
    states=read(S/'results/medium.toml.samples.tsv')
    if '--partial' not in sys.argv:assert len(states)==706
    data=analyze(states,'--partial' not in sys.argv)
    for label,x in data.items():
        print(label,x['count'],x['hits'],*(f"{x[k]['reference_us']:.2f} -> {x[k]['candidate_us']:.2f} ({x[k]['change_pct']:+.2f}%)" for k in ('upper_output','forward')))
    out=S/'results/summary.json'
    if '--write' in sys.argv:
        assert len(states)==706
        out.write_text(json.dumps(data,indent=2)+'\n')
    elif '--partial' not in sys.argv:
        assert json.loads(out.read_text())==data
