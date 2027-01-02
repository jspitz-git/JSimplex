from run import setup,S,P,read,toml,a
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
    old=P/'results'/('span16x4-2.toml' if i else 'prefix.toml')
    ref=toml(old)
    keys=a['NUMERICAL_KEYS'] if i else tuple(k for k in a['NUMERICAL_KEYS'] if k not in ('objective_bits','primal_sha256','original_primal_feasible'))
    a['compare'](d,ref,keys+('pivots','btran_alarm_refactorizations','julia','blas','architecture','adaptive_spans'))
    assert a['monitor'](d)==a['monitor'](ref)
    assert d['paired_permutation_reuse8'] and d['paired_upper_singleton_cache']
    assert d['single_upper_span16x4'] and d['single_upper_diagonal'] and d['single_upper_output_fusion']
    assert d['julia_threads']==d['blas_threads']==1 and d['backend_fallbacks']==d['mode_failures']==0
    assert out.with_suffix('.toml.trajectory.tsv').read_bytes()==old.with_suffix('.toml.trajectory.tsv').read_bytes()
    info=d['single_replay']
    assert info['calls']==(45131 if i else 41)
    assert info['eligible']+sum(info['misses'])==info['calls']
    assert 0<info['prefix_columns']<=info['eligible']*343462
    assert info['samples']==(706 if i else 41) and info['checked']==46*info['samples']
    with out.with_suffix('.toml.samples.tsv').open() as f:
        rows=[{k:int(v) for k,v in row.items()} for row in csv.DictReader(f,delimiter='\t')]
    assert info['arms']==['span16x4', 'hint32', 'block4', 'unit4', 'zero4', 'direct16', 'direct32', 'block_sparse', 'block32']
    assert 0<=info['spans']<=info['eligible'] and 0<info['direct']<=sum(info['misses'])
    assert len(rows)==36*info['samples']
    for j in range(info['samples']):
        block=rows[36*j:36*j+36]
        assert len({tuple(list(r.values())[:14]) for r in block})==1
        arms=[r['candidate'] for r in block]
        for offset in (0,18):
            assert sorted(arms[offset:offset+9])==list(range(9))
            assert arms[offset:offset+9]==arms[offset+9:offset+18][::-1]
        for k,r in enumerate(block):
            assert r['sample']==j+1 and r['position']==k+1
            assert r['direct'] in (0,1) and r['direct']<=int(r['prefix']==0)
            assert r['spans'] in (0,1) and r['spans']<=int(r['prefix']>0)
            assert 0<=r['nonzero']<=r['tail']<=r['n']-r['prefix'] and r['terms']>=0
            assert 0<r['upper_output_ns']<r['forward_ns'] and 0<=r['prefix']<=r['n']
            assert 0<=r['age']<=240 and 0<=r['pivot']<=d['iterations']
            assert (r['call']-1)//(64 if i else 1)==j and r['call']<=info['calls']
    print(d['status'],d['iterations'],d['refactorizations'],d['seconds'],info)
if __name__=='__main__':
    for i in range(2 if len(sys.argv)==1 else 1):
        verify(i)
