#!/bin/bash
# Run all plugin checks: manifest, shell syntax, Python syntax, and tests.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

for tool in omarchy-plugin-validate omarchy-menu-images omarchy-theme-bg-set; do
  command -v "$tool" >/dev/null || { echo "check.sh: $tool is required" >&2; exit 1; }
done
omarchy-menu-images --help 2>&1 | grep -q -- '--print-rows' || {
  echo "check.sh: omarchy-menu-images has no --print-rows" >&2; exit 1
}

omarchy-plugin-validate "$here"
bash -n "$here/bin/list.sh"
python3 -m py_compile "$here/bin/patch_menu.py"
"$here/tests/test_list.sh"
python3 -m unittest discover -s "$here/tests" -p 'test_*.py' -v
if command -v node >/dev/null; then
  node "$here/tests/test_model.js"
else
  echo "check.sh: node not found, skipping Model.js tests"
fi

echo "check.sh: all checks passed"
