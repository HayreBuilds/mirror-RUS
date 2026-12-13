#!/usr/bin/env bash
# Compare direct USB-tether throughput vs. through the Termux SOCKS tunnel.
set -uo pipefail

URL="${URL:-https://proof.ovh.net/files/100Mb.dat}"
SOCKS="${SOCKS:-127.0.0.1:8123}"
MAXTIME="${MAXTIME:-20}"
TOTAL="${TOTAL:-20000000}"   # bytes per test
PAR="${PAR:-4}"

fmt() { awk -v b="$1" -v t="$2" 'BEGIN { if (t<=0) t=0.001; printf "%7.0f KB/s  (%5.1f MB in %5.1fs)", b/1000/t, b/1048576, t }'; }

single() { # $1=label $2=proxy(optional)
	local label="$1" proxy="$2" out b t
	local args=(-s -o /dev/null -m "$MAXTIME" -w '%{size_download} %{time_total}')
	[ -n "$proxy" ] && args+=(-x "$proxy")
	out=$(curl "${args[@]}" "$URL")
	b=${out% *}; t=${out#* }
	printf '%-26s %s\n' "$label" "$(fmt "$b" "$t")"
}

parallel() { # $1=label $2=proxy(optional)
	local label="$1" proxy="$2" i s e chunk tmpdir pids=() out b t max=0 sum=0
	chunk=$(( TOTAL / PAR ))
	tmpdir=$(mktemp -d)
	for ((i=0; i<PAR; i++)); do
		s=$(( i*chunk )); e=$(( s+chunk-1 ))
		local args=(-s -o /dev/null -m "$MAXTIME" -w '%{size_download} %{time_total}' -r "$s-$e")
		[ -n "$proxy" ] && args+=(-x "$proxy")
		curl "${args[@]}" "$URL" > "$tmpdir/$i" &
		pids+=($!)
	done
	wait "${pids[@]}" 2>/dev/null
	for ((i=0; i<PAR; i++)); do
		out=$(cat "$tmpdir/$i"); b=${out% *}; t=${out#* }
		sum=$(awk -v a="$sum" -v b="$b" 'BEGIN{print a+b}')
		max=$(awk -v a="$max" -v b="$t" 'BEGIN{print (b>a)?b:a}')
	done
	rm -rf "$tmpdir"
	printf '%-26s %s\n' "$label" "$(fmt "$sum" "$max")"
}

echo "target: $URL   budget/test: $((TOTAL/1000000)) MB   cap: ${MAXTIME}s"
echo
single   "1 stream  direct tether" ""
single   "1 stream  via tunnel"    "socks5h://$SOCKS"
parallel "${PAR} streams direct tether" ""
parallel "${PAR} streams via tunnel"    "socks5h://$SOCKS"
