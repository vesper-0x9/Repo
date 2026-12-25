#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -ne 0 ]] || { echo 'Run without sudo, from your desktop user account.'; exit 1; }
base="${XDG_CONFIG_HOME:-$HOME/.config}"
state="${XDG_STATE_HOME:-$HOME/.local/state}/middle-earth-test"
dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [[ ${1:-} == --undo ]]; then
  [[ -f "$state/active" ]] || { echo 'No active Middle Earth test found.'; exit 1; }
  conflict=0
  for v in 3.0 4.0; do
    target="$base/gtk-$v/gtk.css"
    if [[ -L "$target" || ! -f "$target" ]] || ! sha256sum -c "$state/$v.sha256" --status 2>/dev/null; then
      echo "Not changing $target: it was modified or removed after the test."
      conflict=1
      continue
    fi
    if [[ -f "$state/$v.was-present" ]]; then cp -p -- "$state/$v.original" "$target"; else rm -- "$target"; fi
  done
  if ((conflict)); then echo "Backup kept in $state; restore the remaining file manually."; exit 1; fi
  rm -f "$state/active"
  echo 'Previous GTK styles restored. Close and reopen your apps to see the change.'
  exit 0
fi
[[ -z ${1:-} ]] || { echo 'Usage: bash middle-earth-test.sh [--undo]'; exit 1; }
[[ -f "$dir/middle-earth-gtk.css" ]] || { echo 'Missing stylesheet. Run git pull first.'; exit 1; }
[[ ! -e "$state/active" ]] || { echo 'The test is already active. Undo it before starting again.'; exit 1; }
for v in 3.0 4.0; do
  target="$base/gtk-$v/gtk.css"
  [[ ! -L "$target" && ( ! -e "$target" || -f "$target" ) ]] || { echo "$target is a symlink or unusual file; no changes made."; exit 1; }
done
mkdir -p "$state"
for v in 3.0 4.0; do
  target="$base/gtk-$v/gtk.css"
  mkdir -p "$(dirname "$target")"
  rm -f "$state/$v.was-present" "$state/$v.original" "$state/$v.sha256"
  if [[ -f "$target" ]]; then cp -p -- "$target" "$state/$v.original"; touch "$state/$v.was-present"; fi
done
# Backups are ready before either active file is replaced.
touch "$state/active"
trap 'echo "Installation stopped; backups are in $state." >&2' ERR
for v in 3.0 4.0; do
  target="$base/gtk-$v/gtk.css"
  cp -- "$dir/middle-earth-gtk.css" "$target"
  sha256sum "$target" > "$state/$v.sha256"
done
echo 'Middle Earth GTK colours installed. Close and reopen your apps to see them.'
echo 'To restore your previous styles: bash middle-earth-test.sh --undo'
