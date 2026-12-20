#!/usr/bin/env bash
# Batch rename matching basenames inside one existing /home/<user> directory.
# Default: dry run. No file contents, accounts, groups, or system config are edited.
# Back up the home directory and log out its user before applying.
set -euo pipefail

usage() {
  printf 'Usage: %s /home/USERNAME OLD NEW [--apply]\n' "${0##*/}" >&2
  exit 2
}
[[ $# -ge 3 && $# -le 4 ]] || usage
requested=$1; old=$2; new=$3; mode=${4:-}
[[ -z "$mode" || "$mode" == --apply ]] || usage
[[ "$old" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ && "$new" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ && "$old" != "$new" ]] || usage
root=$(realpath -e -- "$requested")
if [[ ! "$root" =~ ^/home/[^/]+$ || "$requested" != "$root" || ! -d "$root" ]]; then
  printf 'Refusing: specify a real, existing /home/USERNAME directory (no symlinks or trailing slash).\n' >&2
  exit 2
fi

# Finish the scan successfully before applying any changes.
list=$(mktemp)
trap 'rm -f -- "$list"' EXIT
find -P "$root" -xdev -depth -mindepth 1 -iname "*$old*" -print0 > "$list"
shopt -s nocasematch
count=0; skipped=0; changed=0
while IFS= read -r -d '' p; do
  name=${p##*/}
  dest=${p%/*}/${name//"$old"/"$new"}
  [[ "$p" != "$dest" ]] || continue
  ((count+=1))
  if [[ -e "$dest" || -L "$dest" ]]; then
    printf 'SKIP (destination exists): %q -> %q\n' "$p" "$dest"
    ((skipped+=1))
    continue
  fi
  if [[ "$mode" != --apply ]]; then
    printf 'PREVIEW: %q -> %q\n' "$p" "$dest"
    continue
  fi
  # GNU mv: never overwrite and never move the source into a destination directory.
  if mv -nT -- "$p" "$dest" && [[ ! -e "$p" && ! -L "$p" ]]; then
    printf 'RENAMED: %q -> %q\n' "$p" "$dest"
    ((changed+=1))
  else
    printf 'SKIP (rename failed): %q -> %q\n' "$p" "$dest" >&2
    ((skipped+=1))
  fi
done < "$list"
printf '\nMatches: %d | Renamed: %d | Skipped: %d\n' "$count" "$changed" "$skipped"
if [[ "$mode" != --apply ]]; then
  printf 'Dry run only. Review all paths; rerun with --apply to rename.\n'
fi
((skipped == 0))
