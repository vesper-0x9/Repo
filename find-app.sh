#!/usr/bin/env bash
cat <<'COMMAND'
find /usr /var/lib/flatpak ~/.local/share/flatpak -iname '*APPNAME*' 2>/dev/null
COMMAND
