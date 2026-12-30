"""Verify the frozen single-RHS measurements after relocating the checkout or changing HEAD."""
from pathlib import Path
from statistics import mean


def verify(a):
    root, archive, measured = a["ROOT"], a["ARCHIVED"], a["MEASURED"]
    read, sha, toml, pin = a["read"], a["sha"], a["toml"], a["pinned_path"]
    previous = read(archive)
    profile = root / "diagnostics/ft-forward-reuse8-profile"
    replay = root / "diagnostics/ft-single-diagonal-replay"
    prior = root / "diagnostics/ft-paired-permutation-reuse8-full"
    model = root / "diagnostics/medium-equality-sparsification/inputs/medium.mps"
    certificate = pin(previous["evidence"]["medium_certificate"])
    trace = pin(previous["evidence"]["medium_pivot_trace"])
    ref = toml(certificate)
    assert ref["status"] == "OPTIMAL" and ref["original_certificate_last"] and ref["original_primal_feasible"]
    assert sha(model) == ref["input_sha256"]
    start = certificate.with_suffix(".started.json")
    baseline = read(start)
    for folder in (replay, measured):
        for line in (folder / "SHA256SUMS").read_text().splitlines():
            digest, name = line.split("  ", 1)
            assert sha(folder / name) == digest, name
    # The predecessor manifest is archived byte for byte. Everything else stays in place.
    pins = {"diagnostics/current-direct-ft.json": sha(archive)}
    for path in (a["PREVIOUS"]/"reproduce/audit.py", model, certificate, trace, start,
                 prior/"results/summary.json", prior/"timing.jl", prior/"run.py", prior/"kernel.jl",
                 prior/"results/prefix.toml", profile/"pivots.jl", profile/"run.py",
                 replay/"kernel.jl", replay/"SHA256SUMS"):
        pins[str(path.relative_to(root))] = sha(path)
    sources = {f: sha(measured/f) for f in ("run.py","timing.jl")}
    summary = read(measured / "results/summary.json")
    order = ["ref-1", "cache-1", "cache-2", "ref-2"]
    assert list(summary["runs"]) == order
    previous_end = 0
    for name in ["prefix", *order]:
        output = measured / "results" / (name + ".toml")
        receipt = read(output.with_suffix(".started.json"))
        proc = read(output.with_suffix(".process.json"))
        assert receipt["head"] == a["BASE"] and receipt["sources"] == sources and receipt["pins"] == pins
        assert proc["returncode"] == 0 and previous_end <= proc["started"] < proc["ended"]
        previous_end = proc["ended"]
        old = Path(baseline["cmd"][8].split("=",1)[1]).parents[2]
        recorded = Path(receipt["cmd"][8].split("=",1)[1]).parents[2]
        def relocate(s):
            return s.replace(str(old)+"/",str(recorded)+"/")
        cmd = [relocate(s) for s in baseline["cmd"]]
        cmd[9] = str(recorded / measured.relative_to(root) / "timing.jl")
        cmd[-2:] = [str(recorded / output.relative_to(root)), "1"]
        assert cmd[:3] == ["taskset","-c","2"] and cmd[8] == "--project="+str(recorded/previous["working_project"])
        enabled = not name.startswith("ref")
        prefix = name == "prefix"
        settings = {k:relocate(v) for k,v in baseline["settings"].items() if not k.startswith(("FT_RHS_","FT_PERM_"))}
        settings.update(FT_FORWARD_PROFILE_LIMIT="960" if prefix else "0", FT_SINGLE_CACHE=str(int(enabled)))
        assert (receipt["cmd"], receipt["settings"]) == (cmd, settings)
        assert settings["FT_REFACTOR_INTERVAL"]=="240" and settings["FT_BTRAN_MONITOR_MODE"]=="refactor"
        d = toml(output)
        assert 0 < d["seconds"] <= proc["wall_seconds"]
        assert d["paired_permutation_reuse8"] and d["paired_upper_singleton_cache"]
        assert d["julia_threads"] == d["blas_threads"] == 1
        assert d["backend_fallbacks"] == d["mode_failures"] == 0
        target = replay/"results/smoke.toml" if prefix else certificate
        expected = toml(target) if prefix else ref
        keys = a["NUMERICAL_KEYS"]
        if prefix:
            keys = tuple(k for k in keys if k not in ("objective_bits","primal_sha256","original_primal_feasible"))
            assert d["status"]=="ITERATION_LIMIT" and d["iterations"]==960
        a["compare"](d, expected, keys+("pivots","btran_alarm_refactorizations","julia","blas","architecture","adaptive_spans"))
        assert a["monitor"](d) == a["monitor"](expected)
        assert output.with_suffix(a["TRACE"]).read_bytes() == target.with_suffix(a["TRACE"]).read_bytes()
        timing = d["single_timed"]
        assert timing["candidate"] == enabled
        groups = timing["groups"]
        assert groups["reduced"]["calls"] == (41 if prefix else 39671)
        assert groups["original"]["calls"] == (0 if prefix else 5460)
        assert groups["original"]["used"] == 0
        assert groups["reduced"]["used"] == ((34 if prefix else 38853) if enabled else 0)
        assert groups["reduced"]["columns"] == ((11654001 if prefix else 10831604675) if enabled else 0)
        for group,n in (("original",586972),("reduced",343462)):
            g = groups[group]
            assert g["rows"] == n*g["calls"] and g["used"] <= g["columns"] <= g["used"]*n
            assert 0 <= g["used_upper_ns"] <= g["used_single_ns"] <= g["single_ns"]
            assert g["used_upper_ns"] <= g["upper_ns"] <= g["single_ns"]
        total = {k:sum(g[k] for g in groups.values()) for k in groups["reduced"]}
        u,f = total["upper_ns"]/1e9,total["single_ns"]/1e9
        assert 0 < u < f < d["seconds"]
        if not prefix:
            row = summary["runs"][name]
            assert (row["upper"],row["single"],row["solve"]) == (u,f,d["seconds"])
            assert (row["calls"],row["uses"],row["columns"]) == (total["calls"],total["used"],total["columns"])
            assert (row["rest_single"],row["rest_solve"]) == (f-u,d["seconds"]-f)
    for group,indices in (("1",[1]),("2",[2]),("mean",[1,2])):
        for metric,stats in summary["pairs"][group].items():
            r,c = (mean(summary["runs"][f"{arm}-{i}"][metric] for i in indices) for arm in ("ref","cache"))
            assert stats == dict(reference=r,candidate=c,delta=c-r,pct=100*(c-r)/r)
    print("Verified both measured single U pairs and the medium certificate.",flush=True)
    return summary
