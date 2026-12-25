#!/usr/bin/env bash
set -Eeuo pipefail

# Fedora Workstation (GNOME): install or undo a dragon observatory desktop.
if [[ ${EUID} -eq 0 ]]; then echo 'Run this as your normal desktop user, without sudo.'; exit 1; fi
command -v gsettings >/dev/null && command -v dconf >/dev/null || { echo 'GNOME settings tools are missing.'; exit 1; }
state="${XDG_STATE_HOME:-$HOME/.local/state}/dragon-desktop"
wall="$state/wallpaper.png"
uuid='dash-to-dock@micxgx.gmail.com'
style_uuid='dragon-stone@local'
style_dir="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$style_uuid"
gtkroot="${XDG_CONFIG_HOME:-$HOME/.config}"
keys=(/org/gnome/desktop/background/picture-uri /org/gnome/desktop/background/picture-uri-dark /org/gnome/desktop/background/picture-options /org/gnome/desktop/interface/color-scheme /org/gnome/desktop/interface/icon-theme /org/gnome/mutter/dynamic-workspaces /org/gnome/desktop/wm/preferences/num-workspaces /org/gnome/shell/extensions/dash-to-dock/dock-position /org/gnome/shell/extensions/dash-to-dock/extend-height /org/gnome/shell/extensions/dash-to-dock/dash-max-icon-size /org/gnome/shell/extensions/dash-to-dock/dock-fixed /org/gnome/shell/extensions/dash-to-dock/intellihide /org/gnome/shell/extensions/dash-to-dock/autohide)
if [[ ${1:-} == --undo ]]; then
  [[ -f "$state/complete" ]] || { echo 'No saved settings were found.'; exit 1; }
  i=0
  for key in "${keys[@]}"; do
    if [[ -f "$state/key-$i" ]]; then
      if [[ -s "$state/key-$i" ]]; then dconf write "$key" "$(cat "$state/key-$i")"; else dconf reset "$key"; fi
    fi
    ((i+=1))
  done
  if [[ $(cat "$state/dock-was-enabled") == no ]] && command -v gnome-extensions >/dev/null; then
    gnome-extensions disable "$uuid" 2>/dev/null || true
  fi
  gnome-extensions disable "$style_uuid" 2>/dev/null || true
  for v in 3.0 4.0; do
    target="$gtkroot/gtk-$v/gtk.css"
    if [[ -f "$state/gtk-$v-installed.sha256" && -f "$target" ]] && sha256sum -c "$state/gtk-$v-installed.sha256" --status 2>/dev/null; then
      rm -f "$target"
    elif [[ -f "$state/gtk-$v-installed.sha256" ]]; then
      echo "Your GTK $v style changed since installation; leaving it at $target."
    fi
  done
  if [[ -f "$style_dir/.dragon-desktop-owned" ]]; then rm -rf "$style_dir"; fi
  echo "Previous settings restored. Installed packages and wallpaper remain; backup: $state"
  rm -f "$state/complete"
  exit 0
fi
[[ ${1:-} == '' ]] || { echo 'Usage: bash dragon-desktop.sh [--undo]'; exit 1; }
[[ ${XDG_CURRENT_DESKTOP:-} == *GNOME* ]] || { echo 'This setup needs an active GNOME desktop session. No settings changed.'; exit 1; }
[[ -f "$(dirname "$(realpath "$0")")/dragon-wallpaper.png" ]] || { echo 'Wallpaper is missing. Run git pull in the Repo folder.'; exit 1; }
command -v python3 >/dev/null || { echo 'Python 3 is required.'; exit 1; }
command -v dnf >/dev/null || { echo 'DNF not found. This installer supports standard Fedora Workstation.'; exit 1; }
if [[ -e "$style_dir" ]]; then echo 'The dragon-stone extension directory already exists; refusing to overwrite it.'; exit 1; fi
if [[ -f "$state/complete" ]]; then echo 'A previous installation backup exists. Run with --undo before reinstalling.'; exit 1; fi
printf 'Installing Fedora packages for the dock and icons. Your password may be requested.\n'
sudo dnf install -y gnome-shell-extension-dash-to-dock papirus-icon-theme-dark
mkdir -p "$state" "$(dirname "$wall")"
rm -f "$state/gtk-3.0-installed.sha256" "$state/gtk-4.0-installed.sha256"
i=0
for key in "${keys[@]}"; do dconf read "$key" > "$state/key-$i"; ((i+=1)); done
if gnome-extensions list --enabled 2>/dev/null | grep -Fxq "$uuid"; then echo yes > "$state/dock-was-enabled"; else echo no > "$state/dock-was-enabled"; fi
touch "$state/complete"
trap 'echo "Setup stopped. Restore saved settings with: bash dragon-desktop.sh --undo" >&2' ERR
cp "$(dirname "$(realpath "$0")")/dragon-wallpaper.png" "$wall"
uri=$(python3 -c 'from pathlib import Path; import sys; print(Path(sys.argv[1]).as_uri())' "$wall")
gsettings set org.gnome.desktop.background picture-uri "$uri"
gsettings set org.gnome.desktop.background picture-uri-dark "$uri"
gsettings set org.gnome.desktop.background picture-options 'zoom'
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark'
gsettings set org.gnome.mutter dynamic-workspaces false
gsettings set org.gnome.desktop.wm.preferences num-workspaces 1
gsettings set org.gnome.shell.extensions.dash-to-dock dock-position 'BOTTOM'
gsettings set org.gnome.shell.extensions.dash-to-dock extend-height false
gsettings set org.gnome.shell.extensions.dash-to-dock dash-max-icon-size 40
gsettings set org.gnome.shell.extensions.dash-to-dock dock-fixed true
gsettings set org.gnome.shell.extensions.dash-to-dock intellihide false
gsettings set org.gnome.shell.extensions.dash-to-dock autohide false
# Add dark stone and bronze window accents only when the user has no custom CSS.
for v in 3.0 4.0; do
  target="$gtkroot/gtk-$v/gtk.css"
  if [[ ! -e "$target" && ! -L "$target" ]]; then
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'STYLE'
/* Dragon Observatory: dark carved-stone headers and aged bronze edges. */
headerbar, .titlebar {
  background-image: linear-gradient(to bottom, #302a25, #151311);
  color: #e7d4b0;
  border-bottom: 2px solid #997344;
  box-shadow: inset 0 1px #b58b51, inset 0 -3px #241c15;
}
headerbar button, .titlebar button { border-radius: 5px; border: 1px solid #76562f; color: #ead4a6; }
STYLE
    sha256sum "$target" > "$state/gtk-$v-installed.sha256"
  else
    echo "Existing GTK $v custom style preserved; window chrome for that version was not changed."
  fi
done
# Small user-owned GNOME Shell extension provides the stone dock styling.
major=$(gnome-shell --version | sed -nE 's/.* ([0-9]+).*/\1/p')
if [[ $major =~ ^[0-9]+$ ]] && ((major >= 45)); then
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
  if ! gnome-extensions enable "$style_uuid" 2>/dev/null; then
    echo 'After logging out and back in, enable Dragon Stone Dock in the Extensions app if necessary.'
  fi
else
  echo 'The custom dock style needs GNOME 45 or newer; keeping the standard dock.'
fi
if gnome-extensions enable "$uuid" 2>/dev/null; then
  echo 'Dock enabled.'
else
  echo 'The dock may appear after you log out and back in. If needed, enable Dash to Dock in the Extensions app.'
fi
printf '\nDesktop settings applied. To restore them: bash dragon-desktop.sh --undo\n'
