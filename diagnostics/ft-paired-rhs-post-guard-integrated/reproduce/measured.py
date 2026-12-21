"""Revalidate the post_guard runs against the archived prototype and receipts."""
from pathlib import Path
import runpy


def verify(a):
    root, archive, measured = a["ROOT"], a["ARCHIVED"], a["MEASURED"]
    read, sha, toml, trace = a["read"], a["sha"], a["toml"], a["TRACE"]
    previous = read(archive)
    ref_path = a["pinned_path"](previous["evidence"]["medium_certificate"])
    ref = toml(ref_path)
    trajectory = a["pinned_path"](previous["evidence"]["medium_pivot_trace"])
    model = root/"diagnostics/medium-equality-sparsification/inputs/medium.mps"
    assert sha(model) == ref["input_sha256"]
    baseline = read(ref_path.with_suffix(".started.json"))
    old_root = Path(baseline["cmd"][8].split("=",1)[1]).parents[2]
    run = runpy.run_path(str(measured/"run.py"))
    assert run["BASE"] == a["BASE"]
    assert run["PLAN"] == (("post_guard",0),("reference",1),("post_guard",1),("post_guard",2),("reference",2))
    results = measured/"results"
    pairs = {}
    last = 0
    for arm, repeat in run["PLAN"]:
        path, start, stop = a["artifacts"](results/f"medium-{arm}-{repeat}.toml")
        receipt, done = read(start), read(stop)
        assert last < receipt["started"] < done["ended"] and done["returncode"] == 0
        last = done["ended"]
        checkout = Path(receipt["cmd"][8].split("=",1)[1]).parents[2]
        experiment = Path(receipt["cmd"][9]).parent

        def relocate(s):
            return s.replace(str(old_root)+"/",str(checkout)+"/")

        limit = 0 if repeat else 960
        cmd = [relocate(s) for s in baseline["cmd"]]
        cmd[9] = str(experiment/"worker.jl")
        cmd[-2:] = [str(experiment/"results"/path.name),str(repeat or 1)]
        settings = {k:relocate(v) for k,v in baseline["settings"].items()
                    if not k.startswith("FT_RHS_")}
        settings.update(FT_RHS_LIMIT=str(limit),FT_RHS_ARM=arm)
        assert receipt["cmd"] == cmd and cmd[:3] == ["taskset","-c","2"]
        assert cmd[8] == "--project="+str(checkout/previous["working_project"])
        assert settings["FT_BTRAN_MONITOR_MODE"] == "refactor"
        assert receipt["settings"] == settings and settings["FT_REFACTOR_INTERVAL"] == "240"
        assert receipt["head"] == a["BASE"]
        sources = receipt["sources"]
        for name, digest in sources.items():
            local = archive if name == "diagnostics/current-direct-ft.json" else root/name
            if name.startswith("suite:"):
                local = measured/name[6:]
            assert sha(local) == digest, name
        assert sources["diagnostics/current-direct-ft.json"] == sha(archive)
        for file in ("worker.jl","timing.jl","kernel.jl","run.py","fixtures.jl"):
            assert sources["suite:"+file] == sha(measured/file)
        screen = root/"diagnostics/ft-paired-rhs-fixed-next-screen/kernel.jl"
        assert sources[str(screen.relative_to(root))] == sha(screen)
        assert (measured/"kernel.jl").read_bytes() == screen.read_bytes()
        row = run["validate"](path,limit,ref,trajectory,arm)
        assert row == read(path.with_suffix(".validated.json"))
        assert row["seconds"] <= done["wall_seconds"]
        if repeat:
            pairs.setdefault(str(repeat),{})[arm] = row
    for pair in pairs.values():
        r,c = pair["reference"],pair["post_guard"]
        pair["changes"] = {k:dict(seconds=c[k]-r[k],percent=100*(c[k]/r[k]-1))
                           for k in ("preparation","rest","seconds")}
    assert len({p[k]["timing"]["divides"] for p in pairs.values() for k in ("reference","post_guard")}) == 1
    for pair in pairs.values():
        assert pair["post_guard"]["timing"]["applied"] == 172593
    assert pairs == read(results/"summary.json")
    print("Verified both reversed FT/240 pairs and post_guard bit checks.", flush=True)
    return pairs
