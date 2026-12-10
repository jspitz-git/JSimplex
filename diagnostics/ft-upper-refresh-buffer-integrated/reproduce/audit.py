"""Verify the buffered first refresh and the inherited direct FT evidence."""
import json
from pathlib import Path, PurePosixPath
import runpy
import subprocess
import sys

S = Path(__file__).resolve().parents[1]
ROOT = S.parents[1]
PREVIOUS = S.with_name('ft-upper-fresh-refresh-integrated')
BENCHMARK = S.with_name('ft-upper-refresh-buffer-full')
old = runpy.run_path(str(PREVIOUS / 'reproduce/audit.py'))
sha, toml, save, stamp, acquire, base, EXPORT = (old[k] for k in (
    'sha', 'toml', 'save', 'stamp', 'acquire', 'base', 'EXPORT'))
checks = runpy.run_path(str(S / 'reproduce/run.py'))


def verify_files():
    for name in ('sources.json', 'references.json'):
        for path, digest in json.loads((S / name).read_text()).items():
            assert sha(ROOT / path) == digest, path


def verify():
    inherited = old['verify']()
    verify_files()
    return inherited


def verify_medium():
    results = BENCHMARK / 'results'
    benchmark = json.loads((results / 'summary.json').read_text())
    assert benchmark['complete'] and len(benchmark['pairs']) == 2 and benchmark['cpu'] == 2
    expected_orders = [['reference', 'bulk'], ['bulk', 'reference']]
    assert [pair['order'] for pair in benchmark['pairs']] == expected_orders
    previous_medium = ROOT / json.loads((S / 'previous-prototype.json').read_text())['evidence']['medium_certificate']['path']
    old_start = json.loads(previous_medium.with_suffix('.started.json').read_text())
    old_settings = old_start['environment']
    for key in ('FT_INDEX_FULL_ARM', 'FT_SUPPORT_REFRESH_ARM', 'FT_FRESH_REFRESH_ARM'):
        del old_settings[key]
    reference_data = toml(previous_medium)
    reference_trace = previous_medium.with_suffix('.toml.trajectory.tsv').read_bytes()
    end = 0
    for number, pair in enumerate(benchmark['pairs'], 1):
        for arm in pair['order']:
            path = results / f'medium-{arm}-{number}.toml'
            start, stop = (json.loads(path.with_suffix(ext).read_text()) for ext in ('.started.json', '.process.json'))
            cmd = start['cmd']
            worker = PurePosixPath(cmd[-6])
            recorded_root = worker.parents[2]
            assert worker.relative_to(recorded_root).as_posix() == 'diagnostics/ft-upper-refresh-buffer-full/worker.jl'
            assert cmd[:3] == ['taskset', '-c', '2'] and start['cpu'] == 2
            assert cmd[-5:-2] == ['candidate', 'plain', 'medium'] and cmd[-1] == str(number)
            assert start['head'] == benchmark['head'] == '0addc829f408e0e28ddc1b97ff95daa4ace35dc2'
            assert end <= start['started'] < stop['ended'] and stop['returncode'] == 0
            end = stop['ended']
            for name, digest in start['sources'].items():
                local = ROOT / PurePosixPath(name).relative_to(recorded_root)
                assert sha(local) == digest, local
            settings = dict(old_settings, FT_PREP_SCREEN=arm, FT_UPPER_SMOKE_LIMIT='0',
                            FT_PREP_LIMIT='9223372036854775807')
            for key in ('FT_MODEL_PATH', 'FT_MONITOR_ENTRYPOINT'):
                relative = PurePosixPath(settings[key]).relative_to('/home/jspitz/JSimplex.jl')
                settings[key] = str(recorded_root / relative)
            assert start['settings'] == settings
            data = toml(path)
            assert data['status'] == 'OPTIMAL' and data['original_certificate_last'] and data['original_primal_feasible']
            for field in ('iterations', 'refactorizations', 'objective_bits', 'primal_sha256', 'factory_counts',
                          'original_certificate_calls', 'original_certificate_true_calls', 'input_sha256',
                          'core_options', 'numerical_options', 'mode_failures', 'backend_fallbacks',
                          'btran_alarm_refactorizations', 'julia_threads', 'blas_threads', 'sparse_elimination'):
                assert data[field] == reference_data[field], (arm, number, field)
            assert checks['monitor_signature'](data) == checks['monitor_signature'](reference_data)
            assert path.with_suffix('.toml.trajectory.tsv').read_bytes() == reference_trace
            assert sha(path) == pair['runs'][arm]['report_sha256']
            assert data['seconds'] == pair['runs'][arm]['seconds'] and 0 < data['seconds'] <= stop['wall_seconds']
            counters = data['first_upper_screen']
            assert counters['mode'] == arm and not counters['samples']
            assert (counters['bulk_uses'] > 0) == (arm == 'bulk')
    return benchmark


def verify_medium_prefix():
    report = S / 'results/medium-prefix.toml'
    trace = report.with_suffix('.toml.trajectory.tsv')
    record = json.loads(report.with_suffix('.verified.json').read_text())
    assert record['passed'] and record['report_sha256'] == sha(report) and record['trace_sha256'] == sha(trace)
    observed = toml(report)
    full = BENCHMARK / 'results/medium-bulk-2.toml'
    expected = toml(full)
    limit = record['iterations']
    assert limit == observed['iterations'] == 2400 and observed['status'] == 'ITERATION_LIMIT'
    assert observed['input_sha256'] == expected['input_sha256'] == record['input_sha256']
    assert observed['core_options'] == dict(expected['core_options'], iteration_limit=str(limit))
    assert observed['backend_fallbacks'] == observed['mode_failures'] == 0
    lines = full.with_suffix('.toml.trajectory.tsv').read_bytes().splitlines(keepends=True)
    assert trace.read_bytes() == b''.join([lines[0], *(line for line in lines[1:] if int(line.split()[0]) <= limit)])
    assert observed['fill_feasibility_trace']['records'] == record['trace_records'] == 40
    assert observed['upper_refresh_buffer'] == record['upper_refresh_buffer']
    assert observed['upper_refresh_buffer']['bulk_refreshes'] > 0
    return record


def verify_reports():
    return {case: checks['verified'](S / 'results' / f'{case}.toml', case) for case in checks['CASES']}


if __name__ == '__main__':
    subprocess.run([sys.executable, '-B', str(PREVIOUS / 'verify-descendant.py')], cwd=ROOT, check=True)
    verify_files()
    for case, d in verify_reports().items():
        print(case, d['status'], d['iterations'], d['refactorizations'], d['upper_refresh_buffer'], flush=True)
    verify_medium_prefix()
    verify_medium()
    print('Verified the live medium prefix and both whole-solve medium FT/240 pairs and their certificate and trajectory.')
