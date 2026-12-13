#!/usr/bin/env bash
# phone-fetch.sh — download a URL *on the phone* (Termux curl, normal mobile-data
# path, invisible to tethering detection) and pull it to this PC over USB.
#
# Usage:  ./phone-fetch.sh <url> [remote-filename]
#
# Why: bytes downloaded by Termux are attributed to the Termux app, not to USB
# tethering. The copy back to the PC travels over the USB cable, so it costs no
# mobile data and runs at ~19 MB/s on this machine.
set -euo pipefail

URL="${1:?usage: phone-fetch.sh <url> [remote-filename]}"
NAME="${2:-$(basename "${URL%%\?*}")}"
[ -n "$NAME" ] || NAME="download.bin"

TERMUX_USER="${TERMUX_USER:-u0_a338}"
SSH_PORT="${SSH_PORT:-8022}"
KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"

GW="$(ip route show default | awk '/dev enx/ {print $3; exit}')"
[ -n "${GW}" ] || { echo "no USB-tether default route (phone not connected?)" >&2; exit 1; }

SSH=(ssh -p "$SSH_PORT" -i "$KEY" -o BatchMode=yes -o StrictHostKeyChecking=accept-new
	-o ConnectTimeout=10 -o LogLevel=ERROR "$TERMUX_USER@$GW")

REMOTE_HOME="$("${SSH[@]}" 'printf %s "$HOME"')"
REMOTE_DIR="$REMOTE_HOME/dl"
REMOTE_PATH="$REMOTE_DIR/$NAME"

# Report free space before starting (warn only).
free_mb="$("${SSH[@]}" "df -Pk '$REMOTE_HOME' | tail -1" | awk '{printf "%d", $4/1024}')"
echo "phone free space: ${free_mb} MB"

echo "downloading on phone: $URL"
"${SSH[@]}" "mkdir -p '$REMOTE_DIR' && curl -L --fail --retry 10 --retry-delay 3 --retry-all-errors -C - -o '$REMOTE_PATH' '$URL' && ls -l '$REMOTE_PATH'"

echo "copying over USB -> ./$NAME"
scp -P "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR \
	"$TERMUX_USER@$GW:$REMOTE_PATH" "./$NAME"

echo "done: $(ls -lh "./$NAME" | awk '{print $5, $9}')"
echo "phone copy kept at $REMOTE_PATH"
echo "remove it with: ssh -p $SSH_PORT -i $KEY $TERMUX_USER@$GW rm -f '$REMOTE_PATH'"
