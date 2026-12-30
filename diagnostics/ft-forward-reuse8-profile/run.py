"""Measure the installed single and paired FTRAN phases without replacing either algorithm."""
import json, os, sys, runpy, subprocess, time, resource
from pathlib import Path
ROOT=Path.cwd()
S=Path(__file__).resolve().parent
BASE="d8ad57f2007112357883f9182071aa654b3a42b7"
MAN=ROOT/'diagnostics/current-direct-ft.json'
AUD=ROOT/'diagnostics/ft-paired-permutation-reuse8-integrated/reproduce/audit.py'
a=runpy.run_path(str(AUD))
sha,read,save,toml,pin=(a[k] for k in ('sha','read','save','toml','pinned_path'))
RUNS=[('smoke',1,960),('medium',1,0)]
def setup(idx):
    arm,repeat,limit=RUNS[idx]
    assert subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()==BASE
    subprocess.run(['git','diff','--exit-code','HEAD','--'],check=True)
    m=read(MAN)
    assert m['suite']=='diagnostics/ft-paired-permutation-reuse8-integrated'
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
    out=S/'results'/(arm+'-forward.toml')
    cmd[9],cmd[-2],cmd[-1]=str(S/'profile.jl'),str(out),str(max(1,repeat))
    settings={k:move(v) for k,v in old['settings'].items() if not k.startswith(('FT_RHS_','FT_PERM_'))}
    settings['FT_FORWARD_PROFILE_LIMIT']=str(limit)
    assert cmd[:3]==['taskset','-c','2'] and cmd[8]=='--project='+str(ROOT/m['working_project'])
    assert settings['FT_REFACTOR_INTERVAL']=='240' and settings['FT_BTRAN_MONITOR_MODE']=='refactor'
    pins={str(p.relative_to(ROOT)):sha(p) for p in (MAN,AUD,model,report,trace,receipt)}
    prior=ROOT/'diagnostics/ft-paired-permutation-reuse8-full'
    for path in (prior/'results/summary.json',prior/'timing.jl',prior/'run.py',prior/'kernel.jl',prior/'results/prefix.toml'):
        pins[str(path.relative_to(ROOT))]=sha(path)
    sources={k:sha(S/k) for k in ('run.py','profile.jl','pivots.jl')}
    return out,ref,trace,dict(head=BASE,sources=sources,pins=pins,settings=settings,cmd=cmd)
def summarize(report):
    phases = report["forward_profile"]["phases"]
    rows = {}
    total_ns = 0
    for route in ("single", "pair"):
        total = phases[route + "_total"][1]
        total_ns += total
        stage_rows = {}
        other = total
        for key, (calls, elapsed, work) in phases.items():
            parent, name = key.split("_", 1)
            if parent != route or name in ("total", "fallback"):
                continue
            assert elapsed >= 0 and work >= 0
            other -= elapsed
            stage_rows[name] = dict(calls=calls, seconds=elapsed/1e9, work_proxy=work,
                                    pct_of_route=100*elapsed/total,
                                    us_per_call=elapsed/calls/1e3 if calls else None)
        assert other >= 0
        calls = phases[route+"_total"][0]
        rows[route] = dict(calls=calls, seconds=total/1e9, pct_of_solve=100*(total/1e9)/report["seconds"],
                           us_per_call=total/calls/1e3, other_seconds=other/1e9, stages=stage_rows)
    fallback, fallback_ns, _ = phases["pair_fallback"]
    total_ns += fallback_ns
    return dict(solve_seconds=report["seconds"], warmup_seconds=report["warmup_seconds"],
                compile_seconds=report["compile_seconds"], gc_seconds=report["gc_seconds"],
                allocations=report["allocations"], allocated_bytes=report["allocated_bytes"],
                iterations=report["iterations"], refactorizations=report["refactorizations"],
                counts=report["forward_profile"]["counts"],
                single_groups=report["forward_profile"]["single_groups"],
                single_cache_hit_upper_seconds=report["forward_profile"]["single_cache_hit_upper_ns"]/1e9,
                forward_seconds=total_ns/1e9, forward_pct=100*(total_ns/1e9)/report["seconds"],
                pair_fallback_calls=fallback, pair_fallback_seconds=fallback_ns/1e9, routes=rows)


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
    p=d['forward_profile']['phases']
    assert d['paired_permutation_fused'] and d['paired_permutation_fused_checks']==0
    assert d['paired_permutation_fixed'] and d['paired_permutation_reuse8']
    assert d['paired_permutation_reuse8_prefix_uses']==0
    assert d['paired_upper_output_fusion'] and d['paired_upper_swap_boundary'] and d['paired_upper_singleton_suffix']
    assert d['paired_upper_singleton_cache'] and d['paired_upper_single_diagonal_check']
    assert d['paired_upper_singleton_cache_elements']==343462
    counts=d['forward_profile']['counts']
    calls=p['pair_total'][0]
    assert calls==counts["pair_fused"]==counts["pair_reused"]
    assert p["single_total"][0]==(41 if limit else 45131)
    for route in ("pair","single"):
        n,t,r=p[route+'_total']
        assert r>0 and 0<t<d['seconds']*1e9
        if route=='pair':
            assert r==n*343462
        assert p[route+'_input'][2]==r and p[route+'_upper_input'][2]==r
        for phase in ('input','lower_checks','lower','spike_begin','spike_finish','history','history_sync','upper_input','upper_index','upper','output'):
            assert p[route+'_'+phase][0]==n,(route,phase,p[route+'_'+phase],n)
    assert p['single_output'][2]==p['single_total'][2]
    assert 0<p['single_upper'][2]<=p['single_total'][2]
    assert 0<p['pair_upper'][2]+p['pair_prefix'][2]<=p['pair_total'][2]
    assert p['pair_output'][2]+p['pair_prefix'][2]==p['pair_total'][2]
    groups=d['forward_profile']['single_groups']
    for k,t in p.items():
        if k.startswith('single_'):
            assert [sum(g['phases'][k][i] for g in groups.values()) for i in range(3)]==t,k
    for name,g in groups.items():
        n,t,r=g['phases']['single_total']
        if name.startswith('reduced'):assert r==343462*n
        if name.startswith('original'):assert r==586972*n
        assert 0<=g['cache_hits']<=n
        assert 0<=g['hit_ns']<=g['phases']['single_upper'][1]
    assert sum(g['hit_ns'] for g in groups.values())==d['forward_profile']['single_cache_hit_upper_ns']
    assert p['pair_diagonals'][0]==calls and p['pair_prefix'][0]==p['pair_span_maintenance'][0]
    assert p['pair_fallback'][0]==p['single_backend_lower_fallback'][0]==p['single_logical_upper'][0]==0
    assert 0<=counts['single_cache_hits']<=p['single_total'][0]
    assert 0<=d['forward_profile']['single_cache_hit_upper_ns']<=p['single_upper'][1]
    assert d['pivots']['events']==d['iterations']
    assert d['pivots']['flips']==0
    if not limit:
        assert d['pivots']==ref['pivots']
        assert d['pivots']['pivot_sha256']=='f714a17aefc1bd599493ab3d4d42c44793dd559e40039c4103488e92938d2177'
    expected=trace.read_bytes()
    if limit:
        assert d['pivots']==toml(trace.parent/'prefix.toml')['pivots']
        assert d['status']=='ITERATION_LIMIT' and d['iterations']==limit==calls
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
        assert calls==ref['perm_time']['calls']
    assert out.with_suffix('.toml.trajectory.tsv').read_bytes()==expected
    assert d["fill_feasibility_trace"]["records"]==len(expected.splitlines())-1
    assert 0<d["seconds"]<=read(out.with_suffix('.process.json'))['wall_seconds']
    summary=summarize(d)
    assert 0<summary['forward_seconds']<d['seconds']
    print('verified',d['status'],d['iterations'],d['refactorizations'],d['seconds'],summary['forward_seconds'],flush=True)
    return summary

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
    summary=validate(out,ref,trace,meta,limit)
    path=out.with_suffix('.summary.json')
    if verify:
        assert read(path)==summary
    else:
        save(path,summary)

if __name__=='__main__':
    for idx in (range(2) if sys.argv[1]=='all' else [int(sys.argv[1])]):
        print('Checking' if '--verify' in sys.argv else 'Starting',idx,RUNS[idx],flush=True)
        run(idx,'--verify' in sys.argv)
