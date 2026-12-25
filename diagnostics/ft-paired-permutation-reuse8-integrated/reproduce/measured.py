"""Verify the frozen ABBA runs after the active manifest and checkout have changed."""
from pathlib import Path
import runpy
import subprocess
import sys


def verify(a):
    root, archive, measured = a["ROOT"], a["ARCHIVED"], a["MEASURED"]
    read, sha, toml, pin = a["read"], a["sha"], a["toml"], a["pinned_path"]
    previous = read(archive)
    ref_path = pin(previous["evidence"]["medium_certificate"])
    ref = toml(ref_path)
    trajectory = pin(previous["evidence"]["medium_pivot_trace"])
    model = root/"diagnostics/medium-equality-sparsification/inputs/medium.mps"
    assert sha(model) == ref["input_sha256"]
    baseline = read(ref_path.with_suffix(".started.json"))
    old_root = Path(baseline["cmd"][8].split("=",1)[1]).parents[2]
    run = runpy.run_path(str(measured/"run.py"))
    assert run["BASE"] == a["BASE"] and run["ROOT"] == root
    assert run["RUNS"] == [("reuse8",0,960),("reference",1,0),("reuse8",1,0),("reuse8",2,0),("reference",2,0)]
    for name,digest in read(measured/"checksums.json").items():
        assert sha(measured/name) == digest, name
    assert sha(measured/"kernel.jl") == read(measured/"screen-checksums.json")["kernel.jl"]
    sources = {f:sha(measured/f) for f in ("run.py","worker.jl","pivots.jl","timing.jl","kernel.jl","fixtures.jl","screen-checksums.json")}
    # The only relocated pin is the byte-for-byte archive of the former active manifest.
    pins = {"diagnostics/current-direct-ft.json":sha(archive)}
    prior = root/"diagnostics/ft-paired-permutation-fixed-full"
    for path in (a["PREVIOUS"]/"reproduce/audit.py",model,ref_path,trajectory,ref_path.with_suffix(".started.json"),
                 prior/"results/summary.json",prior/"timing.jl",prior/"run.py",prior/"kernel.jl"):
        pins[str(path.relative_to(root))] = sha(path)
    def relocate(v):
        return v.replace(str(old_root)+"/",str(root)+"/")
    for arm, repeat, limit in run["RUNS"]:
        report = measured/"results"/("prefix.toml" if limit else f"medium-{arm}-{repeat}.toml")
        cmd = [relocate(s) for s in baseline["cmd"]]
        cmd[9] = str(measured/"worker.jl")
        cmd[-2:] = [str(report),str(repeat or 1)]
        settings = {k:relocate(v) for k,v in baseline["settings"].items() if not k.startswith(("FT_RHS_","FT_PERM_"))}
        settings.update(FT_RHS_LIMIT=str(limit),FT_PERM_ARM=arm)
        assert cmd[:3] == ["taskset","-c","2"] and cmd[8] == "--project="+str(root/previous["working_project"])
        assert settings["FT_BTRAN_MONITOR_MODE"] == "refactor" and settings["FT_REFACTOR_INTERVAL"] == "240"
        run["validate"](report,ref,trajectory,dict(pins=pins,sources=sources,cmd=cmd,settings=settings),limit)
        if arm == "reuse8":
            timing = toml(report)["perm_time"]
            assert timing["reuse8_calls"] == timing["calls"]
        assert 0 < toml(report)["seconds"] <= read(report.with_suffix(".process.json"))["wall_seconds"]
    subprocess.run([sys.executable,"-B",measured/"analyze.py","--verify"],cwd=root,check=True)
    return read(measured/"results/summary.json")
