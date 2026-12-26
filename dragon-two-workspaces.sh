#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -ne 0 ]] || { echo 'Run without sudo, from your Fedora desktop.'; exit 1; }
[[ ${XDG_CURRENT_DESKTOP:-} == *GNOME* ]] || { echo 'Open a terminal on the GNOME desktop and try again.'; exit 1; }
state="${XDG_STATE_HOME:-$HOME/.local/state}/dragon-two-workspaces"
ext="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/dragon-workspaces@local"
uuid=dragon-workspaces@local
keys=(/org/gnome/desktop/background/picture-uri /org/gnome/desktop/background/picture-uri-dark /org/gnome/desktop/background/picture-options /org/gnome/mutter/dynamic-workspaces /org/gnome/desktop/wm/preferences/num-workspaces)
if [[ ${1:-} == --undo ]]; then
  [[ -f $state/complete ]] || { echo 'No backup found.'; exit 1; }
  gnome-extensions disable "$uuid" 2>/dev/null || true
  i=0; for key in "${keys[@]}"; do if [[ -s $state/key-$i ]]; then dconf write "$key" "$(cat "$state/key-$i")"; else dconf reset "$key"; fi; ((i+=1)); done
  if [[ -f $ext/.dragon-owned ]]; then rm -rf -- "$ext"; fi
  rm -f "$state/complete"
  echo 'Previous wallpaper and workspace settings restored. Log out and back in if needed.'
  exit
fi
[[ -z ${1:-} ]] || { echo 'Usage: bash dragon-two-workspaces.sh [--undo]'; exit 1; }
[[ ! -e $ext && ! -f $state/complete ]] || { echo 'Already installed or extension folder exists. No changes made.'; exit 1; }
command -v gnome-extensions >/dev/null && command -v python3 >/dev/null && command -v dconf >/dev/null || { echo 'GNOME extension tools, dconf or Python missing.'; exit 1; }
major=$(gnome-shell --version | sed -nE 's/.* ([0-9]+).*/\1/p')
[[ $major == 51 ]] || { echo "This setup was prepared for GNOME 51; found $major. No changes made."; exit 1; }
source_image="$(dirname "$(realpath "$0")")/dragon-second.webp"
[[ -f $source_image ]] || { echo 'Second wallpaper missing. Run git pull in Repo.'; exit 1; }
mkdir -p "$state" "$ext"
i=0; for key in "${keys[@]}"; do dconf read "$key" > "$state/key-$i"; ((i+=1)); done
touch "$state/complete" "$ext/.dragon-owned"
trap 'echo "Setup stopped. Restore with: bash dragon-two-workspaces.sh --undo" >&2' ERR
cp "$source_image" "$state/second.webp"
first=$(gsettings get org.gnome.desktop.background picture-uri-dark)
python3 - "$first" "$state/second.webp" "$ext/extension.js" <<'PY'
import ast,json,sys
from pathlib import Path
first=ast.literal_eval(sys.argv[1]); second=Path(sys.argv[2]).resolve().as_uri()
js='''import Gio from 'gi://Gio';
import { Extension } from 'resource:///org/gnome/shell/extensions/extension.js';
const images = IMAGES;
export default class DragonWorkspaces extends Extension {
    enable() {
        this.settings = new Gio.Settings({schema_id: 'org.gnome.desktop.background'});
        this.signal = global.workspace_manager.connect('active-workspace-changed', () => this.update());
        this.update();
    }
    update() {
        const index = global.workspace_manager.get_active_workspace_index();
        const uri = images[index === 1 ? 1 : 0];
        this.settings.set_string('picture-uri', uri);
        this.settings.set_string('picture-uri-dark', uri);
        this.settings.set_string('picture-options', 'zoom');
    }
    disable() {
        if (this.signal) global.workspace_manager.disconnect(this.signal);
        this.signal = 0;
        this.settings = null;
    }
}
'''.replace('IMAGES',json.dumps([first,second]))
Path(sys.argv[3]).write_text(js)
PY
printf '%s\n' '{"uuid":"dragon-workspaces@local","name":"Dragon Workspaces","description":"Two workspace backgrounds","shell-version":["51"]}' > "$ext/metadata.json"
gsettings set org.gnome.mutter dynamic-workspaces false
gsettings set org.gnome.desktop.wm.preferences num-workspaces 2
gsettings set org.gnome.desktop.background picture-options zoom
if gnome-extensions enable "$uuid"; then
  echo 'Two workspaces configured. Switch with Super+Page Up / Super+Page Down.'
else
  echo 'Log out and back in, then run: gnome-extensions enable dragon-workspaces@local'
fi
echo 'To undo: bash dragon-two-workspaces.sh --undo'
