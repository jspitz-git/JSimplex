from pathlib import Path
import ast,hashlib,json,importlib.util
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
assert not (S/'sources.json').exists()
sources={str(p.resolve()):sha(p) for name in ('reproduce','kernel','snapshot','inputs') for p in (S/name).rglob('*') if p.is_file() and '__pycache__' not in p.parts}
for n in ('README.md','PLAN.md'):sources[str((S/n).resolve())]=sha(S/n)
refs={}
for name in ('ft-support-four-pairs','ft-support-overhead','ft-support-pinned-four-pairs','ft-adaptive-ftran'):
 prior=ROOT/'diagnostics'/name
 for manifest in (prior/'sources.json',prior/'references.json'):
  refs[str(manifest)]=sha(manifest)
  for p,h in json.loads(manifest.read_text()).items():assert sha(p)==h,p;refs[p]=h
for p in (ROOT/'diagnostics/ft-support-routing/results').glob('canonical-*.bin'):refs[str(p)]=sha(p)
for n in ('export.toml','sources.json','references.json','measurement-sources.json','final-verification.json'):
 p=ROOT/'diagnostics/ft-support-routing/results'/n;refs[str(p)]=sha(p)
for p in (S/'reproduce').glob('*.py'):ast.parse(p.read_text(),filename=str(p))
pin={key:sha(S/'reproduce'/file) for key,file in [('cs_sha256','HostPin.cs'),('ps_sha256','guardian.ps1'),('probe_sha256','lock-probe.py'),('owner_sha256','run.py'),('pulse_sha256','pulse.py')]}
(R/'guardian-source-pin.json').write_text(json.dumps(pin,indent=2)+'\n')
sources[str((R/'guardian-source-pin.json').resolve())]=sha(R/'guardian-source-pin.json')
(S/'sources.json').write_text(json.dumps(sources,indent=2)+'\n');(S/'references.json').write_text(json.dumps(refs,indent=2)+'\n')
print('Frozen source/reference',len(sources),len(refs))
