#!/usr/bin/env bash
# Temporary, approximate IP-based allowlist. Rollback is armed before changes.
set -u
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
if [ "$(id -u)" -ne 0 ]; then printf 'Run this firewall trial with sudo.\n'; exit 1; fi
for cmd in nft systemctl systemd-run python3 mktemp flock timeout; do
  command -v "$cmd" >/dev/null 2>&1 || { printf 'Firewall trial NOT RUN: %s is missing.\n' "$cmd"; exit 1; }
done
command -v firewall-cmd >/dev/null 2>&1 || { printf 'Firewall trial NOT RUN: firewalld is not installed.\n'; exit 1; }
umask 077
task_dir=$(mktemp -d /run/fedora-guard.XXXXXXXX) || exit 1
suffix=${task_dir##*.}
table="fedora_guard_$suffix"
unit="fedora-guard-$suffix"
if nft list table inet "$table" >/dev/null 2>&1; then printf 'Firewall trial NOT RUN: temporary table name already exists.\n'; exit 1; fi
printf 'Resolving a limited set of service hostnames; changing CDN addresses and subdomains may not work.\n'
python3 - "$task_dir/rules.nft" "$table" <<'PY'
import ipaddress, socket, sys
names = ['google.com', 'www.google.com', 'youtube.com', 'www.youtube.com',
         'googlevideo.com', 'ytimg.com', 'github.com', 'api.github.com',
         'raw.githubusercontent.com', 'githubusercontent.com',
         'github.githubassets.com', 'openai.com', 'api.openai.com',
         'chatgpt.com', 'cdn.oaistatic.com', 'files.oaiusercontent.com']
addresses={4:set(), 6:set()}; success=[]
for host in names:
    try:
        found={str(ipaddress.ip_address(a[4][0].split('%')[0])) for a in socket.getaddrinfo(host, None, type=socket.SOCK_STREAM)}
        for addr in found: addresses[ipaddress.ip_address(addr).version].add(addr)
        if found: success.append(host)
    except (OSError,ValueError) as e: print('Could not resolve {}: {}'.format(host,e))
for group, choices in [('Google',['google.com','www.google.com']),('YouTube',['youtube.com','www.youtube.com']),('GitHub',['github.com']),('OpenAI',['openai.com','chatgpt.com'])]:
    if not any(n in success for n in choices):
        print('Firewall trial NOT RUN: unable to resolve',group); sys.exit(1)
if not addresses[4] and not addresses[6]: sys.exit(1)
path, table = sys.argv[1:]
def nftset(version):
    values=', '.join(sorted(addresses[version]))
    return 'set allowed{} {{ type ipv{}_addr; elements = {{ {} }} }}'.format(version,version,values) if values else 'set allowed{} {{ type ipv{}_addr; }}'.format(version,version)
with open(path,'w') as f:
    f.write('''table inet %s {
 %s
 %s
 chain input {
  type filter hook input priority 10; policy drop;
  iifname "lo" accept
  ct state established,related accept
  meta l4proto ipv6-icmp accept
  udp sport 67 udp dport 68 accept
  udp sport 547 udp dport 546 accept
 }
 chain output {
  type filter hook output priority 10; policy drop;
  oifname "lo" accept
  ct state established,related accept
  meta l4proto ipv6-icmp accept
  udp sport 68 udp dport 67 accept
  udp sport 546 udp dport 547 accept
  udp dport { 53, 123 } accept
  tcp dport 53 accept
  ip daddr @allowed4 tcp dport { 80, 443 } accept
  ip6 daddr @allowed6 tcp dport { 80, 443 } accept
  ip daddr @allowed4 udp dport 443 accept
  ip6 daddr @allowed6 udp dport 443 accept
  ip daddr @allowed4 ip protocol icmp icmp type echo-request accept
 }
}
''' % (table,nftset(4),nftset(6)))
print('Resolved {} service names into {} IPv4 and {} IPv6 addresses.'.format(len(success),len(addresses[4]),len(addresses[6])))
PY
if [ "$?" -ne 0 ]; then rm -rf -- "$task_dir"; exit 1; fi
if ! nft -c -f "$task_dir/rules.nft"; then printf 'Firewall trial NOT RUN: rules could not be validated.\n'; rm -rf -- "$task_dir"; exit 1; fi
was_active=0
systemctl is-active --quiet firewalld.service && was_active=1
cat > "$task_dir/undo" <<EOF
#!/usr/bin/env bash
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
exec 9>"$task_dir/lock"
flock -x 9 || exit 1
[ -e "$task_dir/restored" ] && exit 0
if nft list table inet "$table" >/dev/null 2>&1; then
  nft delete table inet "$table" || exit 1
fi
if [ "$was_active" -eq 0 ]; then systemctl stop firewalld.service || exit 1; fi
touch "$task_dir/restored"
EOF
chmod 700 "$task_dir/undo"
exec 9>"$task_dir/lock"
flock -x 9 || exit 1
if ! systemd-run --unit="$unit" --on-active=120s --timer-property=AccuracySec=1s "$task_dir/undo"; then
  printf 'Firewall trial NOT RUN: automatic rollback could not be scheduled.\n'; flock -u 9; rm -rf -- "$task_dir"; exit 1
fi
if ! systemctl is-active --quiet "$unit.timer"; then
  printf 'Firewall trial NOT RUN: rollback timer is not active.\n'; flock -u 9; "$task_dir/undo"; exit 1
fi
if [ "$was_active" -eq 0 ]; then
  printf 'Starting firewalld temporarily.\n'
  if ! timeout 30 systemctl start firewalld.service; then
    printf 'Firewall trial NOT RUN: firewalld could not be started. Rolling back.\n'
    flock -u 9; "$task_dir/undo"; exit 1
  fi
fi
if ! systemctl is-active --quiet "$unit.timer"; then
  printf 'Firewall trial NOT RUN: rollback timer expired. Rolling back.\n'; flock -u 9; "$task_dir/undo"; exit 1
fi
if ! nft -f "$task_dir/rules.nft"; then
  printf 'Firewall trial failed; rolling back.\n'; flock -u 9; "$task_dir/undo"; exit 1
fi
flock -u 9
printf '\nTemporary firewall trial is active. The timer restores the previous state about 2 minutes after it was armed.\n'
printf 'Try: ping -c 3 google.com; also test Google, YouTube, GitHub and ChatGPT in a browser.\n'
printf 'Fedora update servers and other websites are not intentionally included in this trial. Existing connections are retained.\n'
printf 'A shared IP can serve other websites; this is not a precise domain filter. Some allowed services may fail due to changing CDN addresses.\n'
printf 'For immediate rollback, run: sudo %s/undo\n' "$task_dir"
printf 'This trial is not saved across reboots.\n'
