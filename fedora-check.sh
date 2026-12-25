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
section 'Two-minute firewall trial'
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [ -r "$script_dir/fedora-firewall-trial.sh" ]; then
  if sudo bash "$script_dir/fedora-firewall-trial.sh"; then
    printf 'Test connections in another terminal or browser now. Normal update checks will begin after the rollback timer.\n'
    sleep 125
  else incomplete 'The temporary firewall trial did not complete; review the messages above.'; fi
else incomplete 'Firewall trial script missing; run git pull to get both files.'; fi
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
section 'Containers and image vulnerabilities'
container_seen=0
for engine in podman docker; do
  if have "$engine"; then
    container_seen=1
    printf '%s local images:\n' "$engine"
    image_ids=$(runcheck "$engine" images --quiet --no-trunc 2>&1); rc=$?
    if [ "$rc" -ne 0 ]; then printf '%s\n' "$image_ids"; incomplete "Could not inspect $engine images or access its service."; continue; fi
    if [ -z "$image_ids" ]; then printf 'No local images found for %s.\n' "$engine"; continue; fi
    printf '%s\n' "$image_ids"
    if ! have trivy; then
      incomplete "Container images were found, but Trivy is not installed. Install it with: sudo dnf install trivy; then rerun the script."
      continue
    fi
    if ! have python3; then incomplete 'Python 3 is needed to interpret image vulnerability scan results.'; continue; fi
    printf 'Scanning local %s images; Trivy may download its vulnerability database and create a local cache.\n' "$engine"
    while IFS= read -r image_id; do
      [ -n "$image_id" ] || continue
      printf '\nScanning image %s\n' "$image_id"
      temp_report=$(mktemp) || { incomplete 'Could not create a temporary image scan report.'; break; }
      if have timeout; then timeout 1800 trivy image --image-src "$engine" --scanners vuln --format json --output "$temp_report" "$image_id"; rc=$?
      else trivy image --image-src "$engine" --scanners vuln --format json --output "$temp_report" "$image_id"; rc=$?; fi
      if [ "$rc" -ne 0 ]; then incomplete "Could not scan image $image_id (exit $rc); check Trivy, its database, and $engine access."
      else
        python3 - "$temp_report" <<'PY'
import json,sys
try:
    with open(sys.argv[1]) as f: data=json.load(f)
    results=data.get('Results') or []
    vulns=[v for r in results for v in (r.get('Vulnerabilities') or [])]
    if not results: print('NOT CHECKED: Scanner returned no results; inspect the image and scanner configuration.'); sys.exit(2)
    print('Known vulnerability findings:', len(vulns))
    if vulns:
        print('ACTION: Review the following vulnerabilities; rebuild or update the image using a trusted fixed base image. A finding is not proof of exploitability.')
        for v in vulns:
            print('  {} | {} | {} | installed {} | fixed {}'.format(v.get('Severity','UNKNOWN'),v.get('VulnerabilityID','unknown'),v.get('PkgName','unknown'),v.get('InstalledVersion','unknown'),v.get('FixedVersion') or 'not specified'))
    else: print('No known vulnerabilities reported by this scanner; coverage is limited to its database and supported packages.')
except Exception as e:
    print('Could not interpret scan results:', e); sys.exit(2)
PY
        [ "$?" -eq 0 ] || incomplete "Image $image_id could not be fully interpreted."
      fi
      rm -f -- "$temp_report"
    done <<< "$image_ids"
    printf 'Images owned by other users, root, other engines or remote registries may need separate checks.\n'
  fi
done
[ "$container_seen" -ne 0 ] || printf 'No supported container engine detected.\n'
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
section 'Listening network services and firewall exposure'
if have ss; then
  printf 'Listening TCP/UDP sockets and processes (where available):\n'
  runcheck sudo ss -lntup || incomplete 'Could not list listening network services.'
  printf 'ACTION: Review unfamiliar services and addresses. A listening port is not necessarily reachable from the internet; loopback addresses are local only.\n'
else incomplete 'Listening network services could not be checked.'; fi
if have firewall-cmd && [ "$(firewall-cmd --state 2>/dev/null)" = running ]; then
  printf '\nActive firewall zones, allowed services, ports and rules:\n'
  runcheck sudo firewall-cmd --list-all-zones || incomplete 'Could not inspect firewall zones.'
  printf 'ACTION: Review rules on active interfaces; verify any SSH or Tailscale access before changing firewall rules.\n'
else incomplete 'Detailed firewalld zone inspection unavailable; another firewall may be in use.'; fi
section 'System package file integrity'
if have rpm; then
  printf 'Verifying files against the RPM database; this can take a while. Configuration changes are often legitimate.\n'
  verify_report=$(mktemp) || verify_report=''
  if [ -z "$verify_report" ]; then incomplete 'Could not create a temporary RPM verification report.'
  else
    sudo rpm -Va --noscripts > "$verify_report" 2>&1; rc=$?
    if [ -s "$verify_report" ]; then
      cat "$verify_report"
      note 'RPM reported differences or errors above. Modified configuration files can be normal; investigate unexpected changed or missing program files before taking action.'
    elif [ "$rc" -eq 0 ]; then printf 'RPM reported no file differences. This does not prove the system is clean.\n'
    else incomplete "RPM verification failed (exit $rc)."; fi
    [ "$rc" -eq 0 ] || incomplete 'RPM verification returned a nonzero result; review output for verification failures or errors.'
    rm -f -- "$verify_report"
  fi
else incomplete 'RPM is unavailable; package file integrity was not checked.'; fi
section 'Malware scan of your home directory'
if have clamscan; then
  clamscan --version || incomplete 'ClamAV version unavailable.'
  printf 'Scanning %s recursively. This may take a long time. No files will be deleted or quarantined.\n' "$HOME"
  printf 'ClamAV size and archive limits apply. Current antivirus definitions are needed for meaningful results.\n'
  clamscan --recursive --infected --cross-fs=no "$HOME"; rc=$?
  case $rc in
    0) printf 'ClamAV reported no detections in the accessible files it scanned.\n';;
    1) note 'ClamAV reported potential malware above. Do not open the files; verify detections before quarantining or deleting anything.';;
    *) incomplete "ClamAV scan failed or could not read some files (exit $rc). Check that its signature database is current and accessible.";;
  esac
  printf 'ACTION: Check ClamAV signature updates and rerun after fixing any scan errors. Other users, system directories, mounted filesystems and oversized files were not fully scanned.\n'
else
  incomplete 'Malware scan not performed because ClamAV is missing. On standard Fedora install it with: sudo dnf install clamav clamav-freshclam. Set up and update the signature database, then rerun this script.'
fi
section 'Final notes'
printf 'Project virtual environments, other users, custom Flatpak installations, manually downloaded applications, containers, and vendor-specific software may need separate checks.\n'
printf 'Scans have limited coverage and may miss threats. The script makes network requests and refreshes metadata; it does not install updates. A separate two-minute firewall trial is automatically rolled back.\n'
printf 'Incomplete checks: %s. Review every ACTION and NOT CHECKED message above.\n' "$issues"
[ "$issues" -eq 0 ] || exit 1
