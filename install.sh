#!/bin/sh
# Installs Cadenza on a jailbroken iPhone or iPod touch (rootful jailbreak) over SSH (macOS / Linux / WSL).
#
#   ./install.sh <device-ip>            picks the right build for your device, downloads it and installs it
#   ./install.sh <device-ip> file.deb   installs a .deb you already have
#
# Needs: OpenSSH on the device (Cydia: "OpenSSH"), the device on the same Wi-Fi.
# ssh asks for the device password (the default on a fresh jailbreak is "alpine"; this script never sees it).
set -e

REPO="georgewoodall82/cadenza"
IP="$1"
DEB="$2"
if [ -z "$IP" ]; then
    echo "usage: $0 <device-ip-address> [file.deb]" >&2
    echo "  find the address on the device: Settings > Wi-Fi > (i) next to your network" >&2
    exit 2
fi

# iPod touch 2G / 3G only speak old SSH algorithms, newer OpenSSH clients need to be told to allow them.
SSH_OPTS="-oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa -oControlMaster=auto -oControlPath=/tmp/cadenza-ssh-%r@%h -oControlPersist=120"
run() { ssh $SSH_OPTS "root@$IP" "$@"; }

if [ -z "$DEB" ]; then
    echo "Connecting to $IP (type the device password when asked)..."
    MODEL=$(run "uname -m")
    case "$MODEL" in
        iPod1,*|iPod2,*) FILE="Cadenza-iPod2G.deb" ;;           # ARMv6, smallest build, includes the background service
        *)               FILE="Cadenza.deb" ;;                  # universal, works everywhere
    esac
    echo "Device: $MODEL -> $FILE"
    DEB="${TMPDIR:-/tmp}/$FILE"
    curl -fL --progress-bar -o "$DEB" "https://github.com/$REPO/releases/latest/download/$FILE"
fi

echo "Installing $(basename "$DEB")..."
run "cat > /tmp/cadenza.deb && dpkg -i /tmp/cadenza.deb && rm -f /tmp/cadenza.deb" < "$DEB"
echo
echo "Done. Cadenza is on your home screen (if the icon is missing, respring or run 'uicache' over SSH)."
echo "Put music in /var/mobile/Media/Music, then open Cadenza > Settings > Rescan Library."
ssh $SSH_OPTS -O exit "root@$IP" >/dev/null 2>&1 || true
