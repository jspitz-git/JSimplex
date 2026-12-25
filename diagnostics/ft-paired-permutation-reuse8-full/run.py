"""Full medium FT/240 solves in ABBA order with kernel and permutation timers."""
import json, os, sys, runpy, subprocess, time, resource
from pathlib import Path
ROOT=Path.cwd()
S=Path(__file__).resolve().parent
BASE="1b2158800db0c0a66439f0923009cf45440bb8c2"
MAN=ROOT/'diagnostics/current-direct-ft.json'
AUD=ROOT/'diagnostics/ft-paired-permutation-fixed-integrated/reproduce/audit.py'
a=runpy.run_path(str(AUD))
sha,read,save,toml,pin=(a[k] for k in ('sha','read','save','toml','pinned_path'))
RUNS=[('reuse8',0,960),('reference',1,0),('reuse8',1,0),('reuse8',2,0),('reference',2,0)]
def setup(idx):
    arm,repeat,limit=RUNS[idx]
    assert subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()==BASE
    subprocess.run(['git','diff','--exit-code','HEAD','--'],check=True)
    m=read(MAN)
    assert m['suite']=='diagnostics/ft-paired-permutation-fixed-integrated'
    for k in ('entrypoint','medium_entrypoint','monitor_entrypoint'): pin(m[k])
    for p in list(m['source_manifests'].values())+m['candidate_definition']: pin(p)
    for name in ('sources','references'):
        for path,h in read(ROOT/m['suite']/(name+'.json')).items(): assert sha(ROOT/path)==h,path
    model=ROOT/'diagnostics/medium-equality-sparsification/inputs/medium.mps'
    report=pin(m['evidence']['medium_certificate'])
    ref=toml(report)
    trace=pin(m['evidence']['medium_pivot_trace'])
    assert sha(model)==ref['input_sha256']
    receipt=report.with_suffix('.started.json')
    assert ref['status']=='OPTIMAL' and ref['original_primal_feasible'] and ref['original_certificate_last']
    old=read(receipt)
    oldroot=str(Path(old['cmd'][8].split('=',1)[1]).parents[2])+'/'
    def move(v): return v.replace(oldroot,str(ROOT)+'/')
    cmd=[move(x) for x in old['cmd']]
    out=S/'results'/('prefix.toml' if limit else f'medium-{arm}-{repeat}.toml')
    cmd[9],cmd[-2],cmd[-1]=str(S/'worker.jl'),str(out),str(max(1,repeat))
    settings={k:move(v) for k,v in old['settings'].items() if not k.startswith(('FT_RHS_','FT_PERM_'))}
    settings['FT_RHS_LIMIT']=str(limit)
    settings['FT_PERM_ARM']=arm
    assert cmd[:3]==['taskset','-c','2'] and cmd[8]=='--project='+str(ROOT/m['working_project'])
    assert settings['FT_REFACTOR_INTERVAL']=='240' and settings['FT_BTRAN_MONITOR_MODE']=='refactor'
    pins={str(p.relative_to(ROOT)):sha(p) for p in (MAN,AUD,model,report,trace,receipt)}
    prior=ROOT/'diagnostics/ft-paired-permutation-fixed-full'
    for path in (prior/'results/summary.json',prior/'timing.jl',prior/'run.py',prior/'kernel.jl'):
        pins[str(path.relative_to(ROOT))]=sha(path)
    assert sha(S/'kernel.jl')==read(S/'screen-checksums.json')['kernel.jl']
    sources={k:sha(S/k) for k in ('run.py','worker.jl','pivots.jl','timing.jl','kernel.jl','fixtures.jl','screen-checksums.json')}
    return out,ref,trace,dict(head=BASE,sources=sources,pins=pins,settings=settings,cmd=cmd)
def validate(out,ref,trace,meta,limit):
    receipt=read(out.with_suffix('.started.json'))
    assert receipt['sources']==meta['sources'] and receipt['pins']==meta['pins']
    assert receipt['head']==BASE
    prior_suite=str(Path(receipt['cmd'][9]).parent)+'/'
    prior_root=str(Path(receipt['cmd'][8].split('=',1)[1]).parents[2])+'/'
    def local(s): return s.replace(prior_suite,str(S)+'/').replace(prior_root,str(ROOT)+'/')
    assert [local(x) for x in receipt['cmd']]==meta['cmd']
    assert {k:local(v) for k,v in receipt['settings'].items()}==meta['settings']
    assert read(out.with_suffix('.process.json'))['returncode']==0
    d=toml(out)
    assert d['input_sha256']==ref['input_sha256']
    assert d['mode_failures']==d['backend_fallbacks']==0
    assert d['julia_threads']==d['blas_threads']==1
    assert d['paired_lower_index'] and d['paired_upper_lookahead'] and d['paired_upper_direct_tail']
    assert d['paired_rhs_layout']['interleaved'] and all(d['ast_body_checks'].values())
    assert d['lower_proof_version']=='arrays' and all(d['lower_proof_source_checks'].values())
    assert d['paired_rhs_bits'] and d['paired_rhs_checks']==0
    assert d['paired_rhs_simd'] and d['paired_rhs_simd_checks']==0
    assert d['paired_rhs_fixed'] and d['paired_rhs_fixed_checks']==0
    assert d['julia']==ref['julia'] and d['blas']==ref['blas'] and d['architecture']==ref['architecture']=='aarch64'
    assert d['paired_rhs_post_guard'] and d['paired_rhs_post_guard_checks']==0
    p=d['perm_time']
    assert p['arm']==meta['settings']['FT_PERM_ARM']
    assert p['calls']>0 and p['rows']==p['calls']*343462
    assert d['paired_permutation_fused'] and d['paired_permutation_fused_checks']==0
    assert p['applied']==p['calls']
    assert d['paired_permutation_fixed']
    assert p['reuse8_calls']==sum(p['reused_windows']) and len(p['reused_windows'])==8
    for i,count in enumerate(p['reused_windows']):
        assert 0<=count<=min(24000,max(0,p['calls']-24000*i))
    if p['arm']=='reference':assert p['reuse8_calls']==0
    else:assert p['arm']=='reuse8' and 0<p['reuse8_calls']<=p['calls']
    assert p['checks']==limit and p['width']==24000
    assert 0<p['permutation_ns']<=p['paired_ns']<=d['seconds']*1e9
    for name in ('permutation','paired'):
        windows=p[name+'_windows_ns']
        assert len(windows)==8 and sum(windows)==p[name+'_ns']
        assert all((t>0)==(i*24000<p['calls']) for i,t in enumerate(windows))
    assert all(x<=y for x,y in zip(p['permutation_windows_ns'],p['paired_windows_ns']))
    assert d['pivots']['events']==d['iterations']
    assert d['pivots']['flips']==0
    if not limit:
        assert d['pivots']['pivot_sha256']=='f714a17aefc1bd599493ab3d4d42c44793dd559e40039c4103488e92938d2177'
    if not limit and out.name!='medium-reference-1.toml':
        assert d['pivots']==toml(S/'results/medium-reference-1.toml')['pivots']
    expected=trace.read_bytes()
    if limit:
        assert d['status']=='ITERATION_LIMIT' and d['iterations']==limit==p['calls']
        assert d['core_options']==dict(ref['core_options'],iteration_limit=str(limit))
        old=f", {ref['core_options']['iteration_limit']}, "
        assert d['numerical_options']==ref['numerical_options'].replace(old,f", {limit}, ",1)
        lines=expected.splitlines(keepends=True)
        expected=b''.join([lines[0],*(line for line in lines[1:] if int(line.split()[0])<=limit)])
    else:
        a['compare'](d,ref,a['NUMERICAL_KEYS']+('btran_alarm_refactorizations',))
        assert a['monitor'](d)==a['monitor'](ref)
        assert d['status']=='OPTIMAL' and d['original_primal_feasible'] and d['original_certificate_last']
        assert d['adaptive_spans']==ref['adaptive_spans']
        assert p['calls']==ref['perm_time']['calls']
    assert out.with_suffix('.toml.trajectory.tsv').read_bytes()==expected
    print("verified",d['status'],d['iterations'],d['refactorizations'],p['calls'],p['reuse8_calls'],d['seconds'],p['permutation_ns']/1e9,p['paired_ns']/1e9,flush=True)
def run(idx,verify=False):
    limit=RUNS[idx][2]
    out,ref,trace,meta=setup(idx)
    if not verify:
        out.parent.mkdir(exist_ok=True)
        assert not out.exists() and not out.with_suffix('.started.json').exists()
        now=time.time()
        save(out.with_suffix('.started.json'),dict(meta,started=now))
        env={k:v for k,v in os.environ.items() if not k.startswith('FT_')}|meta['settings']
        before=resource.getrusage(resource.RUSAGE_CHILDREN)
        with out.with_suffix('.log').open('x') as log:
            proc=subprocess.run(meta['cmd'],env=env,stdout=log,stderr=subprocess.STDOUT)
        after=resource.getrusage(resource.RUSAGE_CHILDREN)
        save(out.with_suffix('.process.json'),dict(returncode=proc.returncode,wall_seconds=time.time()-now,
            user_seconds=after.ru_utime-before.ru_utime,sys_seconds=after.ru_stime-before.ru_stime))
        proc.check_returncode()
        assert setup(idx)[-1]==meta
    validate(out,ref,trace,meta,limit)

if __name__=='__main__':
    for idx in (range(5) if sys.argv[1]=='all' else [int(sys.argv[1])]):
        print('Checking' if '--verify' in sys.argv else 'Starting',idx,RUNS[idx],flush=True)
        run(idx,'--verify' in sys.argv)
