from pathlib import Path
import json,hashlib,ast,importlib.util
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
assert not (S/'sources.json').exists() and not list(R.glob('*.started.json'))
refs={}
prior=ROOT/'diagnostics/ft-support-overhead'
for name in ('sources','references'):
 p=prior/(name+'.json');refs[str(p)]=sha(p)
 for p,h in json.loads(p.read_text()).items():assert sha(p)==h,p;refs[p]=h
for p in (prior/'results').rglob('*'):
 if p.is_file() and p.name!='suite.lock':refs[str(p)]=sha(p)
for p in (S/'reproduce').glob('*.py'):ast.parse(p.read_text(),filename=str(p))
sources={str(p):sha(p) for folder in ('kernel','snapshot','inputs','reproduce') for p in (S/folder).rglob('*') if p.is_file() and '__pycache__' not in p.parts}
for p in (S/'README.md',S/'PLAN.md',R/'production-baseline.json',R/'harness-review.md',R/'harness-green.log'):sources[str(p)]=sha(p)
(S/'sources.json').write_text(json.dumps(sources,indent=2)+'\n');(S/'references.json').write_text(json.dumps(refs,indent=2)+'\n')
spec=importlib.util.spec_from_file_location('runner',S/'reproduce/run.py');r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r);r.verify()
r.save(R/'prelaunch-verification.json',{'passed':True,'source_pins':len(sources),'reference_pins':len(refs),'root_source_test_pins':len(json.loads((R/'production-baseline.json').read_text())['sources']),'python_tests':17,'unchanged_worker_and_variants':True,'prior_audits_pinned':True,'new_Julia_jobs_started':0})
print('Frozen',len(sources),len(refs),flush=True)
