"""Regressions for the final-review reporting findings; no numerical reruns."""
from pathlib import Path
import importlib.util,json,unittest
R=Path(__file__).resolve().parent
sp=importlib.util.spec_from_file_location('analysis',R/'analyze.py');a=importlib.util.module_from_spec(sp);sp.loader.exec_module(a)
class Postprocessing(unittest.TestCase):
 def test_padded_sched_key(self):
  raw='se.nr_migrations                             :                  17\n'
  self.assertEqual(a.values(raw)['se.nr_migrations'],'17')
 def test_migrations_from_raw_intervals(self):
  def count(row):return int(next(x for x in row['sched'].splitlines() if x.lstrip().startswith('se.nr_migrations')).split(':')[-1].strip())
  for n,expected in enumerate((4,3,6,4),1):
   report=json.loads((R/f'diagnostic-reference-{n}.analysis.json').read_text());window=report['intervals'];phase=json.loads((R/f'diagnostic-reference-{n}.phases.json').read_text());start=next(x['wall_ns'] for x in phase['events'] if x['line'].startswith('START '));end=start+int(report['summary']['seconds']*1e9)
   raw=[json.loads(x) for x in (R/f'diagnostic-reference-{n}.linux.jsonl').read_text().splitlines()];rows=[x for x in raw if start<=x['wall_ns']<=end and isinstance(x.get('stat'),dict)]
   self.assertEqual(count(rows[-1])-count(rows[0]),expected);self.assertEqual(report['summary']['main_migrations'],expected)
 def test_scope_and_process_cap_reported(self):
  for n in range(1,5):
   d=json.loads((R/f'diagnostic-reference-{n}.analysis.json').read_text());s=d['summary']
   self.assertIn('process_majflt',s);self.assertNotIn('main_majflt',s);self.assertIn('process_cpu_ticks_seconds',s)
   self.assertGreater(s['host_process_list_cap_hits'],0);self.assertIn('host_recorded_other_process_mean_one_core_percent',s)
   self.assertIn('missing processes are not measured zero',d['limits'])
if __name__=='__main__':unittest.main(verbosity=2)
