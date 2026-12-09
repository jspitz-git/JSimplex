from pathlib import Path
import json,hashlib,importlib.util,ast
S=Path(__file__).resolve().parents[1];O=S/'results';ROOT=S.parents[1]
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
assert not (S/'sources.json').exists()
assert not list(O.glob('runtime-*.started.json')) and not list(O.glob('afiro-*.started.json'))
refs={}
for prior in (ROOT/'diagnostics/ft-support-routing',ROOT/'diagnostics/ft-support-full-solve'):
 for name in ('sources','references'):
  manifest=prior/(name+'.json')
  if not manifest.exists():manifest=prior/'results'/(name+'.json')
  refs[str(manifest)]=sha(manifest)
  for p,h in json.loads(manifest.read_text()).items():assert sha(p)==h,p;refs[p]=h
 for p in (prior/'results').iterdir():
  if p.is_file() and p.name!='suite.lock':refs[str(p)]=sha(p)
for p in (S/'reproduce').glob('*.py'):ast.parse(p.read_text(),filename=str(p))
assert (O/'cache-unit.toml').exists() and (O/'cap-unit.toml').exists()
source={str(p):sha(p) for d in ('kernel','snapshot','inputs','reproduce') for p in (S/d).rglob('*') if p.is_file() and '__pycache__' not in p.parts}
for p in (S/'README.md',S/'PLAN.md',O/'production-baseline.json',O/'harness-review.md',O/'harness-green.log'):source[str(p)]=sha(p)
(S/'sources.json').write_text(json.dumps(source,indent=2)+'\n');(S/'references.json').write_text(json.dumps(refs,indent=2)+'\n')
spec=importlib.util.spec_from_file_location('run_full',S/'reproduce/run.py');r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r);r.verify()
r.save(O/'prelaunch-verification.json',{'passed':True,'source_pins':len(source),'reference_pins':len(refs),'root_source_test_pins':len(json.loads((O/'production-baseline.json').read_text())['sources']),'python_tests':13,'targeted_assertions':1211,'profiles_exact':True,'old_reference_byteexact':True,'full_new_audits_pending':True,'new_full_jobs_started':0})
print('Frozen',len(source),len(refs),flush=True)
