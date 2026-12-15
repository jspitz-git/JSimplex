"""Adaptive paired FT output. Run from the prototype root, with 'verify' to check saved data."""
import fcntl
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tomllib

HERE = Path(__file__).resolve().parent
OUT = HERE / "results"
OLD = HERE.parent / "ft-paired-upper-contiguous-models"
models = runpy.run_path(str(OLD / "run.py"))
base, prior, audit, sha, save, read = (models[k] for k in ("base","prior","audit","sha","save","read"))
INPUT = {**models["MODELS"], "medium": base["MODEL"]}
TRACE = ".toml.trajectory.tsv"
TIMING = models["TIMING"]


def setup(model, arm, pair):
    _, cmd, settings = prior["setup"](arm,pair,0)
    report = OUT / f"{model}-{arm}-{pair}.toml"
    free = model in ("net12","bab5","air04")
    if arm == "candidate":
        cmd[9] = str(HERE / "worker.jl")
        settings["FT_SPAN_FREE"] = str(int(free))
    elif free:
        cmd[9] = str(OLD / "free-worker.jl")
    cmd[-2] = str(report)
    settings["FT_MODEL_PATH"] = str(INPUT[model])
    assert cmd[-3] == "medium" and settings["FT_REFACTOR_INTERVAL"] == "240"
    assert settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
    return report, cmd, settings


def archived(model, sources):
    folder = (models["FULL"] if model == "medium" else OLD) / "results"
    index = folder / "summary.json"
    old = read(index)
    assert old["complete"] and old["head"] == prior["HEAD"] and old["cpu"] == base["CPU"]
    pairs = old["pairs"] if model == "medium" else old["models"][model]
    row = pairs[0]["runs"]["reference"]
    toml = folder / f"{model}-reference-1.toml"
    start = toml.with_suffix(".started.json")
    receipt = read(start)
    assert receipt["head"] == prior["HEAD"]
    _, cmd, settings = setup(model,"reference",1)
    cmd[-2] = str(toml)
    assert cmd == receipt["cmd"] and settings == receipt["settings"]
    assert sha(toml) == row["report_sha256"]
    assert sha(toml.with_suffix(TRACE)) == row["trace_sha256"]
    assert tomllib.loads(toml.read_text())["input_sha256"] == sha(INPUT[model])
    for key, digest in receipt["sources"].items():
        path = Path(key)
        if path == OLD/"run.py" and model == "runtime":
            path = OLD/"runtime-run.py"
        if path == models["FULL"]/"run.py" and digest != sha(path):
            path = models["FULL"]/"initial-run.py"
        assert sha(path) == digest, path
    paths = (index,toml,toml.with_suffix(TRACE),start,INPUT[model])
    return toml, sources | {str(p):sha(p) for p in paths}


def validate(path,arm,limit,ref,original):
    model = path.stem.split("-")[0]
    d = tomllib.loads(path.read_text())
    old = tomllib.loads(original.read_text())
    assert d["input_sha256"] == sha(INPUT[model])
    audit["compare"](d,ref,("numerical_options","core_options","basis_update","julia_threads","blas_threads"))
    audit["compare"](d,old,audit["NUMERICAL_KEYS"] + ("btran_alarm_refactorizations",))
    assert audit["monitor"](d) == audit["monitor"](old)
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert d["backend_fallbacks"] == d["mode_failures"] == 0
    assert all(d["ast_body_checks"].values()) and d["paired_rhs_layout"]["interleaved"]
    for k in ("paired_upper_swap_boundary","paired_upper_output_fusion","paired_upper_singleton_suffix",
              "paired_upper_singleton_cache","paired_upper_single_diagonal_check"):
        assert d[k], k
    trace = path.with_suffix(TRACE)
    assert trace.read_bytes() == original.with_suffix(TRACE).read_bytes()
    assert d["fill_feasibility_trace"]["records"] == len(trace.read_bytes().splitlines())-1
    t = d[TIMING]
    assert t["arm"] == arm and t["smoke_checks"] == 0
    for k in ("calls","columns","cache_hits","fused_calls","fused_columns"):
        assert t[k] == old[TIMING][k], k
    a = d.get("adaptive_spans",{})
    maintenance = (t["publication_ns"]+t["maintenance_ns"])/1e9
    if arm == "candidate":
        assert (a["window"],a["on_mean"],a["off_mean"],a["window_bytes"]) == (16,4096,2048,128)
        assert a["checks"] > 0 if limit else a["checks"] == 0
        assert a["on"] - a["off"] == int(a["enabled"])
        assert 0 <= t["rebuilds"] + t["rotations"] <= a["span_calls"] <= t["fused_calls"]
        assert 0 <= a["span_columns"] <= t["fused_columns"]
        if a["span_calls"]:
            assert maintenance > 0 and t["peak_capacity_bytes"] >= 24*t["peak_spans"] > 0
            assert t["rebuilds"] > 0
        if not a["on"]:
            assert maintenance == t["peak_capacity_bytes"] == a["span_calls"] == 0
    else:
        assert not a and maintenance == t["peak_capacity_bytes"] == 0
    division = t["division_output_ns"]/1e9
    assert 0 <= division <= t["upper_ns"]/1e9 <= d["seconds"]
    return {k:d[k] for k in ("seconds","warmup_seconds","compile_seconds","gc_seconds","allocations",
            "allocated_bytes","peak_rss_bytes","iterations","refactorizations","objective","primal_sha256",
            "objective_bits","status","input_sha256")} | dict(
        timing=t,adaptive=a,report_sha256=sha(path),trace_sha256=sha(trace),
        trace_records=d["fill_feasibility_trace"]["records"],upper_seconds=t["upper_ns"]/1e9,
        division_output_seconds=division,maintenance_seconds=maintenance,
        division_with_maintenance=division+maintenance,
        upper_with_publication=(t["upper_ns"]+t["publication_ns"])/1e9)


def main():
    assert sys.argv[1:] in ([],["verify"],["preflight"])
    verify = sys.argv[1:] == ["verify"]
    OUT.mkdir(exist_ok=True)
    with (OUT/"suite.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        ref, sources = models["prepare_inputs"]()
        subprocess.run(["julia","--startup-file=no",HERE/"fixtures.jl"],check=True)
        for p in (OLD/"free-worker.jl", HERE/"run.py", *sorted(HERE.glob("*.jl"))):
            sources[str(p)] = sha(p)
        records = {model:archived(model,sources) for model in INPUT}
        check = OUT/"net12-check.toml"
        smoke = validate(check,"candidate",1,ref,records["net12"][0])
        print("Verified live net12 output",smoke["adaptive"],flush=True)
        if sys.argv[1:] == ["preflight"]:
            return
        base.update(OUT=OUT,BASE=prior["HEAD"],validate=validate)
        result = dict(head=prior["HEAD"],cpu=base["CPU"],models={},check=smoke,complete=False)
        last_end = 0
        for model,(original,pins) in records.items():
            base["setup"] = lambda arm,pair,limit: setup(model,arm,pair)
            pairs = result["models"][model] = []
            for number,order in enumerate(prior["PAIRS"],1):
                runs = {}
                for arm in order:
                    path,cmd,settings = setup(model,arm,number)
                    if verify:
                        start = read(path.with_suffix(".started.json"))
                        stop = read(path.with_suffix(".process.json"))
                        assert start["cmd"] == cmd and start["settings"] == settings
                        assert start["sources"] == pins and start["head"] == prior["HEAD"]
                        assert start["cpu"] == base["CPU"] and stop["returncode"] == 0
                        row = validate(path,arm,0,ref,original)
                        assert row == read(path.with_suffix(".validated.json"))
                        assert 0 < row["seconds"] <= stop["wall_seconds"]
                    else:
                        row = base["run"](arm,number,0,ref,original,pins)
                    runs[arm] = row
                    start = read(path.with_suffix(".started.json"))
                    stop = read(path.with_suffix(".process.json"))
                    assert last_end <= start["started"] < stop["ended"]
                    last_end = stop["ended"]
                r,c = runs["reference"],runs["candidate"]
                changes = {k:dict(delta=c[k]-r[k],pct=100*(c[k]/r[k]-1) if r[k] else None)
                           for k in ("division_output_seconds","maintenance_seconds","division_with_maintenance",
                                     "upper_with_publication","seconds")}
                pairs.append(dict(order=order,runs=runs,changes=changes))
                print(model,number,c["adaptive"],changes,flush=True)
                if not verify:
                    save(OUT/"summary.json",result)
        result["complete"] = True
        if verify:
            assert read(OUT/"summary.json") == json.loads(json.dumps(result))
        else:
            save(OUT/"summary.json",result)
        print("VERIFIED 20 complete solves",flush=True)


if __name__ == "__main__":
    main()
