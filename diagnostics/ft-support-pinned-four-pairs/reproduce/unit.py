import copy,importlib.util,unittest
from pathlib import Path
sp=importlib.util.spec_from_file_location('runner',Path(__file__).with_name('run.py'));r=importlib.util.module_from_spec(sp);sp.loader.exec_module(r)
class Harness(unittest.TestCase):
 def setUp(self):r.ready={'vm_process':123}
 def test_order(self):self.assertEqual([(a,n) for _,a,n in r.old.jobs()],[('reference',1),('candidate',1),('candidate',2),('reference',2),('reference',3),('candidate',3),('candidate',4),('reference',4)])
 def test_unique_mapping(self):
  a={'times':[{'Thread':1,'Creation':10,'Kernel100ns':0,'User100ns':0},{'Thread':2,'Creation':20,'Kernel100ns':0,'User100ns':0}]};b=copy.deepcopy(a);b['times'][0]['User100ns']=40_000_000
  self.assertEqual(r.dominant(a,b,4)[0]['thread'],1)
 def test_ambiguous_mapping_rejected(self):
  a={'times':[{'Thread':1,'Creation':10,'Kernel100ns':0,'User100ns':0},{'Thread':2,'Creation':20,'Kernel100ns':0,'User100ns':0}]};b=copy.deepcopy(a)
  for x in b['times']:x['User100ns']=20_000_000
  with self.assertRaises(AssertionError):r.dominant(a,b,4)
 def test_thread_reuse_rejected(self):
  a={'times':[{'Thread':1,'Creation':10,'Kernel100ns':0,'User100ns':0}]};b=copy.deepcopy(a);b['times'][0]['Creation']=20
  with self.assertRaises(AssertionError):r.dominant(a,b,4)
 def binding(self):return {'Passed':True,'Alive':True,'Process':123,'Group':0,'Mask':4096}
 def test_windows_binding(self):r.good_binding(self.binding())
 def test_wrong_core_rejected(self):
  b=self.binding();b['Mask']=8192
  with self.assertRaises(AssertionError):r.good_binding(b)
 def test_foreign_process_rejected(self):
  b=self.binding();b['Process']=124
  with self.assertRaises(AssertionError):r.good_binding(b)
 def trace(self):return {'ConsumerAlive':True,'ProcessTraceResult':0,'DecodeErrors':0,'EventsLost':0,'RealTimeBuffersLost':0,'Target':5,'TargetOffCoreSwitches':0}
 def test_windows_trace(self):r.good_trace(self.trace())
 def test_dead_consumer_rejected(self):
  t=self.trace();t['ConsumerAlive']=False
  with self.assertRaises(AssertionError):r.good_trace(t)
 def test_off_core_rejected(self):
  t=self.trace();t['TargetOffCoreSwitches']=1
  with self.assertRaises(AssertionError):r.good_trace(t)
 def test_dropped_trace_rejected(self):
  t=self.trace();t['EventsLost']=1
  with self.assertRaises(AssertionError):r.good_trace(t)
 def test_numerical_gate(self):
  d=r.old.read(r.OLD/'results/runtime-reference-plain-repeat1.toml');d['original_primal_feasible']=False
  with self.assertRaises(AssertionError):r.old.valid(d)
if __name__=='__main__':unittest.main(verbosity=2)
