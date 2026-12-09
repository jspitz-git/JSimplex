"""Reversed FT/240 timing pairs plus untimed numerical audits."""
from pathlib import Path
import json
import os
import runpy
import signal
import subprocess
import sys
import time

suite = Path(__file__).resolve().parent
root = suite.parents[1]
results = suite / "results"
night_dir = suite.parent / "ft-night-screen"
night = runpy.run_path(str(night_dir / "run.py"))
ref = json.loads((suite / "reference.json").read_text())
prototype = root / ref["suite"]
sha, save, toml, driver = (night[k] for k in ("sha", "save", "toml", "driver"))
current = root / "diagnostics/current-direct-ft.json"
large = suite.parent / "ft-local-incidence-large-miplib/inputs"
models = {name: (prototype / f"inputs/{name}.mps", "auto") for name in ("runtime", "sc50a")}
models.update({name: (large / f"{name}.mps", "free") for name in ("net12", "bab5")})
order = (("reference", 1), ("forward", 1), ("forward", 2), ("reference", 2))
keys = driver["base"].FINAL
trace = driver["base"].TRACE
count_groups = ("btran", "sparse_route", "unit_btran_oracle", "adaptive_ftran", "paired_ftran")
hooks = ["paired-layout", "single-adaptive", "single-generic-1", "single-generic-2"]


def verify_inputs():
    assert current.read_bytes() == (suite / "reference.json").read_bytes()
    assert json.loads((night_dir / "reference.json").read_text()) == ref
    sources = night["verify"]()
    evidence = []
    for label in ("full-640-forward-alt-1", "full-640-forward-alt-2", "audit-640-forward"):
        p = night_dir / f"results/{label}.toml"
        markers = [p.with_suffix(f".{t}.json") for t in ("started", "process")]
        start, end = (json.loads(f.read_text()) for f in markers)
        assert end["returncode"] == 0 and end["reason"] is None
        assert start["sources"] == sources and start["environment"]["FT_NIGHT_ARM"] == "forward"
        d=toml(p)
        assert d["original_certificate_last"] and d["night_checks"] == ["forward_pair", "forward_single"]
        evidence.extend((p, *markers))
    files = [suite / n for n in ("reference.json", "worker.jl", "run.py")]
    for name, (path, _) in models.items():
        files.append(path)
        if name in ref["reusable_audits"]:
            assert sha(path) == ref["reusable_audits"][name]["input_sha256"]
    return {**sources, **{str(f): sha(f) for f in (*files, *evidence)}}


def from_pin(model):
    entry = ref["reusable_audits"].get(model)
    return toml(root / entry["path"]) if entry else None


def equal(d, previous, selected):
    mismatches = [k for k in selected if d[k] != previous[k]]
    assert not mismatches, mismatches


def accept(d, model, arm, repeat, audit):
    assert d["experiment_arm"] == arm and d["repeat"] == repeat
    assert d["experiment_patches"] == (["forward_pair", "forward_single"] if arm == "forward" else [])
    assert d["input_sha256"] == sha(models[model][0]) and d["problem"] == model
    assert d["mode"] == ("audit" if audit else "plain") and d["timed_audit"] == audit
    assert d["core_options"] == from_pin("runtime")["core_options"]
    assert d["status"] == "OPTIMAL" and d["original_primal_feasible"] and d["original_certificate_last"]
    assert d["julia_threads"] == d["blas_threads"] == 1 and d["mode_failures"] == 0
    assert d["grouped_history"]["enabled"] and d["paired_rhs_layout"]["interleaved"]
    clock = d["ftran_clock"]
    assert clock["enabled"] == (not audit)
    if not audit:
        assert clock["hooks"] == hooks
        assert all(clock[k] > 0 for k in ("single_calls", "paired_calls", "single_ns", "paired_ns"))
        assert (clock["single_ns"] + clock["paired_ns"]) / 1e9 <= d["seconds"]
    reference = from_pin(model)
    if reference:
        equal(d, reference, keys + (trace if audit else ()))
    return d


def environment(model, arm, audit):
    path, fmt = models[model]
    env = dict(ref["plain_environment"], FT_NIGHT_ARM=arm,
        FT_FTRAN_WORKER=str(root / ref["entrypoint"]["path"]), FT_FTRAN_TIMED="0" if audit else "1",
        FT_FTRAN_MODEL_PATH=str(path), FT_FTRAN_MODEL_FORMAT=fmt)
    if audit:
        env.update(driver["base"].role_flags("candidate", True))
        env.update(FT_SUPPORT_WORK="1", FT_ADAPT_AUDIT="1", FT_ADAPT_WORK="1")
    return env


def read(label, model, arm, repeat, audit, sources):
    p = results / f"{label}.toml"
    started, finished = [json.loads(p.with_suffix(f".{x}.json").read_text()) for x in ("started", "process")]
    assert started["sources"] == sources and started["env"] == environment(model, arm, audit)
    assert finished["returncode"] == 0 and finished["reason"] is None
    assert started["start"] < finished["end"] and str(p) in started["cmd"]
    return accept(toml(p), model, arm, repeat, audit), (started["start"], finished["end"], started["cpu"])


def run(label, model, arm, repeat, audit, cpu, locks, sources):
    p = results / f"{label}.toml"
    start, end = (p.with_suffix(f".{x}.json") for x in ("started", "process"))
    if not end.exists():
        assert not p.exists() and not start.exists() and night["memory_ok"]()
        env = environment(model, arm, audit)
        cmd = ["julia", "--startup-file=no", "--compiled-modules=existing", "-O1", "-g0",
               "--project="+str(root / ref["working_project"]), str(suite / "worker.jl"),
               "candidate", "audit" if audit else "plain", model, str(p), str(repeat)]
        save(start, dict(env=env, cmd=cmd, cpu=cpu, sources=sources, start=time.monotonic_ns()))
        print("START", label, flush=True)
        reason = None
        base_env = {k: v for k, v in os.environ.items() if not k.startswith("FT_")}
        with p.with_suffix(".log").open("x") as log, subprocess.Popen(cmd, cwd=root,
                env={**base_env, **env}, stdout=log, stderr=subprocess.STDOUT, preexec_fn=night["limit"],
                pass_fds=tuple(f.fileno() for f in locks), start_new_session=True) as job:
            while job.poll() is None:
                if not night["memory_ok"]():
                    reason = "memory guard"
                    os.killpg(job.pid, signal.SIGTERM)
                    try:
                        job.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        os.killpg(job.pid, signal.SIGKILL)
                        job.wait()
                    break
                time.sleep(1)
        save(end, dict(returncode=job.returncode, reason=reason, end=time.monotonic_ns()))
        assert job.returncode == 0 and reason is None, label
    d, _ = read(label, model, arm, repeat, audit, sources)
    print(f"PASS {label}: {d['iterations']} iterations, {d['seconds']:.6f}s, {d['ftran_clock']}", flush=True)
    return d


def main(mode, selected):
    (results / "suite.lock").touch(exist_ok=True)
    locks = driver["acquire"]()
    sources = verify_inputs()
    cpu = min(os.sched_getaffinity(0))
    os.sched_setaffinity(0, {cpu})
    for model in (selected or models):
        def launch(label, arm, repeat, audit):
            return run(label, model, arm, repeat, audit, cpu, locks, sources)
        if mode == "pairs":
            a = None
            for arm, repeat in order:
                d = launch(f"{model}-{arm}-{repeat}", arm, repeat, False)
                if a is None:
                    a = d
                equal(d, a, keys)
        elif mode == "audit":
            a = from_pin(model)
            if a is None:
                a = launch(f"{model}-audit-reference", "reference", 0, True)
            d = launch(f"{model}-audit-forward", "forward", 0, True)
            equal(d, a, keys + trace)
            for k in count_groups:
                assert d[k]["counts"] == a[k]["counts"], k
            assert d["unit_btran_oracle"]["checked"] == a["unit_btran_oracle"]["checked"] > 0
        else:
            assert mode == "verify"
    assert verify_inputs() == sources

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
