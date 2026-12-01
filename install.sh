#!/bin/bash
#
# Install the wallpaper carousel as an Omarchy shell plugin and make it the
# picker behind the existing "Background" menu row (and its keybindings).
# Safe to run repeatedly.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
id=kich.wallpaper-carousel
plugins_dir="$HOME/.config/omarchy/plugins"
target="$plugins_dir/$id"
backup_config=""

fail() {
  echo "install: $*" >&2
  exit 1
}

command -v jq >/dev/null || fail "jq is required"
command -v python3 >/dev/null || fail "python3 is required"

# Stage a clean copy first, then swap it in. A user-edited branch folder is
# kept across reinstalls.
stage="$plugins_dir/.wallpaper-carousel.install.$$"
rm -rf "$stage"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage"

# The branch folder is user data: create it if absent, never replace it.
mkdir -p "$HOME/Pictures/Wallpapers"

cp -a "$here"/. "$stage"/
rm -rf "$stage/.git" "$stage/__pycache__" "$stage/tests/__pycache__"
find "$stage" -name '*.pyc' -delete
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
