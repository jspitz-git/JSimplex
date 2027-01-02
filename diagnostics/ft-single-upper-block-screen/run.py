from pathlib import Path
import runpy,sys,resource,subprocess,os,time
S=Path(__file__).resolve().parent
ROOT=Path.cwd()
P=ROOT/'diagnostics/ft-single-upper-tail-full'
a=runpy.run_path(str(ROOT/'diagnostics/ft-single-upper-tail-integrated/reproduce/audit.py'))
sha,read,save,toml,pin=(a[k] for k in ('sha','read','save','toml','pinned_path'))
def setup(i):
    head=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
    assert head=='4062e89d050f699fe4f028d5ddeb3f4787cbd951'
    subprocess.run(['git','diff','--exit-code','HEAD','--'],check=True)
    path=ROOT/'diagnostics/current-direct-ft.json'
    m=read(path)
    pins={str(path.relative_to(ROOT)):sha(path)}
    for entry in [m['entrypoint'],m['medium_entrypoint'],*m['candidate_definition'],*m['source_manifests'].values(),
                  m['evidence']['medium_certificate'],m['evidence']['medium_pivot_trace']]:
        pin(entry)
        pins[entry['path']]=entry['sha256']
    for entry in m['source_manifests'].values():
        for k,v in read(pin(entry)).items():
            assert sha(ROOT/k)==v,k
            pins[k]=v
    ref=pin(m['evidence']['medium_certificate'])
    assert ref==P/'results/span16x4-2.toml'
    record=read(ref.with_suffix('.started.json'))
    out=S/'results'/('medium.toml' if i else 'smoke.toml')
    old=str(Path(record['cmd'][8].split('=',1)[1]).parents[2])+'/'
    fix=lambda v:v.replace(old,str(ROOT)+'/')
    cmd=list(map(fix,record['cmd']))
    settings={k:fix(v) for k,v in record['settings'].items()}
    assert settings.pop('FT_SINGLE_SPAN16X4')=='1'
    assert settings['FT_REFACTOR_INTERVAL']=='240' and settings['FT_BTRAN_MONITOR_MODE']=='refactor'
    assert settings['FT_FORWARD_PROFILE_LIMIT']=='0'
    settings['FT_FORWARD_PROFILE_LIMIT']='0' if i else '960'
    model=Path(settings['FT_MODEL_PATH'])
    key=str(model.relative_to(ROOT))
    assert sha(model)==record['pins'][key]
    pins[key]=record['pins'][key]
    assert cmd[1:3]==['-c','2'] and cmd[10:13]==['candidate','plain','medium']
    cmd[9]=str(S/'replay.jl')
    cmd[-2]=str(out)
    sources={k:sha(S/k) for k in ('run.py','kernel.jl','replay.jl')}
    return out,dict(head=head,cmd=cmd,settings=settings,sources=sources,pins=pins)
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
