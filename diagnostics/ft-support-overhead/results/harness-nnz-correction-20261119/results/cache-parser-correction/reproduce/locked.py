import pathlib,sys,os,contextlib,fcntl,subprocess,time,json,hashlib
S=pathlib.Path(__file__).resolve().parents[1];R=S.parents[1];O=S/'results'
label=sys.argv[1];cmd=sys.argv[2:]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def write(p,d):
 t=p.with_suffix(p.suffix+'.tmp');t.write_text(json.dumps(d,indent=2)+'\n');t.replace(p)
assert not (O/(label+'.started.json')).exists(),'no automatic retry'
sources={str(p):sha(p) for directory in (R/'src',R/'test',S/'reproduce',S/'kernel',S/'snapshot',S/'export-kernel',S/'export-snapshot') for p in directory.rglob('*') if p.is_file()}
with contextlib.ExitStack() as st:
 hs=[]
 for p in sorted(R.glob('diagnostics/**/suite.lock')):
  f=st.enter_context(p.open('a+'));fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB);hs.append(f)
 start=time.time();write(O/(label+'.started.json'),dict(command=cmd,start=start,sources=sources))
 with (O/(label+'.log')).open('x') as log:
  p=subprocess.Popen(cmd,cwd=R,stdout=log,stderr=subprocess.STDOUT,pass_fds=tuple(f.fileno() for f in hs),env=dict(os.environ,JULIA_NUM_THREADS='1',OPENBLAS_NUM_THREADS='1',OMP_NUM_THREADS='1'))
  while p.poll() is None:
   write(O/'status.json',dict(state='preparation_running',job=label,updated=time.time(),elapsed=time.time()-start));time.sleep(2)
 changed=[p for p,h in sources.items() if sha(pathlib.Path(p))!=h]
 write(O/(label+'.process.json'),dict(exit=p.returncode,start=start,end=time.time(),locks=len(hs),changed_sources=changed))
 assert not changed
 print(label,'exit',p.returncode,flush=True);sys.exit(p.returncode)
