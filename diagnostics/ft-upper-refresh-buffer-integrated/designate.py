"""Designate the verified active-index buffer reuse as the current direct FT."""
from datetime import datetime, timezone
import json
from pathlib import Path
import runpy
import subprocess
import sys

S = Path(__file__).resolve().parent
ROOT = S.parents[1]
audit = runpy.run_path(str(S / 'reproduce/audit.py'))
PREVIOUS, BENCHMARK, sha = (audit[key] for key in ('PREVIOUS', 'BENCHMARK', 'sha'))


def pin(path):
    return {'path': str(path.relative_to(ROOT)), 'sha256': sha(path)}


def write(path, content):
    temporary = path.with_suffix(path.suffix + '.tmp')
    temporary.write_text(json.dumps(content, indent=2) + '\n')
    temporary.replace(path)


def audit_record(case, d):
    report = S / 'results' / f'{case}.toml'
    fields = ('input_sha256', 'numerical_options', 'core_options', 'iterations',
              'refactorizations', 'objective_bits', 'primal_sha256', 'factory_counts',
              'original_certificate_last', 'original_primal_feasible', 'diagonal_signs',
              'support_refresh', 'lazy_zeros_live', 'fresh_upper', 'upper_refresh_buffer')
    start = report.with_suffix('.started.json')
    result = pin(report) | {k:d[k] for k in fields} | dict(recorded_variant=d['variant'],
        start_receipt=pin(start), process_receipt=pin(report.with_suffix('.process.json')),
        cpu=json.loads(start.read_text())['cpu'])
    if 'unit_btran_oracle' in d:
        result['exact_unit_btran_checks'] = d['unit_btran_oracle']['checked']
    if 'fill_feasibility_trace' in d:
        result['trajectory'] = pin(report.with_suffix('.toml.trajectory.tsv')) | {
            'records': d['fill_feasibility_trace']['records']}
    return result


def manifest_files(path, files):
    write(path, {str(file.relative_to(ROOT)): sha(file) for file in sorted(files)})


def main():
    current = ROOT / 'diagnostics/current-direct-ft.json'
    archive = S / 'previous-prototype.json'
    assert current.read_bytes() == archive.read_bytes()
    previous = json.loads(archive.read_text())
    subprocess.run([sys.executable, '-B', str(PREVIOUS / 'verify-descendant.py')], cwd=ROOT, check=True)
    reproduction = S / 'reproduce'
    for test in ('compare-live.jl', 'branch-check.jl'):
        subprocess.run(['julia', '--startup-file=no', str(reproduction/test), 'candidate', 'plain'], cwd=ROOT, check=True)
    measured = audit['verify_medium']()
    audit['verify_medium_prefix']()
    reports = {case:audit_record(case, d) for case, d in audit['verify_reports']().items()}
    end = max(json.loads((ROOT / r['process_receipt']['path']).read_text())['ended'] for r in reports.values())
    medium = BENCHMARK / 'results/medium-bulk-2.toml'
    trajectory = medium.with_suffix('.toml.trajectory.tsv')
    comparison = BENCHMARK / 'results/summary.json'
    verification = S / 'results/integration-verification.json'
    write(verification, dict(passed=True, reports=reports, comparison=pin(comparison),
                            reused_medium_certificate=pin(medium), reused_medium_trace=pin(trajectory),
                            medium_prefix=pin(S/'results/medium-prefix.verified.json'),
                            matching_solve_transforms=pin(reproduction/'compare-live.jl'),
                            branch_check=pin(reproduction/'branch-check.jl')))
    source_files = [*reproduction.glob('*.jl'), *reproduction.rglob('*.py'), Path(__file__).resolve(),
                    ROOT/'diagnostics/ft-first-cluster-full-solve/reference.jl', BENCHMARK/'run.py',
                    BENCHMARK/'worker.jl', SUITE_SCREEN/'worker.jl', SUITE_SCREEN/'reuse.jl']
    references = [archive, S/'README.md', *sorted((S/'results').glob('*.toml*')),
                  *sorted((S/'results').glob('*.json')), comparison]
    for number, pair in enumerate(measured['pairs'], 1):
        for arm in pair['order']:
            report = BENCHMARK / 'results' / f'medium-{arm}-{number}.toml'
            references += [report, *(report.with_suffix(ext) for ext in (
                '.process.json', '.started.json', '.toml.trajectory.tsv'))]
    manifest_files(S/'sources.json', source_files)
    manifest_files(S/'references.json', references)
    audit['verify_files']()
    current_value = dict(previous, designated_utc=datetime.fromtimestamp(end,timezone.utc).isoformat(),
        authorization='User requested integration of the measured active U buffer reuse and bulk refresh',
        suite=str(S.relative_to(ROOT)), entrypoint=pin(reproduction/'direct-worker.jl'),
        monitor_entrypoint=pin(reproduction/'ft-monitor-worker.jl'), medium_entrypoint=pin(reproduction/'medium-worker.jl'),
        candidate_definition=[*previous['candidate_definition'], pin(reproduction/'upper-buffer.jl')],
        source_manifests={name:pin(S/name) for name in ('sources.json','references.json')},
        previous_prototype=pin(archive), previous_comparison=previous['last_comparison'], new_numerical_runs=len(reports),
        scope='Experimental Float64 direct FT with reuse of owned active U index storage on same-size '
              'refactorization and bulk writes during the original certified first combined index/sign refresh. '
              'The diagonal tests, delayed sign publication and original fallback remain in place. FT/240 default.',
        reusable_audits={k:reports[f'{k}-240-audit'] for k in ('afiro','sc50a','runtime')},
        runtime_interval_audits={'640':reports['runtime-640-audit']},
        evidence={'verification':pin(verification), 'medium_certificate':pin(medium),
                  'medium_pivot_trace':pin(trajectory), 'whole_solve_comparison':pin(comparison),
                  'medium_prefix':pin(S/'results/medium-prefix.verified.json'),
                  'matching_solve_transforms':pin(reproduction/'compare-live.jl'),
                  'branch_check':pin(reproduction/'branch-check.jl'), 'interpretation':pin(S/'README.md'),
                  'designator':pin(Path(__file__).resolve())},
        last_comparison={'scope':'Two sequential reversed whole-solve medium FT/240 pairs',
            'whole_solve_timing_run':True, 'evidence':pin(comparison),
            'medium_pairs':[dict(order=p['order'], reference_seconds=p['runs']['reference']['seconds'],
               candidate_seconds=p['runs']['bulk']['seconds'], reference_refresh_seconds=p['runs']['reference']['refresh_seconds'],
               candidate_refresh_seconds=p['runs']['bulk']['refresh_seconds']) for p in measured['pairs']]})
    write(current, current_value)
    print('Designated', current_value['entrypoint']['path'], flush=True)


SUITE_SCREEN = S.with_name('ft-upper-refresh-buffer-screen')

if __name__ == '__main__':
    main()
