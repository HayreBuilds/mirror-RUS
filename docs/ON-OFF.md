# Turning it on and off yourself

Two halves: the **phone** runs an SSH server, the **PC** runs the tunnel that
uses it. Either half alone does nothing.

| what you want | phone | PC |
|---|---|---|
| Normal phone, normal tethering/hotspot (**current state**) | server off | tunnel off |
| One app on the PC through the phone (SOCKS) | server on | `tetherctl start` |
| The whole PC through the phone | server on | `tetherctl transparent on` |

## Phone (Termux)

### Turn the server off (it is off now)

```bash
sv down sshd
touch $PREFIX/var/service/sshd/down
termux-wake-unlock
```

If `$PREFIX` is empty in your shell (it was in one Termux session), use the
absolute path instead:

```bash
touch /data/data/com.termux/files/usr/var/service/sshd/down
```

Check it: `sv status sshd` must say `down: sshd...`, and `pgrep sshd` must print
nothing.

### Turn the server back on

```bash
rm -f $PREFIX/var/service/sshd/down
sv up sshd
termux-wake-lock
```

Check it: `sv status sshd` now says `run: sshd: (pid ...)`.

What each piece does:

* `sv up` / `sv down` — start/stop `sshd` (port 8022) under runit.
* the `down` file — tells runit "do not start this when Termux opens". Creating
  it is what makes the phone truly back to normal after a reboot of Termux.
  Removing it restores auto-start.
* `termux-wake-lock` / `termux-wake-unlock` — keep Termux alive with the screen
  off / release that.
* Closing Termux (swipe from recents) or rebooting the phone still stops
  everything; there is no Termux:Boot hook installed.
* One-off server without runit: `sshd`, then `pkill sshd` to stop.

## PC (Ubuntu)

Check the state:

```bash
tetherctl status
ss -tlnp | grep -E '8123|12300'     # prints nothing when everything is off
```

### Turn everything off (it is off now)

```bash
tetherctl off                  # SOCKS service: stop + do not start at login
tetherctl transparent off      # whole-PC mode: stop (asks for sudo)
```

Same thing without the helper:

```bash
systemctl --user disable --now tether-tunnel.service
sudo systemctl disable --now tether-transparent
```

If `systemctl is-active tether-transparent` says **failed**, that only means it
stopped with an error at some point; it is not running and it is disabled. Clear
the red mark (optional, needs sudo):

```bash
sudo systemctl reset-failed tether-transparent
```

### Turn the SOCKS tunnel on (no root)

```bash
tetherctl start
curl --socks5-hostname 127.0.0.1:8123 https://api.ipify.org
```

Then point apps at `127.0.0.1:8123`, e.g. Firefox → SOCKS5 host `127.0.0.1`,
port `8123`, "Proxy DNS when using SOCKS v5" on; or in a shell:

```bash
export ALL_PROXY=socks5h://127.0.0.1:8123
```

Stop it with `tetherctl stop` (keeps it at login) or `tetherctl off` (also
disables login start).

### Turn the whole-PC mode on (needs root, TCP + DNS only)

```bash
cd ~/Music/RUS
sudo scripts/transparent-setup.sh    # only the first time
tetherctl transparent on
```

Stop it with `tetherctl transparent off`. Use **either** this **or** the SOCKS
tunnel, not both.

## Is everything really off?

| check | expected when off |
|---|---|
| `sv status sshd` on the phone | `down: sshd...` |
| `pgrep sshd` on the phone | no output |
| Termux notification | `Termux — 1 session` (no "wake lock held") |
| `tetherctl status` | `tunnel service: inactive` |
| `systemctl is-active tether-transparent` | `inactive` (or `failed` = stopped) |
| `ss -tlnp \| grep -E '8123\|12300'` | no output |
| `gsettings get org.gnome.system.proxy mode` | `'none'` |
| `curl -s https://api.ipify.org` | your normal ISP IP, not the phone's |

## What stays installed (and is harmless)

Termux packages, `~/bin/tetherctl`, the repo scripts, `sshuttle`, and the two
systemd unit files (both **disabled**). None of them does anything until you
start it, and nothing starts at login or boot now.

Remove completely, if you ever want to:

```bash
tetherctl off
sudo systemctl disable --now tether-transparent
sudo rm -f /etc/systemd/system/tether-transparent.service
sudo apt remove sshuttle
rm -f ~/.config/systemd/user/tether-tunnel.service
```

(On the phone: `pkg uninstall openssh termux-services` — you do not need to.)

## Everyday cases

* **Phone on its own** — nothing to start. There is no tethering to hide.
* **Phone as a normal hotspot/USB tether** — nothing to start on either side;
  the PC just uses it. This is the fastest PC setup when the carrier is not
  shaping tethering.
* **PC through the phone, per app** — phone server on, `tetherctl start`.
* **PC through the phone, all apps** — phone server on,
  `tetherctl transparent on`.
* **Slow speed** — not a tunnel setting. It is the radio; see
  [`SIGNAL-APN.md`](SIGNAL-APN.md).
* After switching USB ↔ hotspot ↔ Bluetooth: `tetherctl restart` (the scripts
  auto-detect the phone's address; nothing else to edit).
