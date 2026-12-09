import copy,datetime as dt,importlib.util,json,os,runpy,unittest
from unittest.mock import patch
from pathlib import Path
from telemetry import procstat,PMU
spec=importlib.util.spec_from_file_location('runner',Path(__file__).with_name('run.py'));r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r)
class Checks(unittest.TestCase):
 def host(self,second):
  ts=dt.datetime.fromtimestamp(second,dt.timezone.utc).isoformat()
  return {'kind':'sample','at':ts,'end':ts,'cpu':[{'ProcessorFrequency':4000}]*18,'processes':[{'Name':'test'}],'memory':{'AvailableMBytes':10000},'power':{'PowerStatusAvailable':True}}
 def test_procstat(self):
  a=procstat(Path('/proc/self/stat').read_text());self.assertGreater(a['threads'],0);self.assertGreaterEqual(a['processor'],0);self.assertGreater(a['rss_pages'],0)
 def test_procstat_parentheses(self):
  a=Path('/proc/self/stat').read_text();b=a[:a.index('(')]+'(a b) c)'+a[a.rindex(')')+1:];self.assertEqual(procstat(a),procstat(b))
 def test_pmu_domains(self):
  p=PMU(0)
  try:self.assertFalse(p.errors);self.assertEqual(len(p.fds),8);self.assertEqual(len(p.pmus),2);self.assertTrue(all('time_running_ns' in v for v in p.read().values()))
  finally:p.close()
 def test_calibration(self):
  a=json.loads((r.R/'pmu-calibration.json').read_text());self.assertEqual(len(a),6);self.assertTrue(all(v['retired_instruction_calibration_passed'] for v in a));self.assertEqual(set(x['cpu'] for x in a),{2,6,10,12})
 def test_reference_fixture(self):
  d=r.old.read(r.OLD/'results/runtime-reference-plain-repeat1.toml');r.old.valid(d);self.assertTrue(all(d[k]==r.old.read(r.old.AUDITS['reference'])[k] for k in r.old.FINAL))
 def test_false_original_feasible(self):
  d=r.old.read(r.OLD/'results/runtime-reference-plain-repeat1.toml');d['original_primal_feasible']=False
  with self.assertRaises(AssertionError):r.old.valid(d)
 def test_false_certificate(self):
  d=r.old.read(r.OLD/'results/runtime-reference-plain-repeat1.toml');d['original_certificate_last']=False
  with self.assertRaises(AssertionError):r.old.valid(d)
 def test_worker_plain_flags(self):
  f=r.old.role_flags('reference');self.assertEqual(f['FT_SUPPORT_WORK'],'0');self.assertEqual(f['JULIA_NUM_THREADS'],'1');self.assertEqual(f['OPENBLAS_NUM_THREADS'],'1')
 def test_host_fresh(self):r.fresh_host([self.host(99),self.host(100)],105_000_000_000)
 def test_host_stale(self):
  with self.assertRaises(AssertionError):r.fresh_host([self.host(99),self.host(100)],130_000_000_000)
 def test_host_not_advancing(self):
  with self.assertRaises(AssertionError):r.fresh_host([self.host(100),self.host(100)],105_000_000_000)
 def test_host_coverage(self):
  rows=[self.host(s) for s in range(101)];self.assertTrue(r.host_coverage(rows,10_000_000_000,90_000_000_000)['passed'])
  self.assertFalse(r.host_coverage(rows[:60],10_000_000_000,90_000_000_000)['passed'])
  self.assertFalse(r.host_coverage(rows[:40]+rows[70:],10_000_000_000,90_000_000_000)['passed'])
 def test_host_missing_not_zero(self):
  row=self.host(100);row['cpu']={'unavailable':'fault'};self.assertFalse(r.valid_host(row))
 def test_duplicate_cannot_stop_host(self):
  with patch('fcntl.flock',side_effect=BlockingIOError('synthetic duplicate')),patch.object(Path,'write_text',autospec=True) as writes,patch('os.replace'):
   with self.assertRaises(BlockingIOError):runpy.run_path(str(r.S/'reproduce/run.py'),run_name='__main__')
   self.assertFalse(any(c.args[0].name=='host.stop' for c in writes.call_args_list))
 def test_pmu_exception_does_not_escape_child_monitor(self):
  errors=[]
  with patch.object(r,'PMU',side_effect=RuntimeError('synthetic pmu failure')):self.assertIsNone(r.start_pmu(0,errors))
  self.assertTrue(errors)
 def test_sample_exception_does_not_escape_child_monitor(self):
  errors=[]
  with patch.object(r,'sample',side_effect=RuntimeError('synthetic sampler failure')):row=r.collect_sample(0,None,errors)
  self.assertTrue(errors);self.assertIn('unavailable',row)
if __name__=='__main__':unittest.main(verbosity=2)
