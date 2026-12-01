"""Tests for bin/patch_menu.py: JSONC stays valid and install is idempotent."""

import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "bin" / "patch_menu.py"


def parse_jsonc(text):
    lines = [line for line in text.splitlines() if not re.match(r"^\s*//", line)]
    without_comments = "\n".join(lines)
    return json.loads(re.sub(r",\s*([}\]])", r"\1", without_comments))


class PatchMenuTest(unittest.TestCase):
    def run_script(self, home, command):
        env = dict(os.environ, HOME=str(home))
        subprocess.run(
            [sys.executable, str(SCRIPT), command],
            env=env, check=True, capture_output=True, text=True,
        )

    def test_insert_idempotent_and_restore(self):
        with tempfile.TemporaryDirectory() as temp:
            home = pathlib.Path(temp)
            extensions = home / ".config/omarchy/extensions"
            extensions.mkdir(parents=True)
            menu = extensions / "omarchy-menu.jsonc"
            original = '{\n  // keep this comment\n  "about": {"action":"x"}\n}\n'
            menu.write_text(original)

            self.run_script(home, "install")
            first = menu.read_text()
            data = parse_jsonc(first)
            self.assertIn("appearance.background", data)
            self.assertEqual(data["about"]["action"], "x")
            self.assertIn("summon kich.wallpaper-carousel", data["appearance.background"]["action"])

            self.run_script(home, "install")
            self.assertEqual(menu.read_text(), first, "install must be idempotent")

            self.run_script(home, "uninstall")
            self.assertEqual(menu.read_text(), original, "uninstall must restore the backup")
            self.assertFalse((extensions / ".omarchy-menu.jsonc.wallpaper-carousel.bak").exists())

    def test_replace_existing_entry(self):
        with tempfile.TemporaryDirectory() as temp:
            home = pathlib.Path(temp)
            extensions = home / ".config/omarchy/extensions"
            extensions.mkdir(parents=True)
            menu = extensions / "omarchy-menu.jsonc"
            original = ('{\n  "appearance.background": {"action":"old"},\n'
                        '  "about": {"action":"x"}\n}\n')
            menu.write_text(original)

            self.run_script(home, "install")
            data = parse_jsonc(menu.read_text())
            self.assertNotEqual(data["appearance.background"]["action"], "old")
            self.assertEqual(data["about"]["action"], "x")

            self.run_script(home, "uninstall")
            self.assertEqual(menu.read_text(), original)


if __name__ == "__main__":
    unittest.main()
