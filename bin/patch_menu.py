#!/usr/bin/env python3
"""Wire the wallpaper carousel into the Omarchy menu without losing user JSONC.

Usage: patch_menu.py install|uninstall

The menu is JSONC, so a one-line regex cannot safely replace an entry: a value
may span lines and contain nested braces, strings and comments. The scanner
below finds the *whole* top-level entry and replaces/removes exactly that range.
"""

import pathlib
import re
import sys

ID = "kich.wallpaper-carousel"
HOME = pathlib.Path.home()
MENU = HOME / ".config/omarchy/extensions/omarchy-menu.jsonc"
BACKUP = MENU.with_name(".omarchy-menu.jsonc.wallpaper-carousel.bak")

KEY = "appearance.background"
KEY_RE = re.compile(r'^\s*"' + re.escape(KEY) + r'"\s*:', re.MULTILINE)
# No `label`: the stock i18n catalog already provides a localized one and
# extension entries keep fields they do not override.
ENTRY_BODY = (
    '"' + KEY + '": {"icon":"\uf03e",'
    '"aliases":["background","wallpaper"],'
    '"action":"omarchy-shell shell summon ' + ID + ' \'{}\'"}'
)
ENTRY = "  " + ENTRY_BODY


def skip_space_and_comments(text, i):
    """Advance past whitespace and // or /* */ comments."""
    n = len(text)
    while i < n:
        if text[i].isspace():
            i += 1
        elif text[i:i + 2] == "//":
            newline = text.find("\n", i)
            i = n if newline < 0 else newline
        elif text[i:i + 2] == "/*":
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
        else:
            break
    return i


def scan_value(text, i):
    """Return the index just past the JSON value that starts at i."""
    n = len(text)
    i = skip_space_and_comments(text, i)
    if i >= n:
        return i

    opener = text[i]
    if opener in "{[":
        stack = [opener]
        i += 1
        quoted = False
        escaped = False
        while i < n and stack:
            char = text[i]
            if quoted:
                if escaped:
                    escaped = False
                elif char == "\\":
                    escaped = True
                elif char == '"':
                    quoted = False
            elif char == '"':
                quoted = True
            elif text[i:i + 2] == "//":
                newline = text.find("\n", i)
                i = n if newline < 0 else newline
                continue
            elif text[i:i + 2] == "/*":
                end = text.find("*/", i + 2)
                i = n if end < 0 else end + 2
                continue
            elif char in "{[":
                stack.append(char)
            elif char in "}]":
                stack.pop()
            i += 1
        return i

    if opener == '"':
        i += 1
        escaped = False
        while i < n:
            char = text[i]
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                return i + 1
            i += 1
        return i

    while i < n and text[i] not in ",}]" and text[i] not in "\r\n":
        i += 1
    return i


def find_entry(text):
    """Locate the whole entry: leading whitespace, value, and trailing comma."""
    match = KEY_RE.search(text)
    if not match:
        return None
    value_end = scan_value(text, match.end())
    after = skip_space_and_comments(text, value_end)
    comma = after < len(text) and text[after] == ","
    return {
        "start": match.start(),
        "end": after + 1 if comma else value_end,
        "comma": comma,
    }


def has_entries(text):
    """True when the document still declares at least one key."""
    without_comments = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    without_comments = re.sub(r"//[^\n]*", "", without_comments)
    return bool(re.search(r'^\s*"[^"]+"\s*:', without_comments, re.MULTILINE))


EMPTY_SENTINEL = "{\n}\n"


def patched_text(text):
    """Return `text` with exactly one correct appearance.background entry."""
    entry = find_entry(text)
    if entry:
        replacement = ENTRY + "," if entry["comma"] else ENTRY
        return text[:entry["start"]] + replacement + text[entry["end"]:]

    stripped = text.rstrip()
    if not stripped.endswith("}"):
        raise SystemExit("menu extension has no closing brace")
    body = stripped[:-1].rstrip()
    if body != "{" and not body.endswith(","):
        body += ","
    return body + "\n" + ENTRY + ",\n}\n"


def install():
    if not BACKUP.exists():
        BACKUP.write_text(MENU.read_text() if MENU.exists() else EMPTY_SENTINEL)
    MENU.write_text(patched_text(MENU.read_text() if MENU.exists() else BACKUP.read_text()))


def uninstall():
    if not MENU.exists():
        BACKUP.unlink(missing_ok=True)
        return

    current = MENU.read_text()
    backup = BACKUP.read_text() if BACKUP.exists() else None

    # Untouched by the user since install: restore byte-for-byte, including
    # the case where there was no extension file at all.
    if backup is not None and current == patched_text(backup):
        if backup == EMPTY_SENTINEL:
            MENU.unlink()
        else:
            MENU.write_text(backup)
        BACKUP.unlink(missing_ok=True)
        return

    # The user edited the menu while the plugin was installed: remove only
    # our entry and keep every other key, comment and formatting.
    entry = find_entry(current)
    if entry:
        current = current[:entry["start"]] + current[entry["end"]:]
    if has_entries(current):
        MENU.write_text(current)
    else:
        MENU.unlink()
    BACKUP.unlink(missing_ok=True)


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "install":
        install()
    elif command == "uninstall":
        uninstall()
    else:
        raise SystemExit("usage: patch_menu.py install|uninstall")
