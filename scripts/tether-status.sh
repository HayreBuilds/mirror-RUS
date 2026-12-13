#!/usr/bin/env bash
# tether-status.sh — one-glance health check for the phone tunnel.
set -uo pipefail

PORT="${SSH_PORT:-8022}"
SOCKS_PORT="${SOCKS_PORT:-8123}"

find_phone() {
	local h
	if [ -n "${TETHER_HOST:-}" ]; then echo "$TETHER_HOST"; return 0; fi
	for h in $( { ip route show default 2>/dev/null | awk '{print $3}'
		printf '%s\n' 10.38.121.244 192.168.43.1 192.168.42.1 192.168.44.1; } | awk '!seen[$0]++'); do
		if timeout 5 bash -c "cat </dev/null >/dev/tcp/$h/$PORT" 2>/dev/null; then
			echo "$h"; return 0
		fi
	done
	return 1
}

GW="$(find_phone)"
printf 'phone address     : %s\n' "${GW:-NONE (no USB/hotspot/BT tether?)}"
printf 'tunnel service    : %s\n' "$(systemctl --user is-active tether-tunnel.service 2>/dev/null)"
printf 'tunnel restarts   : %s\n' "$(systemctl --user show tether-tunnel.service -p NRestarts --value 2>/dev/null)"

if [ -n "${GW}" ]; then
	if timeout 5 bash -c "cat </dev/null >/dev/tcp/${GW}/${PORT}" 2>/dev/null; then
		printf 'phone sshd :%s   : open\n' "$PORT"
	else
		printf 'phone sshd :%s   : CLOSED\n' "$PORT"
	fi
fi

if ss -ltn 2>/dev/null | grep -q ":${SOCKS_PORT} "; then
	printf 'socks listener    : 127.0.0.1:%s\n' "$SOCKS_PORT"
	direct="$(curl -s -m 10 https://api.ipify.org 2>/dev/null)"
	tunnel="$(curl -s -m 10 --socks5-hostname "127.0.0.1:${SOCKS_PORT}" https://api.ipify.org 2>/dev/null)"
	printf 'egress direct     : %s\n' "${direct:-failed}"
	printf 'egress via tunnel : %s\n' "${tunnel:-failed}"
else
	printf 'socks listener    : MISSING\n'
fi
