import os
import subprocess
import sys
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "mac.py"


class HelpTests(unittest.TestCase):
    def test_help_survives_a_cp1252_console(self):
        done = subprocess.run([sys.executable, str(SCRIPT), "sim", "--help"], capture_output=True, timeout=60,
                              env={**os.environ, "PYTHONIOENCODING": "cp1252"})
        self.assertEqual(done.returncode, 0, done.stderr.decode("utf-8", "replace"))
        self.assertIn("深色模式", done.stdout.decode("utf-8"))


if __name__ == "__main__":
    unittest.main()
