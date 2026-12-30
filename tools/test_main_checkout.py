"""The tools' logs/ and local/ from each kind of checkout, every one running its own files."""
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

TOOLS = pathlib.Path(__file__).resolve().parent
COPIED = ("main_checkout.py", "logserver.py", "phone_report.py", "apk_asset.py", "apk_palette.py")

SERVER_FOLDER = """
import sys, types, logserver
def make_server(port, root, quiet, plan):
    print("ROOT", root)
    print("PLAN", plan)
    return types.SimpleNamespace(serve_forever=lambda: None, server_close=lambda: None)
logserver.make_server = make_server
logserver.lan_addresses = lambda: []
sys.argv = ["logserver.py", "--no-bonjour"]
logserver.main()
"""
# The gate's tools lane has neither package, and the paths need none of them.
APK_FOLDERS = """
import sys
from unittest import mock
for name in ("loguru", "androguard", "androguard.core", "androguard.core.axml"):
    sys.modules[name] = mock.MagicMock()
import apk_asset, apk_palette
for path in (apk_asset.DEFAULT_APK, apk_palette.DEFAULT_APK, apk_palette.DEFAULT_JSON):
    print(path)
"""


def git(folder, *args):
    subprocess.run(["git", *args], cwd=folder, check=True, capture_output=True, text=True)


class MainCheckoutTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.checkout = pathlib.Path(folder.name).resolve() / "checkout"
        self.worktree = self.checkout.with_name("elsewhere") / "worktree"
        self.download = self.checkout.with_name("download")
        # Its .git is a file, as a submodule's is, yet it is no worktree.
        self.separate = self.checkout.with_name("separate")
        for root in (self.checkout, self.download):
            (root / "tools").mkdir(parents=True)
            for name in COPIED:
                shutil.copy(TOOLS / name, root / "tools")
        git(self.checkout, "init", "-q")
        git(self.checkout, "add", ".")
        git(self.checkout, "-c", "user.name=test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
            "commit", "-q", "-m", "first")
        git(self.checkout, "worktree", "add", "-q", "--detach", str(self.worktree))
        store = self.checkout.with_name("store")
        store.mkdir()
        git(self.checkout, "clone", "-q", "--separate-git-dir", str(store / "git"), ".", str(self.separate))
        self.assertTrue((self.separate / ".git").is_file())
        # Each root, and the one whose folders it uses.
        self.roots = {self.checkout: self.checkout, self.worktree: self.checkout, self.download: self.download,
                      self.separate: self.separate}

    def run_python(self, root, *args):
        """Started from outside the root, so nothing leans on the current folder."""
        environment = {**os.environ, "PYTHONPATH": str(root / "tools"), "PYTHONIOENCODING": "utf-8"}
        return subprocess.run([sys.executable, *args], cwd=root.parent, env=environment, capture_output=True, text=True,
                              encoding="utf-8")

    def output(self, root, *args):
        result = self.run_python(root, *args)
        self.assertEqual(0, result.returncode, result.stderr)
        return result.stdout.splitlines()

    def test_the_log_server_writes_to_the_main_checkout_and_serves_its_own_plan(self):
        for root, main in self.roots.items():
            with self.subTest(root=root.name):
                lines = self.output(root, "-c", SERVER_FOLDER)
                self.assertIn(f"ROOT {main / 'logs'}", lines)
                self.assertIn(f"Writing to {main / 'logs'}", lines)
                self.assertIn(f"PLAN {root / 'tools' / 'speedtest_plan.json'}", lines)

    def test_the_latest_phone_report_reads_the_main_checkout(self):
        for root in (self.checkout, self.worktree):
            result = self.run_python(root, str(root / "tools" / "phone_report.py"), "--latest")
            self.assertEqual(2, result.returncode)
            self.assertIn(f"no session under {self.checkout / 'logs'}", result.stderr)
        for main in (self.checkout, self.download, self.separate):
            session = main / "logs" / "2026-12-30" / f"{main.name}.jsonl"
            session.parent.mkdir(parents=True)
            session.write_text(json.dumps({"seq": 1, "msg": "x"}) + "\n", encoding="utf-8")
        for root, main in self.roots.items():
            with self.subTest(root=root.name):
                lines = self.output(root, str(root / "tools" / "phone_report.py"), "--latest")
                self.assertEqual(f"{main.name}.jsonl", lines[0])

    def test_the_apk_tools_use_the_main_checkout(self):
        for root, main in self.roots.items():
            with self.subTest(root=root.name):
                local = main / "local"
                self.assertEqual([str(local / "iBiliPlayer-bili.apk"), str(local / "iBiliPlayer-bili.apk"),
                                  str(local / "apk-palette.json")], self.output(root, "-c", APK_FOLDERS))

    def test_a_worktree_git_no_longer_knows_stops_the_tool(self):
        shutil.rmtree(self.checkout / ".git" / "worktrees")
        result = self.run_python(self.worktree, str(self.worktree / "tools" / "phone_report.py"), "--latest")
        self.assertNotEqual(0, result.returncode)
        self.assertIn("git can't find the main checkout", result.stderr)


if __name__ == "__main__":
    unittest.main()
