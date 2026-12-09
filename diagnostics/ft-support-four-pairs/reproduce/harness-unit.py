"""No Julia solves: acceptance negatives, exact queue, marker and FD contracts."""
import copy, importlib.util, json, os, subprocess, sys, tempfile, unittest
from pathlib import Path
spec=importlib.util.spec_from_file_location('runner',Path(__file__).with_name('run.py'))
r=importlib.util.module_from_spec(spec); spec.loader.exec_module(r)
class Harness(unittest.TestCase):
 def fixture(self,arm='candidate'):
  return r.read(r.PRIOR/'results'/f'runtime-{arm}-plain-repeat1.toml')
 def rejected(self,change):
  d=copy.deepcopy(self.fixture()); change(d)
  with self.assertRaises((AssertionError,KeyError)): r.valid(d)
 def test_existing_good_reports(self):
  for arm in r.AUDITS:
   for rep in range(1,5):
    d=self.fixture(arm);d['repeat']=rep;r.valid(d)
 def test_order(self):
  self.assertEqual([(a,n) for _,a,n in r.jobs()],[(a,n) for n,arms in [(1,'RC'),(2,'CR'),(3,'RC'),(4,'CR')] for a in [('reference' if a=='R' else 'candidate') for a in arms]])
  self.assertEqual(len({n for n,_,_ in r.jobs()}),8)
 def test_false_feasibility(self): self.rejected(lambda d:d.update(original_primal_feasible=False))
 def test_false_certificate(self): self.rejected(lambda d:d.update(original_certificate_last=False))
 def test_zero_cert_calls(self): self.rejected(lambda d:d.update(original_certificate_true_calls=0))
 def test_nonoptimal(self): self.rejected(lambda d:d.update(status='NUMERICAL_ERROR'))
 def test_fallback(self): self.rejected(lambda d:d.update(backend_fallbacks=1))
 def test_wrong_repeat(self): self.rejected(lambda d:d.update(repeat=5))
 def test_instrumented(self): self.rejected(lambda d:d['sparse_route'].update(work_instrumented=True))
 def test_wrong_version(self): self.rejected(lambda d:d['sparse_route'].update(version='reference'))
 def test_resource_invalid(self):
  for value in (float('nan'),float('inf'),-1):self.rejected(lambda d:d.update(seconds=value))
 def test_compilation_included(self):
  d=self.fixture();d['compile_seconds']=3.;r.valid(d)
 def test_recompilation_invalid(self):
  for value in (float('nan'),float('inf'),-1):self.rejected(lambda d:d.update(recompile_seconds=value))
 def test_symmetric_plain_flags(self):
  self.assertEqual(r.role_flags('reference'),r.role_flags('candidate'))
  self.assertEqual(r.role_flags('reference')['FT_SUPPORT_WORK'],'0')
  for k in ('FT_ROW_ORACLE','FT_AUDIT_WORK','FT_PAIR_AUDIT','FT_SPIKE_AUDIT','FT_BTRAN_ROW_CERT'):self.assertEqual(r.role_flags('reference')[k],'0')
 def test_no_retry(self):
  with tempfile.TemporaryDirectory() as name:
   s=Path(name)/'started';p=Path(name)/'process';r.assert_fresh(s,p)
   s.touch()
   with self.assertRaises(AssertionError):r.assert_fresh(s,p)
   s.unlink();p.touch()
   with self.assertRaises(AssertionError):r.assert_fresh(s,p)
 def test_fd_inheritance(self):
  with tempfile.TemporaryFile() as f:
   code='import os,sys;os.fstat(int(sys.argv[1]))'
   proc=subprocess.run([sys.executable,'-c',code,str(f.fileno())],pass_fds=(f.fileno(),),capture_output=True)
   self.assertEqual(proc.returncode,0,proc.stderr)
 def test_owned_kernel_identity(self):
  for folder in ('kernel','snapshot','inputs'):
   for p in (r.S/folder).rglob('*'):
    if p.is_file():self.assertEqual(r.sha(p),r.sha(r.PRIOR/folder/p.relative_to(r.S/folder)))
  for name in ('route.jl','reference-route.jl','worker.jl','acceptance-base.py'):
   self.assertEqual(r.sha(r.S/'reproduce'/name),r.sha(r.PRIOR/'reproduce'/name))
if __name__=='__main__':unittest.main(verbosity=2)
