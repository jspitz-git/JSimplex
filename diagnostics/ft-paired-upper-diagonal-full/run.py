"""Run two serial reversed pairs for the direct FT paired U substitution experiment."""
import fcntl
import hashlib
import json
from pathlib import Path
import os
import subprocess
import sys
import time
import tomllib

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
OUT = Path(os.environ.get('FT_PAIRED_UPPER_RESULTS', SUITE / 'results')).resolve()
CPU = 2
BASE = '8f3466ecedd6c6472974cf8bb1e8c688d3719aa1'
PAIRS = (('reference', 'physical'), ('physical', 'reference'))
ARCHIVE = ROOT / 'diagnostics/ft-upper-refresh-buffer-integrated/results/integration-verification.json'
OLD_RECEIPT = ROOT / 'diagnostics/ft-upper-refresh-buffer-full/results/medium-bulk-2.started.json'
MODEL = ROOT / 'diagnostics/medium-equality-sparsification/inputs/medium.mps'
LAUNCHER = ROOT / 'diagnostics/ft-first-cluster-full-solve/reference.jl'
LAUNCHER_SHA = '8b133bbcdaded9202c8c18d577682f7823381b1a21c15be92025449973964596'
PHYSICAL_KERNEL = ROOT / 'diagnostics/ft-paired-upper-diagonal-screen/upper.jl'
PHYSICAL_SHA = 'fffb99f14c26e4136513219863a42aecc8a05f0c26ce3014ee9f7290a8fcf3e0'
BOOT_ID = Path('/proc/sys/kernel/random/boot_id').read_text().strip()
OLD_ROOT = str(Path(json.loads(OLD_RECEIPT.read_text())['cmd'][9]).parents[2]) + '/'


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def jsonfile(path, value):
    temporary = path.with_suffix(path.suffix + '.tmp')
    temporary.write_text(json.dumps(value, indent=2) + '\n')
    temporary.replace(path)


def pins():
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    assert head == BASE, head
    subprocess.run(['git', 'diff', '--exit-code', BASE, '--'], check=True)
    assert sha(LAUNCHER) == LAUNCHER_SHA
    assert sha(PHYSICAL_KERNEL) == PHYSICAL_SHA
    record = json.loads(ARCHIVE.read_text())
    roles = tuple(record[name] for name in ('reused_medium_certificate', 'reused_medium_trace', 'matching_solve_transforms'))
    for pin in roles:
        assert sha(ROOT / pin['path']) == pin['sha256'], pin['path']
    ref = tomllib.loads((ROOT / roles[0]['path']).read_text())
    assert ref['input_sha256'] == sha(MODEL)
    checks = subprocess.check_output([sys.executable, '-B', 'diagnostics/ft-upper-refresh-buffer-integrated/reproduce/audit.py'], text=True)
    assert checks.count(' OPTIMAL ') == 14
    pinned = (MODEL, ARCHIVE, OLD_RECEIPT, LAUNCHER, SUITE / 'run.py', SUITE / 'worker.jl',
              PHYSICAL_KERNEL,
              *(ROOT / role['path'] for role in roles))
    return ref, ROOT / roles[1]['path'], {str(path): sha(path) for path in pinned}


def setup(arm, pair, limit):
    def local(value):
        return value.replace(OLD_ROOT, str(ROOT) + '/')

    saved = json.loads(OLD_RECEIPT.read_text())
    mode = 'smoke' if limit else 'medium'
    report = OUT / f'{mode}-{arm}-{pair}.toml'
    cmd = [local(item) for item in saved['cmd']]
    cmd[9], cmd[-2], cmd[-1] = str(SUITE / 'worker.jl'), str(report), str(pair)
    settings = {key: local(value) for key, value in saved['settings'].items()}
    for key in ('FT_PREP_SCREEN', 'FT_PREP_LIMIT', 'FT_UPPER_SMOKE_LIMIT'):
        del settings[key]
    settings.update(FT_PAIRED_UPPER_ARM=arm, FT_PAIRED_UPPER_LIMIT=str(limit))
    assert cmd[:3] == ['taskset', '-c', str(CPU)]
    return report, cmd, settings


def monitor(report):
    data = report['btran_monitor']
    return dict(data, cycles=[{k: v for k, v in cycle.items() if not k.startswith('sample_ns')}
                              for cycle in data['cycles']])


def validate(path, arm, limit, ref, trace_path):
    d = tomllib.loads(path.read_text())
    assert d['input_sha256'] == ref['input_sha256']
    assert d['mode_failures'] == d['backend_fallbacks'] == 0
    assert d['julia_threads'] == d['blas_threads'] == 1
    archive_trace = trace_path.read_bytes()
    if limit:
        assert d['status'] == 'ITERATION_LIMIT' and d['iterations'] == limit
        assert d['core_options'] == dict(ref['core_options'], iteration_limit=str(limit))
        lines = archive_trace.splitlines(keepends=True)
        archive_trace = b''.join([lines[0], *(line for line in lines[1:] if int(line.split()[0]) <= limit)])
    else:
        for key in ('status', 'iterations', 'refactorizations', 'objective_bits', 'primal_sha256',
                    'factory_counts', 'core_options', 'numerical_options', 'original_certificate_calls',
                    'original_certificate_true_calls', 'original_primal_feasible', 'original_certificate_last',
                    'btran_alarm_refactorizations', 'sparse_elimination', 'ast_body_checks'):
            assert d[key] == ref[key], key
        assert d['status'] == 'OPTIMAL' and d['original_certificate_last'] and d['original_primal_feasible']
        assert monitor(d) == monitor(ref)
    trace = path.with_suffix('.toml.trajectory.tsv')
    assert trace.read_bytes() == archive_trace
    assert d['fill_feasibility_trace']['records'] == len(archive_trace.splitlines()) - 1
    timing=d['paired_upper_live']
    assert timing['arm']==arm and timing['fixtures']==12
    assert 0 < timing['elapsed_ns'] < d['seconds']*1e9
    assert timing['calls'] == (limit if limit else 172891)
    if not limit:
        assert timing['columns'] == 59381488012
    return {key: d[key] for key in ('seconds', 'gc_seconds', 'allocations', 'allocated_bytes', 'peak_rss_bytes',
                                   'warmup_seconds', 'compile_seconds', 'iterations', 'refactorizations')} | {
        'timing': timing, 'report_sha256': sha(path), 'trace_sha256': sha(trace),
        'upper_seconds':timing['elapsed_ns']/1e9,
        'upper_us_per_call':timing['elapsed_ns']/timing['calls']/1e3,
        'trace_records':d['fill_feasibility_trace']['records']}


def run(arm, pair, limit, ref, trace_path, sources):
    report, cmd, settings = setup(arm, pair, limit)
    start_path, stop_path, log_path = (report.with_suffix(suffix) for suffix in ('.started.json', '.process.json', '.log'))
    env = {k: v for k, v in os.environ.items() if not k.startswith('FT_')}
    env.update(settings)
    assert all(sha(Path(path)) == digest for path, digest in sources.items())
    metadata = dict(cmd=cmd, settings=settings, sources=sources, cpu=CPU, head=BASE)
    if stop_path.exists():
        start = json.loads(start_path.read_text())
        stop = json.loads(stop_path.read_text())
        assert all(start[key] == value for key, value in metadata.items())
        assert stop['returncode'] == 0
    else:
        if start_path.exists():
            interrupted=json.loads(start_path.read_text())
            assert interrupted['boot_id'] != BOOT_ID, f'Incomplete run on current boot: {report.stem}'
            backup=(OUT/'interrupted'/str(interrupted['started']))
            backup.mkdir(parents=True,exist_ok=False)
            for artifact in OUT.glob(f'{report.stem}.*'):
                artifact.rename(backup/artifact.name)
        assert not start_path.exists() and not report.exists() and not report.with_suffix('.toml.trajectory.tsv').exists(), report
        started = time.time()
        jsonfile(start_path, dict(metadata, started=started, boot_id=BOOT_ID, julia_depot=env.get('JULIA_DEPOT_PATH')))
        print(f'START {report.stem} CPU {CPU}', flush=True)
        with log_path.open('x') as log:
            process = subprocess.run(cmd, env=env, stdout=log, stderr=subprocess.STDOUT)
        stop = dict(returncode=process.returncode, ended=time.time(), wall_seconds=time.time()-started)
        jsonfile(stop_path, stop)
        process.check_returncode()
    subprocess.run(['git', 'diff', '--exit-code', BASE, '--'], check=True)
    assert all(sha(Path(path)) == digest for path, digest in sources.items())
    row = validate(report, arm, limit, ref, trace_path)
    assert 0 < row['seconds'] <= stop['wall_seconds']
    jsonfile(report.with_suffix('.validated.json'), row)
    print(f'VERIFIED {report.stem} {row["iterations"]} iterations, paired U {row["upper_seconds"]:.3f}s, solve {row["seconds"]:.3f}s', flush=True)
    return row


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT / 'suite.lock').open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        ref, archive, sources = pins()
        if sys.argv[1:] == ['smoke']:
            run('reference', 1, 960, ref, archive, sources)
            run('physical', 1, 960, ref, archive, sources)
            return
        assert not sys.argv[1:]
        results = []
        for pair, order in enumerate(PAIRS, 1):
            runs = {arm: run(arm, pair, 0, ref, archive, sources) for arm in order}
            for count in ('calls','columns'):
                assert runs['reference']['timing'][count]==runs['physical']['timing'][count], count
            reference, candidate = (runs[arm] for arm in ('reference', 'physical'))
            diff = {key: dict(delta_seconds=candidate[key]-reference[key], pct=100*(candidate[key]/reference[key]-1))
                    for key in ('seconds', 'upper_seconds')}
            results.append(dict(order=order, runs=runs, changes=diff))
            jsonfile(OUT / 'summary.json', dict(complete=len(results)==2, cpu=CPU, head=BASE, pairs=results))
        print('VERIFIED all four solves and both reversed pairs', flush=True)


if __name__ == '__main__':
    main()
