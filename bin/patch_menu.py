#!/usr/bin/env python3
"""Wire the wallpaper carousel into the Omarchy menu without losing user JSONC.

Usage: patch_menu.py install|uninstall
"""

import pathlib
import re
import sys

ID = "kich.wallpaper-carousel"
HOME = pathlib.Path.home()
MENU = HOME / ".config/omarchy/extensions/omarchy-menu.jsonc"
BACKUP = MENU.with_name(".omarchy-menu.jsonc.wallpaper-carousel.bak")

ENTRY = (
    '  "appearance.background": {"icon":"\uf03e","label":"Фон",'
    '"aliases":["background","wallpaper"],'
    '"action":"omarchy-shell shell summon ' + ID + ' \'{}\'"},'
)
LINE = re.compile(r'^\s*"appearance\.background"\s*:.*$', re.MULTILINE)


def install() -> None:
    if not BACKUP.exists():
        if MENU.exists():
            BACKUP.write_text(MENU.read_text())
        else:
            BACKUP.write_text("{\n}\n")

    text = MENU.read_text() if MENU.exists() else BACKUP.read_text()
    if LINE.search(text):
        text = LINE.sub(lambda _: ENTRY, text, count=1)
    else:
        stripped = text.rstrip()
        if not stripped.endswith("}"):
            raise SystemExit("menu extension has no closing brace")
        body = stripped[:-1].rstrip()
        if not body.endswith(","):
            body += ","
        text = body + "\n" + ENTRY + "\n}\n"
    MENU.write_text(text)


def uninstall() -> None:
    if BACKUP.exists():
        MENU.write_text(BACKUP.read_text())
        BACKUP.unlink()
        return
    if not MENU.exists():
        return
    text = LINE.sub("", MENU.read_text(), count=1)
    MENU.write_text(text)


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "install":
        install()
    elif command == "uninstall":
        uninstall()
    else:
        raise SystemExit("usage: patch_menu.py install|uninstall")
