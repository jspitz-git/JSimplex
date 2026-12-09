from pathlib import Path
import subprocess,os,sys
S=Path(__file__).resolve().parents[1]
flags=dict(JULIA_NUM_THREADS='1',OPENBLAS_NUM_THREADS='1',FT_ROW_CANDIDATE='1',FT_ROW_ALLOC='1',FT_ORDER_UNBOX='1',FT_ROW_ORACLE='0',FT_AUDIT_WORK='0',FT_PAIR='1',FT_PAIR_AUDIT='0',FT_PAIR_CAPTURE='0')
cmd=[sys.executable,str(S/'reproduce/locked.py'),'export','julia','--startup-file=no','--compiled-modules=existing','-O1','-g0','--project='+str(S/'export-snapshot'),str(S/'reproduce/export.jl')]
sys.exit(subprocess.call(cmd,env={**os.environ,**flags}))
