#!/usr/bin/env bash
# transparent-setup.sh — system-wide routing through the phone (run with sudo).
#
#   sudo scripts/transparent-setup.sh
#
# Installs sshuttle, a root wrapper that finds the phone and routes ALL TCP
# traffic (and DNS) through the Termux sshd, plus a systemd unit that keeps it
# running. Only TCP can be tunnelled: QUIC/UDP goes direct and browsers fall
# back to TCP automatically.
set -euo pipefail

[ "$(id -u)" = "0" ] || { echo "run with sudo" >&2; exit 1; }

SRC="$(cd "$(dirname "$0")" && pwd)"
USER_NAME="${SUDO_USER:-$(logname)}"
HOME_DIR="$(getent passwd "$USER_NAME" | cut -d: -f6)"
TERMUX_USER="${TERMUX_USER:-u0_a338}"
SSH_PORT="${SSH_PORT:-8022}"

command -v sshuttle >/dev/null 2>&1 || {
	echo "installing sshuttle..."
	apt-get update -qq && apt-get install -y sshuttle
}

cat > /usr/local/bin/tether-transparent <<EOF
#!/usr/bin/env bash
set -uo pipefail
T=$TERMUX_USER
KEY=$HOME_DIR/.ssh/id_ed25519
for h in \$( { ip route show default 2>/dev/null | awk '{print \$3}'
	printf '%s\n' 10.38.121.244 192.168.43.1 192.168.42.1 192.168.44.1; } | awk '!seen[\$0]++'); do
	if timeout 5 bash -c "cat </dev/null >/dev/tcp/\$h/$SSH_PORT" 2>/dev/null; then
		exec sshuttle --dns -r "\$T@\$h:$SSH_PORT" \\
			--ssh-cmd "ssh -i \$KEY -p $SSH_PORT -o StrictHostKeyChecking=accept-new" \\
			-x 10.0.0.0/8 -x 172.16.0.0/12 -x 192.168.0.0/16 \\
			-x 127.0.0.0/8 0/0
	fi
done
echo "tether-transparent: phone not reachable on port $SSH_PORT" >&2
exit 1
EOF
chmod 755 /usr/local/bin/tether-transparent

cat > /etc/systemd/system/tether-transparent.service <<EOF
[Unit]
Description=Route all PC traffic through the phone (sshuttle)
After=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/tether-transparent
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
echo "installed. control it with:"
echo "  sudo systemctl start   tether-transparent"
echo "  sudo systemctl stop    tether-transparent"
echo "  sudo systemctl enable  tether-transparent   # at boot"
echo
echo "note: stop the SOCKS tunnel first if you do not need both."
