# Measured results

Environment: Ubuntu 24.04 PC ← USB tether (RNDIS) → Samsung SM-A245F, Android 16,
Termux (Play build `googleplay.2026.10.09`), Ethio telecom LTE as the active data SIM.
Measured 2026-12-13, Addis Ababa.

## Throughput

Target: `https://proof.ovh.net/files/100Mb.dat`, 20 MB budget per test, 20 s cap.
Raw logs: `bench-1.txt`, `bench-2.txt`.

| Test | Run A | Run B (round 1) | Run B (round 2) |
|---|---|---|---|
| 1 stream, direct tether | 2188 KB/s | 1153 KB/s | 215 KB/s |
| 1 stream, via SOCKS tunnel | 2243 KB/s | 568 KB/s | 1143 KB/s |
| 4 streams, direct tether | 2267 KB/s | 754 KB/s | 780 KB/s |
| 4 streams, via SOCKS tunnel | failed* | 1075 KB/s | 1140 KB/s |

\* All four parallel SOCKS connections were refused within ~1 s. Immediately
afterwards two parallel connections completed at 1.6 MB/s aggregate, so this was a
transient link/sshd event, not a configuration limit.

Earlier spot checks (same link) ranged from **0.2 to 2.2 MB/s**.
USB copy phone → PC: **200 MB in 10.5 s ≈ 19 MB/s**.

## What the numbers mean

1. **The tunnel does not add bandwidth.** It is a single extra TCP hop to your own
   phone; direct and tunnel throughput overlap within the link's noise.
2. **Parallel connections do not reliably help here.** Two parallel streams
   (1.6 MB/s aggregate) were slower than one stream (2.2 MB/s), which points at a
   congested radio link rather than per-connection shaping.
3. **The radio link is the ceiling.** Reported LTE state: band 3 (1800 MHz),
   RSRP −100 … −113 dBm, RSRQ −8 … −14 dB, SINR ≈ 0–3 dB, carrier aggregation
   off, NR unavailable. That is a weak, noisy cell — consistent with the swings.
4. **The phone is not the bottleneck.** CPU ≈ 92 % idle, thermal status 0,
   AP 44 °C, no thermal throttling. Internal storage is 92 % full (≈9 GB free),
   which does limit staging large files on-device.

## What the tunnel actually buys you

The carrier sees one long-lived encrypted SSH flow originating from the phone's
own UID, not NAT'ed tethered clients with decremented TTLs and desktop
User-Agents. That is the part that defeats tethering detection/caps — it does
**not** defeat account-level fair-use throttling, and it cannot exceed the
capacity of the cell you are camped on.

## Third run: tether-shaping check (`throttle-test.txt`)

Interleaved 10 MB samples on the same link — phone-native vs direct tether vs
tunnel — so congestion drift hits all three:

| round | phone | direct tether | tunnel |
|---|---|---|---|
| 1 | 14 KB/s | 58 KB/s | 115 KB/s |
| 2 | 412 KB/s | 88 KB/s | 652 KB/s |
| 3 | 387 KB/s | 548 KB/s | 0 KB/s |
| median | 387 KB/s | 88 KB/s | 115 KB/s |

All three collapse and recover together (round 1: even the phone itself managed
14 KB/s; round 3: direct was the fastest path while the tunnel got nothing).
There is **no repeatable ordering**, so there is no evidence of tether-specific
shaping on this SIM/cell — the variance is the radio link.

This is not proof that no cap exists: a cap can sit at a volume threshold that
was not reached, or be applied to the whole plan (APN/account level), where no
tunnel can help.

## Hotspot runs (`hotspot-test.txt`, `hotspot-test2.txt`)

Same test over the phone's 5 GHz hotspot (`Kamal`, PC at `10.170.38.9`):

| run | phone | direct hotspot | tunnel |
|---|---|---|---|
| run 1 (2 rounds, median) | 378 KB/s | 59 KB/s | 733 KB/s |
| run 2 (4 rounds, median) | 38 KB/s | 182 KB/s | 67 KB/s |

Run 1 looked like textbook tether shaping (12× in favour of the tunnel). Run 2
reversed it, and in run 2 even the phone itself was down at 38 KB/s. **The two
runs contradict each other, so neither proves shaping** — the cell simply
collapses and recovers on a timescale of minutes. A meaningful test needs many
samples spread over time, on a link that is otherwise healthy.

## Why far endpoints crawl: packet loss, not "throttling"

`scripts/latency-check.sh` separates DNS, TCP connect and TLS. From the phone:

| endpoint | DNS | TCP connect | TLS |
|---|---|---|---|
| speed.cloudflare.com (local POP) | 3 ms | **60 ms** | 0.24 s |
| www.youtube.com | fast | fast | fast |
| telegram.org | 80 ms | 0.31 s | 0.57 s |
| github.com | 3 ms | **1.3–3.3 s** | 3.9–10.9 s |
| Telegram DC 149.154.175.53 | — | **2.3 s** | — |

DNS is fine. The 1 s / 2 s / 3 s connect times are textbook TCP retransmit
timeouts — **packet loss on the long-haul path**. A single TCP flow that loses
packets stalls for an RTO before recovering, which is exactly why:

* YouTube / Cloudflare-backed sites feel fast (local caches + many parallel flows),
* Telegram files crawl (one MTProto flow to a European DC),
* HTTP downloads with one stream crawl, but `aria2c -x16` is ~7× faster.

The tunnel does not help here — SSH is itself a single TCP flow, so it inherits
and can even amplify the loss (TCP-over-TCP). For far endpoints, plain tethering
is often faster than the tunnel; for tethered-shaping, the tunnel is faster.
They are different problems.

Mitigations that actually work against loss: a VPN/proxy with better peering
(a local Cloudflare/ISP POP instead of the raw long-haul path), parallel
connections, or a source closer to you. Nothing on the device removes loss.

## The radio link: measured band, modulation and APN

`scripts/signal-check.sh` over adb, plus the phone's own `*#0011#` screen:

| item | value (Ethio telecom, data SIM) |
|---|---|
| band / bandwidth | band 3 (1800 MHz), 20 MHz, EARFCN 1301, PCI 471 |
| RSRP / RSRQ / SINR | −96…−102 dBm / −10…−19 dB / **−4…+7 dB** |
| DL modulation | QPSK…16QAM only (never 64QAM) |
| carrier aggregation | not supported |
| single-stream throughput | 0.03…1.08 MB/s |

At QPSK a 20 MHz carrier can carry roughly 24 Mbit/s per layer before
retransmissions, so the observed few Mbit/s is exactly what an interference-
limited signal produces. This is why moving the phone is the only lever with a
large effect, and why APN changes do not help: measured `etc` vs the
carrier's `google` APN gave 1080/100/674 KB/s vs 26/194/1035 KB/s — the same
spread inside each APN, with a different egress gateway (details and the
screenshot of that APN's third-party HTTP proxy are in
[`SIGNAL-APN.md`](SIGNAL-APN.md)).

Also worth recording: `dumpsys telephony.registry` reported `mBands=[20]` while
ServiceMode showed band 3 (EARFCN 1301 is band 3). On Samsung, trust `*#0011#`
for the band.

## How to test an actual cap properly

1. Find the plan's threshold and current usage (carrier app / USSD).
2. Record a baseline: `ROUNDS=3 scripts/throttle-test.sh`.
3. Consume the remaining allowance with `scripts/phone-fetch.sh` on large files.
4. Re-run the same test after the threshold:
   * phone **and** tunnel collapse, direct stays lower → plan-level throttle;
     the tunnel cannot beat it.
   * only direct collapses → tethering shaping; the tunnel does beat it.
   * all three equal → nothing is being shaped on this cell.

## Practical conclusions

* For browsing on the PC, the SOCKS tunnel (`127.0.0.1:8123`) is enough and
  needs no root.
* For multi-GB downloads, use `scripts/phone-fetch.sh`: the bytes are ordinary
  Termux data (not tether data) and the copy back to the PC is over USB at
  ~19 MB/s. With 9 GB free on the phone, pull files in ~4 GB chunks.
* Don't expect "GB in minutes": at the observed 0.5–2 MB/s, 14 GB is roughly
  2–8 hours. The only real lever is a better signal (window/higher floor) or a
  less congested cell — procedure and thresholds in
  [`SIGNAL-APN.md`](SIGNAL-APN.md). APN changes were measured and made no
  difference.

## Limits / caveats

* This may violate the carrier's terms of service; tethering restrictions exist
  for a reason and accounts can be throttled or suspended.
* The original method targets Verizon-era (2017) detection. Modern carriers also
  use DPI, DNS inspection, IP/ID fingerprints and plan-level quotas, so results
  are carrier-specific.
* Nothing here was tested against an actual cap being hit; no guarantee of
  avoiding one.
