#!/usr/bin/env bash
# signal-check.sh — read the phone's serving cell from the PC over adb.
#
#   ./scripts/signal-check.sh              one snapshot of every SIM
#   ./scripts/signal-check.sh -n 10 -i 3   ten samples, 3 s apart, then a summary
#   ./scripts/signal-check.sh --csv rf.csv append every sample to a CSV
#
# Everything here comes from `dumpsys telephony.registry`, which needs no root.
# For the noisy details that dumpsys gets wrong on Samsung (real band, DL
# modulation, CA state) use the phone's own ServiceMode: dial *#0011#.
set -uo pipefail

SAMPLES=1
INTERVAL=3
CSV=""
ADB="${ADB:-adb}"

while [ $# -gt 0 ]; do
	case "$1" in
	-n|--samples) SAMPLES="${2:?}"; shift 2 ;;
	-i|--interval) INTERVAL="${2:?}"; shift 2 ;;
	--csv) CSV="${2:?}"; shift 2 ;;
	-h|--help) sed -n '2,12p' "$0"; exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done

command -v "$ADB" >/dev/null 2>&1 || {
	echo "adb not found; install android-tools-adb or add platform-tools to PATH" >&2
	exit 1
}
"$ADB" get-state >/dev/null 2>&1 || { echo "no phone over adb (enable USB debugging)" >&2; exit 1; }

RAW="$(mktemp)"
trap 'rm -f "$RAW"' EXIT

# One dumpsys per sample; parsed by python (available on any Ubuntu).
read -r -d '' PARSER <<'PY'
import re, sys

text = sys.stdin.read()
chunks = text.split("mServiceState=")[1:]

rows = []
for ch in chunks:
    def g(pat, default="-"):
        m = re.search(pat, ch)
        return m.group(1).strip() if m else default

    op    = g(r"mOperatorAlphaLong=([^,]*)")
    tech  = g(r"getRilDataRadioTechnology=(\w+)")
    bands = g(r"mBands=\[([0-9, ]+)\]")
    bw    = g(r"mCellBandwidths=\[([0-9, ]*)\]")
    state = g(r"mDataConnectionState=(-?\d+)")
    nr    = g(r"isNrAvailable = (true|false)")

    m = re.search(r"CellSignalStrengthLte: rssi=(-?\d+) rsrp=(-?\d+) rsrq=(-?\d+) rssnr=(-?\d+)", ch)
    if m:
        rssi, rsrp, rsrq, sinr = map(int, m.groups())
    else:
        rssi = rsrp = rsrq = sinr = 0

    lvl = re.search(r"CellSignalStrengthLte:[^\n]*?level=(\d+)", ch)
    level = lvl.group(1) if lvl else "-"

    # mCellBandwidths is in kHz (e.g. [20000]); show the widest carrier in MHz
    bwmhz = "-"
    if bw.strip():
        try:
            bwmhz = f"{max(int(v) for v in bw.replace(' ', '').split(',') if v)/1000:g}MHz"
        except ValueError:
            bwmhz = bw

    apn = "-"
    if "state: CONNECTED" in ch:
        a = re.search(r"\[ApnSetting\] ([^,]+),", ch)
        if a:
            apn = a.group(1)
    connected = state == "2"

    if not op and not rsrp:
        continue
    rows.append(dict(op=op or "?", tech=tech, band=bands or "-",
                     bw=bwmhz, rsrp=rsrp, rsrq=rsrq, sinr=sinr,
                     rssi=rssi, level=level, apn=apn,
                     state="CONNECTED" if connected else "idle",
                     nr=nr))

hdr = f"{'operator':<16}{'tech':<6}{'band':<7}{'BW':<10}{'RSRP':>6}{'RSRQ':>6}{'SINR':>6}{'bars':>6}  {'data':<10}{'APN':<8}"
print(hdr)
print("-" * len(hdr))
for r in rows:
    print(f"{r['op']:<16}{r['tech']:<6}{r['band']:<7}{r['bw']:<10}"
          f"{r['rsrp']:>6}{r['rsrq']:>6}{r['sinr']:>6}{r['level']:>6}  "
          f"{r['state']:<10}{r['apn']:<8}")
# machine-readable line for the shell to accumulate
for r in rows:
    print("SAMPLE\t{}\t{}\t{}\t{}\t{}\t{}\t{}".format(
        r["op"], r["band"], r["rsrp"], r["rsrq"], r["sinr"], r["level"], r["state"]))
PY

: > "$RAW"
: > "$RAW.log"
if [ -n "$CSV" ]; then
	echo "time,operator,band,rsrp_dbm,rsrq_db,sinr_db,bars,data" > "$CSV"
fi

i=1
while [ "$i" -le "$SAMPLES" ]; do
	"$ADB" shell dumpsys telephony.registry > "$RAW" 2>/dev/null
	OUT="$(python3 -c "$PARSER" < "$RAW")"
	if [ "$SAMPLES" -eq 1 ]; then
		echo "$OUT" | grep -v '^SAMPLE'
	else
		echo "$OUT" | grep '^SAMPLE' | awk -F'\t' -v s="$i" -v OFS='\t' \
			'{print s, $2, $3, $4, $5, $6, $7, $8}' >> "$RAW.log"
		if [ -n "$CSV" ]; then
			echo "$OUT" | grep '^SAMPLE' | awk -F'\t' -v t="$(date -Iseconds)" \
				'{print t","$2","$3","$4","$5","$6","$7","$8}' >> "$CSV"
		fi
	fi
	[ "$i" -lt "$SAMPLES" ] && sleep "$INTERVAL"
	i=$((i + 1))
done

if [ "$SAMPLES" -gt 1 ]; then
	echo "== $SAMPLES samples, ${INTERVAL}s apart"
	awk -F'\t' 'BEGIN{printf "%-4s %-16s %-7s %6s %6s %6s %5s  %s\n",
		"#", "operator", "band", "RSRP", "RSRQ", "SINR", "bars", "data"}
		{printf "%-4s %-16s %-7s %6s %6s %6s %5s  %s\n", $1,$2,$3,$4,$5,$6,$7,$8}' "$RAW.log"
	echo
	echo "== summary per SIM"
	python3 - "$RAW.log" <<'PY'
import sys, statistics as st
rows = [l.rstrip("\n").split("\t") for l in open(sys.argv[1]) if l.strip()]
by = {}
for r in rows:
    by.setdefault(r[1], []).append(r)
for op, rs in by.items():
    def col(i):
        return [int(x[i]) for x in rs if len(x) > i and x[i].lstrip("-").isdigit()]
    rsrp, rsrq, sinr = col(3), col(4), col(5)
    bands = sorted({x[2] for x in rs})
    state = rs[-1][7]
    print(f"{op}  (band {'/'.join(bands)}, {state})")
    if rsrp:
        print(f"  RSRP {min(rsrp)}..{max(rsrp)} dBm mean {st.mean(rsrp):.0f}")
        print(f"  RSRQ {min(rsrq)}..{max(rsrq)} dB  mean {st.mean(rsrq):.0f}")
        print(f"  SINR {min(sinr)}..{max(sinr)} dB  mean {st.mean(sinr):.1f}")
PY
	rm -f "$RAW.log"
fi

if [ -n "$CSV" ]; then
	echo "CSV written to $CSV"
fi

cat <<'EOF'

What the numbers mean (LTE):
  RSRP  -80 or better  excellent     -90 good      -100 fair      -110 poor
  RSRQ  -10 or better  good          -15 usable    below -15 very noisy
  SINR  >20 excellent  13..20 good   0..13 fair    <0 unusable
  bars  4 = full       1 = barely attached

Speed follows SINR, not bars: at SINR 0-3 the modem can only use QPSK/16QAM,
which caps a 20 MHz carrier well below its nominal peak no matter what the
tunnel or the APN does. Move the phone, re-run, keep the spot with the highest
SINR. `*#0011#` on the phone shows the same values plus the real band, the DL
modulation and the CA state.
EOF
