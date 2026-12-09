"""Verify the new upper-diagonal overlay and its pinned predecessor."""
import json
from pathlib import Path
import runpy

S = Path(__file__).resolve().parents[1]
ROOT = S.parents[1]
REF = json.loads((S / "previous-prototype.json").read_text())
old = runpy.run_path(str(ROOT / REF["suite"] / "reproduce/audit.py"))
sha, toml, save, stamp, acquire, base, EXPORT = (old[k] for k in (
    "sha", "toml", "save", "stamp", "acquire", "base", "EXPORT"))


def verify():
    inherited = old["verify"]()
    for name in ("sources.json", "references.json"):
        for path, digest in json.loads((S / name).read_text()).items():
            assert sha(ROOT / path) == digest, path
    for p in (REF["entrypoint"], REF["monitor_entrypoint"], *REF["source_manifests"].values(),
              *REF["reusable_audits"].values(), *REF["runtime_interval_audits"].values()):
        assert sha(ROOT / p["path"]) == p["sha256"], p["path"]
    return inherited


if __name__ == "__main__":
    print(f"Verified integrated U transpose shortcut and {verify()} inherited source pins")
