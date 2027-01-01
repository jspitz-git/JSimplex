"""Recompute all timings and compare reversible pairs from their raw reports."""
from run import RUNS,S,verify,read
import json,sys,csv,io
import statistics as stats
results=S/'results'
def record(name):
    d,t=verify(name)
    proc=read(results/(name+'.process.json'))
    u,f,s=t['upper_output_ns']/1e9,t['single_ns']/1e9,d['seconds']
    calls=t['calls']
    result=dict(start=proc['started'],end=proc['ended'],wall=proc['wall_seconds'],user=proc['user_seconds'],
                system=proc['sys_seconds'],warmup=d['warmup_seconds'],compile=d['compile_seconds'],gc=d['gc_seconds'],
                allocations=d['allocations'],bytes=d['allocated_bytes'],iters=d['iterations'],refactors=d['refactorizations'],
                calls=calls,uses=t['used'],spans=t['spans'],restarts=t['restarts'],columns=t['columns'],upper_output=u,single=f,rest_single=f-u,solve=s,
                rest_solve=s-f,upper_output_us=1e6*u/calls,single_us=1e6*f/calls)
    for k,g in d['single_timed']['groups'].items():
        result[k+'_upper_output']=g['upper_output_ns']/1e9
        result[k+'_single']=g['single_ns']/1e9
        result[k+'_uses']=g['used']
        result[k+'_calls']=g['calls']
    result['hit_u']=t['used_upper_output_ns']/1e9
    result['hit_f']=t['used_single_ns']/1e9
    result['fallback_u']=u-result['hit_u']
    result['fallback_f']=f-result['hit_f']
    return result
def compare(ref,span16x4):
    result={}
    for k in ('upper_output','single','solve','rest_single','rest_solve','reduced_upper_output','reduced_single','original_upper_output','original_single','upper_output_us','single_us','hit_u','hit_f','fallback_u','fallback_f','gc','allocations','bytes'):
        r=stats.mean(x[k] for x in ref)
        c=stats.mean(x[k] for x in span16x4)
        result[k]=dict(reference=r,candidate=c,delta=c-r,pct=100*(c-r)/r)
    return result
def main():
    verify('prefix')
    runs={k:record(k) for k in RUNS[1:]}
    for first,second in zip(list(runs.values()),list(runs.values())[1:]):
        assert first['end']<=second['start']
    pairs={str(i):compare([runs[f'ref-{i}']],[runs[f'span16x4-{i}']]) for i in [1,2]}
    pairs['mean']=compare([runs['ref-1'],runs['ref-2']],[runs['span16x4-1'],runs['span16x4-2']])
    for key in pairs:
        print(key, {metric:tuple(round(v,5) for v in m.values()) for metric,m in pairs[key].items()})
    f=io.StringIO()
    table=csv.DictWriter(f,['name',*runs['ref-1']],lineterminator='\n')
    table.writeheader()
    for name,row in runs.items():
        table.writerow(dict(name=name,**row))
    for filename,s in [('summary.json',json.dumps(dict(runs=runs,pairs=pairs),indent=2)+'\n'),('times.csv',f.getvalue())]:
        p=results/filename
        if '--write' in sys.argv and not p.exists():p.write_text(s)
        assert s==p.read_text()
if __name__=='__main__':main()
