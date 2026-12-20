#!/usr/bin/env bash
set -euo pipefail
[[ $# == 3 && "$1" == /home/* && -d "$1" && ! -L "$1" && "$2" =~ ^[a-zA-Z0-9_]+$ && "$3" =~ ^[a-zA-Z0-9_]+$ ]] || { echo "Usage: bash replace-text-fast.sh /home/USER OLD NEW"; exit 2; }
root=$(realpath -e -- "$1")
[[ "$root" =~ ^/home/[^/]+$ ]] || exit 2
find -P "$root" -xdev -type f -exec grep -IlZi -- "$2" {} + 2>/dev/null |
xargs -0 -r -n 1 sed -i "s/$2/$3/gI"
