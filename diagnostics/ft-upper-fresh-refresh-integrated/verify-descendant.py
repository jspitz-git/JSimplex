"""Verify the stored direct FT audits from an unchanged descendant.

Run with python3 -B diagnostics/ft-upper-fresh-refresh-integrated/verify-descendant.py.
The historical verifier reads its recorded baseline from temporary Git metadata.
Its inputs and evidence are read from the current checkout.
"""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


SUITE = Path(__file__).resolve().parent
ROOT = SUITE.parents[1]
BASELINE = "e698721f09a95b2c1d7080a2be55b1eed47d0086"
PROTECTED = ("src/", "test/", "Project.toml")
GIT_ENV = {**os.environ, "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_REPLACE_OBJECTS": "1"}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, env=GIT_ENV)


def verify_checkout():
    head = git("rev-parse", "--verify", "HEAD^{commit}").decode().strip()
    ancestry = subprocess.run(
        ["git", "merge-base", "--is-ancestor", BASELINE, head], cwd=ROOT, env=GIT_ENV
    )
    if ancestry.returncode == 1:
        raise SystemExit(f"HEAD {head} must be {BASELINE} or its descendant.")
    ancestry.check_returncode()

    committed = git(
        "diff", "--no-ext-diff", "--no-textconv", "--name-only",
        BASELINE, head, "--", *PROTECTED,
    )
    if committed:
        raise SystemExit(f"Committed paths differ from the audited baseline:\n{os.fsdecode(committed).rstrip()}")

    pending = git("status", "--porcelain=v1", "--untracked-files=all", "--ignored", "--", *PROTECTED)
    if pending:
        raise SystemExit(f"Working tree or index differs on audited paths:\n{os.fsdecode(pending).rstrip()}")

    # The historical SHA-256 list covers src/ and test/. Check the project
    # descriptor byte-for-byte as well, including edits hidden by Git filters.
    if (ROOT / "Project.toml").read_bytes() != git("show", f"{BASELINE}:Project.toml"):
        raise SystemExit("Working tree Project.toml differs from the audited baseline.")
    return head


def main():
    head = verify_checkout()
    objects = Path(os.fsdecode(git("rev-parse", "--path-format=absolute", "--git-path", "objects").rstrip(b"\n")))
    git_env_names = git("rev-parse", "--local-env-vars").decode().splitlines()
    historical_env = {name: value for name, value in GIT_ENV.items() if name not in git_env_names}
    historical_env["GIT_NO_REPLACE_OBJECTS"] = "1"

    # The historical harness and its source hashes stay intact. Only the
    # subprocess that checks its evidence sees the recorded baseline as HEAD.
    with tempfile.TemporaryDirectory(prefix="jsimplex-ft-audit-") as directory:
        metadata = Path(directory)
        subprocess.run(
            ["git", "init", "--quiet", "--bare", "--template=", str(metadata)],
            cwd=ROOT, env=historical_env, check=True,
        )
        (metadata / "objects" / "info" / "alternates").write_bytes(os.fsencode(objects) + b"\n")
        (metadata / "HEAD").write_text(BASELINE + "\n", encoding="ascii")
        historical_env.update(GIT_DIR=str(metadata), GIT_WORK_TREE=str(ROOT))
        print(f"Verified checkout {head} against FT baseline {BASELINE}.", flush=True)
        result = subprocess.run(
            [sys.executable, "-E", "-B", str(SUITE / "verify-entrypoints.py"), "verify"],
            cwd=ROOT, env=historical_env,
        )
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
