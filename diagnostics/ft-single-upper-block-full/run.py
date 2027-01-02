"""Checked end-to-end single FTRAN experiment. Launch from the prototype worktree."""
from pathlib import Path
import runpy,sys,resource,subprocess,os,time
ROOT=Path.cwd()
S=Path(__file__).resolve().parent
R=ROOT/'diagnostics/ft-single-upper-block-screen'
base=runpy.run_path(str(R/'run.py'))
sha,read,save,toml,a=(base[k] for k in ('sha','read','save','toml','a'))
RUNS=['prefix','ref-1','block4-1','block4-2','ref-2']
def setup(name):
    full=int(name!='prefix')
    out=S/'results'/(name+'.toml')
    _,meta=base['setup'](full)
    subprocess.run(['sha256sum','-c','--quiet','SHA256SUMS'],cwd=R,check=True)
    assert sha(R/'SHA256SUMS')=='eb3f7e6efdfeca9bc8ea2a6a91f80a15809453fecd14f0ef2dcab541dd6af703'
    meta['cmd'][9]=str(S/'timing.jl')
    meta['cmd'][-2]=str(out)
    meta['settings']['FT_SINGLE_BLOCK4']=str(int(not name.startswith('ref')))
    meta['sources']={k:sha(S/k) for k in ('run.py','timing.jl')}
    for k in (R/'run.py',R/'kernel.jl',R/'SHA256SUMS'):
        meta['pins'][str(k.relative_to(ROOT))]=sha(k)
    return out,meta
def verify(name):
    out,meta=setup(name)
    receipt=read(out.with_suffix('.started.json'))
    prior=str(Path(receipt['cmd'][8].split('=',1)[1]).parents[2])+'/'
    def local(s):return s.replace(prior,str(ROOT)+'/')
    receipt['cmd']=list(map(local,receipt['cmd']))
    receipt['settings']={k:local(v) for k,v in receipt['settings'].items()}
    old_dir=str(Path(receipt['cmd'][9]).parent)+'/'
    receipt['cmd']=[v.replace(old_dir,str(S)+'/') for v in receipt['cmd']]
    assert receipt==meta
    proc=read(out.with_suffix('.process.json'))
    assert proc['returncode']==0
    d=toml(out)
    assert 0<d['seconds']<=proc['wall_seconds']
    full=name!='prefix'
    old=R/'results'/('medium.toml' if full else 'smoke.toml')
    ref=toml(old)
    keys=a['NUMERICAL_KEYS'] if full else tuple(k for k in a['NUMERICAL_KEYS'] if k not in ('objective_bits','primal_sha256','original_primal_feasible'))
    a['compare'](d,ref,keys+('pivots','btran_alarm_refactorizations','julia','blas','architecture','adaptive_spans'))
    assert a['monitor'](d)==a['monitor'](ref)
    assert d['paired_permutation_reuse8'] and d['paired_upper_singleton_cache']
    assert d['julia_threads']==d['blas_threads']==1 and d['backend_fallbacks']==d['mode_failures']==0
    assert out.with_suffix('.toml.trajectory.tsv').read_bytes()==old.with_suffix('.toml.trajectory.tsv').read_bytes()
    info=d['single_timed']
    assert info['candidate']==(not name.startswith('ref'))
    g=info['groups']
    assert g['reduced']['calls']==(39671 if full else 41)
    assert g['original']['calls']==(5460 if full else 0)
    for k,n in [('reduced',343462),('original',586972)]:
        row=g[k]
        assert row['rows']==n*row['calls']
        assert 0<=row['used']<=row['calls'] and row['used']<=row['columns']<=row['used']*n
        assert 0<=row['used_upper_output_ns']<=row['used_single_ns']<=row['single_ns']
        assert row['used_upper_output_ns']<=row['upper_output_ns']<=row['single_ns']
    total={k:sum(row[k] for row in g.values()) for k in g['reduced']}
    assert 0<total['upper_output_ns']<total['single_ns']<1e9*d['seconds']
    assert total['used']>0 and d['single_upper_diagonal']
    assert d['single_upper_output_fusion'] and d['single_upper_span16x4']
    assert g['original']['used']==0
    assert 0<total['spans']<=total['used']
    assert total['calls']==(45131 if full else 41)
    if full:
        assert d['status']=='OPTIMAL' and d['original_certificate_last'] and d['original_primal_feasible']
        assert d['iterations']==172925 and d['refactorizations']==744
    assert 0<=total['restarts']<=total['used']
    assert d['single_upper_checks']==d['single_upper_prefix_uses']==0
    print(name,d['status'],d['iterations'],d['refactorizations'],total['used'],total['spans'],total['restarts'],total['upper_output_ns']/1e9,total['single_ns']/1e9,d['seconds'],flush=True)
    return d,total
def run(name):
    out,meta=setup(name)
    out.parent.mkdir(exist_ok=True)
    if out.exists():return verify(name)
    assert not out.with_suffix('.started.json').exists()
    save(out.with_suffix('.started.json'),meta)
    start=time.time()
    print('Start',name,time.ctime(),flush=True)
    env={k:v for k,v in os.environ.items() if not k.startswith('FT_')}|meta['settings']
    before=resource.getrusage(resource.RUSAGE_CHILDREN)
    with out.with_suffix('.log').open('x') as log:
        proc=subprocess.run(meta['cmd'],env=env,stdout=log,stderr=subprocess.STDOUT)
    after=resource.getrusage(resource.RUSAGE_CHILDREN)
    save(out.with_suffix('.process.json'),dict(returncode=proc.returncode,wall_seconds=time.time()-start,
        user_seconds=after.ru_utime-before.ru_utime,sys_seconds=after.ru_stime-before.ru_stime,
        started=start,ended=time.time()))
    proc.check_returncode()
    verify(name)
if __name__=='__main__':
    assert sys.argv[1] in ('run','verify')
    for name in RUNS:
        (run if sys.argv[1]=='run' else verify)(name)
