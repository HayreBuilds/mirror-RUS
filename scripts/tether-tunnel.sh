#!/usr/bin/env bash
# tether-tunnel.sh — SOCKS tunnel from this PC to the phone's Termux sshd.
#
# Works over USB tether, Wi-Fi hotspot or Bluetooth tethering: it probes every
# default gateway (plus the usual Android tether addresses) and uses the first
# one that accepts an SSH login on port 8022.
#
# Managed by the systemd user unit tether-tunnel.service.
set -uo pipefail

TERMUX_USER="${TERMUX_USER:-u0_a338}"
SSH_PORT="${SSH_PORT:-8022}"
SOCKS_PORT="${SOCKS_PORT:-8123}"
KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"

# Optional override: TETHER_HOST=192.168.43.1 tether-tunnel.sh
candidates() {
	[ -n "${TETHER_HOST:-}" ] && echo "$TETHER_HOST"
	ip route show default 2>/dev/null | awk '{print $3}'
	# Fallbacks seen on Android: Samsung USB tether, Wi-Fi hotspot, BT PAN, legacy.
	echo 10.38.121.244
	echo 192.168.43.1
	echo 192.168.42.1
	echo 192.168.44.1
	echo 192.168.1.1
}

ssh_base=(-p "$SSH_PORT" -i "$KEY" -o BatchMode=yes -o StrictHostKeyChecking=accept-new
	-o ConnectTimeout=4 -o LogLevel=ERROR)

find_phone() {
	local host
	for host in $(candidates | awk '!seen[$0]++'); do
		if ssh "${ssh_base[@]}" "$TERMUX_USER@$host" true 2>/dev/null; then
			echo "$host"
			return 0
		fi
	done
	return 1
}

host=""
for attempt in $(seq 1 60); do
	host="$(find_phone)" && break
	echo "tether-tunnel: waiting for the phone on the tether link (attempt $attempt)..." >&2
	sleep 5
done
[ -n "$host" ] || { echo "tether-tunnel: phone not reachable on any transport" >&2; exit 1; }

echo "tether-tunnel: using phone at $host:$SSH_PORT" >&2
exec ssh -N \
	-D "127.0.0.1:${SOCKS_PORT}" \
	"${ssh_base[@]}" \
	-o ExitOnForwardFailure=yes \
	-o ServerAliveInterval=15 \
	-o ServerAliveCountMax=3 \
	-o TCPKeepAlive=yes \
	-o "Ciphers=aes128-gcm@openssh.com,chacha20-poly1305@openssh.com" \
	-o Compression=no \
	"${TERMUX_USER}@${host}"
