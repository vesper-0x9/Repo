#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -ne 0 ]] || { echo 'Run as your normal desktop user, without sudo.'; exit 1; }
[[ ${XDG_CURRENT_DESKTOP:-} == *GNOME* ]] || { echo 'Please run this in the Fedora GNOME desktop session.'; exit 1; }
state="${XDG_STATE_HOME:-$HOME/.local/state}/dragon-dock-fix"
uuid='dash-to-dock@micxgx.gmail.com'
keys=(/org/gnome/shell/extensions/dash-to-dock/dock-position /org/gnome/shell/extensions/dash-to-dock/extend-height /org/gnome/shell/extensions/dash-to-dock/dock-fixed /org/gnome/shell/extensions/dash-to-dock/intellihide /org/gnome/shell/extensions/dash-to-dock/autohide /org/gnome/shell/disable-user-extensions)
change_extension() {
  python3 - "$1" "$uuid" <<'PY'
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
if [[ ${1:-} == --undo ]]; then
  [[ -f "$state/active" ]] || { echo 'No saved dock fix found.'; exit 1; }
  for i in "${!keys[@]}"; do
    if [[ -s "$state/key-$i" ]]; then dconf write "${keys[i]}" "$(cat "$state/key-$i")"; else dconf reset "${keys[i]}"; fi
  done
  if [[ $(cat "$state/already-enabled") == no ]]; then change_extension remove; fi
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
if command -v gnome-extensions >/dev/null && gnome-extensions list | grep -Fxq "$uuid"; then
  gnome-extensions enable "$uuid" || true
fi
echo 'The bottom dock is set to stay visible. Log out and back in if it is not visible yet.'
echo 'Undo: bash dragon-dock.sh --undo'
