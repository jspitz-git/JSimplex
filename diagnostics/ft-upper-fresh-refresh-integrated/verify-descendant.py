"""Verify the stored direct FT audits with either the original package or the tested master fixes.

Run with python3 -B diagnostics/ft-upper-fresh-refresh-integrated/verify-descendant.py.
The historical verifier reads its recorded baseline from temporary Git metadata.
Recorded repository paths are resolved inside the current checkout.
"""

import hashlib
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
# Package files from master e6f8c504. Historical FT evidence still belongs
# to BASELINE. No master ref is required in a clone of the FT branch.
FIXED_TREES = {
    "src": "eb54840d889461a9f37901149a332da822fc5f58",
    "test": "38b069c766c2804147aaf2e1d191a0ab179267fd",
}
FIXED_FILES = {
    "src/dual_simplex.jl": "d549d44e3f0eb058917044a90482739a2da4db11ab13bf163ba9ec5a3383859d",
    "src/presolve_small_exact.jl": "9bde89076a85235a891d1035c802e487050f526d2b6532a03bf7fbfd37b64910",
    "test/moi/result_tests.jl": "69aacdb5e647fb4c99128336e61b712746582e20d9632fc40192b3bfb836e79b",
    "test/propagation_equal_activity_denominator_allocation_tests.jl": "51711c6d97453e60578232a48f143bb9e3db06dd97110c1c63921a9322b9ea56",
    "test/propagation_equal_candidate_denominator_allocation_tests.jl": "c747e2d2e248e2eeb23f697937fc483763c1acc22a62c5f963869d54c38b679e",
    "test/propagation_equal_quotient_denominator_allocation_tests.jl": "72c0bf740c7b3bdcdd3bffcbd1a36d65e39fad628e4053b55e96190827164bca",
    "test/propagation_equal_row_bounds_allocation_tests.jl": "9f6717108f0cc291a4765d75be5f4893b1c9b79d5a47b4aae202dd97d91d150f",
    "test/propagation_equal_sum_denominator_allocation_tests.jl": "819848623a4d91c0ad9ebf73c292a2247d1e470270e4a7c466d9a2deec590666",
    "test/propagation_negative_division_allocation_tests.jl": "0100bacad3407be216c59c1dd4c6d27a313ce2c357d008f599244a02762ad7c2",
    "test/propagation_shared_fixed_sums_allocation_tests.jl": "7092804935fe041fdf9edcd09b14a1730331cf5f53af5da42c7f351ddc3b409c",
    "test/propagation_unit_division_allocation_tests.jl": "0028ea5b8c2f426b96fb950aca93510207915efba8c4e35e9b84a9f90087c79e",
    "test/propagation_zero_difference_allocation_tests.jl": "322377a8ff22504729afbbf99757766d519d7da707599df03d1212cd97df2e21",
    "test/propagation_zero_endpoint_negation_allocation_tests.jl": "b7627b21a6d4aba31f1b03a8f53c3dd6a9d71a9525d26d6cb2d4d3ed7b8880bb",
    "test/propagation_zero_total_negation_allocation_tests.jl": "33a16d508256eb440cdc31fc01781c670a393191c4dfa6abdd67a292c0334248",
    "test/simplex_phase_one_completion_tests.jl": "0c531204b4aa052e05bcc2e3d6df2a135011751b7408449cf8e5f801a74f3674",
    "test/solver_tests.jl": "460e8de3157c93b68bb989c093e5bf46092cce63573eb736776fe73ac7663005",
}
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
        if set(os.fsdecode(committed).splitlines()) != set(FIXED_FILES) or any(
            git("rev-parse", f"{head}:{name}").decode().strip() != tree
            for name, tree in FIXED_TREES.items()
        ):
            raise SystemExit(f"Unrecognized package changes:\n{os.fsdecode(committed).rstrip()}")
        for name, want in FIXED_FILES.items():
            path = ROOT / name
            if (path.is_symlink() or path.resolve(strict=True) != path
                    or hashlib.sha256(path.read_bytes()).hexdigest() != want):
                raise SystemExit(f"Working file differs from the tested package: {name}")

    pending = git("status", "--porcelain=v1", "--untracked-files=all", "--ignored", "--", *PROTECTED)
    if pending:
        raise SystemExit(f"Working tree or index differs on audited paths:\n{os.fsdecode(pending).rstrip()}")

    # The historical SHA-256 list covers src/ and test/. Check the project
    # descriptor byte-for-byte as well, including edits hidden by Git filters.
    if (ROOT / "Project.toml").read_bytes() != git("show", f"{BASELINE}:Project.toml"):
        raise SystemExit("Working tree Project.toml differs from the audited baseline.")
    return head, bool(committed)


def recorded_path(path):
    return str(RECORDED_ROOT.joinpath(*Path(path).relative_to(ROOT).parts))


def verify_archived(fixed=False):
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
                    if fixed and str(relative) in FIXED_FILES:
                        # The historical driver compares this actual Git blob
                        # against its original independent SHA-256 manifest.
                        return hashlib.sha256(git("show", f"{BASELINE}:{relative}")).hexdigest()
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
    head, fixed = verify_checkout()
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
        package = "master e6f8c504" if fixed else BASELINE
        print(f"Verified checkout {head} against {package}. Historical FT baseline: {BASELINE}.", flush=True)
        result = subprocess.run(
            [sys.executable, "-E", "-B", "-c",
             'import runpy, sys; runpy.run_path(sys.argv[1])["verify_archived"](sys.argv[2] == "fixed")',
             str(Path(__file__).resolve()), "fixed" if fixed else "original"],
            cwd=ROOT, env=historical_env,
        )
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
