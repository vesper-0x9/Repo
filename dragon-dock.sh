#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -ne 0 ]] || { echo 'Run as your normal desktop user, without sudo.'; exit 1; }
[[ ${XDG_CURRENT_DESKTOP:-} == *GNOME* ]] || { echo 'Please run this in the Fedora GNOME desktop session.'; exit 1; }
state="${XDG_STATE_HOME:-$HOME/.local/state}/dragon-dock-fix"
uuid='dash-to-dock@micxgx.gmail.com'
style_uuid='dragon-stone@local'
style_dir="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$style_uuid"
keys=(/org/gnome/shell/extensions/dash-to-dock/dock-position /org/gnome/shell/extensions/dash-to-dock/extend-height /org/gnome/shell/extensions/dash-to-dock/dock-fixed /org/gnome/shell/extensions/dash-to-dock/intellihide /org/gnome/shell/extensions/dash-to-dock/autohide /org/gnome/shell/disable-user-extensions)
change_extension() {
  python3 - "$1" "${2:-$uuid}" <<'PY'
import ast, subprocess, sys
op, name = sys.argv[1:]
schema = 'org.gnome.shell'
raw = subprocess.check_output(['gsettings','get',schema,'enabled-extensions'],text=True).strip()
if raw.startswith('@as '): raw = raw[4:]
items = ast.literal_eval(raw)
if not isinstance(items,list) or not all(isinstance(x,str) for x in items):
    raise SystemExit('Could not safely parse enabled extensions; no changes made to that list.')
if op == 'add' and name not in items: items.append(name)
if op == 'remove': items = [x for x in items if x != name]
subprocess.run(['gsettings','set',schema,'enabled-extensions',str(items)],check=True)
PY
}
extension_listed() {
  python3 - "$1" <<'PYEXT'
import ast, subprocess, sys
raw = subprocess.check_output(['gsettings', 'get', 'org.gnome.shell', 'enabled-extensions'], text=True).strip()
if raw.startswith('@as '): raw = raw[4:]
sys.exit(0 if sys.argv[1] in ast.literal_eval(raw) else 1)
PYEXT
}
if [[ ${1:-} == --undo ]]; then
  [[ -f "$state/active" ]] || { echo 'No saved dock fix found.'; exit 1; }
  for i in "${!keys[@]}"; do
    if [[ -s "$state/key-$i" ]]; then dconf write "${keys[i]}" "$(cat "$state/key-$i")"; else dconf reset "${keys[i]}"; fi
  done
  if [[ $(cat "$state/already-enabled") == no ]]; then change_extension remove; fi
  if [[ -f "$state/style-added" ]]; then change_extension remove "$style_uuid"; fi
  rm -f "$state/active"
  echo 'Previous dock settings restored; installed package retained.'
  exit 0
fi
[[ -z ${1:-} ]] || { echo 'Usage: bash dragon-dock.sh [--undo]'; exit 1; }
[[ ! -e "$state/active" ]] || { echo 'Dock fix already applied. Log out and back in; use --undo to restore.'; exit 1; }
command -v dnf >/dev/null && command -v python3 >/dev/null && command -v gsettings >/dev/null && command -v dconf >/dev/null || { echo 'Required Fedora GNOME tools are missing.'; exit 1; }
echo 'Installing Fedora Dash to Dock package if needed; password may be requested.'
sudo dnf install -y gnome-shell-extension-dash-to-dock
mkdir -p "$state"
rm -f "$state/style-added"
for i in "${!keys[@]}"; do dconf read "${keys[i]}" > "$state/key-$i"; done
python3 - "$uuid" > "$state/already-enabled" <<'PY'
import ast, subprocess, sys
raw = subprocess.check_output(['gsettings','get','org.gnome.shell','enabled-extensions'],text=True).strip()
if raw.startswith('@as '): raw=raw[4:]
items=ast.literal_eval(raw)
if not isinstance(items,list) or not all(isinstance(x,str) for x in items): raise SystemExit('Cannot safely parse enabled extensions')
print('yes' if sys.argv[1] in items else 'no')
PY
touch "$state/active"
trap 'echo "Dock fix stopped. Restore with: bash dragon-dock.sh --undo" >&2' ERR
gsettings set org.gnome.shell.extensions.dash-to-dock dock-position BOTTOM
gsettings set org.gnome.shell.extensions.dash-to-dock extend-height false
gsettings set org.gnome.shell.extensions.dash-to-dock dock-fixed true
gsettings set org.gnome.shell.extensions.dash-to-dock intellihide false
gsettings set org.gnome.shell.extensions.dash-to-dock autohide false
gsettings set org.gnome.shell disable-user-extensions false
change_extension add
# A simple local shell stylesheet adds stone-coloured and bronze dock accents.
# Never overwrite an existing extension; existing styles can remain in use.
major=$(gnome-shell --version | sed -nE 's/.* ([0-9]+).*/\1/p')
if [[ $major =~ ^[0-9]+$ ]] && ((major >= 45)) && [[ ! -e "$style_dir" ]]; then
  mkdir -p "$style_dir"
  touch "$style_dir/.dragon-desktop-owned"
  printf '{"uuid":"%s","name":"Dragon Stone Dock","description":"Stone and bronze dock accents","shell-version":["%s"]}\n' "$style_uuid" "$major" > "$style_dir/metadata.json"
  cat > "$style_dir/extension.js" <<'JAVASCRIPT'
import { Extension } from 'resource:///org/gnome/shell/extensions/extension.js';
export default class DragonStone extends Extension { enable() {} disable() {} }
JAVASCRIPT
  cat > "$style_dir/stylesheet.css" <<'STYLE'
#dashtodockContainer #dash {
  background-color: rgba(37, 32, 27, 0.96);
  border: 2px solid #997344;
  border-radius: 10px;
  padding: 5px;
}
STYLE
  if ! extension_listed "$style_uuid"; then touch "$state/style-added"; change_extension add "$style_uuid"; fi
elif [[ -f "$style_dir/.dragon-desktop-owned" ]]; then
  if ! extension_listed "$style_uuid"; then touch "$state/style-added"; change_extension add "$style_uuid"; fi
  echo 'Existing Dragon Stone Dock style enabled.'
elif [[ -e "$style_dir" ]]; then
  echo 'An existing Dragon Stone Dock style was preserved without changes.'
fi
if command -v gnome-extensions >/dev/null && gnome-extensions list | grep -Fxq "$uuid"; then
  gnome-extensions enable "$uuid" || true
fi
echo 'The bottom dock is set to stay visible. Log out and back in if it is not visible yet.'
echo 'Undo: bash dragon-dock.sh --undo'
