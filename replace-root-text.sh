#!/usr/bin/env bash
set -euo pipefail
[[ $# -ge 2 && $# -le 3 && "$1" =~ ^[a-zA-Z0-9_]+$ && "$2" =~ ^[a-zA-Z0-9_]+$ && "$1" != "$2" && ( $# == 2 || "$3" == --apply ) ]] || { echo "Usage: sudo bash replace-root-text.sh OLD NEW [--apply]"; exit 2; }
old=$1; new=$2; mode=${3:-}
find -P / -xdev \( -path /proc -o -path /sys -o -path /dev -o -path /run -o -path /var/lib -o -path /boot -o -path '*/.git' \) -prune -o -type f -links 1 ! -perm /7000 ! -path /etc/passwd ! -path /etc/passwd- ! -path /etc/group ! -path /etc/group- ! -path /etc/shadow ! -path /etc/shadow- ! -path /etc/gshadow ! -path /etc/gshadow- ! -path /etc/subuid ! -path /etc/subgid ! -path /etc/subuid- ! -path /etc/subgid- ! -path '/etc/sudoers*' -exec grep -IlZi -- "$old" {} + |
while IFS= read -r -d '' f; do
  printf '%q\n' "$f"
  if [[ "$mode" == --apply ]]; then
    sed -i "s/$old/$new/gI" -- "$f" || printf 'FAILED: %q\n' "$f" >&2
  fi
done
