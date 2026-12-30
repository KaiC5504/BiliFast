"""The pass scripts/gate.py records and testflight.py reads, in a checkout and in a worktree, where .git is a file."""

import contextlib
import importlib.util
import io
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"
KEPT = ("GATE_STAMP", "LAST_RUN", "PROJECT_NOTES", "PROJECT_NOTES_KEPT")


def git(folder: Path, *args: str) -> str:
    return subprocess.run(["git", *args], cwd=folder, check=True, capture_output=True, text=True).stdout.strip()


class StampTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.checkout = Path(folder.name).resolve() / "checkout"
        self.worktree = self.checkout.with_name("worktree")
        (self.checkout / "scripts").mkdir(parents=True)
        for name in ("gate.py", "testflight.py"):
            shutil.copy(SCRIPTS / name, self.checkout / "scripts")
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

    def release_paths(self, root: Path) -> dict[str, Path]:
        """Where that folder's own testflight.py looks, in a process of its own so that it loads the gate beside it."""
        code = f"import json, testflight as t; print(json.dumps({{n: str(getattr(t, n)) for n in {KEPT}}}))"
        result = subprocess.run([sys.executable, "-c", f"import sys; sys.path.insert(0, 'scripts'); {code}"],
                                cwd=root, check=True, capture_output=True, text=True, encoding="utf-8")
        return {name: Path(path) for name, path in json.loads(result.stdout).items()}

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

    def test_a_release_reads_the_pass_of_the_folder_it_starts_in(self):
        for root in (self.checkout, self.worktree):
            _, stamp = self.run_gate(root)
            self.assertEqual(stamp, self.release_paths(root)["GATE_STAMP"])

    def test_a_release_from_a_worktree_keeps_its_files_in_the_main_checkout(self):
        main, worktree = self.release_paths(self.checkout), self.release_paths(self.worktree)
        self.assertEqual({"LAST_RUN": self.checkout / ".git" / "testflight-last-run",
                          "PROJECT_NOTES": self.checkout / "CLAUDE.md",
                          "PROJECT_NOTES_KEPT": self.checkout / "local" / "claude-md"},
                         {name: path for name, path in main.items() if name != "GATE_STAMP"})
        for name in KEPT[1:]:
            self.assertEqual(main[name], worktree[name], name)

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
