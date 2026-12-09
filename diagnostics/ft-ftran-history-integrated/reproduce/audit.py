"""Verify the pinned prototype and compare the compiled integration with its audits."""
from pathlib import Path
import json
import runpy

S = Path(__file__).resolve().parents[1]
R = S / "results"
ROOT = S.parents[1]
REF = json.loads((S / "reproduce/reference.json").read_text())
PREVIOUS = ROOT / REF["suite"]
EXPERIMENT = S.parent / "ft-ftran-history-240"
NIGHT = S.parent / "ft-night-screen"
old = runpy.run_path(str(PREVIOUS / "reproduce/audit.py"))
sha, toml, stamp, save, acquire, base, EXPORT = (old[k] for k in
    ("sha", "toml", "stamp", "save", "acquire", "base", "EXPORT"))
BENCHMARK = json.loads((EXPERIMENT / "results/summary.json").read_text())
COUNT_GROUPS = ("btran", "sparse_route", "unit_btran_oracle", "adaptive_ftran", "paired_ftran")


def check_pin(p):
    assert sha(ROOT / p["path"]) == p["sha256"], p["path"]


def verify():
    count = old["verify"]()
    for name in ("sources.json", "references.json"):
        for path, digest in json.loads((S/name).read_text()).items():
            assert sha(ROOT/path) == digest, path
    pins = (REF["entrypoint"], *REF["source_manifests"].values(), *REF["candidate_definition"],
            *REF["evidence"].values(), *REF["reusable_audits"].values(),
            *REF["runtime_interval_audits"].values())
    for p in pins:
        check_pin(p)
    for directory in ("kernel", "snapshot", "inputs"):
        def tree(p):
            return {f.relative_to(p): sha(f) for f in p.rglob("*") if f.is_file()}
        assert tree(S/directory) == tree(PREVIOUS/directory)
    original = PREVIOUS/"reproduce"
    integrated = S/"reproduce"
    changed = {p.name for p in original.glob("*.jl") if (integrated/p.name).read_bytes() != p.read_bytes()}
    assert changed == {"grouped-history.jl", "paired.jl", "adaptive.jl"}, changed
    assert BENCHMARK["verified"] and all(sha(path) == v for path, v in BENCHMARK["sources"].items())
    for model, d in BENCHMARK["models"].items():
        for name in ("reference", "candidate"):
            check_pin(d["audit_hashes"][name])
        for r in d["runs"].values():
            check_pin(r["report"])
    return count


def numeric_reference(model, interval):
    if interval == 640:
        assert model == "runtime"
        return NIGHT / "results/audit-640-forward.toml"
    assert interval == 240
    if model in ("runtime", "sc50a"):
        return ROOT / BENCHMARK["models"][model]["audit_hashes"]["candidate"]["path"]
    return ROOT / REF["reusable_audits"][model]["path"]


def compare(path, model, interval, audit):
    d = toml(path)
    reference = numeric_reference(model, interval)
    a = toml(reference)
    base.valid(dict(d, variant="candidate", kernel_lineage="kernel-candidate"))
    keys = base.FINAL + (base.TRACE if audit else ())
    checks = {k: d[k] == a[k] for k in keys}
    checks["arms"] = d["timed_audit"] == audit and d["problem"] == model
    checks["input_content"] = sha(S/"inputs"/(model+".mps")) == d["input_sha256"]
    checks["specialized_forward"] = d["adaptive_ftran"]["source_checks"]["single_history_grouped"]
    g = d["grouped_history"]
    checks["grouped"] = g["enabled"] and (g["calls"] > 0 if audit else g["calls"] == 0)
    if audit:
        for k in COUNT_GROUPS:
            checks[k+"_counts"] = d[k]["counts"] == a[k]["counts"]
        checks["unit_oracle"] = d["unit_btran_oracle"]["checked"] == a["unit_btran_oracle"]["checked"] > 0
        checks["capture_permutation"] = d["capture_permutation"] == a["capture_permutation"]
        checks["grouped_work"] = (g == a["grouped_history"] if model != "afiro"
                                  else 0 < g["group_reads"] <= g["original_reads"])
    save(path.with_suffix(".comparison.json"), dict(target=str(reference), interval=interval,
         passed=all(checks.values()), checks=checks))
    assert all(checks.values()), [k for k,v in checks.items() if not v]
    return d
