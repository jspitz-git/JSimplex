"""Verify the integrated successor and its immutable predecessor."""
import json
from pathlib import Path
import runpy

S = Path(__file__).resolve().parents[1]
ROOT = S.parents[1]
PREVIOUS = S.with_name("ft-ftran-history-integrated")
REF = json.loads((S / "previous-prototype.json").read_text())
old = runpy.run_path(str(PREVIOUS / "reproduce/audit.py"))
sha, toml, save, stamp, acquire, base, EXPORT = (old[k] for k in
    ("sha", "toml", "save", "stamp", "acquire", "base", "EXPORT"))


def verify():
    inherited = old["verify"]()
    for file in ("sources.json", "references.json"):
        for path, digest in json.loads((S / file).read_text()).items():
            assert sha(ROOT / path) == digest, path
    # Keep the existing verifier's return value for callers that check the
    # inherited baseline coverage. The overlay pins are verified above.
    return inherited


if __name__ == "__main__":
    print(f"Verified the integrated overlay and {verify()} inherited source pins")
