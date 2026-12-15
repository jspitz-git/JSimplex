"""Verify the frozen adaptive experiment, including receipts from other checkout paths."""
from pathlib import Path
import runpy


def verify(a):
    root, archive, measured = a["ROOT"], a["ARCHIVED"], a["MEASURED"]
    read, sha, toml, trace = a["read"], a["sha"], a["toml"], a["TRACE"]
    evidence = read(archive)["evidence"]
    precedent = a["pinned_path"](evidence["medium_certificate"])
    ref = toml(precedent)
    expected_trace = a["pinned_path"](evidence["medium_pivot_trace"]).read_bytes()
    run = runpy.run_path(str(measured / "run.py"))
    # Reuse the measured command builder with the archived baseline receipt.
    run["prior"]["setup"].__globals__["receipt"] = precedent.with_suffix(".started.json")
    out = measured / "results"
    summary = read(out / "summary.json")
    assert summary["head"] == a["BASE"] and summary["complete"] and summary["cpu"] == 2
    assert list(summary["models"]) == list(run["INPUT"])
    end = 0
    for model, input_path in run["INPUT"].items():
        folder = run["models"]["FULL"] if model == "medium" else run["OLD"]
        baseline = folder / "results" / f"{model}-reference-1.toml"
        index = read(folder / "results/summary.json")
        old_pairs = index["pairs"] if model == "medium" else index["models"][model]
        saved = old_pairs[0]["runs"]["reference"]
        assert sha(baseline) == saved["report_sha256"]
        assert sha(baseline.with_suffix(trace)) == saved["trace_sha256"]
        assert toml(baseline)["input_sha256"] == sha(input_path)
        if model == "medium":
            assert baseline.with_suffix(trace).read_bytes() == expected_trace
            a["compare"](toml(baseline), ref, a["NUMERICAL_KEYS"] + ("btran_alarm_refactorizations",))
            assert a["monitor"](toml(baseline)) == a["monitor"](ref)
        if model == "net12":
            assert summary["check"] == run["validate"](out/"net12-check.toml","candidate",1,ref,baseline)
            assert summary["check"]["adaptive"]["checks"] == 55
        pairs = summary["models"][model]
        assert [p["order"] for p in pairs] == [["reference","candidate"],["candidate","reference"]]
        for number, pair in enumerate(pairs,1):
            for arm in pair["order"]:
                path, cmd, settings = run["setup"](model,arm,number)
                report, start, stop = a["artifacts"](path)
                receipt, done = read(start), read(stop)
                checkout = Path(receipt["cmd"][9]).parents[2]

                def archived(value):
                    return value.replace(str(root)+"/",str(checkout)+"/")

                assert receipt["head"] == a["BASE"] and receipt["cpu"] == 2
                assert receipt["cmd"] == [archived(v) for v in cmd]
                assert receipt["settings"] == {k:archived(v) for k,v in settings.items()}
                assert end <= receipt["started"] < done["ended"] and done["returncode"] == 0
                end = done["ended"]
                for name, digest in receipt["sources"].items():
                    rel = Path(name).relative_to(checkout)
                    local = archive if rel == Path("diagnostics/current-direct-ft.json") else root/rel
                    assert sha(local) == digest, rel
                for source in (input_path, Path(cmd[9]), measured/"adaptive.jl", measured/"controller.jl",
                               baseline, baseline.with_suffix(trace), root/"diagnostics/current-direct-ft.json"):
                    assert archived(str(source)) in receipt["sources"]
                row = run["validate"](report,arm,0,ref,baseline)
                assert row == pair["runs"][arm] == read(path.with_suffix(".validated.json"))
                assert row["seconds"] <= done["wall_seconds"]
            for key, change in pair["changes"].items():
                r,c = (pair["runs"][arm][key] for arm in ("reference","candidate"))
                assert change == dict(delta=c-r,pct=100*(c/r-1) if r else None)
        assert pairs[0]["runs"]["candidate"]["adaptive"] == pairs[1]["runs"]["candidate"]["adaptive"]
    print("Verified 20 full FT/240 solves and the independent bit checks on net12.", flush=True)
    return summary
