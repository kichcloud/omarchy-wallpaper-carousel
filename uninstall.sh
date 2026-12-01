#!/bin/bash
#
# Remove the plugin and restore the stock "Background" menu action.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
id=kich.wallpaper-carousel
target="$HOME/.config/omarchy/plugins/$id"

if [[ -f $target/bin/patch_menu.py ]]; then
  python3 "$target/bin/patch_menu.py" uninstall
fi

if [[ -e $target ]]; then
  omarchy-plugin-disable "$id" >/dev/null 2>&1 || true
  rm -rf -- "$target"
fi

omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
echo "Uninstalled $id; stock background picker restored."
