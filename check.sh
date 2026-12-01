#!/bin/bash
# Run all plugin checks: manifest, shell syntax, Python syntax, and tests.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

omarchy-plugin-validate "$here"
bash -n "$here/bin/list.sh"
python3 -m py_compile "$here/bin/patch_menu.py"
"$here/tests/test_list.sh"
python3 -m unittest discover -s "$here/tests" -p 'test_*.py' -v

echo "check.sh: all checks passed"
