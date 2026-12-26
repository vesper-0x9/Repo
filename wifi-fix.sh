#!/usr/bin/env bash
set -euo pipefail
echo "options rtw88_pci disable_aspm=1" | sudo tee /etc/modprobe.d/rtw88.conf
echo "options rtw88_core disable_lps_deep=y" | sudo tee -a /etc/modprobe.d/rtw88.conf
