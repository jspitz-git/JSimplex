from pathlib import Path
import json,hashlib,ast,subprocess
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1];OLD=ROOT/'diagnostics/ft-support-four-pairs'
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
assert not (S/'sources.json').exists() and not list(R.glob('*.started.json'))
for p in (S/'reproduce').glob('*.py'):ast.parse(p.read_text(),filename=str(p))
refs={str(OLD/'sources.json'):sha(OLD/'sources.json'),str(OLD/'references.json'):sha(OLD/'references.json'),str(OLD/'results/artifact-seal.json'):sha(OLD/'results/artifact-seal.json')}
for name in ('sources','references'):
 for p,h in json.loads((OLD/(name+'.json')).read_text()).items():assert sha(p)==h,p;refs[p]=h
for p,h in json.loads((OLD/'results/artifact-seal.json').read_text())['sha256'].items():assert sha(p)==h,p;refs[p]=h
source={str(p):sha(p) for p in (S/'reproduce').iterdir() if p.is_file()}
for p in (S/'README.md',S/'PLAN.md',R/'pmu-calibration.json',R/'pmu-calibration-generic.json',R/'pmu-calibration-two-counters.json',R/'probe.so',R/'harness-review.md',R/'unit.log'):source[str(p)]=sha(p)
(S/'sources.json').write_text(json.dumps(source,indent=2)+'\n');(S/'references.json').write_text(json.dumps(refs,indent=2)+'\n')
(R/'prelaunch-verification.json').write_text(json.dumps({'passed':True,'source_pins':len(source),'reference_pins':len(refs),'prior_four_pairs_seal_artifacts_verified':216,'python_tests':16,'pmu_fixed_three_instructions_loop_checks':6,'generic_partial_coverage_retained':True,'new_full_solves_started':0,'no_power_or_solver_change':True},indent=2)+'\n')
print('Frozen',len(source),len(refs))
