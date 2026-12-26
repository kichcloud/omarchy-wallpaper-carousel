# Wallpaper Carousel

An Omarchy shell overlay plugin: the stock wallpaper carousel with an **upward branch**.
There are two full-size carousels. The stock row holds the usual backgrounds (theme
backgrounds plus `~/.config/omarchy/backgrounds/<theme>`); the branch above holds
wallpapers from your own folder — by default `~/Pictures/Wallpapers`.

Pressing `Up` brings the branch into the vertical centre of the screen; `Down`
brings the stock carousel back. The picker opens on the row that contains the
current wallpaper.

## Controls

| Key | Action |
|-----|--------|
| `←` / `→`, mouse wheel / touchpad | Move inside the active row |
| `↑` | Bring the branch to the centre |
| `↓` | Bring the stock row back to the centre |
| `Enter` | Apply the selected wallpaper |
| `Esc` | Close |

Clicking a card selects it and makes its row active; clicking the selected card applies it.
Video wallpapers get a `▶ M:SS` badge (duration cached by path, mtime and size).

## Install

Use Omarchy's standard plugin command — there is no separate installer script:

```bash
omarchy plugin add https://github.com/kichcloud/omarchy-wallpaper-carousel.git --enable
```

`omarchy plugin add` validates the manifest, clones the plugin into
`~/.config/omarchy/plugins/io.github.kichcloud.wallpaper-carousel` and enables it.
Because the overlay is `keepLoaded`, enabling it is enough to activate the menu
integration: on mount, a bundled helper registers an `appearance.background`
override in `~/.config/omarchy/extensions/omarchy-menu.jsonc` and refreshes the
menu. The **Background** row and the existing `Super+Ctrl+W` /
`Super+Ctrl+Space` bindings therefore open this carousel out of the box.

The helper is idempotent, refuses symlinks, bounds the file size and writes
atomically. It backs up the menu once and restores it byte-for-byte on removal;
if you edit the menu while the plugin is installed, removal surgically deletes
only our entry and keeps every one of your changes. The entry also falls back
to the stock picker if the plugin is ever not summonable, so a stale row after
a shell crash is harmless.

## Remove

```bash
omarchy plugin remove io.github.kichcloud.wallpaper-carousel
```

Disabling or removing the plugin destroys the overlay, which runs the same
helper with `uninstall` and restores the menu. The helper is copied to a
private `~/.local/state/omarchy/wallpaper-carousel/` directory on install, so
cleanup still works after the plugin folder itself has been deleted; that copy
removes itself when it is done.

### Requirements

All of these are already present on a stock Omarchy installation:

- `jq` — hard dependency of the `omarchy` package; the listing script emits JSON.
- `python3` — used only by the menu helper.
- `omarchy-menu-images`, `omarchy-theme-bg-set`, `omarchy-shell`, plugin CLI.
- `ffprobe` (from `ffmpeg`) — optional; without it video badges read `▶ ?`.
- `ffmpegthumbnailer` — optional; without it the stock picker hides videos.

## Configuration

Create `~/.config/omarchy/wallpaper-carousel.json` (outside the plugin folder,
so `omarchy plugin update` never fails on local changes):

```json
{ "branchDir": "~/Pictures/Wallpapers" }
```

Precedence for the folder is: summon payload argument →
`OMARCHY_WALLPAPER_BRANCH_DIR` environment variable → user config → bundled
default. `~` is expanded. The default folder is created on first use.

## Direct invocation

```bash
omarchy-shell shell summon io.github.kichcloud.wallpaper-carousel '{}'
omarchy-shell shell summon io.github.kichcloud.wallpaper-carousel '{"branch":true,"branchDir":"/path"}'
```

`branch` forces a row; omit it to follow the current wallpaper. An explicitly
forced but empty row falls back to the other one when that one has wallpapers.

## How it works

- Rows and thumbnails come from `omarchy-menu-images --print-rows`, so the cache
  is shared with Omarchy's stock image picker. The listing script prints one
  JSON object; QML parses it with `JSON.parse`.
- The current wallpaper is resolved the same way the stock picker resolves
  `--selected` (`find -L … -samefile`), and rows are deduplicated by file name.
- Only the cards near the selection are rendered; preview images decode at the
  expanded card's physical size.
- Applying a wallpaper calls `omarchy-theme-bg-set`, keeping the symlink and
  live shell background in sync.
- UI text is translated via `Commons.Translations` with `i18n/en.json` and
  `i18n/ru.json`; other locales fall back to English.

## Security and marketplace notes

The plugin edits the user menu file while enabled, so a marketplace scanner
will correctly classify it as having an installer capability and route it to
manual maintainer review. There is no network access, no secret handling, no
privilege escalation, no service changes, no remote builds, and no bundled
executable binaries.

Untrusted data is handled defensively: the listing script runs helpers from
fixed absolute paths under a deadline, caps every subprocess output before
buffering it, rejects oversized or malformed rows, and keeps its duration cache
in a private directory with exclusive, atomic, symlink-safe writes. The menu
helper refuses symlinks, bounds the file size and writes atomically without
discarding user edits. QML renders all text with `Text.PlainText`, bounds every
model and string, and calls helpers through argv without a shell.

## Checks

```bash
./check.sh
```

Runs `omarchy-plugin-validate`, shell/Python syntax checks, and the tests in
`tests/` (menu patching and idempotency, JSON shape, `~` expansion, precedence,
injection safety, symlink resolution, video badges and their cache, row parsing
and windowing). MIT licensed — see `LICENSE`.
