# Tested setup: Ubuntu 24.04 PC + Samsung A24 (Android 16) over USB tether

This is the exact, verified version of the README method as tested on 2026-12-13.
It differs from the original guide in three ways: **no python2**, **no sshuttle
required** for testing, and the tunnel is kept alive by a systemd user service.

## What was proven

* `sshd` runs inside Termux on the phone and is reachable at `<usb-gateway>:8022`.
* Public-key login from the PC works.
* A SOCKS proxy (`ssh -D 8123`) carries PC traffic out through the **phone's own
  data path** (requests resolve and exit from the phone's egress IP).
* The tunnel survives USB re-plugs because systemd restarts it.

## 1. Phone side (Termux)

Install **Termux**. The Play Store build is fine on current Android (the old
"only F-Droid works" advice is outdated). Then, inside Termux:

```bash
pkg install -y openssh python curl termux-services
mkdir -p ~/.ssh
# add your PC public key (paste it, see note below)
echo 'ssh-ed25519 AAAA...you@pc' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
termux-wake-lock        # stops Android from freezing Termux in the background
```

`termux-services` makes `sshd` part of a supervised runit tree so it comes back
automatically. If you install it in a session that was already open, `sv` cannot
find its supervisor yet. Fix it once, in that session:

```bash
export SVDIR=$PREFIX/var/service
nohup runsvdir $SVDIR >/dev/null 2>&1 &
sv-enable sshd          # or: sv up sshd
sv status sshd          # expect: run: sshd: (pid ...)
```

After the next Termux restart the profile sets `SVDIR` and starts `runsvdir`
by itself, so `sshd` is up whenever Termux starts.

![sshd supervised by runit](images/termux-sshd.png)

Plain `sshd` (no runit) also works if you only need a temporary server.

Notes:

* `pkg install python` is only needed if you want `sshuttle` (the remote payload
  is Python). Plain `ssh -D` needs nothing extra.
* The README's `python2` + symlink step is **not** needed anymore.
* Termux (targetSdk 37) **cannot read `/sdcard/Android/data/...`** — scoped
  storage blocks it. Pasting the key into the terminal is the reliable path.

## 2. PC side (Ubuntu)

```bash
ssh -p 8022 -i ~/.ssh/id_ed25519 u0_a338@$(ip route show default | awk '/dev enx/ {print $3; exit}')
```

Start a SOCKS proxy:

```bash
ssh -N -D 127.0.0.1:8123 -p 8022 -i ~/.ssh/id_ed25519 u0_a338@<usb-gateway>
```

Test it:

```bash
curl --socks5-hostname 127.0.0.1:8123 https://api.ipify.org
```

## 3. Persistent tunnel (what is installed here)

* `~/bin/tether-tunnel.sh` — resolves the USB-tether gateway dynamically and runs
  `ssh -N -D 127.0.0.1:8123`.
* `~/.config/systemd/user/tether-tunnel.service` — `Restart=always`, restarts the
  tunnel after USB re-enumeration or a dropped connection.

```bash
systemctl --user enable --now tether-tunnel.service
systemctl --user status tether-tunnel.service
```

`Linger=yes` is already enabled for this user, so the service keeps running even
when you are not logged in.

## 4. Choosing the transport (USB vs hotspot vs Bluetooth)

The tunnel is transport-agnostic: it only needs to reach `phone:8022`. The script
probes every default gateway plus the usual Android tether addresses, so switching
transport needs no edits.

| Transport | Link speed | What it means in practice |
|---|---|---|
| Phone only, no tether | — | Fastest and simplest. The tunnel exists only to hide tethering from the PC; on the phone there is nothing to hide. |
| **USB tether (RNDIS)** | 150–480 Mbps | Best for the PC. Measured `scp` phone→PC: **19 MB/s**. The internet speed is still whatever LTE gives you. |
| **Wi-Fi hotspot** | 20–100 Mbps | Works with the same tunnel. Slightly higher latency than USB, and the phone's Wi-Fi chip shares the work. Good enough for everything except the largest transfers. |
| **Bluetooth tethering (PAN)** | ~1–2 Mbps | Works with the tunnel, but it is a hardware limit — expect ~100–250 KB/s, i.e. 10–50× slower than USB. Fine for browsing/ssh, unusable for multi-GB files. No software trick changes this. |

Because the LTE link here measured **0.2–2.2 MB/s**, any transport faster than
~20 Mbps (USB, 5 GHz hotspot) is already invisible; the radio is the bottleneck.

## 5. Control

Installed as `~/bin/tetherctl` (source in `scripts/tetherctl`):

```bash
tetherctl start      # start + enable at login
tetherctl stop       # stop now
tetherctl restart    # restart
tetherctl off        # stop and disable at login  <- "turn it off completely"
tetherctl status     # gateway, service state, sshd reachability, egress IP
tetherctl test       # just print the egress IP through the tunnel
tetherctl logs       # follow the service log
tetherctl host       # which phone address is in use
```

On the phone: `sv down sshd` (or simply close Termux) stops the server side.
Switching back to normal tethering is just `tetherctl off`.

## 6. Routing the whole PC (optional, needs root)

The SOCKS proxy only covers applications that honour `ALL_PROXY` or can be told
to use a proxy. For kernel-wide routing use `sshuttle`:

```bash
sudo apt install -y sshuttle
sudo sshuttle -r u0_a338@<usb-gateway>:8022 \
     --ssh-cmd 'ssh -i /home/hayredin/.ssh/id_ed25519 -p 8022' \
     --dns -x 10.38.121.0/24 0/0
```

Excluding `10.38.121.0/24` is important: it is the USB-tether subnet, and routing
it through the tunnel would loop.

## 7. Bulk downloads without touching the tether at all

Traffic downloaded by Termux is ordinary mobile data, not tethered traffic.
So for multi-GB files the fastest and safest route is:

```bash
./scripts/phone-fetch.sh <url>
```

It downloads on the phone with `curl` and copies the file back over USB
(measured **~19 MB/s** on this machine, i.e. free).

## Gotchas found while setting this up

| Symptom | Cause | Fix |
|---|---|---|
| `Permission denied (publickey)` | `authorized_keys` empty because `cat /sdcard/Android/data/...` was denied | paste the key straight into the terminal |
| adb command failed with `can't create ...` | `&&` / `>>` were parsed by the *phone's* shell | wrap the remote command in single quotes |
| Tunnel died silently | USB tether re-enumerated (`enx...` renamed) | systemd `Restart=always` |
| sshd stops responding after a while | Android froze Termux | `termux-wake-lock` |
| `ssh -D` worked, then refused | stale known_hosts / dead listener | dynamic gateway lookup + auto restart |
