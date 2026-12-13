#!/usr/bin/env bash
# latency-check.sh — where does the time go: DNS, TCP connect, or TLS?
#
# Run it on the PC and, with --phone, on the phone over ssh. Big TCP-connect
# times (1 s, 2 s, 3 s ...) are TCP retransmit timeouts, i.e. packet loss to that
# endpoint. That is what makes single-connection downloads (Telegram) crawl while
# locally cached, parallel traffic (YouTube) looks fine.
set -uo pipefail

MODE="${1:-pc}"
TERMUX_USER="${TERMUX_USER:-u0_a338}"
SSH_PORT="${SSH_PORT:-8022}"
KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"

HOSTS=(
	https://speed.cloudflare.com
	https://www.youtube.com
	https://telegram.org
	https://github.com
)

probe() {
	local u
	for u in "${HOSTS[@]}"; do
		printf '  %-30s ' "$u"
		curl -s -o /dev/null -m 15 \
			-w 'dns=%{time_namelookup}s tcp=%{time_connect}s tls=%{time_appconnect}s total=%{time_total}s\n' \
			"$u" 2>/dev/null || echo "failed"
	done
}

if [ "$MODE" = "--phone" ]; then
	H="${TETHER_HOST:-$(ip route show default | awk '{print $3; exit}')}"
	for h in $( { echo "$H"; printf '%s\n' 10.38.121.244 192.168.43.1; } | awk '!seen[$0]++'); do
		if timeout 5 bash -c "cat </dev/null >/dev/tcp/$h/$SSH_PORT" 2>/dev/null; then H="$h"; break; fi
	done
	echo "== on the phone ($H)"
	ssh -p "$SSH_PORT" -i "$KEY" -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
		-o LogLevel=ERROR "$TERMUX_USER@$H" \
		"for u in ${HOSTS[*]}; do printf '  %-30s ' \"\$u\"; curl -s -o /dev/null -m 15 -w 'dns=%{time_namelookup}s tcp=%{time_connect}s tls=%{time_appconnect}s total=%{time_total}s\n' \"\$u\" 2>/dev/null || echo failed; done"
else
	echo "== on this PC"
	probe
fi
