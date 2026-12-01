#!/bin/bash
#
# Remove the plugin and restore the stock "Background" menu action.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
id=io.github.kichcloud.wallpaper-carousel
target="$HOME/.config/omarchy/plugins/$id"

fail() {
  echo "uninstall: $*" >&2
  exit 1
}

if [[ -f $target/bin/patch_menu.py ]]; then
  python3 "$target/bin/patch_menu.py" uninstall
fi

if [[ -L $target ]]; then
  fail "refusing to follow a symlink at $target"
elif [[ -e $target ]]; then
  omarchy-plugin-disable "$id" >/dev/null 2>&1 || true
  rm -rf -- "$target"
fi

omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
echo "Uninstalled $id; stock background picker restored."
