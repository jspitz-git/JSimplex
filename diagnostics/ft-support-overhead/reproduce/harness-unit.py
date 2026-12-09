import unittest,importlib.util,copy
from pathlib import Path
p=Path(__file__).with_name('run.py');spec=importlib.util.spec_from_file_location('run_full',p);r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r)
def fixture(arm='candidate'):
 d=r.read(r.PRIOR/'results/runtime-candidate-audit.toml');d=copy.deepcopy(d);d['variant']=arm;d['kernel_lineage']='kernel';d['implementation']='sparse-BTRAN-support-overhead-optimization'
 d['sparse_route']={'enabled':True,'version':arm,'source_checks':{'prepared_lower_copy_inverse':True} if arm=='candidate' else {},'work_instrumented':True,'counts':{'upper_sparse':10,'lower_sparse':10} if arm=='candidate' else {'native_upper_terms':100}}
 d['unit_btran_oracle']={'checked':10,'samples':[{'holds_current_lower':True,'column_capacity_within_current_bound':True} for _ in range(2*d['refactorizations']+1)],'max_one_context_owned_bytes':1000 if arm=='candidate' else 0}
 return d
class Gates(unittest.TestCase):
 def test_accept_roles(self):
  for arm in ('reference','candidate'):r.valid(fixture(arm))
 def test_route_wrong_arm(self):
  d=fixture('reference');d['sparse_route']['version']='candidate'
  with self.assertRaises(AssertionError):r.valid(d)
 def test_route_work_missing(self):
  d=fixture();d['sparse_route']['counts']={}
  with self.assertRaises(AssertionError):r.valid(d)
 def test_missing_oracle(self):
  d=fixture();d['unit_btran_oracle']['checked']=0
  with self.assertRaises(AssertionError):r.valid(d)
 def test_stale_lower(self):
  d=fixture();d['unit_btran_oracle']['samples'][0]['holds_current_lower']=False
  with self.assertRaises(AssertionError):r.valid(d)
 def test_excess_capacity(self):
  d=fixture();d['unit_btran_oracle']['samples'][0]['column_capacity_within_current_bound']=False
  with self.assertRaises(AssertionError):r.valid(d)
 def test_false_feasible(self):
  d=fixture();d['original_primal_feasible']=False
  with self.assertRaises(AssertionError):r.valid(d)
 def test_false_certificate(self):
  d=fixture();d['original_certificate_last']=False
  with self.assertRaises(AssertionError):r.valid(d)
 def test_nonfinite_time(self):
  d=fixture();d['seconds']=float('nan')
  with self.assertRaises(AssertionError):r.valid(d)
 def test_compile_recorded(self):
  d=fixture();d['compile_seconds']=1;r.valid(d)
 def test_reverse_order(self):
  q=r.jobs();self.assertEqual(len(q),9);self.assertTrue(all(x[2]=='audit' for x in q[:5]));self.assertEqual([x[1] for x in q[5:]],['reference','candidate','candidate','reference'])
 def test_flags(self):
  for arm in ('reference','candidate'):
   for audit in (False,True):
    f=r.role_flags(arm,audit);self.assertEqual(f['FT_SUPPORT_WORK'],str(int(audit)));self.assertEqual(f['FT_BTRAN_EXACT'],f['FT_BTRAN_SLIM']);self.assertEqual(f['FT_BTRAN_SLIM'],'1')
 def test_no_retry_of_interrupted_reference(self):
  self.assertNotIn('runtime-reference-audit',[x[0] for x in r.jobs()])
  self.assertEqual(r.sha(r.S/'reproduce/reference-route.jl'),r.sha(r.PRIOR/'reproduce/route.jl'))
 def test_kernel_exact(self):
  for p in (r.S/'kernel').glob('*.jl'):self.assertEqual(r.sha(p),r.sha(r.ROOT/'diagnostics/ft-support-routing/kernel'/p.name))
  self.assertEqual(r.sha(r.S/'reproduce/reference-route.jl'),r.sha(r.PRIOR/'reproduce/route.jl'))
if __name__=='__main__':unittest.main()
