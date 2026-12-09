"""Verify the pinned integrated direct FT prototype and its reference."""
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
EXPERIMENT = S.parent / "ft-btran-fused-capture"
old = runpy.run_path(str(PREVIOUS / "reproduce/audit.py"))
sha, save, acquire, toml, stamp, base, EXPORT = (
    old[name] for name in ("sha", "save", "acquire", "toml", "stamp", "base", "EXPORT"))


def verify():
    production = old["verify"]()
    for name in ("sources.json", "references.json"):
        for path, digest in json.loads((S / name).read_text()).items():
            assert sha(ROOT / path) == digest, path
    for pin in (REF["entrypoint"], *REF["source_manifests"].values(),
                *REF["candidate_definition"], *REF["evidence"].values(),
                *REF["reusable_audits"].values()):
        assert sha(ROOT / pin["path"]) == pin["sha256"], pin["path"]
    for model, pin in REF["reusable_audits"].items():
        assert sha(S / "inputs" / f"{model}.mps") == pin["input_sha256"]
    for directory in ("kernel", "snapshot", "inputs"):
        original = PREVIOUS / directory
        local = S / directory
        def files(path):
            return {p.relative_to(path): sha(p) for p in path.rglob("*") if p.is_file()}
        assert files(local) == files(original), directory
    return production


def compare(path, model):
    d = toml(path)
    target = EXPERIMENT / "results" / f"audit-{model}.toml"
    a = toml(target)
    base.valid(dict(d, variant="candidate", kernel_lineage="kernel-candidate"))
    checks = {key: d[key] == a[key] for key in base.FINAL + base.TRACE}
    checks.update({f"{key}_counts": d[key]["counts"] == a[key]["counts"]
                   for key in ("btran", "sparse_route", "unit_btran_oracle",
                               "adaptive_ftran", "paired_ftran")})
    checks["oracle_checked"] = d["unit_btran_oracle"]["checked"] == a["unit_btran_oracle"]["checked"] > 0
    proof = toml(EXPERIMENT / "results" / f"audit-{model}.toml.fusion.toml")
    checks["shared_copy"] = all(d["capture_permutation"][key] == proof[key] for key in proof)
    # These fields count objects that happen to be reachable after the last GC.
    transient = {"adaptive_ftran": {"audit_scratch_bytes", "proof_contexts_alive"},
                 "paired_rhs_layout": {"live_payload_bytes"}}
    for group, excluded in transient.items():
        checks[group] = ({k: v for k, v in d[group].items() if k not in excluded} ==
                         {k: v for k, v in a[group].items() if k not in excluded})
    memory = {group: {k: {"reference": a[group][k], "integrated": d[group][k]}
                      for k in sorted(excluded)} for group, excluded in transient.items()}
    save(path.with_suffix(".comparison.json"),
         dict(target=str(target), passed=all(checks.values()), checks=checks, gc_snapshot=memory))
    assert all(checks.values()), [k for k, matches in checks.items() if not matches]
    return d


if __name__ == "__main__":
    subprocess.run([sys.executable, str(S / "run.py"), "audit"], check=True)
