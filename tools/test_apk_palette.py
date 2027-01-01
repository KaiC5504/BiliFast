import os
import pathlib
import subprocess
import sys
import unittest

TOOL = pathlib.Path(__file__).resolve().parent / "apk_palette.py"


class HelpTest(unittest.TestCase):
    def test_help_survives_a_cp1252_console(self):
        done = subprocess.run([sys.executable, str(TOOL), "--help"], capture_output=True, timeout=60,
                              env={**os.environ, "PYTHONIOENCODING": "cp1252"})
        self.assertEqual(done.returncode, 0, done.stderr.decode("utf-8", "replace"))
        self.assertIn("深色模式", done.stdout.decode("utf-8"))


if __name__ == "__main__":
    unittest.main()
