#!/bin/bash
#
# Install the wallpaper carousel as an Omarchy shell plugin and make it the
# picker behind the existing "Background" menu row (and its keybindings).
# Safe to run repeatedly.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
id=io.github.kichcloud.wallpaper-carousel
plugins_dir="$HOME/.config/omarchy/plugins"
target="$plugins_dir/$id"
backup_config=""

fail() {
  echo "install: $*" >&2
  exit 1
}

command -v jq >/dev/null || fail "jq is required"
command -v python3 >/dev/null || fail "python3 is required"
command -v omarchy-shell >/dev/null || fail "omarchy-shell is required"
command -v omarchy-plugin-list >/dev/null || fail "omarchy-plugin-list is required"
command -v omarchy-plugin-enable >/dev/null || fail "omarchy-plugin-enable is required"
command -v omarchy-menu-images >/dev/null || fail "omarchy-menu-images is required"
command -v omarchy-theme-bg-set >/dev/null || fail "omarchy-theme-bg-set is required"

# These are internal Omarchy interfaces. Fail loudly on a version that changed
# them instead of installing a picker that silently shows no wallpapers.
omarchy-menu-images --help 2>&1 | grep -q -- '--print-rows' ||
  fail "omarchy-menu-images has no --print-rows; this Omarchy version is unsupported"

# Stage a clean copy in an unpredictable directory first, then swap it in.
# A user-edited branch folder is kept across reinstalls.
mkdir -p "$plugins_dir"
[[ ! -L $plugins_dir && -d $plugins_dir ]] || fail "$plugins_dir is not a real directory"
[[ ! -L $target ]] || fail "$target is a symlink; refusing to replace it"
stage=$(mktemp -d "$plugins_dir/.wallpaper-carousel.XXXXXX") || fail "cannot create staging directory"
[[ ! -L $stage && -d $stage ]] || fail "staging directory is not a real directory"
trap 'rm -rf -- "$stage"' EXIT

# The branch folder is user data: create it if absent, never replace it.
mkdir -p "$HOME/Pictures/Wallpapers"

cp -a "$here"/. "$stage"/
rm -rf -- "$stage/.git"
find "$stage" -type d -name '__pycache__' -prune -exec rm -rf -- {} +
find "$stage" -type f -name '*.pyc' -delete
chmod 755 "$stage/install.sh" "$stage/uninstall.sh" "$stage/check.sh" \
          "$stage/bin/list.sh" "$stage/bin/patch_menu.py" "$stage/tests/test_list.sh"

if [[ -f $target/config.json ]]; then
  cp -- "$target/config.json" "$stage/config.json"
  backup_config=1
fi

rm -rf "$target"
mv -- "$stage" "$target"
trap - EXIT

# Let the running shell discover the new plugin, then enable it.
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
for _ in {1..40}; do
  omarchy-plugin-list --json 2>/dev/null | jq -e --arg id "$id" 'any(.[]; .id == $id)' >/dev/null 2>&1 && break
  sleep 0.05
done

if ! omarchy-plugin-list --json 2>/dev/null | jq -e --arg id "$id" 'any(.[]; .id == $id and .enabled)' >/dev/null 2>&1; then
  omarchy-plugin-enable "$id"
fi

python3 "$target/bin/patch_menu.py" install

echo "Installed $id into $target"
if [[ -n $backup_config ]]; then
  echo "Kept your existing config.json"
fi
echo "Background now opens the two-row carousel (Super+Ctrl+W / Super+Ctrl+Space)."
