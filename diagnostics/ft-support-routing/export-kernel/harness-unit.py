import copy,importlib.util,unittest
from pathlib import Path
p=Path(__file__).with_name('run.py');spec=importlib.util.spec_from_file_location('pair_run',p);r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r)
def fixture():
 d=r.read(r.PRIOR/'runtime-candidate-audit.toml')
 d['paired_ftran']={'enabled':True,'oracle':True,'counts':{'pairs_computed':3,'pairs_consumed':2,'oracle_equal':2},'samples':[]}
 d['pair_source_checks']={'iteration_inverse':True,'dse_inverse':True}
 return d
class Acceptance(unittest.TestCase):
 def test_actual_prior_fixture(self):r.valid(fixture())
 def test_false_original_feasibility(self):
  d=fixture();d['original_primal_feasible']=False
  with self.assertRaises(AssertionError):r.valid(d)
 def test_missing_certificate(self):
  d=fixture();d['original_certificate_last']=False
  with self.assertRaises(AssertionError):r.valid(d)
 def test_unobserved_consumed_pair(self):
  d=fixture();d['paired_ftran']['counts']['oracle_equal']=1
  with self.assertRaises(AssertionError):r.valid(d)
 def test_no_coverage(self):
  d=fixture();d['paired_ftran']['counts']['pairs_consumed']=0
  with self.assertRaises(AssertionError):r.valid(d)
 def test_nonfinite_time(self):
  d=fixture();d['seconds']=float('nan')
  with self.assertRaises(AssertionError):r.valid(d)
 def test_compile_included_not_excluded(self):
  d=fixture();d['compile_seconds']=12;r.valid(d)
 def test_reverse_order_and_replay_before_plain(self):
  q=r.jobs();plain=[x[2][0] for x in q if '-plain-' in x[0]]
  self.assertEqual(plain,['reference','candidate','candidate','reference'])
  self.assertLess([x[0] for x in q].index('replay'),next(i for i,x in enumerate(q) if '-plain-' in x[0]))
if __name__=='__main__':unittest.main()
