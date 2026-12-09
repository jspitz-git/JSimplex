"""Exclusive diagnostic child; does not launch a solve by itself."""
from pathlib import Path
import fcntl,importlib.util,os,subprocess,sys
S=Path(__file__).resolve().parents[1];ROOT=S.parents[1]
sp=importlib.util.spec_from_file_location('flags',ROOT/'diagnostics/ft-support-four-pairs/reproduce/acceptance-base.py');m=importlib.util.module_from_spec(sp);sp.loader.exec_module(m)
handles=[]
for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
 h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);handles.append(h)
flags=m.role_flags('candidate',False);flags.update(FT_ADAPT_WORK=os.environ.get('FT_ADAPT_WORK','1'),FT_SUPPORT_WORK='0',OMP_NUM_THREADS='1')
cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(S/'snapshot'),*sys.argv[1:]]
print('Inherited locks',len(handles),flush=True)
sys.exit(subprocess.run(cmd,cwd=ROOT,env={**os.environ,**flags},pass_fds=tuple(h.fileno() for h in handles)).returncode)
