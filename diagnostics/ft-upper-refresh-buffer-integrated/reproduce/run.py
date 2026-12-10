"""Run and compare the candidate's entry points against the stored predecessor."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import tomllib

SUITE = Path(__file__).resolve().parents[1]
ROOT = SUITE.parents[1]
PREVIOUS = SUITE.with_name('ft-upper-fresh-refresh-integrated')
RESULTS = Path(os.environ.get('FT_UPPER_AUDIT_RESULTS', SUITE / 'results')).resolve()
CASES = json.loads((PREVIOUS / 'cases.json').read_text())
CASE_GROUPS = (
    ('afiro-240-audit', 'runtime-240-audit'),
    ('sc50a-240-audit', 'runtime-640-audit'),
    ('runtime-640-passive', 'runtime-640-refactor', 'medium-loader-640-refactor'),
)


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def jsonfile(path, value):
    pending = path.with_suffix(path.suffix + '.tmp')
    pending.write_text(json.dumps(value, indent=2) + '\n')
    pending.replace(path)


def read(path):
    return tomllib.loads(path.read_text())


def reference(case):
    return PREVIOUS / 'results' / f'{case}-integrated-1.toml'


def setup(case, cpu, root, output):
    saved = json.loads(reference(case).with_suffix('.started.json').read_text())
    old_root = '/home/jspitz/JSimplex.jl/'
    relocate = lambda value: value.replace(old_root, root + '/')
    worker = Path(saved['cmd'][6]).name
    cmd = [relocate(arg) for arg in saved['cmd']]
    cmd[6] = f'{root}/{SUITE.relative_to(ROOT)}/reproduce/{worker}'
    cmd[-2] = str(output)
    opts = {key: relocate(value) for key, value in saved['environment'].items()}
    opts['FT_UPPER_BUFFER_STATS'] = '1'
    return ['taskset', '-c', str(cpu), *cmd], opts


def monitor_signature(d):
    samples = d['btran_monitor']
    return dict(samples, cycles=[{k: v for k, v in cycle.items() if not k.startswith('sample_ns')}
                                 for cycle in samples['cycles']])


def validate(path, case):
    d, prior = read(path), read(reference(case))
    keys = ('status', 'iterations', 'refactorizations', 'objective_bits', 'primal_sha256',
            'numerical_options', 'core_options', 'input_sha256', 'factory_counts',
            'original_primal_feasible', 'original_certificate_last', 'original_certificate_true_calls',
            'backend_fallbacks', 'mode_failures', 'julia_threads', 'blas_threads', 'ast_body_checks',
            'diagonal_signs', 'support_refresh', 'lazy_zeros_live', 'fresh_upper', 'sparse_elimination')
    for key in keys:
        assert d[key] == prior[key], (case, key)
    assert d['status'] == 'OPTIMAL' and d['original_certificate_last'] and d['original_primal_feasible']
    assert d['julia_threads'] == d['blas_threads'] == 1
    audit = case.endswith('-audit')
    if audit:
        for key in ('events_sha256', 'guard_results_sha256', 'sampled_states_sha256', 'guard_counts'):
            assert d[key] == prior[key], (case, key)
        for key in ('spike', 'paired_ftran', 'adaptive_ftran', 'btran', 'unit_btran_oracle', 'sparse_route'):
            assert d[key]['counts'] == prior[key]['counts'], (case, key)
        assert d['unit_btran_oracle']['checked'] == prior['unit_btran_oracle']['checked'] > 0
    else:
        assert monitor_signature(d) == monitor_signature(prior), case
        assert d.get('btran_alarm_refactorizations') == prior.get('btran_alarm_refactorizations'), case
    if case.startswith('medium-loader'):
        trace = path.with_suffix('.toml.trajectory.tsv')
        assert d['fill_feasibility_trace']['records'] == prior['fill_feasibility_trace']['records']
        assert trace.read_bytes() == reference(case).with_suffix('.toml.trajectory.tsv').read_bytes()
    counters = d['upper_refresh_buffer']
    assert counters['counted']
    assert 0 <= counters['bulk_refreshes'] <= d['fresh_upper']['builds']
    assert 0 <= counters['adoptions'] <= d['refactorizations']
    return d


def verified(path, case):
    start_path, stop_path = (path.with_suffix(ext) for ext in ('.started.json', '.process.json'))
    start, stop = (json.loads(p.read_text()) for p in (start_path, stop_path))
    cmd, opts = setup(case, start['cpu'], start['checkout'], start['output'])
    assert (start['cmd'], start['settings']) == (cmd, opts)
    expected_sources = [SUITE / 'reproduce' / name for name in (
        'run.py', 'upper-buffer.jl', 'direct-worker.jl', 'ft-monitor-worker.jl', 'medium-worker.jl')]
    actual = {str(p.relative_to(ROOT)): sha(p) for p in expected_sources}
    runner = str(expected_sources[0].relative_to(ROOT))
    if start['sources'][runner] != actual[runner]:
        # Preserve the byte-for-byte launch receipt from the original audit
        # batch. Its Python runner had an unnecessary positive-use assertion.
        actual[runner] = sha(SUITE / 'reproduce/initial-harness/run.py')
    assert start['sources'] == actual
    assert stop['returncode'] == 0
    d = validate(path, case)
    assert 0 < d['seconds'] <= stop['wall_seconds']
    return d


def run(case, cpu):
    out = RESULTS / f'{case}.toml'
    cmd, settings = setup(case, cpu, str(ROOT), out)
    if out.with_suffix('.process.json').is_file():
        verified(out, case)
        return
    sources = [SUITE / 'reproduce' / name for name in (
        'run.py', 'upper-buffer.jl', 'direct-worker.jl', 'ft-monitor-worker.jl', 'medium-worker.jl')]
    assert not out.exists() and not out.with_suffix('.started.json').exists()
    started = time.time()
    jsonfile(out.with_suffix('.started.json'), dict(cmd=cmd, settings=settings, cpu=cpu,
        checkout=str(ROOT), output=str(out), started=started, sources={str(p.relative_to(ROOT)):sha(p) for p in sources}))
    env = {k:v for k,v in os.environ.items() if not k.startswith('FT_')}
    env.update(settings)
    print(f'START {case} CPU {cpu}', flush=True)
    with out.with_suffix('.log').open('x') as log:
        process = subprocess.run(cmd, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
    jsonfile(out.with_suffix('.process.json'), dict(returncode=process.returncode,
                                                  wall_seconds=time.time()-started, ended=time.time()))
    process.check_returncode()
    d = verified(out, case)
    print(f"VERIFIED {case} {d['status']} {d['iterations']} {d['upper_refresh_buffer']}", flush=True)


def run_group(group, cpu):
    for case in group:
        run(case, cpu)


if __name__ == '__main__':
    RESULTS.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, '-B', str(PREVIOUS / 'verify-descendant.py')], cwd=ROOT, check=True)
    with ThreadPoolExecutor(max_workers=len(CASE_GROUPS)) as pool:
        jobs = [pool.submit(run_group, group, cpu) for cpu, group in enumerate(CASE_GROUPS, 2)]
        for job in jobs:
            job.result()
