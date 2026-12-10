import json
import os
from pathlib import Path
import subprocess
import sys

root = Path.cwd()
suite = Path(__file__).resolve().parent
outdir = Path(os.environ.get('FT_SCREEN_RESULTS', suite / 'results')).resolve()
outdir.mkdir(parents=True, exist_ok=True)
raw = json.loads((root / 'diagnostics/ft-upper-fresh-refresh/results/medium-fused-1.started.json').read_text())
old = '/home/jspitz/JSimplex.jl/'

def relocated(text):
    return text.replace(old, str(root) + '/')

worker = suite / 'worker.jl'
mode, limit, label = sys.argv[1:4]
report = outdir / f'{label}.toml'
env = {k:v for k,v in os.environ.items() if not k.startswith('FT_')}
env.update({k:relocated(v) for k,v in raw['environment'].items()})
for key in ('FT_INDEX_FULL_ARM', 'FT_SUPPORT_REFRESH_ARM', 'FT_FRESH_REFRESH_ARM'):
    del env[key]
env.update(FT_PREP_SCREEN=mode, FT_PREP_LIMIT=limit)
cmd = [relocated(s) for s in raw['cmd']]
cmd[6], cmd[-2] = str(worker), str(report)
if report.exists() or report.with_suffix('.toml.trajectory.tsv').exists():
    sys.exit(f'{report} already exists')
cmd = ['taskset', '-c', '2', *cmd]
(outdir / f'{label}.command.json').write_text(json.dumps({'cmd':cmd, 'environment':{k:v for k,v in env.items() if k.startswith(('FT_', 'JULIA_', 'OPENBLAS_', 'OMP_'))}}, indent=2))
subprocess.run(cmd, env=env, check=True)
