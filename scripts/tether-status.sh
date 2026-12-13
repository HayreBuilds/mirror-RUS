#!/usr/bin/env bash
# tether-status.sh — one-glance health check for the phone tunnel.
set -uo pipefail

PORT="${SSH_PORT:-8022}"
SOCKS_PORT="${SOCKS_PORT:-8123}"

GW="$(ip route show default | awk '/dev enx/ {print $3; exit}')"
printf 'usb gateway       : %s\n' "${GW:-NONE (phone not tethered?)}"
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
