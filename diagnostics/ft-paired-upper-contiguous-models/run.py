"""Measure the existing FT/240 contiguous output experiment on four other LP relaxations."""
import fcntl
import gzip
import hashlib
from pathlib import Path
import runpy
import sys
import tomllib

ROOT = Path.cwd()
SUITE = Path(__file__).resolve().parent
OUT = SUITE / "results"
FULL = ROOT / "diagnostics/ft-paired-upper-contiguous-full"
prior = runpy.run_path(str(FULL / "run.py"))
base, audit, sha, save, read = (prior[k] for k in ("base", "audit", "sha", "save", "read"))
MODELS = {
    "runtime": ROOT / "diagnostics/ft-ftran-history-integrated/inputs/runtime.mps",
    "net12": ROOT / "diagnostics/ft-local-incidence-large-miplib/inputs/net12.mps",
    "bab5": ROOT / "diagnostics/ft-local-incidence-large-miplib/inputs/bab5.mps",
    "air04": SUITE / "inputs/air04.mps",
}
TRACE = ".toml.trajectory.tsv"
TIMING = "paired_upper_contiguous_full"


def prepare_inputs():
    air = MODELS["air04"]
    if not air.exists():
        air.parent.mkdir(exist_ok=True)
        data = gzip.decompress((Path.home() / "MIPLib/air04.mps.gz").read_bytes())
        assert hashlib.sha256(data).hexdigest() == "8d0956b998dcaef9b8527bb480a8b96c24aaa8895beaa11491d671973490893e"
        temp = air.with_suffix(".tmp")
        temp.write_bytes(data)
        temp.replace(air)
    ref, _, sources = prior["pins"]()
    old = FULL / "results/medium-candidate-2.started.json"
    assert read(old)["sources"] == sources
    sources[str(old)] = sha(old)
    sources[str(SUITE / "run.py")] = sha(SUITE / "run.py")
    return ref, sources


def setup_for(model):
    def setup(arm, pair, limit):
        _, cmd, settings = prior["setup"](arm, pair, limit)
        report = OUT / f"{model}-{arm}-{pair}.toml"
        # "medium" selects the monitor and trace loader. FT_MODEL_PATH selects the input.
        assert cmd[-3] == "medium"
        if model != "runtime":
            cmd[9] = str(SUITE / "free-worker.jl")
        cmd[-2] = str(report)
        settings["FT_MODEL_PATH"] = str(MODELS[model])
        return report, cmd, settings
    return setup


def validate(path, arm, limit, settings_ref, first):
    d = tomllib.loads(path.read_text())
    model = path.stem.split("-")[0]
    assert d["input_sha256"] == sha(MODELS[model])
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert d["backend_fallbacks"] == d["mode_failures"] == 0
    assert all(d["ast_body_checks"].values()) and d["paired_rhs_layout"]["interleaved"]
    for key in ("paired_upper_swap_boundary", "paired_upper_output_fusion", "paired_upper_singleton_suffix",
                "paired_upper_singleton_cache", "paired_upper_single_diagonal_check"):
        assert d[key], key
    audit["compare"](d,settings_ref,("numerical_options","core_options","basis_update","julia_threads","blas_threads"))
    reference = tomllib.loads(first.read_text())
    audit["compare"](d,reference,audit["NUMERICAL_KEYS"] + ("btran_alarm_refactorizations",))
    assert audit["monitor"](d) == audit["monitor"](reference)
    trace = path.with_suffix(TRACE)
    assert trace.read_bytes() == first.with_suffix(TRACE).read_bytes()
    assert d["fill_feasibility_trace"]["records"] == len(trace.read_bytes().splitlines()) - 1
    timing = d[TIMING]
    assert timing["arm"] == arm and timing["smoke_checks"] == 0
    assert 0 <= timing["fused_calls"] <= timing["cache_hits"] <= timing["calls"]
    assert 0 <= timing["fused_columns"] <= timing["columns"]
    for key in ("calls","columns","cache_hits","fused_calls","fused_columns"):
        assert timing[key] == reference[TIMING][key], key
    maintenance = (timing["publication_ns"] + timing["maintenance_ns"]) / 1e9
    division = timing["division_output_ns"] / 1e9
    assert 0 <= division <= timing["upper_ns"]/1e9 <= d["seconds"]
    if arm == "reference":
        assert maintenance == timing["peak_capacity_bytes"] == 0
    elif timing["fused_calls"]:
        assert maintenance > 0 and timing["peak_capacity_bytes"] >= timing["peak_spans"] * 24 > 0
    return {k:d[k] for k in ("seconds","warmup_seconds","compile_seconds","gc_seconds","allocations",
            "allocated_bytes","peak_rss_bytes","iterations","refactorizations","objective","primal_sha256",
            "objective_bits","status","input_sha256")} | dict(
        timing=timing, report_sha256=sha(path), trace_sha256=sha(trace),
        trace_records=d["fill_feasibility_trace"]["records"], upper_seconds=timing["upper_ns"]/1e9,
        division_output_seconds=division, maintenance_seconds=maintenance,
        division_with_maintenance=division+maintenance,
        upper_with_publication=(timing["upper_ns"]+timing["publication_ns"])/1e9)


def main():
    assert sys.argv[1:] in ([],["verify"])
    verify = len(sys.argv) > 1
    OUT.mkdir(exist_ok=True)
    with (OUT/"suite.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        ref, sources = prepare_inputs()
        base.update(OUT=OUT, BASE=prior["HEAD"],validate=validate)
        results = dict(head=prior["HEAD"],cpu=base["CPU"],models={},complete=False)
        last_end = 0
        for model, input_file in MODELS.items():
            first = OUT/f"{model}-reference-1.toml"
            base["setup"] = setup_for(model)
            pins = sources | {str(input_file):sha(input_file)}
            if model == "runtime":
                # These runs predate the free-format adapter. Verify the initial
                # driver's hash in their receipts against its archived bytes.
                pins[str(SUITE / "run.py")] = sha(SUITE / "runtime-run.py")
            else:
                pins[str(SUITE / "free-worker.jl")] = sha(SUITE / "free-worker.jl")
            pairs = results["models"][model] = []
            for number, order in enumerate(prior["PAIRS"],1):
                runs = {}
                for arm in order:
                    path, _, _ = base["setup"](arm,number,0)
                    if verify:
                        assert path.with_suffix(".process.json").is_file(), path
                    if model == "runtime":
                        _, cmd, settings = base["setup"](arm,number,0)
                        start = read(path.with_suffix(".started.json"))
                        stop = read(path.with_suffix(".process.json"))
                        assert start["cmd"] == cmd and start["settings"] == settings
                        assert start["head"] == prior["HEAD"] and start["sources"] == pins
                        assert start["cpu"] == base["CPU"] and stop["returncode"] == 0
                        runs[arm] = validate(path,arm,0,ref,first)
                        assert runs[arm] == read(path.with_suffix(".validated.json"))
                        assert 0 < runs[arm]["seconds"] <= stop["wall_seconds"]
                    else:
                        runs[arm] = base["run"](arm,number,0,ref,first,pins)
                    start = read(path.with_suffix(".started.json"))
                    stop = read(path.with_suffix(".process.json"))
                    assert last_end <= start["started"] < stop["ended"]
                    last_end = stop["ended"]
                r, c = runs["reference"], runs["candidate"]
                changes = {key:dict(delta=c[key]-r[key],pct=100*(c[key]/r[key]-1) if r[key] else None)
                           for key in ("division_output_seconds","maintenance_seconds","division_with_maintenance",
                                       "upper_with_publication","seconds")}
                pairs.append(dict(order=order,runs=runs,changes=changes))
                print(model,number,changes,flush=True)
                if not verify:
                    save(OUT/"summary.json",results)
        results["complete"] = True
        if verify:
            import json
            assert read(OUT/"summary.json") == json.loads(json.dumps(results))
        else:
            save(OUT/"summary.json",results)
        print("VERIFIED all 16 solves",flush=True)


if __name__ == "__main__":
    main()
