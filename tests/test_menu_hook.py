"""Tests for bin/menu_hook.py: JSONC stays valid, install is idempotent,
uninstall restores the original, and the private cleanup copy is managed."""

import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "bin" / "menu_hook.py"
BACKUP_NAME = ".omarchy-menu.jsonc.wallpaper-carousel.bak"


def parse_jsonc(text):
    without_comments = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    without_comments = re.sub(r"//[^\n]*", "", without_comments)
    return json.loads(re.sub(r",\s*([}\]])", r"\1", without_comments))


class MenuHookTest(unittest.TestCase):
    def run_script(self, home, command):
        env = dict(os.environ, HOME=str(home))
        subprocess.run(
            [sys.executable, str(SCRIPT), command],
            env=env, check=True, capture_output=True, text=True,
        )

    def setup_menu(self, original):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        home = pathlib.Path(temp.name)
        extensions = home / ".config/omarchy/extensions"
        extensions.mkdir(parents=True)
        menu = extensions / "omarchy-menu.jsonc"
        menu.write_text(original)
        return home, menu

    def assert_patched(self, menu):
        data = parse_jsonc(menu.read_text())
        self.assertIn("appearance.background", data)
        self.assertNotIn("label", data["appearance.background"], "label must come from the locale catalog")
        action = data["appearance.background"]["action"]
        self.assertIn("summon io.github.kichcloud.wallpaper-carousel", action)
        self.assertIn("omarchy.image-picker", action, "stale entries must fall back to stock")
        self.assertEqual(data["appearance.background"]["aliases"], ["background", "wallpaper"])
        return data

    def state_script(self, home):
        return home / ".local/state/omarchy/wallpaper-carousel/menu_hook.py"

    def test_insert_idempotent_and_restore(self):
        original = '{\n  // keep this comment\n  "about": {"action":"x"}\n}\n'
        home, menu = self.setup_menu(original)

        self.run_script(home, "install")
        first = menu.read_text()
        data = self.assert_patched(menu)
        self.assertEqual(data["about"]["action"], "x")
        self.assertEqual(parse_jsonc(first)["about"]["action"], "x")
        self.assertTrue(self.state_script(home).exists(), "cleanup copy must be published")

        self.run_script(home, "install")
        self.assertEqual(menu.read_text(), first, "install must be idempotent")

        self.run_script(home, "uninstall")
        self.assertEqual(menu.read_text(), original, "uninstall must restore the original")
        self.assertFalse((menu.parent / BACKUP_NAME).exists())
        self.assertFalse(self.state_script(home).exists(), "cleanup copy must be removed")

    def test_replace_existing_entry(self):
        original = ('{\n  "appearance.background": {"action":"old"},\n'
                    '  "about": {"action":"x"}\n}\n')
        home, menu = self.setup_menu(original)

        self.run_script(home, "install")
        data = self.assert_patched(menu)
        self.assertNotEqual(data["appearance.background"]["action"], "old")
        self.assertEqual(data["about"]["action"], "x")

        self.run_script(home, "uninstall")
        self.assertEqual(menu.read_text(), original)

    def test_multiline_entry_with_nested_braces(self):
        original = (
            '{\n'
            '  "appearance.background": {\n'
            '    "icon":"x", // trailing comment\n'
            '    "label":"Background",\n'
            '    "aliases":["a","b"],\n'
            '    "action":"old { with brace } and \\"quote\\""\n'
            '  },\n'
            '  "about": {"action":"y"}\n'
            '}\n'
        )
        home, menu = self.setup_menu(original)

        self.run_script(home, "install")
        data = self.assert_patched(menu)
        self.assertEqual(data["about"]["action"], "y")
        self.assertEqual(parse_jsonc(menu.read_text())["about"]["action"], "y")

        self.run_script(home, "uninstall")
        self.assertEqual(menu.read_text(), original)

    def test_entry_last_without_trailing_comma(self):
        original = '{\n  "about": {"action":"x"},\n  "appearance.background": {"action":"old"}\n}\n'
        home, menu = self.setup_menu(original)

        self.run_script(home, "install")
        self.assert_patched(menu)
        self.run_script(home, "install")
        self.assert_patched(menu)
        self.run_script(home, "uninstall")
        self.assertEqual(menu.read_text(), original)

    def test_uninstall_preserves_user_edits(self):
        original = '{\n  "about": {"action":"x"}\n}\n'
        home, menu = self.setup_menu(original)

        self.run_script(home, "install")
        # A user adds their own row while the plugin is installed.
        text = menu.read_text()
        menu.write_text(text.replace('  "about"', '  "personal.notes": {"action":"note"},\n  "about"'))

        self.run_script(home, "uninstall")
        data = parse_jsonc(menu.read_text())
        self.assertNotIn("appearance.background", data)
        self.assertEqual(data["personal.notes"]["action"], "note")
        self.assertEqual(data["about"]["action"], "x")

    def test_no_original_menu_file(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        home = pathlib.Path(temp.name)
        extensions = home / ".config/omarchy/extensions"
        extensions.mkdir(parents=True)
        menu = extensions / "omarchy-menu.jsonc"

        self.run_script(home, "install")
        self.assertTrue(menu.exists())
        self.assert_patched(menu)

        self.run_script(home, "uninstall")
        self.assertFalse(menu.exists(), "uninstall must restore the absent file")
        self.assertFalse((extensions / BACKUP_NAME).exists())
        self.assertFalse(self.state_script(home).exists())

    def test_published_copy_can_uninstall(self):
        """The copy under ~/.local/state must work after the plugin folder is gone."""
        original = '{\n  "about": {"action":"x"}\n}\n'
        home, menu = self.setup_menu(original)

        self.run_script(home, "install")
        state = self.state_script(home)
        env = dict(os.environ, HOME=str(home))
        subprocess.run([sys.executable, str(state), "uninstall"], env=env,
                       check=True, capture_output=True, text=True)
        self.assertEqual(menu.read_text(), original)
        self.assertFalse(state.exists())


if __name__ == "__main__":
    unittest.main()
