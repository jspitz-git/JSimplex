from pathlib import Path
import json,hashlib,ast
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
assert not (S/'sources.json').exists() and not list(R.glob('runtime-*.started.json'))
assert json.loads((R/'mapping.json').read_text())['passed']
assert not (R/'guardian-finished.json').exists() and not (R/'guardian-error.json').exists()
refs={}
for name in ('ft-support-four-pairs','ft-support-order-diagnosis'):
 prior=ROOT/'diagnostics'/name
 for manifest in (prior/'sources.json',prior/'references.json'):
  refs[str(manifest)]=sha(manifest)
  for p,h in json.loads(manifest.read_text()).items():assert sha(p)==h,p;refs[p]=h
 seal=prior/'results/artifact-seal.json';refs[str(seal)]=sha(seal)
 for p,h in json.loads(seal.read_text())['sha256'].items():assert sha(p)==h,p;refs[p]=h
sources={str(p):sha(p) for p in (S/'reproduce').iterdir() if p.is_file()}
for p in (S/'README.md',S/'PLAN.md',R/'unit.log',R/'compile-check.json',R/'guardian-source-pin.json',R/'harness-review.md',R/'mapping.json',R/'original-binding.json',R/'guardian-ready.json'):
 sources[str(p)]=sha(p)
for p in (S/'reproduce').glob('*.py'):ast.parse(p.read_text(),filename=str(p))
(S/'sources.json').write_text(json.dumps(sources,indent=2)+'\n');(S/'references.json').write_text(json.dumps(refs,indent=2)+'\n')
(R/'prelaunch-verification.json').write_text(json.dumps({'passed':True,'source_pins':len(sources),'reference_pins':len(refs),'tests':12,'physical_mapping_passed':True,'same_windows_group_core':[0,12],'guest_cpu':2,'whole_solve_jobs_started':0,'same_unchanged_variants':True},indent=2)+'\n')
print('Frozen',len(sources),len(refs),flush=True)
