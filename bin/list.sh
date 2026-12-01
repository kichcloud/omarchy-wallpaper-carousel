#!/bin/bash
#
# Collect both carousel rows for the plugin and hand them to QML.
# Output is a single JSON object with the two row strings and the resolved
# current background. JSON keeps tabs/newlines in paths unambiguous and lets
# QML decode with JSON.parse instead of the deprecated Qt.atob().
#
# Rows use the same format as `omarchy-menu-images --print-rows`, so the shell's
# thumbnail cache is shared with the stock picker. A third tab-separated column
# holds a formatted duration for video rows.

set -uo pipefail

# Append "▶ M:SS" to video rows so the carousel can show a duration badge.
# A path+mtime+size cache avoids re-probing every video on every open.
decorate_videos() {
  local line path stamp key seconds duration dirty=0 cached_key
  local -A cached=()

  if [[ -f $duration_cache ]]; then
    while IFS=$'\t' read -r cached_key cached_stamp cached_duration; do
      [[ -n $cached_key ]] && cached["$cached_key|$cached_stamp"]=$cached_duration
    done < "$duration_cache"
  fi

  while IFS= read -r line || [[ -n $line ]]; do
    [[ -n $line ]] || continue
    path=${line%%$'\t'*}

    if [[ ${path,,} =~ \.(mp4|m4v|mov|webm|mkv|avi)$ ]]; then
      stamp=$(stat -Lc '%Y:%s' "$path" 2>/dev/null || true)
      key="$path|$stamp"
      duration=${cached[$key]:-}
      if [[ -z $duration ]]; then
        seconds=$(ffprobe -v error -show_entries format=duration \
          -of default=nw=1:nk=1 "$path" 2>/dev/null || true)
        if [[ -n $seconds && $seconds != N/A ]]; then
          duration=$(awk -v s="$seconds" 'BEGIN {
            t = int(s + 0.5)
            h = int(t / 3600); m = int((t % 3600) / 60); sec = t % 60
            if (h > 0) printf "%d:%02d:%02d", h, m, sec
            else printf "%d:%02d", m, sec
          }')
        else
          duration="?"
        fi
        cached["$key"]=$duration
        dirty=1
      fi
      printf '%s\t%s\n' "$line" "$duration"
    else
      printf '%s\n' "$line"
    fi
  done

  if (( dirty )); then
    mkdir -p "$cache_dir"
    local tmp_cache
    tmp_cache=$(mktemp "$duration_cache.XXXXXX")
    for key in "${!cached[@]}"; do
      # Drop entries for files that no longer exist; keep the other row's.
      [[ -e ${key%|*} ]] || continue
      printf '%s\t%s\t%s\n' "${key%|*}" "${key##*|}" "${cached[$key]}"
    done > "$tmp_cache"
    mv -f "$tmp_cache" "$duration_cache"
  fi
}

home=${HOME:?HOME is required}
cache_dir=${XDG_CACHE_HOME:-$home/.cache}/omarchy-wallpaper-carousel
duration_cache="$cache_dir/durations.tsv"
plugin_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
config_file="$plugin_dir/config.json"

# Payload argument wins over the environment override, which wins over config.
branch_dir=${1:-${OMARCHY_WALLPAPER_BRANCH_DIR:-}}
if [[ -z $branch_dir && -f $config_file ]] && command -v jq >/dev/null 2>&1; then
  branch_dir=$(jq -r '.branchDir // empty' "$config_file" 2>/dev/null || true)
fi
[[ -n $branch_dir ]] || branch_dir="$home/Pictures/Wallpapers"
branch_dir=${branch_dir/#\~/$home}

theme_name=$(cat "$home/.local/state/omarchy/current/theme.name" 2>/dev/null || true)

main_dirs=("$home/.local/state/omarchy/current/theme/backgrounds")
if [[ -n $theme_name ]]; then
  main_dirs+=("$home/.config/omarchy/backgrounds/$theme_name")
fi

# Resolve the current wallpaper the same way omarchy-menu-images does with
# --selected: find the *listed* path, which may be a symlink to the real file.
# Comparing a realpath against row paths breaks when a backgrounds directory
# itself is a symlink (e.g. to the user's wallpaper folder).
selected_real=$(readlink -f "$home/.local/state/omarchy/current/background" 2>/dev/null || true)
selected=""
if [[ -n $selected_real ]]; then
  for dir in "${main_dirs[@]}" "$branch_dir"; do
    [[ -d $dir ]] || continue
    if [[ -f $selected_real && ${selected_real%/*} == "$dir" ]]; then
      selected=$selected_real
      break
    fi
    candidate=$(find -L "$dir" -maxdepth 1 -type f -samefile "$selected_real" -print -quit 2>/dev/null || true)
    if [[ -n $candidate ]]; then
      selected=$candidate
      break
    fi
  done
fi

main_rows=$(omarchy-menu-images --print-rows "${main_dirs[@]}" 2>/dev/null || true)
branch_rows=$(omarchy-menu-images --print-rows "$branch_dir" 2>/dev/null || true)

main_rows=$(printf '%s' "$main_rows" | decorate_videos)
branch_rows=$(printf '%s' "$branch_rows" | decorate_videos)

jq -n \
  --arg branchDir "$branch_dir" \
  --arg main "$main_rows" \
  --arg branch "$branch_rows" \
  --arg selected "$selected" \
  '{branchDir: $branchDir, main: $main, branch: $branch, selected: $selected}'
