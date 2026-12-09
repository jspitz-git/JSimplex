from pathlib import Path
import os,subprocess,time,json,traceback
import harness as h
def main():
 hs=h.acquire();fds=tuple(x.fileno() for x in hs);assert len(hs)==168;h.verify()
 queue=[('ownership','ownership-unit.jl','arrays'),('integration','integration-unit.jl','arrays'),('replay-wrapper','replay.jl','wrapper'),('replay-arrays','replay.jl','arrays')]
 for name,script,version in queue:
  p=h.R/(name+'.toml');started=p.with_suffix('.started.json');assert not p.exists() and not started.exists()
  flags=h.flags('candidate',False);flags.update(FT_L_PROOF_VERSION=version,FT_ADAPT_AUDIT='1',FT_ADAPT_WORK='1')
  cmd=['julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(h.S/'snapshot'),str(h.S/'reproduce'/script),str(p)]
  h.save(started,{'at':h.stamp(),'command':cmd,'flags':flags,'inherited_locks':len(hs)})
  start=time.monotonic_ns()
  with p.with_suffix('.log').open('x') as log:
   c=subprocess.Popen(cmd,env={**os.environ,**flags},stdout=log,stderr=subprocess.STDOUT,pass_fds=fds,cwd=h.ROOT)
   while c.poll() is None:
    h.save(h.R/'status.json',{'state':'validating','job':name,'updated':h.stamp(),'elapsed_seconds':(time.monotonic_ns()-start)/1e9});time.sleep(10)
  h.save(p.with_suffix('.process.json'),{'returncode':c.returncode,'start_monotonic_ns':start,'end_monotonic_ns':time.monotonic_ns(),'at':h.stamp()})
  assert c.returncode==0 and h.read(p)['passed'],'Preserve/no retry; diagnose before fix'
 h.save(h.R/'unit-queue-completed.json',{'passed':True,'jobs':4,'at':h.stamp()})
if __name__=='__main__':
 try:main()
 except Exception as e:h.save(h.R/'status.json',{'state':'failed','error':str(e),'traceback':traceback.format_exc(),'updated':h.stamp()});raise
