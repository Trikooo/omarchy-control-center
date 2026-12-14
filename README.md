# Omarchy Control Center

A macOS-inspired, customizable Control Center bar widget for [Omarchy](https://omarchy.org) (Quickshell + Hyprland).

![Control Center preview](preview.png)

## Highlights

- **Customize Control Center (`Edit Controls`)** — Drag-and-drop (or arrow-button) reordering of every main section, individual widget & tile show/hide toggles with gap-free dynamic bento resizing, Now Playing visibility modes (`Auto` / `Always` / `Hidden`), and behavior preferences saved to `~/.config/omarchy/control-center.json`.
- **Live System Telemetry** — Zero-fork streaming CPU/GPU oscilloscope (NVML + `/proc`), 16-thread LED equalizer, RX/TX network scope, RAM/VRAM/Disk bars, clickable CPU/MEM process sorting, hover quick-kill with confirmation, and auto-hidden Power Profile card on desktops.
- **EDID-Smart Display & HDR** — Auto-detects physical monitor diagonal & PPI, recommends optimal Hyprland scale + interface text size with one-click Apply, macOS-style "Looks like" scale tiles, custom Hyprland `120`-grid scale stepper, Night Light warmth (`2500K–5500K`), and a dedicated **HDR & Color** sub-page (`Off` / `Auto` fullscreen `render:cm_auto_hdr` / `Always On` `hdredid` with SDR white level, brightness, saturation, Gamma 2.2, and black floor).
- **Smart Sound & USB DSP** — Live PipeWire mic VU meter, smart multi-port audio interface naming & sorting, generic ALSA USB DSP hardware switches (AIR, Direct Monitor, +48V Phantom Power, Pad, Safe, Line/Inst), per-app volume sliders, and optional 1-click Mic Mute on the main Sound card.
- **Omarchy-Matched Wi-Fi & Network Inspector** — Live 2×4 telemetry grid (ping, router, throughput, totals, IP, gateway), Wi-Fi QR sharing & Speed Test shortcuts, Wi-Fi band selector, 4-way DNS switcher (`DHCP` / `Cloudflare` / `Google` / `Custom`), and a full per-network details page (radio, channel, link rate, BSSID, IPv4/IPv6, DNS, password reveal/copy, Auto-connect, Metered, and safe 2-click Forget).
- **Upgraded Bluetooth** — Grouped into Connected (with live battery bars), Paired (with Forget), and Nearby (with Pair).
- **AirDrop-Like LocalSend Integration** — Lightweight background LocalSend v2.1 daemon (`localsend-drop.service`) with 1-click on/off, AirDrop-style desktop Accept/Reject notifications, remembered auto-accept devices, Send file picker, and a zero-flicker floating progress overlay.
- **Browser-Style Navigation** — Full Back/Forward history stack with mouse side buttons (`Qt.BackButton` / `Qt.ForwardButton`), `Alt+Left` / `Alt+Right`, `Esc`, and single-key shortcuts (`W B L S D A N M ,`).

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/Trikooo/omarchy-control-center/main/install.sh | bash
```

Then add `trikoo.control-center` to `bar.layout.right` in `~/.config/omarchy/shell.json`:

```json
{ "id": "trikoo.control-center" }
```

## Credits

Originally forked from [culcat/ControlCenter](https://github.com/culcat/ControlCenter) and extensively rebuilt for Omarchy. MIT licensed.
