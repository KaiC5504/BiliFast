"""scripts/gate.py's record of a pass, in a checkout and in a worktree, where .git is a file."""

import contextlib
import importlib.util
import io
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

GATE = Path(__file__).resolve().parents[1] / "scripts" / "gate.py"


def git(folder: Path, *args: str) -> str:
    return subprocess.run(["git", *args], cwd=folder, check=True, capture_output=True, text=True).stdout.strip()


class StampTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.checkout = Path(folder.name) / "checkout"
        self.worktree = Path(folder.name) / "worktree"
        (self.checkout / "scripts").mkdir(parents=True)
        shutil.copy(GATE, self.checkout / "scripts")
        (self.checkout / ".gitignore").write_text("__pycache__/\n", encoding="utf-8")
        git(self.checkout, "init", "-q")
        git(self.checkout, "add", ".")
        git(self.checkout, "-c", "user.name=test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
            "commit", "-q", "-m", "first")
        git(self.checkout, "worktree", "add", "-q", "--detach", str(self.worktree))
        self.head = git(self.checkout, "rev-parse", "HEAD")

    def run_gate(self, root: Path, passes: bool = True) -> tuple[int, Path]:
        """The exit code and the stamp's path of that folder's own gate, with one made-up lane."""
        spec = importlib.util.spec_from_file_location("gate_copy", root / "scripts" / "gate.py")
        gate = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(gate)
        with mock.patch.object(gate, "tool", lambda name: name), \
                mock.patch.object(gate, "run", lambda command, cwd: (passes or command != ["lane"], "")), \
                mock.patch.object(gate, "lanes", lambda quick: {"lane": [(["lane"], root)]}), \
                mock.patch.object(gate.sys, "argv", ["gate.py"]), \
                contextlib.redirect_stdout(io.StringIO()):
            return gate.main(), gate.STAMP

    def test_a_pass_is_recorded_in_a_checkout(self):
        code, stamp = self.run_gate(self.checkout)
        self.assertEqual(0, code)
        self.assertEqual(self.checkout / ".git" / "gate-passed", stamp)
        self.assertEqual(self.head, stamp.read_text(encoding="utf-8").strip())

    def test_a_pass_is_recorded_in_a_worktree(self):
        self.assertTrue((self.worktree / ".git").is_file())
        code, stamp = self.run_gate(self.worktree)
        self.assertEqual(0, code)
        self.assertEqual(self.head, stamp.read_text(encoding="utf-8").strip())

    def test_a_failure_in_a_worktree_clears_only_its_own_record(self):
        _, kept = self.run_gate(self.checkout)
        _, cleared = self.run_gate(self.worktree)
        self.assertTrue(cleared.exists())
        code, _ = self.run_gate(self.worktree, passes=False)
        self.assertEqual(1, code)
        self.assertFalse(cleared.exists())
        self.assertTrue(kept.exists())


if __name__ == "__main__":
    unittest.main()
