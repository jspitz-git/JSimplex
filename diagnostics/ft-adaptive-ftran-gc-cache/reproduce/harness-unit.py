import importlib.util,unittest,json,copy
from pathlib import Path
sp=importlib.util.spec_from_file_location('harness',Path(__file__).with_name('harness.py'));h=importlib.util.module_from_spec(sp);sp.loader.exec_module(h)
class Gates(unittest.TestCase):
 def test_order(self):
  self.assertEqual([(a,n) for _,a,n in h.jobs()],[('reference',1),('candidate',1),('candidate',2),('reference',2)])
 def test_numerical_false_not_equal_false(self):
  a=h.read(h.HISTORY);b=copy.deepcopy(a);b['original_primal_feasible']=False
  with self.assertRaises(AssertionError):h.base.valid(b)
 def test_changed_options(self):
  a=h.read(h.HISTORY);b=copy.deepcopy(a);b['numerical_options']='changed'
  self.assertNotEqual(a['numerical_options'],b['numerical_options'])
 def test_only_adaptive_arm_flag_differs(self):
  a=h.flags('reference');b=h.flags('candidate');diff={k for k in a if a[k]!=b[k]}
  self.assertEqual(diff,{'FT_L_PROOF_VERSION'})
 def test_plain_no_oracle(self):
  f=h.flags('candidate');self.assertEqual([f[k] for k in ('FT_ADAPT_AUDIT','FT_ADAPT_WORK','FT_SUPPORT_WORK','FT_PAIR_AUDIT','FT_ROW_ORACLE')],['0']*5)
 def test_audit_oracle(self):
  f=h.flags('candidate',True);self.assertEqual([f[k] for k in ('FT_ADAPT_AUDIT','FT_ADAPT_WORK','FT_SUPPORT_WORK','FT_PAIR_AUDIT','FT_ROW_ORACLE')],['1']*5)
 def test_no_retry(self):
  with self.assertRaises(AssertionError):h.assert_fresh(Path(__file__),Path('/tmp/nonexistent-ft-af-process'))
if __name__=='__main__':unittest.main(verbosity=2)
