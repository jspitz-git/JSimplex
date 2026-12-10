import hashlib
import json
import os
from pathlib import Path
import sys
import tomllib

repo = Path.cwd()
suite = Path(__file__).resolve().parent
outdir = Path(os.environ.get('FT_SCREEN_RESULTS', suite / 'results')).resolve()
cert = json.loads((repo/'diagnostics/ft-upper-fresh-refresh-integrated/results/integration-verification.json').read_text())

def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

for pin in ('reused_medium_certificate', 'reused_medium_trace'):
    assert sha(repo / cert[pin]['path']) == cert[pin]['sha256'], pin

ref = tomllib.loads((repo / cert['reused_medium_certificate']['path']).read_text())
limit = 6000
lines = (repo / cert['reused_medium_trace']['path']).read_bytes().splitlines(keepends=True)
expected_trace = b''.join([lines[0], *(line for line in lines[1:] if int(line.split()[0]) <= limit)])
model = repo / 'diagnostics/medium-equality-sparsification/inputs/medium.mps'
input_sha = sha(model)
for label in sys.argv[1:]:
    report = outdir / f'{label}.toml'
    data = tomllib.loads(report.read_text())
    assert data['input_sha256'] == ref['input_sha256'] == input_sha
    assert data['status'] == 'ITERATION_LIMIT' and data['iterations'] == limit
    assert data['core_options'] == dict(ref['core_options'], iteration_limit=str(limit))
    assert data['numerical_options'] == ref['numerical_options'].replace('9223372036854775807', str(limit))
    assert data['mode_failures'] == data['backend_fallbacks'] == 0
    assert data['julia_threads'] == data['blas_threads'] == 1
    assert report.with_suffix('.toml.trajectory.tsv').read_bytes() == expected_trace
    assert data['fill_feasibility_trace']['records'] == len(expected_trace.splitlines()) - 1
    diag = data['first_upper_screen']
    totals = {}
    for sample in diag['samples']:
        for start in range(0, len(sample['measurements']), 2):
            left, right = sample['measurements'][start:start+2]
            key = left['arm'] + ' -> ' + right['arm']
            totals.setdefault(key, []).append((sample['repeats'], left, right))
    pairs = {}
    for key, batches in totals.items():
        repeats = sum(count for count, _, _ in batches)
        measures = []
        for index in (1, 2):
            measures.append({k:sum(batch[index][k] for batch in batches) for k in ('ns', 'allocations', 'bytes', 'compile_seconds')})
        pairs[key] = dict(repeats=repeats, totals=measures,
                          change_pct=100*(measures[1]['ns']/measures[0]['ns']-1))
    result = dict(report_sha256=sha(report), **{k:data[k] for k in ('iterations','refactorizations','seconds','warmup_seconds','compile_seconds','allocations','allocated_bytes','peak_rss_bytes')},
                  trace_matches=True, trace_records=data['fill_feasibility_trace']['records'],
                  preparation={k:v for k,v in diag.items() if k != 'samples'},
                  replay_states=len(diag['samples']), pairs=pairs)
    (outdir / f'{label}.summary.json').write_text(json.dumps(result, indent=2)+'\n')
    print(label, json.dumps(result, indent=2))
