"""Where the gitignored `logs/` and `local/` are kept: only in the main checkout, whichever worktree a tool runs in."""
import pathlib
import subprocess

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main_checkout() -> pathlib.Path:
    # A main checkout has a `.git` folder, and a downloaded copy of the source has nothing: neither needs git.
    if not (ROOT / ".git").is_file():
        return ROOT
    result = subprocess.run(["git", "rev-parse", "--git-dir", "--git-common-dir"], cwd=ROOT, capture_output=True,
                            text=True, encoding="utf-8")
    if result.returncode != 0:
        raise SystemExit(f"git can't find the main checkout of {ROOT}: {result.stderr.strip()}")
    own, shared = ((ROOT / line).resolve() for line in result.stdout.splitlines())
    # A submodule's `.git` is a file as well, but its git folder is all its own.
    return ROOT if own == shared else shared.parent
