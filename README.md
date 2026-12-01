# Wallpaper Carousel

An Omarchy shell overlay plugin: the stock wallpaper carousel with an **upward branch**.
There are two full-size carousels, identical to the stock one. The stock row holds the
usual backgrounds (theme backgrounds plus `~/.config/omarchy/backgrounds/<theme>`);
the branch above holds wallpapers from your own folder — by default
`~/Pictures/Wallpapers`.

Pressing `Up` brings the branch into the vertical centre of the screen and slides the
stock carousel down; `Down` brings the stock carousel back to the centre. The inactive
row stays visible as a dimmed strip at the top or bottom. The picker opens on the row
that contains the current wallpaper.

## Controls

| Key | Action |
|-----|--------|
| `←` / `→` | Move inside the active row |
| Mouse wheel / touchpad | Move inside the active row |
| `↑` | Bring the branch to the centre |
| `↓` | Bring the stock row back to the centre |
| `Enter` | Apply the selected wallpaper |
| `Esc` | Close |

Clicking a card selects it and makes its row active; clicking the selected card applies it.
Video wallpapers get a `▶ M:SS` badge (duration cached by path, mtime and size).

## Install

```bash
./install.sh
```

The installer first checks that this Omarchy exposes the interfaces the plugin needs
(`omarchy-menu-images --print-rows`, `omarchy-theme-bg-set`, plugin CLI). On an
incompatible version it fails with a clear message instead of installing a picker that
silently shows no wallpapers.

It then copies the plugin into `~/.config/omarchy/plugins/io.github.kichcloud.wallpaper-carousel`,
enables it, and replaces the `appearance.background` menu action in
`~/.config/omarchy/extensions/omarchy-menu.jsonc`. The menu entry's label is intentionally
not overridden, so it stays localized. A backup of that file is kept alongside it;
`./uninstall.sh` removes only our entry (preserving any edits you made while installed)
and restores the original byte-for-byte when the file was otherwise untouched.

The existing `Super+Ctrl+W` and `Super+Ctrl+Space` bindings summon `background`, which
is one of this entry's aliases, so they open the new carousel automatically.

## Removing

Run the bundled uninstaller from the source checkout. It restores the `Background`
menu entry (including any edits you made while the plugin was installed), disables the
plugin and removes the installed copy:

```bash
./uninstall.sh
```

Omarchy's generic command is `omarchy plugin remove io.github.kichcloud.wallpaper-carousel`
(add `--yes` to skip the confirmation). It only moves the plugin folder to a timestamped
backup and **does not restore the menu entry**, so run the bundled uninstaller first
unless you know the menu patch was never applied.

### Requirements

All of these are already present on a stock Omarchy installation:

- `jq` — hard dependency of the `omarchy` package; the listing script emits JSON.
- `python3` — comes with `flea`, Omarchy's file manager; used only by the menu patcher.
- `omarchy-menu-images`, `omarchy-theme-bg-set`, `omarchy-shell`, plugin CLI.
- `ffprobe` (from `ffmpeg`) — optional; without it video badges read `▶ ?`.
- `ffmpegthumbnailer` — optional; without it the stock picker itself hides videos.

## Configuration

Edit `config.json` in the installed plugin folder (it is preserved on reinstall):

```json
{ "branchDir": "~/Pictures/Wallpapers" }
```

`~` is expanded. Precedence for the folder is: summon payload argument →
`OMARCHY_WALLPAPER_BRANCH_DIR` environment variable → `config.json` → default.

## Direct invocation

```bash
omarchy-shell shell summon io.github.kichcloud.wallpaper-carousel '{}'
omarchy-shell shell summon io.github.kichcloud.wallpaper-carousel '{"branch":true,"branchDir":"/path"}'
```

`branch` forces a row; omit it to follow the current wallpaper. An explicitly forced
but empty row falls back to the other one when that one has wallpapers.

## How it works

- Rows and thumbnails come from `omarchy-menu-images --print-rows`, so the cache is
  shared with Omarchy's stock image picker. The listing script prints one JSON object;
  QML parses it with `JSON.parse` (no deprecated `Qt.atob`).
- The current wallpaper is resolved the same way the stock picker resolves `--selected`
  (`find -L … -samefile`), and rows are deduplicated by file name, matching stock.
- Only the cards near the selection are rendered; the radius follows the display width
  using the stock formula. Preview images decode at the expanded card's physical size.
- Applying a wallpaper calls `omarchy-theme-bg-set`, which keeps the symlink and live
  shell background in sync — exactly the stock apply path.
- UI text is translated via `Commons.Translations` with `i18n/en.json` and `i18n/ru.json`;
  other locales fall back to English.

## Security and marketplace notes

The install/uninstall scripts modify user configuration and enable/disable an Omarchy
plugin, so a marketplace scanner will correctly classify this plugin as having an
**installer** capability and route it to manual maintainer review. There is no network
access, no secret handling, no privilege-escalation helpers, no service changes, no
remote builds, and no bundled executable binaries.

Untrusted data is handled defensively: the listing script runs helpers from fixed
absolute paths under a deadline, caps every subprocess output before buffering it,
rejects oversized or malformed rows, and keeps its duration cache in a private directory
with exclusive, atomic, symlink-safe writes. The menu patcher refuses symlinks, bounds
the file size and writes atomically, and never discards user edits. QML renders all text
with `Text.PlainText`, bounds every model and string, and calls helpers through argv
without a shell.

## Checks

```bash
./check.sh
```

Runs the interface smoke-checks, `omarchy-plugin-validate`, shell/Python syntax checks,
and the tests in `tests/` (menu patching and idempotency, JSON shape, `~` expansion,
precedence, injection safety, symlink resolution, video badges and their cache, row
parsing and windowing). MIT licensed — see `LICENSE`.
