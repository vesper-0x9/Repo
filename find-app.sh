#!/usr/bin/env bash
read -r -p 'App name: ' name
if [[ -z $name ]]; then echo 'Please enter an app name.'; exit 1; fi
find /usr /var/lib/flatpak "$HOME/.local/share/flatpak" -iname "*$name*" 2>/dev/null || true
