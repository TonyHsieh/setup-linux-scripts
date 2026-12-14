# 💻 HP ENVY Notebook (CachyOS / Arch Linux) — Tier 0 Wi-Fi & Hardware Fixes

> [!NOTE]
> **Tier 0 Native Host Configuration (`AGENTS.md` Directive #1)**  
> Everything in this guide modifies native host kernel/udev/NetworkManager configuration (`/etc/udev/hwdb.d`, `/etc/modprobe.d`, `/etc/NetworkManager/conf.d`, `/etc/resolv.conf`). Per the 90/10 Nix-to-Native split, hardware drivers, Wi-Fi, and power/ACPI quirks are **never** managed in Nix.

This document records hardware-specific Wi-Fi stability fixes for the **HP ENVY Notebook** running **CachyOS / Arch Linux**:

| Attribute | Value |
| :--- | :--- |
| **Host Machine** | `envy-cachyos-x8664` (`envy`) |
| **DMI Vendor / Product / Board** | `HP` / `HP ENVY Notebook` / `816D` |
| **DMI Modalias Prefix** | `dmi:*:svnHP:pnHPENVYNotebook:*` |
| **Wi-Fi Adapter** | Intel Dual Band Wireless-AC 3165 (`8086:3165`, `iwlwifi` / `iwlmvm`) |
| **Graphics (Hybrid)** | Intel Skylake HD Graphics 520 (`i915`) + NVIDIA GeForce 940M (`GM108M`, no NVENC) |
| **Airplane Mode ACPI Device** | `HPQ6001` (`wireless_hotkey` module) |

---

## 1. Lid-Open Wi-Fi Soft-Block (`rfkill` / HP EC Scancode Bug)

### Symptoms
- Opening the laptop lid immediately disconnects Wi-Fi and leaves the wireless adapter **soft-blocked** by `rfkill`.
- Closing the lid logs an unknown AT keyboard scancode in the kernel journal:
  ```text
  kernel: atkbd serio0: Unknown key pressed (translated set 2, code 0xd8 on isa0060/serio0).
  systemd-logind: Lid closed.
  ```
- Opening the lid immediately triggers `rfkill` at the exact same timestamp:
  ```text
  systemd-logind: Lid opened.
  wpa_supplicant: rfkill: WLAN soft blocked
  NetworkManager: manager: rfkill: Wi-Fi now disabled by radio killswitch
  ```

### Root Cause
1. The HP ENVY Embedded Controller (EC) emits AT keyboard scancode `e058` (`0xd8`) on **lid close** and `e057` (`0xd7`) on **lid open**.
2. Upstream systemd's `/usr/lib/udev/hwdb.d/60-keyboard.hwdb` has a generic HP rule (`evdev:atkbd:dmi:bvn*:bvr*:bd*:svnHP*:pn*:*`) that maps **`KEYBOARD_KEY_d7=wlan`**.
3. Systemd ships an override (`KEYBOARD_KEY_d7=unknown`) for `HP ENVY x360 Convertible 13`, but it does **not** match this model's DMI string (`pnHPENVYNotebook`).
4. As a result, every lid-open event synthesizes `KEY_WLAN` on `AT Translated Set 2 keyboard` (`event3`), causing the kernel `rfkill` input handler to soft-block Wi-Fi.
5. The physical Airplane Mode key is already handled independently by ACPI `HPQ6001` (`wireless_hotkey`), so unmapping `d7` and `d8` on `atkbd` does not break the hardware wireless toggle.

### Permanent Fix (Takes Effect Immediately, No Reboot Required)
```bash
sudo tee /etc/udev/hwdb.d/90-hp-envy-lid-rfkill.hwdb >/dev/null <<'EOF'
# HP ENVY Notebook (board 816D): EC emits e057 (0xd7) on lid open and e058 (0xd8) on lid close.
# Override generic HP KEYBOARD_KEY_d7=wlan so opening the lid does not soft-block Wi-Fi.
evdev:atkbd:dmi:*:svnHP:pnHPENVYNotebook:*
 KEYBOARD_KEY_d7=unknown
 KEYBOARD_KEY_d8=unknown
EOF

sudo systemd-hwdb update
sudo udevadm trigger --subsystem-match=input --action=change
```

### Verification
Confirm the override is active on the built-in keyboard device (typically `/dev/input/event3` — verify with `grep -B2 -A4 "AT Translated Set 2" /proc/bus/input/devices`):
```bash
udevadm info /dev/input/event3 | grep -E "KEYBOARD_KEY_d[78]"
```
Expected output:
```text
E: KEYBOARD_KEY_d7=unknown
E: KEYBOARD_KEY_d8=unknown
```
Close and reopen the lid — Wi-Fi should remain connected without triggering `rfkill`.

---

## 2. Silent IPv4 Loss on Mesh Wi-Fi Roam (IPv6-Only Zombie State)

### Symptoms
- Laptop appears "connected" to Wi-Fi in KDE Plasma / NetworkManager, yet IPv4 websites, APIs, and rootless Podman `pasta` / `local-tailscale-*` containers fail with `connect: network is unreachable`.
- `ip -4 route` shows **no default IPv4 route**, while IPv6 addresses remain configured.

### Root Cause
When roaming between mesh AP BSSIDs, NetworkManager restarts both `dhcp4` and `dhcp6`. If `dhcp6` succeeds while `dhcp4` momentarily fails or times out (for example, during mesh pod backhaul hiccups), NetworkManager removes the IPv4 address and default route. Because `ipv4.may-fail` defaults to **`yes`**, NetworkManager considers the connection healthy via IPv6 and **never retries DHCPv4**.

### Permanent Fix
Require IPv4 on your Wi-Fi connection profile(s) and allow a 60-second DHCPv4 timeout (replace `<SSID>` with your network name, e.g. `Whome3`):
```bash
nmcli connection modify <SSID> ipv4.may-fail no ipv4.dhcp-timeout 60
```

### Verification
```bash
nmcli -f ipv4.may-fail,ipv4.dhcp-timeout connection show <SSID>
```
Expected output:
```text
ipv4.may-fail:                          no
ipv4.dhcp-timeout:                      60
```

---

## 3. Intel Wireless 3165 (`iwlwifi`) Power Save Instability

### Symptoms
- Intermittent AP disassociations (`Reason: 8=DISASSOC_STA_HAS_LEFT`) or missed DHCP/beacon frames during idle periods on modern Linux kernels.

### Permanent Fix
Disable Wi-Fi power saving both in NetworkManager and at the `iwlwifi`/`iwlmvm` kernel module level:

```bash
# 1. Disable Wi-Fi power save globally in NetworkManager
sudo tee /etc/NetworkManager/conf.d/wifi-powersave-off.conf >/dev/null <<'EOF'
[connection]
wifi.powersave = 2
EOF

# 2. Disable power saving in Intel iwlwifi / iwlmvm drivers (takes full effect on next reboot)
sudo tee /etc/modprobe.d/iwlwifi.conf >/dev/null <<'EOF'
options iwlwifi power_save=0
options iwlmvm power_scheme=1
EOF

# 3. Also set explicitly on the primary Wi-Fi profile (optional)
nmcli connection modify <SSID> 802-11-wireless.powersave 2
```

### Verification
```bash
iw dev wlan0 get power_save
# Expected: Power save: off
```

---

## 4. `systemd-resolved` Stub Symlink (Fixes NetworkManager / Tailscale DNS Race)

### Symptoms
- Toggling Wi-Fi off and back on leaves DNS broken or stalled, with NetworkManager logging:
  ```text
  NetworkManager: <warn> dns-mgr: update-pending changed: DNS plugin did not become ready again. Assume something is wrong
  ```
- `resolvectl status` reports `resolv.conf mode: foreign` instead of `stub`, and `tailscaled` logs `nm-safe=no resolv-conf-mode=foreign`.

### Root Cause
`/usr/lib/NetworkManager/conf.d/dns.conf` configures `dns=systemd-resolved`, but `/etc/resolv.conf` was a regular file written by NetworkManager rather than a symlink to `systemd-resolved`'s stub file. During rapid link changes (IPv4 + IPv6 RA + DHCPv6 + Tailscale rebind), NetworkManager and `tailscaled` race over DNS state.

### Permanent Fix
```bash
sudo ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
sudo systemctl restart systemd-resolved NetworkManager tailscaled
```

### Verification
```bash
ls -la /etc/resolv.conf
# Expected: /etc/resolv.conf -> /run/systemd/resolve/stub-resolv.conf

resolvectl status | grep "resolv.conf mode"
# Expected:     resolv.conf mode: stub
```

---

## 5. Optional: Disabling Unused VPN Daemons Alongside Tailscale

If `nordvpnd` is installed but not actively used alongside Tailscale and UFW, disable it to avoid firewall/ARP/DNS rule interference:
```bash
sudo systemctl disable --now nordvpnd.service nordvpnd.socket
```

---

## 6. Steam & Steam Link / Remote Play on KDE Plasma Wayland (`-pipewire-dmabuf`)

### Symptoms
- Streaming games over **Steam Link / Steam Remote Play** from KDE Plasma Wayland produces a **black screen** (audio/cursor only) because Wayland blocks legacy X11 screen capture.
- Launching `steam` from a remote **SSH / tmux** terminal fails with:
  ```text
  CSdlUpdateUI: SDL_Init failed: No available video device
  CBaseLinuxUpdateUI::BaseCreateWindow: XOpenDisplay failed
  Unable to open X11 display, exiting
  ```

### Root Cause
Steam on Linux does **not** use a `-wayland` flag for Remote Play video capture — it requires **`-pipewire-dmabuf`** (zero-copy GPU capture via PipeWire + XDG Desktop Portal) or **`-pipewire`** (standard PipeWire fallback). Additionally, SSH/tmux shells lack KDE Plasma's `DISPLAY`, `WAYLAND_DISPLAY`, and `XAUTHORITY` session environment variables.

### Prerequisites (Already Present on CachyOS)
Verify PipeWire, KDE's desktop portal, and 32-bit GBM/Mesa (required by 32-bit Steam for DMA-BUF) are installed:
```bash
pacman -Q pipewire wireplumber xdg-desktop-portal-kde lib32-mesa
```

### Permanent Desktop Launcher Override
Copy `/usr/share/applications/steam.desktop` into `~/.local/share/applications/` (so `pacman` upgrades don't overwrite it) and add `-pipewire-dmabuf` to every `Exec=` action:

```bash
mkdir -p ~/.local/share/applications
cp /usr/share/applications/steam.desktop ~/.local/share/applications/steam.desktop
sed -i 's|^Exec=/usr/bin/steam |Exec=/usr/bin/steam -pipewire-dmabuf |' ~/.local/share/applications/steam.desktop
update-desktop-database ~/.local/share/applications
```
*(If `-pipewire-dmabuf` ever causes glitches on hybrid Intel HD 520 + NVIDIA 940M graphics, substitute `-pipewire` instead.)*

### Launching or Restarting Steam Remotely (SSH / tmux)
1. Shut down any already-running Steam instance first (otherwise Steam ignores new CLI flags and focuses the old process):
   ```bash
   steam -shutdown
   ```
2. Launch Steam inside the active KDE Plasma graphical session using `systemd-run --user` (automatically inherits `DISPLAY`, `WAYLAND_DISPLAY`, `XAUTHORITY`, and D-Bus, and stays alive after SSH disconnects):
   ```bash
   systemd-run --user --collect /usr/bin/steam -pipewire-dmabuf
   ```

### Verification & Notes
- Confirm the user launcher override has `-pipewire-dmabuf`:
  ```bash
  grep -n "^Exec=" ~/.local/share/applications/steam.desktop
  ```
- **KDE Screen-Sharing Approval**: The first time Steam Link connects, KDE Plasma displays an XDG Desktop Portal permission dialog on the laptop. Make sure the desktop is unlocked (locally or via `krdp` Remote Desktop) and click **Allow**.
- **Per-Game Launch Options**: Avoid forcing `PROTON_ENABLE_WAYLAND=1` or `SDL_VIDEODRIVER=wayland` inside individual game Launch Options when using Steam Link, as native Wayland game windows can interfere with Steam's overlay/capture hook.
- **Hardware Encoding Note**: The HP ENVY's Maxwell NVIDIA GeForce 940M (`GM108M`) does **not** include NVENC hardware video encoding; Remote Play encoding relies on Intel Skylake VA-API or CPU. If streaming stutters, test toggling **Enable hardware encoding** under **Steam → Settings → Remote Play → Advanced Host Options**.

---

## 🚑 Quick Recovery & Diagnostics (No Reboot Needed)

If Wi-Fi ever drops or stalls, recover without rebooting:
```bash
rfkill unblock wifi
nmcli connection up <SSID>
```

Quick health check:
```bash
rfkill list
iw dev wlan0 get power_save
ip -4 route show default
resolvectl status | grep -E "resolv.conf mode|Current DNS Server"
```
