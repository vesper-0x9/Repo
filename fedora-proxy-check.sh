#!/usr/bin/env bash
export LC_ALL=C LANG=C
printf '\nFedora release:\n'
cat /etc/fedora-release 2>/dev/null || echo 'Unavailable'
printf '\nDesktop: %s\n' "${XDG_CURRENT_DESKTOP:-unknown}"
printf '\nConnection type: '
if [ -n "${SSH_CONNECTION:-}" ]; then echo 'SSH session'; else echo 'No SSH session detected (remote desktop is still possible)'; fi
printf '\nFirewall service: '
systemctl is-active firewalld 2>/dev/null || true
printf '\nTailscale service: '
systemctl is-active tailscaled 2>/dev/null || true
printf '\nInstalled browsers:\n'
for app in firefox chromium google-chrome brave-browser; do command -v "$app" >/dev/null 2>&1 && printf '%s\n' "$app"; done
if command -v flatpak >/dev/null 2>&1; then flatpak list --app --columns=application 2>/dev/null | grep -Ei 'firefox|chromium|chrome|brave' || true; fi
printf '\nSystem package manager: '
if command -v dnf5 >/dev/null 2>&1; then echo 'DNF5'; elif command -v dnf >/dev/null 2>&1; then echo 'DNF4 or compatible'; elif command -v rpm-ostree >/dev/null 2>&1; then echo 'rpm-ostree'; else echo 'unknown'; fi
printf '\nSquid installed: '
if command -v squid >/dev/null 2>&1; then echo yes; else echo no; fi
printf '\nActive proxy environment variables (names only):\n'
for var in http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY; do [ -n "${!var:-}" ] && printf '%s is set\n' "$var"; done
printf '\nDone. This check did not change your system.\n'
