#!/usr/bin/env bash
# Read-only security and update checks. Metadata refreshes and network requests are made.
export LC_ALL=C LANG=C
set -u
issues=0
findings=0
section() { printf '\n==== %s ====\n' "$1"; }
note() { printf 'ACTION: %s\n' "$1"; findings=$((findings+1)); }
incomplete() { printf 'NOT CHECKED: %s\n' "$1"; issues=$((issues+1)); }
have() { command -v "$1" >/dev/null 2>&1; }
runcheck() { if have timeout; then timeout 90 "$@"; else "$@"; fi; }
section 'Fedora version and support'
if [ -r /etc/os-release ]; then . /etc/os-release; printf 'System: %s\n' "${PRETTY_NAME:-unknown}"; else incomplete 'Cannot identify the operating system.'; fi
if [ "${ID:-}" != fedora ]; then incomplete 'This script is designed for Fedora; some results may not apply.'; fi
if have python3 && [ -n "${VERSION_ID:-}" ]; then
  runcheck python3 - "$VERSION_ID" <<'PY'
import datetime, json, sys, urllib.request
version = sys.argv[1]
try:
    req = urllib.request.Request('https://bodhi.fedoraproject.org/releases/?rows_per_page=100', headers={'Accept':'application/json','User-Agent':'FedoraSecurityCheck/1'})
    with urllib.request.urlopen(req, timeout=20) as r: data = json.load(r)
    releases = data.get('releases', [])
    matches = [r for r in releases if str(r.get('name','')).upper() == 'F'+version.upper()]
    if not matches: raise ValueError('Fedora release was not found in the returned list')
    info=matches[0]; end=info.get('eol')
    if not end: print('Support end date not published or unavailable. Check https://docs.fedoraproject.org/en-US/releases/'); sys.exit(2)
    end=datetime.date.fromisoformat(str(end)[:10]); today=datetime.date.today(); days=(end-today).days
    if days < 0: print('ACTION: This Fedora release reached end of support on',end,'— upgrade to a supported release.')
    elif days <= 60: print('ACTION: Support ends on',end,'— plan a Fedora release upgrade.')
    else: print('Fedora release support ends on',end)
except Exception as e:
    print('Could not confirm support status:', e); sys.exit(2)
PY
  rc=$?; [ "$rc" -eq 0 ] || incomplete 'Could not verify Fedora support dates; see https://docs.fedoraproject.org/en-US/releases/.'
else incomplete 'Python 3 or Fedora version unavailable; check support dates manually.'; fi
section 'System package updates and security advisories'
if [ -d /run/ostree-booted ] && have rpm-ostree; then
  if runcheck rpm-ostree upgrade --check; then printf 'Atomic update check completed; see output above.\n'; else incomplete 'Atomic update check failed; verify network access.'; fi
  rpm-ostree status || incomplete 'Atomic deployment status unavailable.'
  printf 'If an update is available, run: rpm-ostree upgrade\nThen reboot to use the new deployment.\n'
elif have dnf5; then
  printf 'Checking package updates; sudo may ask for your password.\n'
  runcheck sudo dnf5 --refresh check-upgrade
  rc=$?
  case $rc in 0) printf 'No package updates reported.\n';; 100) note 'Package updates are available. Run: sudo dnf upgrade --refresh';; *) incomplete "Package update check failed (exit $rc); check repositories and network.";; esac
  printf '\nAvailable security advisories and associated CVEs:\n'
  runcheck sudo dnf5 advisory list --security --with-cve || incomplete 'Security advisory check failed.'
  printf 'Security labels depend on repository advisory metadata. Install all available updates for broader coverage.\n'
  section 'Repository package signatures'
  if have python3; then
    out=$(runcheck dnf5 repo info --json 2>&1); rc=$?
    if [ "$rc" -eq 0 ]; then
      printf '%s' "$out" | python3 -c 'import json,sys
try:
 data=json.load(sys.stdin)
 if not isinstance(data,list): raise ValueError("unexpected repository data")
 for r in data:
  print("{}: package signature verification {}; repository metadata verification {}".format(r.get("id","unknown"), "ON" if r.get("pkg_gpgcheck") is True else "OFF OR UNKNOWN", "ON" if r.get("repo_gpgcheck") is True else "OFF OR UNKNOWN"))
except Exception as e: print("Could not read repository settings:",e); sys.exit(1)' || incomplete 'Could not interpret repository settings.'
      printf 'ACTION: Review package signature checks marked OFF OR UNKNOWN; check signing keys with the vendor. Repository metadata signing is a separate setting and not universally supported.\n'
    else incomplete 'Could not obtain repository settings.'; printf '%s\n' "$out"; fi
  else incomplete 'Python 3 is required to interpret repository settings.'; fi
  section 'Reboot and service restart recommendations'
  runcheck sudo dnf5 needs-restarting; rc=$?
  case $rc in 0) printf 'No reboot recommended by DNF.\n';; 1) note 'A reboot is recommended. Save your work, then run: systemctl reboot';; *) incomplete 'DNF reboot check failed or the plugin is unavailable.';; esac
  runcheck sudo dnf5 needs-restarting --services; rc=$?
  case $rc in 0) printf 'No service restarts recommended by DNF.\n';; 1) note 'Services above may need restarting; reboot if unsure.';; *) incomplete 'DNF service restart check failed or the plugin is unavailable.';; esac
  section 'Automatic update settings'
  if have systemctl; then
    systemctl is-enabled dnf5-automatic.timer 2>/dev/null || true
    systemctl is-active dnf5-automatic.timer 2>/dev/null || true
    printf 'An enabled timer does not prove installation is enabled. Configuration values and defaults:\n'
    for f in /usr/share/dnf5/dnf5-plugins/automatic.conf /usr/share/dnf5/dnf5-plugins/automatic.conf.d/*.conf /etc/dnf/automatic.conf /etc/dnf/automatic.conf.d/*.conf; do
      [ -r "$f" ] || continue
      printf '%s\n' "$f"; sed -n '/^[[:space:]]*\(install_updates\|download_updates\|upgrade_type\|reboot\)[[:space:]]*=/p' "$f"
    done
    printf 'ACTION: Review install_updates and reboot; later configuration files can override earlier settings.\n'
  else incomplete 'Cannot check automatic update timer.'; fi
elif have dnf; then
  runcheck sudo dnf --refresh check-update; rc=$?
  case $rc in 0) printf 'No package updates reported.\n';; 100) note 'Updates are available. Run: sudo dnf upgrade --refresh';; *) incomplete 'DNF update check failed.';; esac
  runcheck sudo dnf updateinfo list security || incomplete 'DNF security advisories could not be checked.'
  incomplete 'DNF4 repository signatures, automatic update configuration and reboot status require manual review.'
else incomplete 'Neither DNF nor rpm-ostree was available to check system updates.'; fi
section 'Flatpak applications and runtimes'
if have flatpak; then
  for scope in user system; do
    out=$(runcheck flatpak remote-ls --"$scope" --updates 2>&1); rc=$?
    if [ "$rc" -ne 0 ]; then printf '%s\n' "$out"; incomplete "Flatpak $scope update check failed."
    elif [ -n "$out" ]; then printf '%s\n' "$out"; note "Possible $scope Flatpak updates shown above. Run: flatpak update"
    else printf 'No updates reported in the %s Flatpak installation.\n' "$scope"; fi
  done
  printf 'Other users and custom Flatpak installations are not checked.\n'
else printf 'Flatpak not installed; skipped.\n'; fi
section 'Device firmware and hardware security'
if have fwupdmgr; then
  runcheck sudo fwupdmgr refresh --force; rc=$?
  [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ] || incomplete 'Firmware metadata refresh failed; results may be stale.'
  runcheck fwupdmgr get-updates; rc=$?
  case $rc in 0) note 'If firmware updates are listed, connect power and run: sudo fwupdmgr update';; 2) printf 'No applicable firmware updates reported.\n';; *) incomplete 'Firmware update check failed.';; esac
  printf '\nHardware security attributes (availability depends on your device):\n'
  runcheck fwupdmgr security || incomplete 'Hardware security attribute check unavailable or reported a problem; review output above.'
else incomplete 'fwupdmgr is not installed; firmware and hardware security attributes were not checked.'; fi
section 'Snap updates'
if have snap; then
  runcheck snap refresh --list; rc=$?
  [ "$rc" -eq 0 ] && printf 'If updates are listed, run: sudo snap refresh\n' || incomplete 'Could not check Snap updates.'
else printf 'Snap not installed; skipped.\n'; fi
section 'Python user packages'
if have python3 && python3 -m pip --version >/dev/null 2>&1; then
  runcheck python3 -m pip list --user --outdated; rc=$?
  [ "$rc" -eq 0 ] && printf 'Review outdated user packages above; update only packages you recognize using their documented installation method.\n' || incomplete 'Could not check Python user packages.'
else printf 'Python pip unavailable; user package check skipped.\n'; fi
section 'Global npm packages'
if have npm; then
  runcheck npm outdated -g; rc=$?
  case $rc in 0) printf 'No outdated global npm packages reported.\n';; 1) note 'Outdated global npm packages are listed above; review and update as appropriate.';; *) incomplete 'Could not check global npm packages.';; esac
else printf 'npm not installed; skipped.\n'; fi
section 'Homebrew packages'
if have brew; then
  out=$(runcheck brew outdated 2>&1); rc=$?
  if [ "$rc" -ne 0 ]; then printf '%s\n' "$out"; incomplete 'Homebrew update check failed.'
  elif [ -n "$out" ]; then printf '%s\n' "$out"; note 'Homebrew packages listed above may need updating; run brew update, then brew outdated to refresh the check.'
  else printf 'No outdated packages reported using current Homebrew metadata; brew update refreshes it.\n'; fi
else printf 'Homebrew not installed; skipped.\n'; fi
section 'Containers'
for engine in podman docker; do
  if have "$engine"; then
    printf '%s local images:\n' "$engine"
    runcheck "$engine" images || incomplete "Could not inspect $engine images or access its service."
    printf 'ACTION: Local image lists do not check registry updates or vulnerabilities. Review images with the registry or a trusted image scanner and rebuild or update as appropriate.\n'
  fi
done
section 'Firewall'
if have firewall-cmd; then
  state=$(firewall-cmd --state 2>/dev/null) || state=unavailable
  if [ "$state" = running ]; then printf 'firewalld is running.\n'; else note 'firewalld is not running or its status is unavailable. Check whether another firewall protects this machine.'; fi
else incomplete 'firewalld is not installed; another firewall may be in use.'; fi
section 'SELinux'
if have getenforce; then
  state=$(getenforce 2>/dev/null) || state=Unknown
  printf 'SELinux: %s\n' "$state"
  [ "$state" = Enforcing ] || note 'SELinux is not enforcing or its status is unknown; review before changing security policy.'
else incomplete 'SELinux status unavailable.'; fi
section 'Secure Boot'
if have mokutil; then
  out=$(mokutil --sb-state 2>&1); rc=$?; printf '%s\n' "$out"
  if [ "$rc" -ne 0 ]; then incomplete 'Could not determine Secure Boot state.'
  elif printf '%s' "$out" | grep -qi 'disabled'; then note 'Secure Boot is disabled. Check hardware compatibility before changing firmware settings.'; fi
else incomplete 'mokutil is unavailable; Secure Boot status was not checked.'; fi
section 'Disk encryption'
if have lsblk; then
  printf 'Block devices and types (crypt indicates a mapped encrypted device):\n'
  lsblk -o NAME,TYPE,FSTYPE,MOUNTPOINTS || incomplete 'Disk layout unavailable.'
  printf 'ACTION: Review whether sensitive data is on encrypted volumes; this listing alone cannot prove full-disk encryption.\n'
else incomplete 'Disk encryption status unavailable.'; fi
section 'Listening network services'
if have ss; then
  ss -lntup || incomplete 'Could not list listening network services.'
  printf 'ACTION: Review unfamiliar listening services; a listening port is not necessarily internet-accessible.\n'
else incomplete 'Listening network services could not be checked.'; fi
section 'Malware protection'
if have clamscan; then
  clamscan --version || incomplete 'ClamAV version unavailable.'
  printf 'ClamAV is installed, but this quick check does not scan files or confirm signature freshness. Review its update service and run a scan if desired.\n'
else printf 'ClamAV not detected; no malware scan was performed.\n'; fi
section 'Final notes'
printf 'Project virtual environments, other users, custom Flatpak installations, manually downloaded applications, containers, and vendor-specific software may need separate checks.\n'
printf 'Security advisories are not a complete vulnerability scan. This script makes network requests and refreshes metadata; it does not install updates or alter firewall settings.\n'
printf 'Incomplete checks: %s. Review every ACTION and NOT CHECKED message above.\n' "$issues"
[ "$issues" -eq 0 ] || exit 1
