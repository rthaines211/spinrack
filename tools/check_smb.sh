#!/bin/bash
# Tries SpinRack's own network drive code against a real file server: Samba,
# started here for the tests with a scratch folder and stopped again. Needs
# smbd (Linux: apt install samba; Mac: brew install samba), and root on Linux,
# because Samba signs people in as users of the system.
#
#   sudo tools/check_smb.sh
set -euo pipefail
cd "$(dirname "$0")/.."
SMBD=${SMBD:-$(command -v smbd || echo "$(brew --prefix 2>/dev/null)/sbin/samba-dot-org-smbd")}
PASSWD=${PASSWD_TOOL:-$(command -v smbpasswd)}
PORT=${PORT:-14450}
D=$(mktemp -d)
trap 'kill "$PID" "$PID2" 2>/dev/null || true; rm -rf "$D"' EXIT
mkdir -p "$D"/{comics,open,private,state}
chmod 755 "$D" "$D"/{comics,open}
chmod 700 "$D/private"

conf() { # name, port, extra
  mkdir -p "$D/state/$1"
  cat > "$D/$1.conf" <<C
[global]
  server role = standalone
  smb ports = $2
  bind interfaces only = no
  map to guest = Bad User
  guest account = nobody
  load printers = no
  disable spoolss = yes
  passdb backend = smbpasswd:$D/smbpasswd
  private dir = $D/state
  lock directory = $D/state/$1
  state directory = $D/state/$1
  cache directory = $D/state/$1
  pid directory = $D/state/$1
  ncalrpc dir = $D/state/$1/ncalrpc
  log file = $D/$1.log
  $3
[Comics]
  path = $D/comics
  comment = What the shelf holds
[Open]
  path = $D/open
  guest ok = yes
[Private]
  path = $D/private
  valid users = nobody
[Hidden\$]
  path = $D/open
C
}
conf plain "$PORT" ""
# A PC with Windows 11: nothing unsigned.
conf signed "$((PORT + 1))" "server signing = mandatory"

ME=$(id -un)
touch "$D/smbpasswd"
printf 'pässword 1\npässword 1\n' | "$PASSWD" -c "$D/plain.conf" -s -a "$ME" >/dev/null
"$SMBD" -F -s "$D/plain.conf" </dev/null >/dev/null 2>&1 & PID=$!
"$SMBD" -F -s "$D/signed.conf" </dev/null >/dev/null 2>&1 & PID2=$!
sleep 1.5
SMB_TEST_DIR="$D" SMB_TEST_PORT="$PORT" SMB_TEST_USER="$ME" \
  flutter test test/smb/samba_test.dart "$@" || { for l in "$D"/*.log; do tail -n 20 "$l"; done; exit 1; }
