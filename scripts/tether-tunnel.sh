#!/usr/bin/env bash
# SOCKS tunnel from this PC to the phone's Termux sshd (over USB tether).
# Managed by systemd user unit: tether-tunnel.service
set -euo pipefail

TERMUX_USER="${TERMUX_USER:-u0_a338}"
SSH_PORT="${SSH_PORT:-8022}"
SOCKS_PORT="${SOCKS_PORT:-8123}"
KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"

# The phone is reachable on the default gateway of the USB-tether interface (enx*).
# Wi-Fi is a different, higher-metric default, so filter for the USB one.
# The USB link re-enumerates now and then; wait for it instead of flapping.
GW=""
for _ in $(seq 1 24); do
	GW="$(ip route show default | awk '/dev enx/ {print $3; exit}')"
	[ -n "${GW}" ] && break
	sleep 5
done
if [ -z "${GW}" ]; then
	echo "tether-tunnel: no USB tether default route after 2 min" >&2
	exit 1
fi

exec ssh -N \
	-D "127.0.0.1:${SOCKS_PORT}" \
	-p "${SSH_PORT}" \
	-i "${KEY}" \
	-o BatchMode=yes \
	-o ExitOnForwardFailure=yes \
	-o ServerAliveInterval=15 \
	-o ServerAliveCountMax=3 \
	-o TCPKeepAlive=yes \
	-o StrictHostKeyChecking=accept-new \
	-o ConnectTimeout=10 \
	"${TERMUX_USER}@${GW}"
