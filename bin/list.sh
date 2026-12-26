#!/bin/bash
#
# Collect both carousel rows for the plugin and hand them to QML as one JSON
# object. Every external output is capped at the producer, under a deadline,
# and oversized data fails closed instead of being parsed after buffering.
#
# Rows use the format of `omarchy-menu-images --print-rows` so the thumbnail
# cache is shared with the stock picker. A third tab-separated column holds a
# formatted duration for video rows.

set -uo pipefail
export LC_ALL=C

# Fixed interpreters and helpers: PATH must not choose which code runs.
readonly BASH_BIN=/usr/bin/bash
readonly JQ_BIN=/usr/bin/jq
readonly AWK_BIN=/usr/bin/awk
readonly STAT_BIN=/usr/bin/stat
readonly FIND_BIN=/usr/bin/find
readonly READLINK_BIN=/usr/bin/readlink
readonly HEAD_BIN=/usr/bin/head
readonly DD_BIN=/usr/bin/dd
readonly MKDIR_BIN=/usr/bin/mkdir
readonly MKSTEMP_BIN=/usr/bin/mktemp
readonly MV_BIN=/usr/bin/mv
readonly RM_BIN=/usr/bin/rm
readonly CHMOD_BIN=/usr/bin/chmod
readonly SETSID_BIN=/usr/bin/setsid
readonly TIMEOUT_BIN=/usr/bin/timeout

# Producer-side ceilings. An over-limit result is rejected, never truncated
# into something that looks valid.
readonly MAX_ROW_BYTES=2097152      # 2 MiB per carousel row
readonly MAX_LINE_BYTES=8192
readonly MAX_ROWS=4096
readonly MAX_JSON_BYTES=5242880     # both rows plus metadata
readonly MAX_CONFIG_BYTES=65536
readonly MAX_NAME_BYTES=256
readonly MAX_PATH_BYTES=4096
readonly MAX_CACHE_BYTES=262144
readonly MAX_CACHE_ENTRIES=8192
readonly MAX_DURATION_BYTES=64
readonly COMMAND_TIMEOUT=20
readonly GLOBAL_TIMEOUT=60
start_seconds=$SECONDS

deadline_reached() {
  (( SECONDS - start_seconds >= GLOBAL_TIMEOUT ))
}

pending_tmp=""
cleanup() {
  [[ -z $pending_tmp ]] || "$RM_BIN" -f -- "$pending_tmp" 2>/dev/null || true
}
trap cleanup EXIT

# Run a command in its own session under an absolute deadline, capping stdout
# with cap+1 bytes so overflow is detectable. stderr is discarded here: no
# helper diagnostic may reach the shell's log through an unbounded collector.
capture() {
  local max=$1 rc out
  shift
  out=$("$SETSID_BIN" -w "$TIMEOUT_BIN" -k 2 -- "$COMMAND_TIMEOUT" "$@" 2>/dev/null \
        | "$HEAD_BIN" -c "$((max + 1))")
  rc=$?
  if (( ${#out} > max )); then
    printf 'command output exceeds %d bytes\n' "$max" >&2
    return 1
  fi
  (( rc == 0 )) || return "$rc"
  printf '%s' "$out"
}

# Accept only the same strictly shaped rows the stock picker emits.
validate_rows() {
  local label=$1 rows=$2 line path thumb count=0
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    (( ${#line} <= MAX_LINE_BYTES )) || {
      printf '%s: row exceeds %d bytes\n' "$label" "$MAX_LINE_BYTES" >&2
      return 1
    }
    [[ $line != *$'\r'* && $line != *$'\e'* ]] || {
      printf '%s: control character in row\n' "$label" >&2
      return 1
    }
    path=${line%%$'\t'*}
    thumb=${line#*$'\t'}
    thumb=${thumb%%$'\t'*}
    [[ ${path:0:1} == / ]] || {
      printf '%s: image path is not absolute\n' "$label" >&2
      return 1
    }
    [[ -z $thumb || ${thumb:0:1} == / ]] || {
      printf '%s: thumbnail path is not absolute\n' "$label" >&2
      return 1
    }
    (( ++count <= MAX_ROWS )) || {
      printf '%s: too many rows\n' "$label" >&2
      return 1
    }
  done <<< "$rows"
}

# Append a duration to video rows so the carousel can show a badge. The cache
# is keyed by path + mtime + size; reads are descriptor-like (no final symlink)
# and writes are an exclusive private temporary replaced by rename.
decorate_videos() {
  local line path stamp key seconds duration dirty=0 cached_key n=0
  local -A cached=()

  if [[ -f $duration_cache && ! -L $duration_cache ]]; then
    local cache_raw
    cache_raw=$(capture "$MAX_CACHE_BYTES" "$DD_BIN" \
      if="$duration_cache" iflag=nofollow,nonblock,count_bytes,fullblock \
      bs=1 count="$((MAX_CACHE_BYTES + 1))" status=none) || cache_raw=""
    while IFS=$'\t' read -r cached_key cached_stamp cached_duration; do
      [[ -n $cached_key ]] || continue
      (( ++n <= MAX_CACHE_ENTRIES )) || {
        printf 'duration cache has too many entries\n' >&2
        return 1
      }
      cached["$cached_key|$cached_stamp"]=$cached_duration
    done <<< "$cache_raw"
  fi

  while IFS= read -r line || [[ -n $line ]]; do
    [[ -n $line ]] || continue
    path=${line%%$'\t'*}

    if [[ ${path,,} =~ \.(mp4|m4v|mov|webm|mkv|avi)$ ]]; then
      stamp=$("$STAT_BIN" -Lc '%Y:%s' "$path" 2>/dev/null || true)
      key="$path|$stamp"
      duration=${cached[$key]:-}
      if [[ -z $duration ]]; then
        # A single global deadline bounds the whole request, not just one probe.
        if deadline_reached; then
          seconds=""
        else
          # -i keeps a leading '-' in a filename from becoming an ffprobe option.
          seconds=$(capture "$MAX_DURATION_BYTES" "$ffprobe_bin" -v error \
            -show_entries format=duration -of default=nw=1:nk=1 -i "$path") || seconds=""
        fi
        if [[ $seconds =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
          duration=$("$AWK_BIN" -v s="$seconds" 'BEGIN {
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
    pending_tmp=$("$MKSTEMP_BIN" "$duration_cache.XXXXXX") || return 1
    n=0
    for key in "${!cached[@]}"; do
      (( ++n <= MAX_CACHE_ENTRIES )) || break
      # Drop entries for files that no longer exist; keep the other row's.
      [[ -e ${key%|*} ]] || continue
      printf '%s\t%s\t%s\n' "${key%|*}" "${key##*|}" "${cached[$key]}"
    done > "$pending_tmp"
    "$MV_BIN" -f -- "$pending_tmp" "$duration_cache" || return 1
    pending_tmp=""
  fi
}

home=${HOME:?HOME is required}
[[ $home == /* ]] || { printf 'HOME must be absolute\n' >&2; exit 1; }

omarchy_bin="${OMARCHY_PATH:-/usr/share/omarchy}/bin"
[[ $omarchy_bin == /* && $omarchy_bin != *..* && $omarchy_bin != *$'\n'* ]] || {
  printf 'OMARCHY_PATH must be a clean absolute path\n' >&2
  exit 1
}
menu_images="$omarchy_bin/omarchy-menu-images"
# Omarchy's own bin comes first; the system ffprobe is the normal fallback.
ffprobe_bin="$omarchy_bin/ffprobe"
[[ -x $ffprobe_bin ]] || ffprobe_bin=/usr/bin/ffprobe

# The cache is private state: owner-only, repaired unconditionally, and never
# written through a symlink that someone planted at a fixed name.
umask 077
cache_dir=${XDG_CACHE_HOME:-$home/.cache}/omarchy-wallpaper-carousel
[[ $cache_dir == /* && $cache_dir != *..* ]] || {
  printf 'XDG_CACHE_HOME must be a clean absolute path\n' >&2
  exit 1
}
"$MKDIR_BIN" -p -m 700 "$cache_dir" || exit 1
[[ ! -L $cache_dir && -d $cache_dir ]] || exit 1
"$FIND_BIN" "$cache_dir" -mindepth 1 -maxdepth 1 ! -type f \
  -exec "$RM_BIN" -rf -- {} + 2>/dev/null || true
"$FIND_BIN" "$cache_dir" -mindepth 1 -maxdepth 1 -type f \
  -exec "$CHMOD_BIN" 600 -- {} + 2>/dev/null || true
duration_cache="$cache_dir/durations.tsv"

plugin_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# The user config lives outside the plugin folder so `omarchy plugin update`
# (a fast-forward git merge) never fails on local changes. The bundled file
# remains as a low-priority fallback for older installs.
user_config="$home/.config/omarchy/wallpaper-carousel.json"
config_file="$user_config"
[[ -f $config_file ]] || config_file="$plugin_dir/config.json"

# Payload argument wins over the environment override, which wins over the
# user config, which wins over the bundled default.
branch_dir=${1:-${OMARCHY_WALLPAPER_BRANCH_DIR:-}}
if [[ -z $branch_dir ]]; then
  config_raw=$(capture "$MAX_CONFIG_BYTES" "$DD_BIN" if="$config_file" \
    iflag=nofollow,nonblock,count_bytes,fullblock bs=1 \
    count="$((MAX_CONFIG_BYTES + 1))" status=none) || config_raw=""
  if [[ -n $config_raw ]]; then
    branch_dir=$(printf '%s' "$config_raw" | "$JQ_BIN" -r '.branchDir // empty') || branch_dir=""
  fi
fi
[[ -n $branch_dir ]] || branch_dir="$home/Pictures/Wallpapers"
branch_dir=${branch_dir/#\~/$home}
(( ${#branch_dir} <= MAX_PATH_BYTES )) || {
  printf 'branchDir exceeds %d bytes\n' "$MAX_PATH_BYTES" >&2
  exit 1
}
[[ $branch_dir != *$'\n'* && $branch_dir != *$'\r'* ]] || {
  printf 'branchDir contains a control character\n' >&2
  exit 1
}

# A standard plugin install never runs a setup script, so create the default
# branch folder on first use. A custom but missing folder simply yields an
# empty branch instead of an error.
if [[ $branch_dir == "$home/Pictures/Wallpapers" && ! -e $branch_dir && ! -L $branch_dir ]]; then
  "$MKDIR_BIN" -p -- "$branch_dir" 2>/dev/null || true
fi

theme_file="$home/.local/state/omarchy/current/theme.name"
theme_name=$(capture "$MAX_NAME_BYTES" "$DD_BIN" if="$theme_file" \
  iflag=nofollow,nonblock,count_bytes,fullblock bs=1 \
  count="$((MAX_NAME_BYTES + 1))" status=none) || theme_name=""
[[ $theme_name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && $theme_name != .. && $theme_name != . ]] || theme_name=""

main_dirs=("$home/.local/state/omarchy/current/theme/backgrounds")
if [[ -n $theme_name ]]; then
  main_dirs+=("$home/.config/omarchy/backgrounds/$theme_name")
fi

# Resolve the current wallpaper the same way omarchy-menu-images --selected
# does: find the *listed* path, which may be a symlink to the real file.
selected_real=$(capture "$MAX_PATH_BYTES" "$READLINK_BIN" -f \
  "$home/.local/state/omarchy/current/background") || selected_real=""
selected=""
if [[ ${selected_real:0:1} == / ]]; then
  for dir in "${main_dirs[@]}" "$branch_dir"; do
    [[ -d $dir && ! -L $dir ]] || continue
    if [[ -f $selected_real && ${selected_real%/*} == "$dir" ]]; then
      selected=$selected_real
      break
    fi
    candidate=$(capture "$MAX_PATH_BYTES" "$FIND_BIN" -L "$dir" -maxdepth 1 \
      -type f -samefile "$selected_real" -print -quit) || candidate=""
    if [[ -n $candidate ]]; then
      selected=$candidate
      break
    fi
  done
fi

main_rows=$(capture "$MAX_ROW_BYTES" "$menu_images" --print-rows "${main_dirs[@]}") || main_rows=""
if [[ -d $branch_dir && ! -L $branch_dir ]]; then
  branch_rows=$(capture "$MAX_ROW_BYTES" "$menu_images" --print-rows "$branch_dir") || branch_rows=""
else
  branch_rows=""
fi
validate_rows main "$main_rows" || exit 1
validate_rows branch "$branch_rows" || exit 1

main_rows=$(printf '%s' "$main_rows" | decorate_videos)
branch_rows=$(printf '%s' "$branch_rows" | decorate_videos)

json=$("$JQ_BIN" -n \
  --arg branchDir "$branch_dir" \
  --arg main "$main_rows" \
  --arg branch "$branch_rows" \
  --arg selected "$selected" \
  '{branchDir: $branchDir, main: $main, branch: $branch, selected: $selected}') || exit 1
(( ${#json} <= MAX_JSON_BYTES )) || {
  printf 'result exceeds %d bytes\n' "$MAX_JSON_BYTES" >&2
  exit 1
}
printf '%s\n' "$json"
