from pathlib import Path
import fcntl,subprocess,os,sys,json
S=Path(__file__).resolve().parents[1];ROOT=S.parents[1];handles=[]
for p in sorted((ROOT/'diagnostics').glob('**/suite.lock')):
 h=p.open('a+');fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB);handles.append(h)
script,label=sys.argv[1:];env={**os.environ,'OPENBLAS_NUM_THREADS':'1','JULIA_NUM_THREADS':'1','FT_ROW_CANDIDATE':'1','FT_ROW_ALLOC':'1','FT_ROW_ORACLE':'0','FT_AUDIT_WORK':'0','FT_ORDER_UNBOX':'1','FT_PAIR_AUDIT':'1'}
with (S/'results'/(label+'.log')).open('w') as log:
 p=subprocess.run(['julia','--startup-file=no','--compiled-modules=existing','-O1','-g1','--project='+str(S/'snapshot'),str(S/'reproduce'/script)],stdout=log,stderr=subprocess.STDOUT,env=env,pass_fds=tuple(h.fileno() for h in handles))
print('exit',p.returncode);print((S/'results'/(label+'.log')).read_text()[-4000:])
