#!/usr/bin/env bash
# throttle-test.sh — is *tethered* traffic shaped relative to the phone's own traffic?
#
# Interleaves three paths so congestion drift affects all of them equally:
#   phone  : curl runs inside Termux on the phone (normal mobile-data path)
#   direct : PC through USB tether (TTL decremented, UA of a desktop)
#   tunnel : PC through the Termux sshd SOCKS proxy (phone originates the flow)
#
# If the carrier shapes tethering, `direct` will be consistently slower than
# `phone` and `tunnel`. If all three track each other, the limit is the radio
# link / plan, not tether detection.
set -uo pipefail

URL="${URL:-https://proof.ovh.net/files/100Mb.dat}"
BYTES="${BYTES:-15000000}"   # per sample
MAXTIME="${MAXTIME:-25}"
ROUNDS="${ROUNDS:-3}"
SOCKS="${SOCKS:-127.0.0.1:8123}"
TERMUX_USER="${TERMUX_USER:-u0_a338}"
SSH_PORT="${SSH_PORT:-8022}"
KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"

GW=""
if [ -n "${TETHER_HOST:-}" ]; then
	GW="$TETHER_HOST"
else
	for h in $( { ip route show default 2>/dev/null | awk '{print $3}'
		printf '%s\n' 10.38.121.244 192.168.43.1 192.168.42.1 192.168.44.1; } | awk '!seen[$0]++'); do
		if timeout 6 bash -c "cat </dev/null >/dev/tcp/$h/$SSH_PORT" 2>/dev/null; then
			GW="$h"; break
		fi
	done
fi
[ -n "$GW" ] || { echo "phone not reachable on port $SSH_PORT (no USB/hotspot/BT tether?)" >&2; exit 1; }
echo "phone at $GW:$SSH_PORT"
SSH=(ssh -p "$SSH_PORT" -i "$KEY" -o BatchMode=yes -o StrictHostKeyChecking=accept-new
	-o ConnectTimeout=10 -o LogLevel=ERROR "$TERMUX_USER@$GW")

rate() { # $1=bytes $2=seconds -> KB/s
	awk -v b="$1" -v t="$2" 'BEGIN { if (t <= 0) t = 0.001; printf "%.0f", b/1000/t }'
}

sample_phone() {
	local out b t
	out="$(timeout $((MAXTIME + 15)) "${SSH[@]}" \
		"curl -s -o /dev/null -m $MAXTIME -w '%{size_download} %{time_total}' '$URL'" 2>/dev/null)"
	[ -n "$out" ] || { echo 0; return; }
	b=${out% *}; t=${out#* }
	rate "$b" "$t"
}

sample_direct() {
	local out b t
	out="$(curl -s -o /dev/null -m "$MAXTIME" -w '%{size_download} %{time_total}' "$URL" 2>/dev/null)"
	[ -n "$out" ] || { echo 0; return; }
	b=${out% *}; t=${out#* }
	rate "$b" "$t"
}

sample_tunnel() {
	local out b t
	out="$(curl -s -o /dev/null -m "$MAXTIME" --socks5-hostname "$SOCKS" -w '%{size_download} %{time_total}' "$URL" 2>/dev/null)"
	[ -n "$out" ] || { echo 0; return; }
	b=${out% *}; t=${out#* }
	rate "$b" "$t"
}

med() { sort -n | awk '{a[NR]=$1} END { if (NR==0) {print 0; exit} print (NR%2 ? a[(NR+1)/2] : int((a[NR/2]+a[NR/2+1])/2)) }'; }

echo "url=$URL sample=$((BYTES/1000000))MB rounds=$ROUNDS"
printf '%-4s %10s %10s %10s\n' round phone direct tunnel
for r in $(seq 1 "$ROUNDS"); do
	p=$(sample_phone); d=$(sample_direct); t=$(sample_tunnel)
	printf '%-4s %8s   %8s   %8s   (KB/s)\n' "$r" "$p" "$d" "$t"
	echo "$p" >> /tmp/.tt_phone; echo "$d" >> /tmp/.tt_direct; echo "$t" >> /tmp/.tt_tunnel
done
printf '%-4s %8s   %8s   %8s   (median KB/s)\n' "med" \
	"$(med < /tmp/.tt_phone)" "$(med < /tmp/.tt_direct)" "$(med < /tmp/.tt_tunnel)"
rm -f /tmp/.tt_phone /tmp/.tt_direct /tmp/.tt_tunnel
