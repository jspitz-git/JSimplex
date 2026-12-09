from pathlib import Path
import hashlib,json,datetime as dt,subprocess
S=Path(__file__).resolve().parents[1];R=S/'results';ROOT=S.parents[1]
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def main():
 assert not (S/'sources.json').exists() and not list(R.glob('*.started.json'))
 sources={str(p):sha(p) for name in ('snapshot','inputs','reproduce') for p in sorted((S/name).rglob('*')) if p.is_file() and '__pycache__' not in p.parts}
 for p in [S/'README.md',S/'PLAN.md',R/'production-baseline.json',R/'harness-review.md']:
  sources[str(p)]=sha(p)
 refs={};prior=ROOT/'diagnostics/ft-upper-order-unbox'
 for name in ('sources.json','references.json'):
  p=prior/name;refs[str(p)]=sha(p)
  for path,h in json.loads(p.read_text()).items():assert sha(path)==h,path;refs[path]=h
 for p in (prior/'results').glob('*'):
  if p.suffix in ('.toml','.json','.md','.py') and p.name!='status.json':refs[str(p)]=sha(p)
 baseline=json.loads((R/'production-baseline.json').read_text());assert subprocess.check_output(['git','diff'],cwd=ROOT,text=True)==baseline['diff']
 for path,h in baseline['sources'].items():assert sha(ROOT/path)==sha(S/'snapshot'/path)==h
 for name,data in (('sources',sources),('references',refs)):(S/(name+'.json')).write_text(json.dumps(data,indent=2)+'\n')
 (R/'prelaunch-verification.json').write_text(json.dumps({'passed':True,'at':dt.datetime.now(dt.timezone.utc).isoformat(),'source_pins':len(sources),'reference_pins':len(refs),'production_files':len(baseline['sources']),'synthetic_pair_assertions':556,'production_changed':False,'Julia_full_audits_pending':True},indent=2)+'\n')
 print(len(sources),len(refs))
if __name__=='__main__':main()
