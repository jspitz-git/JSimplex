"""Check stored measurements from the pinned checkout without solving again."""
import hashlib,sys,subprocess,json
from pathlib import Path
p=Path(__file__).resolve().parent
for name,h in json.loads((p/'checksums.json').read_text()).items():
    assert hashlib.sha256((p/name).read_bytes()).hexdigest()==h,name
for name in ['kernel.jl','fixtures.jl','tests.sh']:
    assert hashlib.sha256((p/name).read_bytes()).hexdigest()==json.loads((p/'screen-checksums.json').read_text())[name]
subprocess.run([sys.executable,'-B',p/'run.py','all','--verify'],check=True)
subprocess.run([sys.executable,'-B',p/'analyze.py','--verify'],check=True)
print('Verified candidate, five reports, trajectories, settings and both reversed pairs.')
# Cross-check differences directly from the raw window sums in nanoseconds.
import tomllib, math
r=p/'results'
s=json.loads((r/'summary.json').read_text())
for i,key in ((1,'first'),(2,'second')):
    rr,cc=[tomllib.loads((r/f'medium-{arm}-{i}.toml').read_text()) for arm in ('reference','reuse8')]
    assert rr['primal_sha256']==cc['primal_sha256'] and rr['objective_bits']==cc['objective_bits']
    def windows(d):
        t=d['perm_time']
        return [(a,b,b-a) for a,b in zip(t['permutation_windows_ns'],t['paired_windows_ns'],strict=True)]
    diff=[tuple(v-u for u,v in zip(a,b,strict=True)) for a,b in zip(windows(rr),windows(cc),strict=True)]
    for j,(w,total) in enumerate([('perm_windows','permutation'),('pair_windows','paired'),('other_windows','other_paired')]):
        for n,t in enumerate(diff):
            assert math.isclose(t[j]/1e9,s[w][i-1][n]['change'],abs_tol=1e-10)
        assert math.isclose(sum(t[j] for t in diff)/1e9,s[total][key]['change'],abs_tol=1e-10)
    residual=cc['seconds']-rr['seconds']-sum(t[1] for t in diff)/1e9
    assert math.isclose(residual,s['outside'][key]['change'],abs_tol=1e-10)
    print(key,'faster permutation windows',sum(t[0]<0 for t in diff),
          'slower remainder of paired FTRAN',sum(t[2]>0 for t in diff))
    assert rr['pivots']==cc['pivots'] and cc['pivots']['events']==172925
    assert rr['perm_time']['reused_windows']==[0]*8
    assert cc['perm_time']['reused_windows']==[24000]*7+[4891]
    assert rr['perm_time']['applied']==cc['perm_time']['applied']==172891
    assert rr['refactorizations']==cc['refactorizations']==744
    for doc in (rr,cc):
        assert doc['fill_feasibility_trace']['records']==2883
    assert math.isclose(s['solution'][key]['change'],cc['seconds']-rr['seconds'],abs_tol=1e-10)
    print(key,'faster paired windows',sum(t[1]<0 for t in diff))
print('All pivots, reuse counts and complete solve times verified.')
