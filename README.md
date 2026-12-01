# Wallpaper Carousel

An Omarchy shell overlay plugin: the stock wallpaper carousel with an **upward branch**.
There are two full-size carousels, identical to the stock one. The stock row holds the
usual backgrounds (theme backgrounds plus `~/.config/omarchy/backgrounds/<theme>`);
the branch above holds wallpapers from your own folder — by default
`~/Pictures/Wallpapers`.

Pressing `Up` brings the branch into the vertical centre of the screen and slides the
stock carousel down; `Down` brings the stock carousel back to the centre. The inactive
row stays visible as a dimmed strip at the top or bottom.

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
The picker opens on the row that contains the current wallpaper, unless the caller
explicitly asks for a row. Video wallpapers get a `▶ M:SS` badge. UI text is translated
through `i18n/en.json` and `i18n/ru.json` (Omarchy's locale setting is respected).

## Install

```bash
./install.sh
```

The installer copies the plugin into `~/.config/omarchy/plugins/kich.wallpaper-carousel`,
enables it, and replaces the `appearance.background` menu action in
`~/.config/omarchy/extensions/omarchy-menu.jsonc`. A backup of that file is kept
alongside it, so `./uninstall.sh` restores the stock picker.

The existing `Super+Ctrl+W` and `Super+Ctrl+Space` bindings call the `background`
menu row, so they open the new carousel automatically.

## Configuration

Edit `config.json` in the installed plugin folder (it is preserved on reinstall):

```json
{ "branchDir": "~/Pictures/Wallpapers" }
```

`~` is expanded. An optional `OMARCHY_WALLPAPER_BRANCH_DIR` environment variable
overrides it, and a caller can pass `{"branchDir": "/some/path"}` in the summon
payload.

## Direct invocation

```bash
omarchy-shell shell summon kich.wallpaper-carousel '{}'
omarchy-shell shell summon kich.wallpaper-carousel '{"branch":true,"branchDir":"/path"}'
```

Rows and thumbnails come from `omarchy-menu-images --print-rows`, so the cache is
shared with Omarchy's stock image picker. Video durations are read with `ffprobe`.
Applying a wallpaper calls `omarchy-theme-bg-set`, which keeps the symlink and live
shell background in sync.

## Checks

```bash
./check.sh
```

Runs `omarchy-plugin-validate`, shell/Python syntax checks, and the tests in `tests/`
(list output shape, `~` expansion, env override, video badges; menu-patch idempotency
and uninstall restore). MIT licensed — see `LICENSE`.
