#!/bin/bash
# Tests for bin/list.sh: JSON shape, ~ expansion, env override, video badges.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

home="$tmp/home"
plugin="$tmp/plugin"
stubs="$tmp/stubs"
mkdir -p "$home/.local/state/omarchy/current/theme/backgrounds" \
         "$home/.config/omarchy/backgrounds/theme" \
         "$home/Pictures/Wallpapers" "$plugin/bin" "$stubs" "$tmp/cache"
export FFPROBE_COUNT="$tmp/ffprobe.count"
: > "$FFPROBE_COUNT"

printf 'theme\n' > "$home/.local/state/omarchy/current/theme.name"
: > "$home/Pictures/Wallpapers/clip.mp4"
ln -s "$home/Pictures/Wallpapers/clip.mp4" "$home/.local/state/omarchy/current/background"

cp "$here/bin/list.sh" "$plugin/bin/list.sh"
printf '{"branchDir": "~/Pictures/Wallpapers"}\n' > "$plugin/config.json"

cat > "$stubs/omarchy-menu-images" <<'STUB'
#!/bin/bash
case "$*" in
  *Wallpapers*) printf '%s\n' "$STUB_BRANCH_ROWS" ;;
  *) printf '%s\n' "$STUB_MAIN_ROWS" ;;
esac
STUB

cat > "$stubs/ffprobe" <<'STUB'
#!/bin/bash
printf 'probe\n' >> "$FFPROBE_COUNT"
printf '91.5\n'
STUB
chmod 755 "$stubs/omarchy-menu-images" "$stubs/ffprobe"

export STUB_MAIN_ROWS=$'/tmp/stock/01-a.jpg\t/tmp/thumb/a.jpg'
export STUB_BRANCH_ROWS="$home/Pictures/Wallpapers/clip.mp4"$'\t'"/tmp/thumb/clip.jpg"$'\n'"$home/Pictures/Wallpapers/01-b.png"$'\t'"/tmp/thumb/b.jpg"
original_branch_rows=$STUB_BRANCH_ROWS

run_list() {
  HOME="$home" XDG_CACHE_HOME="$tmp/cache" PATH="$stubs:$PATH" bash "$plugin/bin/list.sh"
}

output=$(run_list)
jq -e . >/dev/null <<<"$output" || { echo "FAIL: output is not JSON" >&2; exit 1; }

[[ $(jq -r .branchDir <<<"$output") == "$home/Pictures/Wallpapers" ]] || {
  echo "FAIL: ~ was not expanded: $(jq -r .branchDir <<<"$output")" >&2
  exit 1
}

main_rows=$(jq -r .main <<<"$output")
branch_rows=$(jq -r .branch <<<"$output")
selected=$(jq -r .selected <<<"$output")

[[ $main_rows == $'/tmp/stock/01-a.jpg\t/tmp/thumb/a.jpg' ]] || {
  echo "FAIL: main rows" >&2
  exit 1
}
[[ $selected == "$home/Pictures/Wallpapers/clip.mp4" ]] || {
  echo "FAIL: selected path" >&2
  exit 1
}
printf '%s\n' "$branch_rows" | grep -q $'/tmp/thumb/clip.jpg\t1:32' || {
  echo "FAIL: video duration badge missing" >&2
  exit 1
}
printf '%s\n' "$branch_rows" | grep -q '/tmp/thumb/b.jpg' || {
  echo "FAIL: image row missing" >&2
  exit 1
}
if printf '%s\n' "$branch_rows" | grep -q $'/tmp/thumb/b.jpg\t'; then
  echo "FAIL: image row should not have a duration column" >&2
  exit 1
fi

# Empty branch folder still produces a well-formed empty field.
STUB_BRANCH_ROWS=''
output=$(run_list)
jq -e . >/dev/null <<<"$output" || { echo "FAIL: empty branch folder JSON" >&2; exit 1; }
[[ -z $(jq -r .branch <<<"$output") ]] || {
  echo "FAIL: empty branch folder" >&2
  exit 1
}

# An explicit environment override wins over config.json.
output=$(HOME="$home" XDG_CACHE_HOME="$tmp/cache" PATH="$stubs:$PATH" \
  OMARCHY_WALLPAPER_BRANCH_DIR=/custom/art bash "$plugin/bin/list.sh")
[[ $(jq -r .branchDir <<<"$output") == /custom/art ]] || {
  echo "FAIL: env override" >&2
  exit 1
}

# A positional argument (the summon payload) wins over the environment.
output=$(HOME="$home" XDG_CACHE_HOME="$tmp/cache" PATH="$stubs:$PATH" \
  OMARCHY_WALLPAPER_BRANCH_DIR=/env bash "$plugin/bin/list.sh" /arg)
[[ $(jq -r .branchDir <<<"$output") == /arg ]] || {
  echo "FAIL: payload override" >&2
  exit 1
}

# Shell metacharacters in the payload stay literal: no shell is involved.
rm -f /tmp/opencode/pwned
malicious='/tmp/$(touch /tmp/opencode/pwned) `id`'
output=$(HOME="$home" XDG_CACHE_HOME="$tmp/cache" PATH="$stubs:$PATH" \
  bash "$plugin/bin/list.sh" "$malicious")
[[ $(jq -r .branchDir <<<"$output") == "$malicious" ]] || {
  echo "FAIL: payload quoting" >&2
  exit 1
}
[[ ! -e /tmp/opencode/pwned ]] || {
  echo "FAIL: payload executed a command" >&2
  exit 1
}

# A symlinked entry in a main dir wins over the real file in the branch dir,
# matching the stock picker's -samefile resolution.
linked="$home/.local/state/omarchy/current/theme/backgrounds/linked.png"
ln -s "$home/Pictures/Wallpapers/clip.mp4" "$linked"
output=$(run_list)
[[ $(jq -r .selected <<<"$output") == "$linked" ]] || {
  echo "FAIL: symlink resolution: $(jq -r .selected <<<"$output")" >&2
  exit 1
}
rm -f "$linked"

# Duration cache: ffprobe runs once per file until it changes.
rm -rf "$tmp/cache"; mkdir -p "$tmp/cache"; : > "$FFPROBE_COUNT"
STUB_BRANCH_ROWS=$original_branch_rows
run_list >/dev/null
first=$(wc -l < "$FFPROBE_COUNT")
run_list >/dev/null
second=$(wc -l < "$FFPROBE_COUNT")
[[ $first -ge 1 && $second == "$first" ]] || {
  echo "FAIL: duration cache miss: $first then $second" >&2
  exit 1
}
touch -d 'next hour' "$home/Pictures/Wallpapers/clip.mp4"
run_list >/dev/null
third=$(wc -l < "$FFPROBE_COUNT")
[[ $third -gt "$second" ]] || {
  echo "FAIL: stale duration after file change" >&2
  exit 1
}

echo "test_list.sh: ok"
