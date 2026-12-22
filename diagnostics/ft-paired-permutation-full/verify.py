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
