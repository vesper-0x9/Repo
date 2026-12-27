#!/usr/bin/env bash
cat <<'EOF'
Run these commands one at a time:

curl -fLO https://github.com/ajithakdev/claude-desktop-rpm/releases/latest/download/claude-desktop-rpm.sh

curl -fLO https://github.com/ajithakdev/claude-desktop-rpm/releases/latest/download/SHA256SUMS

sha256sum -c SHA256SUMS

Stop and share the checksum result before running the installer.
EOF
