"""Verify the stored direct FT audits from an unchanged descendant.

Run with python3 -B diagnostics/ft-upper-fresh-refresh-integrated/verify-descendant.py.
The historical verifier reads its recorded baseline from temporary Git metadata.
Recorded repository paths are resolved inside the current checkout.
"""

import os
from pathlib import Path, PurePosixPath
import runpy
import subprocess
import sys
import tempfile
from unittest.mock import patch


SUITE = Path(__file__).resolve().parent
ROOT = SUITE.parents[1]
RECORDED_ROOT = PurePosixPath("/home/jspitz/JSimplex.jl")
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


def recorded_path(path):
    return str(RECORDED_ROOT.joinpath(*Path(path).relative_to(ROOT).parts))


def verify_archived():
    run_path = runpy.run_path
    hash_driver = SUITE.with_name("ft-pair-layout-integrated") / "reproduce/audit.py"

    def load_archive(path, *args, **kwargs):
        module = run_path(path, *args, **kwargs)
        if Path(path) == hash_driver:
            # The archive's SHA helper receives recorded absolute strings or
            # Path objects constructed from the checkout by the audit code.
            sha = module["sha"]

            def checkout_sha(path):
                if isinstance(path, str):
                    relative = PurePosixPath(path).relative_to(RECORDED_ROOT)
                    path = ROOT.joinpath(*relative.parts)
                local = path.resolve(strict=True)
                if not local.is_relative_to(ROOT):
                    raise ValueError(f"Audit file resolves outside the checkout: {path}")
                return sha(local)

            sha.__globals__["sha"] = module["sha"] = checkout_sha
        return module

    with patch.object(runpy, "run_path", load_archive):
        archive = runpy.run_path(str(SUITE / "verify-entrypoints.py"))
        verified = archive["verified"]
        setup = archive["setup"]

        def recorded_setup(case, arm, num, core):
            out, cmd, env, pins = setup(case, arm, num, core)
            # Use the recorded spelling for fields rebuilt by setup. Leave
            # inherited arguments and all receipt data untouched for comparison.
            cmd[6], cmd[-2] = recorded_path(cmd[6]), recorded_path(cmd[-2])
            if case.startswith("medium-loader"):
                for name in ("FT_MODEL_PATH", "FT_MONITOR_ENTRYPOINT"):
                    env[name] = recorded_path(env[name])
            return out, cmd, env, {recorded_path(name): digest for name, digest in pins.items()}

        verified.__globals__["setup"] = recorded_setup
        for case in archive["cases"]:
            _, _, d = verified(case)
            print(case, d["status"], d["iterations"], d["refactorizations"], d["fresh_upper"], flush=True)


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
            [sys.executable, "-E", "-B", "-c",
             'import runpy, sys; runpy.run_path(sys.argv[1])["verify_archived"]()',
             str(Path(__file__).resolve())],
            cwd=ROOT, env=historical_env,
        )
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
