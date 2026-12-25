#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -ne 0 ]] || { echo 'Run as your normal desktop user, without sudo.'; exit 1; }
base="${XDG_CONFIG_HOME:-$HOME/.config}"
state="${XDG_STATE_HOME:-$HOME/.local/state}/dragon-frame"
if [[ ${1:-} == --undo ]]; then
  [[ -f "$state/active" ]] || { echo 'No saved frame setup found.'; exit 1; }
  conflict=0
  for v in 3.0 4.0; do
    target="$base/gtk-$v/gtk.css"
    if [[ -L "$target" || ! -f "$target" ]] || ! sha256sum -c "$state/$v.sha256" --status 2>/dev/null; then
      echo "Not changing $target; it has changed since this setup."; conflict=1; continue
    fi
    if [[ -f "$state/$v.was-present" ]]; then cp -p -- "$state/$v.original" "$target"; else rm -- "$target"; fi
  done
  if ((conflict)); then echo "Backups remain at $state."; exit 1; fi
  rm -f "$state/active"
  echo 'Prior window styles restored. Close and reopen apps.'
  exit 0
fi
[[ -z ${1:-} ]] || { echo 'Usage: bash dragon-frame.sh [--undo]'; exit 1; }
[[ ! -e "$state/active" ]] || { echo 'Frame setup already applied. Use --undo to restore.'; exit 1; }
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
touch "$state/active"
trap 'echo "Frame setup stopped; backups remain at $state." >&2' ERR
for v in 3.0 4.0; do
  target="$base/gtk-$v/gtk.css"
  cat >> "$target" <<'STYLE'

/* Dragon Observatory: dark carved-stone colours and aged bronze frame accents. */
headerbar, .titlebar {
  background-image: linear-gradient(to bottom, #39312a, #171411);
  color: #ead9b7;
  border-bottom: 2px solid #a87b41;
  box-shadow: inset 0 1px #b58b51, inset 0 -3px #241c15;
}
headerbar button, .titlebar button {
  border: 1px solid #76562f;
  border-radius: 5px;
  color: #ead4a6;
}
STYLE
  sha256sum "$target" > "$state/$v.sha256"
done
echo 'Bronze window-header accents installed. Close and reopen apps.'
echo 'Undo: bash dragon-frame.sh --undo'
