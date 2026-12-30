from pathlib import Path
import runpy,sys,resource,subprocess,os,time
S=Path(__file__).resolve().parent
P=Path.cwd()/'diagnostics/ft-forward-reuse8-profile'
base=runpy.run_path(str(P/'run.py'))
sha,read,save,toml=(base[k] for k in ('sha','read','save','toml'))
def setup(i):
    _,ref,trace,meta=base['setup'](i)
    out=S/'results'/('medium.toml' if i else 'smoke.toml')
    meta['cmd'][9]=str(S/'replay.jl')
    meta['cmd'][-2]=str(out)
    meta['sources']={k:sha(S/k) for k in ('run.py','kernel.jl','replay.jl')}
    for k in ('pivots.jl','run.py','results/medium-forward.toml'):
        meta['pins'][str((P/k).relative_to(Path.cwd()))]=sha(P/k)
    return out,meta
def run(i):
    out,meta=setup(i)
    out.parent.mkdir(exist_ok=True)
    assert not out.exists() and not out.with_suffix('.started.json').exists()
    save(out.with_suffix('.started.json'),meta)
    start=time.time()
    env={k:v for k,v in os.environ.items() if not k.startswith('FT_')}|meta['settings']
    with out.with_suffix('.log').open('x') as log:
        proc=subprocess.run(meta['cmd'],env=env,stdout=log,stderr=subprocess.STDOUT)
    save(out.with_suffix('.process.json'),dict(returncode=proc.returncode,wall_seconds=time.time()-start))
    proc.check_returncode()
    assert setup(i)[1]==meta
    print(toml(out)['single_replay'])
if __name__=='__main__':run(int(sys.argv[1]))
