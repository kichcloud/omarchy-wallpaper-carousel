#!/usr/bin/env python3
"""Make the wallpaper carousel the Background action without losing user JSONC.

Usage: menu_hook.py install|uninstall

The plugin's keep-loaded overlay calls `install` when it is mounted and
`uninstall` when it is destroyed (disable, remove, or shell shutdown). That is
what makes `omarchy plugin add` / `omarchy plugin remove` enough: no separate
installer script, no manual menu editing.

The menu is JSONC, so a one-line regex cannot safely replace an entry: a value
may span lines and contain nested braces, strings and comments. The scanner
below finds the *whole* top-level entry and replaces/removes exactly that range.

File operations refuse symlinks, cap the input size, and replace files by
atomic rename so a partially written menu can never be observed by the shell.
A private copy of this script is published under ~/.local/state so the cleanup
still works after `omarchy plugin remove` has deleted the plugin folder.
"""

import errno
import json
import os
import pathlib
import re
import stat
import sys
import tempfile

ID = "io.github.kichcloud.wallpaper-carousel"
HOME = pathlib.Path.home()
MENU = HOME / ".config/omarchy/extensions/omarchy-menu.jsonc"
BACKUP = MENU.with_name(".omarchy-menu.jsonc.wallpaper-carousel.bak")
STATE_DIR = HOME / ".local/state/omarchy/wallpaper-carousel"
STATE_SCRIPT = STATE_DIR / "menu_hook.py"

MAX_MENU_BYTES = 1 << 20  # 1 MiB is far beyond any real menu extension
MAX_SCRIPT_BYTES = 1 << 20

KEY = "appearance.background"
KEY_RE = re.compile(r'^\s*"' + re.escape(KEY) + r'"\s*:', re.MULTILINE)

# No `label`: the stock i18n catalog already provides a localized one and
# extension entries keep fields they do not override. The trailing fallback
# keeps the row useful even if a stale entry survives a shell crash: when our
# plugin is not summonable, the stock background picker is used instead.
ACTION = (
    "__wc=$(omarchy-shell shell summon " + ID + " '{}'); "
    '[[ $__wc == ok ]] || omarchy-shell shell summon omarchy.image-picker '
    + json.dumps('{"source":"backgrounds"}')
)
ENTRY = "  " + json.dumps(KEY, ensure_ascii=False) + ":" + json.dumps(
    {
        "icon": "\uf03e",
        "aliases": ["background", "wallpaper"],
        "action": ACTION,
    },
    ensure_ascii=False,
    separators=(",", ":"),
)


def fail(message):
    raise SystemExit("menu_hook: " + message)


def open_regular(path, flags):
    """Open a path only if it is not a symlink; return a file descriptor."""
    try:
        return os.open(path, flags | os.O_NOFOLLOW)
    except OSError as error:
        if error.errno == errno.ELOOP:
            fail("refusing to follow a symlink at " + str(path))
        raise


def read_text(path):
    """Read a bounded UTF-8 regular file without following a final symlink."""
    if not path.exists() and not path.is_symlink():
        return None
    fd = open_regular(path, os.O_RDONLY)
    with os.fdopen(fd, "r", encoding="utf-8") as handle:
        info = os.fstat(handle.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_MENU_BYTES:
            fail("unexpected file type or oversized file: " + str(path))
        return handle.read(MAX_MENU_BYTES + 1)


def write_text(path, text):
    """Write atomically through a private temp file; never write via a symlink."""
    if path.is_symlink():
        fail("refusing to write through a symlink at " + str(path))
    directory = path.parent
    directory.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".omarchy-menu.", suffix=".tmp", dir=directory)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass
        raise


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


def create_backup(content):
    """Create the backup exclusively: never follow or overwrite a planted file."""
    if BACKUP.is_symlink():
        fail("refusing to follow a symlink at " + str(BACKUP))
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW
    try:
        fd = os.open(BACKUP, flags, 0o600)
    except FileExistsError:
        return
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(content)


def publish_state_copy():
    """Keep a private cleanup copy after the plugin folder has been removed."""
    if STATE_SCRIPT.is_symlink():
        fail("refusing to follow a symlink at " + str(STATE_SCRIPT))
    source = pathlib.Path(__file__).resolve()
    if source == STATE_SCRIPT.resolve():
        return
    fd = open_regular(source, os.O_RDONLY)
    with os.fdopen(fd, "rb") as handle:
        info = os.fstat(handle.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_SCRIPT_BYTES:
            fail("unexpected plugin script file")
        data = handle.read(MAX_SCRIPT_BYTES + 1)
    if len(data) > MAX_SCRIPT_BYTES:
        fail("plugin script is too large")

    STATE_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(STATE_DIR, 0o700)
    if STATE_DIR.is_symlink() or not STATE_DIR.is_dir():
        fail("unexpected state directory: " + str(STATE_DIR))
    fd, temporary = tempfile.mkstemp(prefix=".menu_hook.", dir=STATE_DIR)
    try:
        os.fchmod(fd, 0o700)
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.replace(temporary, STATE_SCRIPT)
    except BaseException:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass
        raise


def drop_state_copy():
    """Best-effort removal of the private cleanup copy."""
    if STATE_SCRIPT.is_symlink() or STATE_SCRIPT.exists():
        try:
            STATE_SCRIPT.unlink()
        except OSError:
            pass
    try:
        STATE_DIR.rmdir()
    except OSError:
        pass


def remove(path):
    if path.is_symlink() or path.exists():
        path.unlink()


def install():
    publish_state_copy()
    current = read_text(MENU)
    create_backup(current if current is not None else EMPTY_SENTINEL)
    write_text(MENU, patched_text(current if current is not None else read_text(BACKUP)))


def uninstall():
    current = read_text(MENU)
    if current is None:
        remove(BACKUP)
        drop_state_copy()
        return

    backup = read_text(BACKUP)

    # Untouched by the user since install: restore byte-for-byte, including
    # the case where there was no extension file at all.
    if backup is not None and current == patched_text(backup):
        if backup == EMPTY_SENTINEL:
            remove(MENU)
        else:
            write_text(MENU, backup)
        remove(BACKUP)
        drop_state_copy()
        return

    # The user edited the menu while the plugin was installed: remove only
    # our entry and keep every other key, comment and formatting.
    entry = find_entry(current)
    if entry:
        current = current[:entry["start"]] + current[entry["end"]:]
    if has_entries(current):
        write_text(MENU, current)
    else:
        remove(MENU)
    remove(BACKUP)
    drop_state_copy()


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "install":
        install()
    elif command == "uninstall":
        uninstall()
    else:
        raise SystemExit("usage: menu_hook.py install|uninstall")
