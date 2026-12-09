"""Verify the pinned grouped BTRAN prototype and compare its numerical audits."""
from pathlib import Path
import json
import runpy
import subprocess
import sys

S = Path(__file__).resolve().parents[1]
R = S / "results"
ROOT = S.parents[1]
REF = json.loads((S / "reproduce/reference.json").read_text())
PREVIOUS = ROOT / REF["suite"]
EXPERIMENT = S.parent / "ft-btran-grouped-history"
FIXED = S.parent / "ft-btran-upper-replay"
old = runpy.run_path(str(PREVIOUS / "reproduce/audit.py"))
sha, toml, stamp, save, acquire, base, EXPORT = (
    old[k] for k in ("sha","toml","stamp","save","acquire","base","EXPORT"))


def verify():
    production = old["verify"]()
    for name in ("sources.json","references.json"):
        for path,digest in json.loads((S/name).read_text()).items():
            assert sha(ROOT/path) == digest, path
    for p in (REF["entrypoint"],*REF["source_manifests"].values(),*REF["candidate_definition"],
              *REF["evidence"].values(),*REF["reusable_audits"].values()):
        assert sha(ROOT/p["path"]) == p["sha256"], p["path"]
    for directory in ("kernel","snapshot","inputs"):
        def files(p):
            return {f.relative_to(p):sha(f) for f in p.rglob("*") if f.is_file()}
        assert files(S/directory) == files(PREVIOUS/directory), directory
    return production


def reference(model, interval):
    if interval == 640:
        assert model == "runtime"
        return EXPERIMENT/"results/audit-runtime.toml"
    assert interval == 240
    return ROOT/REF["reusable_audits"][model]["path"]


def compare(path, model, interval=240):
    d = toml(path)
    a = toml(reference(model,interval))
    base.valid(dict(d,variant="candidate",kernel_lineage="kernel-candidate"))
    checks = {k:d[k] == a[k] for k in base.FINAL + base.TRACE}
    for k in ("btran","sparse_route","unit_btran_oracle","adaptive_ftran","paired_ftran"):
        checks[k+"_counts"] = d[k]["counts"] == a[k]["counts"]
    checks["unit_oracle"] = d["unit_btran_oracle"]["checked"] == a["unit_btran_oracle"]["checked"] > 0
    checks["capture_permutation"] = d["capture_permutation"] == a["capture_permutation"]
    checks["layout"] = all(d["paired_rhs_layout"][k] == a["paired_rhs_layout"][k]
                           for k in ("interleaved","simd","audit_calls","audit_fallbacks",
                                     "observed_payload_max_bytes"))
    group = d["grouped_history"]
    checks["group_active"] = group["enabled"] and group["calls"] > 0
    checks["group_reads"] = 0 < group["group_reads"] <= group["original_reads"]
    if interval == 640:
        checks["group_work"] = group == a["cost_profile"]["grouped_history"]
    save(path.with_suffix(".comparison.json"),dict(target=str(reference(model,interval)),
        interval=interval,passed=all(checks.values()),checks=checks))
    assert all(checks.values()), {k:v for k,v in checks.items() if not v}
    return d


if __name__ == "__main__":
    subprocess.run([sys.executable,str(S/"run.py"),"audits"],check=True)
