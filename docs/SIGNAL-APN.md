# Signal, band and APN — the two levers that change real speed

Everything in the other documents is about *hiding tethering*. This one is about
the only two things that raise the number on the speed test: **how good the
radio link is** and **which APN (gateway) you land on**. Both were measured on
this phone, and the answer for this cell is uncomfortable: the limit is the
radio, not the settings.

## 0. What the radio is doing right now

Measured 2026-12-13 ~22:50 EAT, Ethio telecom SIM in slot 2 (data SIM), from
`*#0011#` (ServiceMode) plus `scripts/signal-check.sh`:

| item | value |
|---|---|
| operator / PLMN | Ethio telecom, 636-01, LTE |
| band | **3** (1800 MHz) |
| bandwidth | 20.0 MHz |
| EARFCN / PCI / TAC | 1301 / 471 / 11213 |
| RSRP | −96 … −102 dBm |
| RSRQ | −10 … −19 dB |
| SINR | **−4 … +7 dB**, mostly 0–3 |
| DL modulation | QPSK … 16QAM (never 64QAM) |
| UL modulation | QPSK … 64QAM |
| carrier aggregation | **not supported** |
| Tx power | 13–20 dBm |
| observed single-stream throughput | 0.03 … 1.08 MB/s |

The other SIM (Safaricom, idle) sits on band 1/7 at RSRP −111…−114 dBm with
SINR 5–8 dB.

Two things follow immediately:

1. **20 MHz at QPSK has a hard ceiling.** 100 resource blocks × 12 subcarriers
   × 14 symbols = 16 800 resource elements per ms, minus ~25 % overhead. At
   QPSK (2 bits/RE) that is roughly **24 Mbit/s per layer**, at 16QAM roughly
   48 Mbit/s — before retransmissions. A loaded cell that only grants QPSK and
   repeats 20–40 % of packets lands exactly where the measurements are: a few
   Mbit/s. No tunnel, VPN, APN or DNS setting can change the modulation.
2. **4 bars at SINR 0 is normal.** Bars are derived from RSRP (signal
   *strength*), not from SINR (signal *quality*). Here they showed 4 bars while
   the modem was stuck on QPSK. Trust SINR, not bars.

> A note on `dumpsys`: at one point it reported `mBands=[20]` while ServiceMode
> said band 3 and EARFCN 1301 (which is unambiguously band 3). Samsung's
> `dumpsys` band field is unreliable; `*#0011#` is authoritative.

## 1. How to read the signal — three ways

### a) From the PC, no root: `scripts/signal-check.sh`

The phone is reachable over USB debugging, so the PC can poll the modem:

```bash
./scripts/signal-check.sh                    # one snapshot, both SIMs
./scripts/signal-check.sh -n 30 -i 2         # 30 samples, 2 s apart + summary
./scripts/signal-check.sh -n 30 -i 2 --csv spot-window.csv
```

```
operator         tech  band   BW          RSRP  RSRQ  SINR  bars  data      APN
Ethio telecom    14    3      20MHz        -98   -14     3     4  CONNECTED etc
SAFARICOM        14    1      15MHz       -111    -8     7     2  idle      -
```

Use `-n` and the summary, never a single sample — SINR moves by 5–10 dB within
seconds as the scheduler and the interference change.

### b) On the phone: `*#0011#` (the authoritative screen)

1. Open the dialer, type `*#0011#`, press call.
2. Choose the SIM (`[2] SIM2` for Ethio telecom here).
3. The screen shows: serving PLMN, band, bandwidth, EARFCN, PCI, R0/R1
   RSRP/RSRQ/SNR, Tx power, DL/UL modulation, and the CA state.

![ServiceMode on SIM 2: band 3, 20 MHz, QPSK downlink, CA not supported](images/servicemode-band3.png)

This screen is the ground truth for band and modulation; nothing else on an
unrooted Samsung shows them.

### c) Settings → About phone → Status → SIM status

Shows only "signal strength" in dBm and the bar level. Fine for a quick look,
useless for deciding where to put the phone.

### What the numbers mean

| SINR | what the modem can use | realistic 20 MHz throughput |
|---|---|---|
| < 0 dB | QPSK with constant retransmits | 0.1–1 MB/s, stalls |
| 0–5 dB | QPSK | 0.5–2 MB/s |
| 5–13 dB | 16QAM | 2–5 MB/s |
| 13–20 dB | 64QAM | 5–15 MB/s |
| > 20 dB | 256QAM | 15–30+ MB/s |

| RSRP | meaning | | RSRQ | meaning |
|---|---|---|---|---|
| > −80 dBm | excellent | | > −10 dB | clean |
| −80…−90 | good | | −10…−15 | usable, some interference |
| −90…−100 | fair | | < −15 | heavy interference / load |
| −100…−110 | poor | | | |
| < −110 | very poor | | | |

Rule of thumb: **+6 dB of SINR roughly doubles what the modulation can carry.**
Going from SINR 1 to SINR 13 is a bigger speed-up than every software trick in
this repository combined.

## 2. Moving the phone: a protocol, not a guess

Do this once, properly, and you will know whether the room or the cell is the
problem.

1. Start a sampler on the PC (USB debugging on, phone tethered or not — adb does
   not need the tether):
   `./scripts/signal-check.sh -n 40 -i 2 --csv spot-A.csv`
2. Stand still for the whole 80 s. Note mean SINR, max SINR, band.
3. Move to the next spot, wait 10 s for the modem to re-evaluate, repeat
   (`spot-B.csv`, …). Compare means, not single values.
4. Confirm the winner with a real transfer, because signal is a proxy:
   `curl -o /dev/null -m 30 -w '%{speed_download}\n' https://proof.ovh.net/files/10Mb.dat`
   three times in the best spot vs three times in the current one.
5. Keep the orientation constant during a comparison; rotating a phone 90° can
   change the antenna coupling by 3–6 dB.

What actually attenuates 1800 MHz indoors:

* **Low-E / metallised window glass: 10–30 dB.** "Near the window" can be worse
  than the middle of the room if the glass is coated — open the window, or use a
  balcony/outside wall.
* Concrete with rebar, metal roof sheets, foil insulation: 10–20 dB each.
* Basements and stairwells: often no usable signal at all.
* The phone's own hotspot and charging heat it up; a hot modem raises its noise
  figure and can drop a modulation step. Don't test while it is baking on a
  charger under a pillow.

What you cannot fix by moving: a cell that is simply congested at that hour.
If RSRP is good (−85) but SINR is 0–3 all day, the interference/load is coming
from the network, and only a different cell/sector or a different operator helps.

## 3. Band and cell locking — what is actually possible here

Tested on this exact phone (SM-A245F, Android 16, One UI 8):

| method | result |
|---|---|
| `*#0011#` | works, read-only summary (see above) |
| `*#0011#` → ⋮ → Key Input → `0000` | code is accepted, **no band-selection menu appears** — Samsung removed it on this firmware |
| `*#2263#` (classic Samsung band menu) | not present on this build |
| `*#*#4636#*#*` (AOSP testing menu) | blocked by Samsung |
| Network Signal Guru / similar | needs Qualcomm diag mode; this is an **Exynos 1280**, not supported |
| root + modem service calls | possible in principle, not worth it: the network still decides what it grants, and a wrong band lock leaves you with no data |

So: **no band or cell locking on this phone without root**, and the dialer menus
that used to do it are gone. The two things you *can* do are free:

1. **Toggle airplane mode to re-attach.** Off for 15 s, on, wait. Check PCI and
   EARFCN in `*#0011#`: a new PCI means a different sector. Repeat a few times
   and keep the one with the best SINR. This is the closest thing to "pick a
   better cell" without root.
2. **Change the network mode.** Settings → Connections → Mobile networks →
   Network mode. `LTE/3G/2G (auto)` is what is set now
   (`preferred_network_mode1 = 9`). Try `LTE only` in a weak spot: it stops the
   phone from camping on a slow 3G cell and from ping-ponging, at the cost of
   losing calls if VoLTE drops. Test both with `signal-check.sh` plus a download.

There is also no 5G to lock to: the A24 is an LTE-only model, so every "enable
5G" tip you will find online does not apply.

**The one real hardware lever left: the other SIM.** Safaricom is idle in slot 1
and was sitting on band 1/7 with SINR 5–8 dB. If you have a Safaricom data
bundle, test it with the same three downloads — a different operator is often
the only thing that beats a congested cell, and it costs nothing to compare.

## 4. APN testing

### What is actually on this phone

Settings → Connections → Mobile networks → Access point names → **SIM 2**:

![APN list for the Ethio telecom SIM](images/apn-list.png)

| name | APN | type | proxy | usable for internet? |
|---|---|---|---|---|
| **etc** | `etc` | default, mms, supl, hipri | none | **yes — the current one** |
| google | `dns.google.com` | default, mms, supl, hipri, fota, cbs, mcx, xcap | **167.235.57.221:80** | yes, but through a proxy (see below) |
| ims | `ims` | ims | none | no (VoLTE only) |
| internet | `etc.com` | xcap, ia | none | no (not a data APN) |

The `google` APN is worth looking at twice:

![The "google" APN sends traffic through an HTTP proxy in Germany](images/apn-google-proxy.png)

Its APN name is `dns.google.com`, but its proxy is **167.235.57.221:80**, which
belongs to AS24940 Hetzner in Nuremberg, Germany — not Google. With that APN
selected, plain HTTP requests go through that proxy, and HTTPS is tunnelled
through it with CONNECT. It is a carrier-provisioned proxy APN, not a faster
path, and I would not leave it selected.

### Measured A/B on this SIM

Single stream, 10 MB file, 30 s cap, measured on the phone itself
(`apn-test.txt`):

| APN | run 1 | run 2 | run 3 | egress IP |
|---|---|---|---|---|
| `etc` | 1080 KB/s | 100 KB/s | 674 KB/s | 196.189.127.126 / 196.189.144.224 |
| `google` | 26 KB/s | 194 KB/s | 1035 KB/s | 196.189.145.198 |

The APN does change the gateway (different egress IP), but **not the speed**:
both APNs span the same 25 KB/s – 1 MB/s range. The variance is the radio, not
the APN. This matches the earlier hotspot runs — the cell collapses and recovers
on a timescale of minutes.

### How to test an APN yourself (and how not to fool yourself)

1. Baseline: three runs of the same URL on the current APN, take the **median**.
2. Select the candidate APN (tap its radio button). Wait ~10 s; the status bar
   must show 4G again, and `dumpsys telephony.registry` should name the new APN.
3. Three runs of the same URL, take the median.
4. Revert to `etc`.
5. Only believe a difference bigger than the run-to-run spread. On this cell
   that means: don't believe anything under ~3×.

```bash
# the measurement, run on the phone over ssh
for i in 1 2 3; do
  curl -s -o /dev/null -m 30 -w '%{speed_download}\n' \
    https://proof.ovh.net/files/10Mb.dat
done
```

**Creating a custom APN** (the only configuration worth trying is protocol):

* `+` in the APN list → Name `etc-ipv6`, APN `etc`, MCC `636`, MNC `01`,
  APN type `default,supl`, APN protocol `IPv4/IPv6`, APN roaming protocol
  `IPv4/IPv6`, everything else blank → Save → select it.
* Why: the current APN is IPv4-only. If Ethio telecom hands out IPv6 on that
  profile, dual-stack can reach IPv6-only CDNs directly. In this test IPv6 was
  not usable at all (`curl -6` failed), so expect nothing — but it is a
  ten-second test.
* If the new APN gives no data (wrong APN name, or the profile is not
  provisioned for your SIM), just select `etc` again. Nothing is lost.

Cautions: changing the APN resets the data connection, which drops the PC's
tether for ~10–20 s and makes the SOCKS/sshuttle tunnel log a reconnect. Never
do it in the middle of a download. Also, deleting the carrier's APNs is not
reversible from the phone — use **Reset to default** in the APN menu if you
break something.

## 5. In what order to spend effort

| lever | expected gain | cost | worth it? |
|---|---|---|---|
| Move the phone to a spot with higher SINR | 2–10× (modulation step changes) | free, 20 min | **yes, first** |
| Airplane-mode re-attach to a different PCI | 0–3× | free, 2 min | yes, when SINR is bad |
| Network mode `LTE only` vs auto | 0–2×, more stable | free | test both |
| `google` APN | none measured | free | no; also a privacy downgrade |
| Custom IPv4/IPv6 APN | usually none | free | 10 min, low odds |
| Second operator's SIM (Safaricom) | possibly large | a data bundle | the only real fix for a congested cell |
| Band/cell lock | none available | root | not possible here |
| Tunnel / VPN / DNS tricks | 0× on throughput | — | only for hiding tethering |

The honest summary for this location: **SINR 0–3 dB on a 20 MHz band-3 carrier
is the ceiling**, and it is set by interference and cell load, not by anything
in the phone's settings. Improve the SINR, or change operator/cell — everything
else is rounding error.
