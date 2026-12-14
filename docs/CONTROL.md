# Full control & how it works

## How the tunnel actually works

```
  PC app ──SOCKS5──▶ 127.0.0.1:8123
                          │
                     ssh -D (encrypted, one TCP flow)
                          │
                    USB / Wi-Fi hotspot / BT PAN
                          │
                 phone: Termux sshd :8022
                          │
                 phone's own data socket
                          │
                        carrier  ──▶ internet
```

The PC never sends tethered packets to the carrier. It sends one encrypted SSH
stream to an app *on the phone*, and the phone opens the real internet
connections itself. To the carrier that is ordinary phone traffic.

## Phone side

```bash
sshd                      # start once (foreground daemon, port 8022)
sv status sshd            # is the supervised instance running?
sv up sshd / sv down sshd # start / stop the supervised instance
termux-wake-lock          # keep Termux alive in the background
termux-wake-unlock        # release the wake lock
pkill sshd                # emergency stop
```

Background behaviour:

| Action | sshd keeps running? |
|---|---|
| Screen off | yes, with `termux-wake-lock` |
| Termux in background (not swiped) | yes |
| Termux swiped from recents / force-stopped | **no** |
| Phone rebooted | no, unless Termux:Boot + `~/.termux/boot/start-sshd.sh` |

To survive reboots install **Termux:Boot** and create
`~/.termux/boot/start-sshd.sh`:

```bash
#!/data/data/com.termux/files/usr/bin/sh
termux-wake-lock
sv up sshd
```

Also set Termux battery usage to **Unrestricted** (App info → Battery).

**Phone-only use needs none of this.** With no PC attached there is no tethering
to hide, so the phone's speed is simply the phone's speed. Closing Termux does
not change it.

## PC side

```bash
tetherctl start | stop | restart | off | status | test | logs | host
```

* `start` — enable + start the service (runs at login from now on)
* `stop` — stop now, keep it enabled
* `off` — stop and disable at login (fully off)
* `status` — address, service state, sshd reachability, egress IP
* `test` — print the egress IP through the proxy
* `host` — which phone address is in use

Full on/off sequences for both sides, plus how to confirm everything is really
off: [`ON-OFF.md`](ON-OFF.md).

Point an app at the proxy:

```bash
# curl / wget
curl --socks5-hostname 127.0.0.1:8123 https://example.com

# shell-wide
export ALL_PROXY=socks5h://127.0.0.1:8123
export HTTPS_PROXY=socks5h://127.0.0.1:8123

# Firefox: Settings → Network → SOCKS5 host 127.0.0.1, port 8123, "Proxy DNS"
# GNOME apps:
gsettings set org.gnome.system.proxy mode manual
gsettings set org.gnome.system.proxy.socks host 127.0.0.1
gsettings set org.gnome.system.proxy.socks port 8123
```

Kernel-wide routing (all apps, needs root):

```bash
sudo sshuttle -r u0_a338@<phone-ip>:8022 \
  --ssh-cmd "ssh -i $HOME/.ssh/id_ed25519 -p 8022" --dns -x 10.38.121.0/24 0/0
```

Transport switching needs nothing beyond `tetherctl restart`: the script probes
the default gateway and the usual Android tether addresses.

## Speed: what helps and what does not

| Layer of restriction | Bypassable from the device? |
|---|---|
| Tethering detection (TTL / UA / DPI on hotspotted packets) | **yes** — the tunnel is designed for this |
| Per-flow shaping | partly — parallel connections can help |
| Plan-level FUP / QoS on the SIM (APN/account) | **no** |
| Service-specific blocking (e.g. Telegram media, VoIP) | only with a VPN/proxy, and it is a cat-and-mouse game |

Real levers, in order of impact:

1. **Signal.** RSRP measured −96…−102 dBm, SINR −4…+7 dB on band 3, with the
   modem stuck on QPSK/16QAM — that is the ceiling on everything. Moving to a
   window / higher floor / different cell matters more than any software.
   Full procedure, thresholds and what is (not) possible for band locking:
   [`SIGNAL-APN.md`](SIGNAL-APN.md). Measure with `scripts/signal-check.sh`.
2. **Transport.** USB (measured 19 MB/s copy) or 5 GHz hotspot; Bluetooth PAN is
   capped at ~1–2 Mbps by hardware.
3. **Parallel connections** for plain HTTP(S) files (the LAN link is not the
   bottleneck; a single TCP flow on a lossy LTE link underfills it).
   On the phone: `aria2c -x16 -s16 -k1M -d ~/dl -o file.zip <url>`.
   On the PC through the tunnel:
   `aria2c --all-proxy=socks5h://127.0.0.1:8123 -x16 -s16 -k1M -o file.zip <url>`.
   Measured: a single curl got 868 KB in 45 s in one window; `aria2c -x16`
   fetched the whole 10 MB in ~75 s in the next one.
4. **Different source for the same file.** The Wazuh images are published on
   Wazuh's own servers and GitHub; any Telegram-only copy will be slower and is
   more likely to be DPI-shaped. Telegram transfers are a single MTProto
   connection, which is why YouTube (many parallel HTTPS flows, CDN-cached)
   feels fine while a 3.9 GB Telegram file crawls.

APNs: tested, no gain. `etc` and the carrier's `google` APN gave the same
25 KB/s – 1 MB/s spread (different gateway IP, same radio). See
[`SIGNAL-APN.md`](SIGNAL-APN.md).

Things that do **not** create bandwidth: VPNs (add overhead), DNS tricks,
changing TTL alone, "unlimited" apps, or this tunnel. A radio link at 0.5 MB/s
gives 0.5 MB/s no matter where the socket is opened.
