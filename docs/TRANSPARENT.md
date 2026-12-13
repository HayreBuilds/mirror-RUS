# System-wide mode ("every app, no per-app proxy")

## What it is

`tetherctl transparent on` installs and runs **sshuttle**: every TCP connection
from the PC — browser, Telegram, GitHub, apt, curl — is redirected into the
Phone's sshd without configuring any application.

```
app ──▶ iptables REDIRECT ──▶ sshuttle ──▶ phone sshd ──▶ carrier
```

Set it up once:

```bash
cd ~/Music/RUS
sudo scripts/transparent-setup.sh     # installs sshuttle + the unit
tetherctl transparent on              # start now
tetherctl transparent boot            # optional: start at every boot
tetherctl transparent off             # stop
```

Verified on this machine: with the service up, `ss -tn` shows established
connections from the PC's tether address being redirected into
`127.0.0.1:12300` (sshuttle's interceptor), i.e. apps are covered without any
per-app proxy. Single-stream throughput through it measured 638 KB/s; the same
link measured anything from 0.05 to 2.2 MB/s depending on the minute.

If you use this mode, stop the SOCKS service — running both is redundant:

```bash
tetherctl stop
```

## Coverage — read this before expecting magic

| Traffic | Covered? | Note |
|---|---|---|
| TCP (HTTP/S, SSH, most app traffic) | yes | sshuttle handles it |
| DNS | yes | `--dns` sends queries through the phone |
| UDP / QUIC (YouTube on Chrome, some games) | **no** | sshuttle is TCP-only; browsers fall back to TCP automatically, games/VoIP may not work |
| ICMP (ping) | no | |
| Telegram Desktop | partially | it respects a proxy setting only; set SOCKS 127.0.0.1:8123 or use the system proxy |
| VPNs running on the PC | no | do not combine |

sshuttle also does TCP-over-TCP with its own buffering. On a lossy LTE link that
can be slower than plain tethering for one big stream, and it cannot create
bandwidth. Its value is *hiding tethering* and covering apps you cannot configure.

## Why there is no equivalent on the phone

When the phone is used on its own there is no tethered traffic to disguise —
its apps already use its own data socket. Nothing on the phone can raise the
radio's throughput; only signal quality and load do that. The only phone-side
levers are the ones already applied: `termux-wake-lock`, 5 GHz hotspot, and
choosing a better spot for the cell.

## "Always pick the fastest path"

There is no honest automatic mode that always wins, because the two paths only
differ when the carrier is shaping tethered packets:

* **Not shaped** (what the measurements show on this cell): plain tethering is
  fastest — fewer hops, no TCP-over-TCP. Use `tetherctl off`.
* **Shaped**: the tunnel wins. Use `tetherctl start`.

`scripts/throttle-test.sh` tells you which regime you are in on a given day
(median of direct vs tunnel). It is a per-cell, per-hour property, not a setting.
