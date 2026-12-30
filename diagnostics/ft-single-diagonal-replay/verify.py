from run import setup,S,P,read,toml,base
import csv,sys
def verify(i):
    out,meta=setup(i)
    receipt=read(out.with_suffix('.started.json'))
    original=receipt['cmd'][9].rsplit('/',1)[0]+'/'
    receipt['cmd']=[v.replace(original,str(S)+'/') for v in receipt['cmd']]
    assert receipt==meta
    proc=read(out.with_suffix('.process.json'))
    assert proc['returncode']==0
    d=toml(out)
    assert 0<d['seconds']<=proc['wall_seconds']
    old=P/'results'/('medium-forward.toml' if i else 'smoke-forward.toml')
    ref=toml(old)
    a=base['a']
    keys=a['NUMERICAL_KEYS'] if i else tuple(k for k in a['NUMERICAL_KEYS'] if k not in ('objective_bits','primal_sha256','original_primal_feasible'))
    a['compare'](d,ref,keys+('pivots','btran_alarm_refactorizations','julia','blas','architecture','adaptive_spans'))
    assert a['monitor'](d)==a['monitor'](ref)
    assert d['paired_permutation_reuse8'] and d['paired_upper_singleton_cache']
    assert d['julia_threads']==d['blas_threads']==1 and d['backend_fallbacks']==d['mode_failures']==0
    assert out.with_suffix('.toml.trajectory.tsv').read_bytes()==old.with_suffix('.toml.trajectory.tsv').read_bytes()
    info=d['single_replay']
    assert info['calls']==ref['forward_profile']['phases']['single_total'][0]
    assert info['eligible']+sum(info['misses'])==info['calls']
    assert 0<info['prefix_columns']<=info['eligible']*343462
    assert info['samples']==(706 if i else 41) and info['checked']==11*info['samples']
    with out.with_suffix('.toml.samples.tsv').open() as f:
        rows=[{k:int(v) for k,v in row.items()} for row in csv.DictReader(f,delimiter='\t')]
    assert len(rows)==8*info['samples']
    for j in range(info['samples']):
        block=rows[8*j:8*j+8]
        assert len({tuple(list(r.values())[:9]) for r in block})==1
        for k,r in enumerate(block):
            assert r['sample']==j+1 and r['position']==k+1
            assert r['candidate']==((0,1,1,0,1,0,0,1)[k]^((j+1)%2))
            assert 0<r['upper_ns']<r['forward_ns'] and 0<=r['prefix']<=r['n']
            assert 0<=r['age']<=240 and 0<=r['pivot']<=d['iterations']
            assert (r['call']-1)//(64 if i else 1)==j and r['call']<=info['calls']
    print(d['status'],d['iterations'],d['refactorizations'],d['seconds'],info)
if __name__=='__main__':
    for i in range(2 if len(sys.argv)==1 else 1):
        base['run'](i,True)
        verify(i)
