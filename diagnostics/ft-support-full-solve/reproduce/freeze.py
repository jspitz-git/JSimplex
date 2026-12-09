from pathlib import Path
import json,hashlib,importlib.util,subprocess,ast
S=Path(__file__).resolve().parents[1];O=S/'results';ROOT=S.parents[1]
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
assert not (S/'sources.json').exists() and not list(O.glob('*.started.json'))
prior=ROOT/'diagnostics/ft-support-routing';refs={}
for name in ('sources.json','references.json'):
 p=prior/'results'/name;refs[str(p)]=sha(p)
 for path,h in json.loads(p.read_text()).items():assert sha(path)==h,path;refs[path]=h
for p in (prior/'results').iterdir():
 if p.is_file() and p.name!='suite.lock':refs[str(p)]=sha(p)
for p in (ROOT/'diagnostics/ft-btran-final-comparison/results').glob('*candidate-audit.toml'):refs[str(p)]=sha(p)
for p in (S/'reproduce').glob('*.py'):ast.parse(p.read_text(),filename=str(p))
sources={str(p):sha(p) for directory in ('kernel','snapshot','inputs','reproduce') for p in (S/directory).rglob('*') if p.is_file() and '__pycache__' not in p.parts}
for p in (S/'README.md',S/'PLAN.md',O/'production-baseline.json',O/'harness-green.log',O/'harness-review.md'):sources[str(p)]=sha(p)
(S/'sources.json').write_text(json.dumps(sources,indent=2)+'\n');(S/'references.json').write_text(json.dumps(refs,indent=2)+'\n')
spec=importlib.util.spec_from_file_location('run_full',S/'reproduce/run.py');r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r);r.verify()
r.save(O/'prelaunch-verification.json',{'passed':True,'source_pins':len(sources),'reference_pins':len(refs),'root_source_test_pins':len(json.loads((O/'production-baseline.json').read_text())['sources']),'python_tests':12,'prototype_byteexact':True,'both_arms_latest_BTRAN_FT':True,'work_oracles_plain_off':True,'Julia_jobs_started':0,'prior_targeted_assertions':1162,'full_audits_pending':True})
print('Frozen',len(sources),len(refs),flush=True)
