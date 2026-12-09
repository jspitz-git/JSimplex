"""Verify the integrated fresh upper refresh and its pinned predecessor."""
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
    for filename in ("sources.json", "references.json"):
        files = json.loads((S / filename).read_text())
        for path, digest in files.items():
            assert sha(ROOT / path) == digest, path
    pins = (REF["entrypoint"], REF["monitor_entrypoint"], REF["medium_entrypoint"], *REF["source_manifests"].values(),
            *REF["reusable_audits"].values(), *REF["runtime_interval_audits"].values())
    for record in pins:
        assert sha(ROOT / record["path"]) == record["sha256"], record["path"]
    return inherited


if __name__ == "__main__":
    print(f"Verified the integrated fresh upper refresh and {verify()} inherited source pins")
