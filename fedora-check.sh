#!/usr/bin/env bash
# Fedora update and security checks; does not install updates.
export LC_ALL=C LANG=C
set -u
issue=0
section() { printf '\n== %s ==\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }
failed() { printf 'CHECK INCOMPLETE: %s\n' "$1"; issue=1; }
section 'Fedora version'
if [ -r /etc/os-release ]; then . /etc/os-release; printf '%s\n' "${PRETTY_NAME:-Unknown OS}"; else failed 'Could not identify OS'; fi
printf 'Release support dates: https://docs.fedoraproject.org/en-US/releases/\n'
if [ "${ID:-}" != fedora ]; then printf 'This script is intended for Fedora; results may not apply.\n'; fi
section 'System updates'
if [ -d /run/ostree-booted ] && have rpm-ostree; then
  rpm-ostree upgrade --check || failed 'Atomic system update check failed'
  rpm-ostree status || failed 'Atomic status check failed'
elif have dnf5; then
  printf 'Checking enabled repositories for package updates (sudo may request your password).\n'
  sudo dnf5 --refresh check-upgrade
  rc=$?
  case $rc in 0) printf 'No package updates reported.\n';; 100) printf 'Package updates are available above.\n';; *) failed "Package update check failed (exit $rc)";; esac
  section 'Security advisories and CVEs'
  sudo dnf5 advisory list --security --with-cve || failed 'Security advisory check failed'
  printf 'Advisories depend on metadata published by enabled repositories.\n'
  section 'Repository signing settings'
  if have python3; then
    repos=$(dnf5 repo info --json) || repos=''
    if [ -n "$repos" ]; then
      printf '%s' "$repos" | python3 -c 'import json,sys
try:
 data=json.load(sys.stdin)
 for r in data:
  print("{}: package signatures {}; metadata signatures {}".format(r.get("id", "unknown"), "ON" if r.get("pkg_gpgcheck") is True else "OFF OR UNKNOWN", "ON" if r.get("repo_gpgcheck") is True else "OFF OR UNKNOWN"))
except Exception as e:
 print("Could not interpret repository settings:", e); sys.exit(1)' || failed 'Repository settings could not be interpreted'
    else failed 'Repository information unavailable'; fi
  else failed 'python3 is needed to interpret repository settings'; fi
  printf 'Review any package-signature setting marked OFF OR UNKNOWN. Metadata signature support varies.\n'
  section 'Reboot and service restart hints'
  sudo dnf5 needs-restarting
  rc=$?
  case $rc in 0) printf 'No reboot recommended by this check.\n';; 1) printf 'A reboot is recommended.\n';; *) failed "Reboot check failed or plugin missing (exit $rc)";; esac
  section 'Automatic update timer'
  if systemctl is-enabled dnf5-automatic.timer >/dev/null 2>&1; then printf 'DNF5 automatic timer is enabled. Check its configuration to see whether it installs updates.\n'; else printf 'DNF5 automatic timer is not enabled or not installed.\n'; fi
else
  failed 'DNF5 not found; this script cannot check standard system updates on this Fedora version'
fi
section 'Flatpak apps and runtimes'
if have flatpak; then
  printf 'Checking available Flatpak updates for this user and the default system installation.\n'
  out=$(flatpak remote-ls --updates 2>&1); rc=$?
  if [ "$rc" -ne 0 ]; then printf '%s\n' "$out"; failed 'Flatpak update check failed'
  elif [ -z "$out" ]; then printf 'No Flatpak updates reported.\n'
  else printf '%s\n' "$out"; printf 'Potential updates listed above; confirm with flatpak update.\n'; fi
  printf 'Additional system installations or other users may need separate checks.\n'
else printf 'Flatpak is not installed; skipped.\n'; fi
section 'Device firmware'
if have fwupdmgr; then
  sudo fwupdmgr refresh --force
  rc=$?
  if [ "$rc" -ne 0 ] && [ "$rc" -ne 2 ]; then failed "Firmware metadata refresh failed (exit $rc); results may be stale"; fi
  fwupdmgr get-updates
  rc=$?
  case $rc in 0) printf 'Firmware updates are listed above if available.\n';; 2) printf 'No applicable firmware updates reported.\n';; *) failed "Firmware update check failed (exit $rc)";; esac
else printf 'fwupdmgr is not installed; firmware was not checked.\n'; fi
section 'Other software'
printf 'Check containers, other users, Snap, language packages and manually installed apps separately.\n'
printf 'A clean report cannot guarantee the absence of vulnerabilities.\n'
if [ "$issue" -ne 0 ]; then printf '\nSome checks were incomplete; review the messages above.\n'; exit 1; fi
printf '\nChecks completed. Review the results above. No updates were installed.\n'
