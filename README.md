# Omarchy Control Center

A customizable Control Center bar widget for Omarchy.

![Preview](preview.png)

## What's in it

- **Layout customization (`Edit Controls`)**: reorder sections by dragging or using the arrow buttons, show/hide individual widgets and tiles, pick Now Playing visibility (`Auto`, `Always`, `Hidden`), and toggle shortcuts. Saved to `~/.config/omarchy/control-center.json`.
- **System**: live CPU/GPU graph, per-thread bar graph, network RX/TX graph, RAM/VRAM/disk bars, top processes sortable by CPU or RAM with quick kill, and laptop power profiles (hidden on desktops).
- **Display & HDR**: reads monitor EDID size and PPI to suggest scale + interface text size, "Looks like" scale tiles, custom Hyprland scale stepper, resolution and refresh rate pickers, Night Light warmth (`2500K` to `5500K`), and an HDR sub-page (`Off`, fullscreen `Auto`, or `Always On` with SDR white level, brightness, saturation, Gamma 2.2, and black floor controls).
- **Sound**: output and input device switching with clean naming, per-app volume sliders, live PipeWire mic meter, quick mic mute button on the main card, and hardware toggles for USB audio interfaces via ALSA (phantom power, AIR, direct monitor, pad, line/inst) when supported.
- **Wi-Fi & Network**: live ping/throughput/IP stats, QR share and speed test shortcuts, Wi-Fi band and DNS provider switcher (`DHCP`, `Cloudflare`, `Google`, `Custom`), and a per-network details page (radio, channel, link rate, BSSID, IPv4/IPv6, DNS, password reveal/copy, auto-connect, metered, forget).
- **Bluetooth**: grouped into Connected (with battery level), Paired (with forget), and Nearby.
- **LocalSend**: built-in LocalSend v2.1 sender/receiver toggle, auto-accept list for trusted devices, desktop accept/reject notifications, and a floating transfer progress bar.
- **Navigation**: supports mouse back/forward side buttons, `Alt+Left`/`Alt+Right`, `Esc`, and single-key shortcuts (`w`, `b`, `l`, `s`, `d`, `a`, `n`, `m`, `,`).

## Install

```sh
omarchy plugin add https://github.com/Trikooo/omarchy-control-center.git --enable
```

If you want the LocalSend background receiver service to run on login, install the unit file (it runs `scripts/localsend_drop.py` directly from the plugin directory):

```sh
install -Dm644 ~/.config/omarchy/plugins/trikoo.control-center/systemd/localsend-drop.service ~/.config/systemd/user/localsend-drop.service
systemctl --user daemon-reload
systemctl --user enable --now localsend-drop.service
```

## Update

```sh
omarchy plugin update trikoo.control-center
```

If you enabled the optional LocalSend service, refresh the unit file and restart the service so it runs the updated receiver (if you previously copied `localsend_drop.py` into `~/.local/share/localsend-drop/`, you can remove that old copy):

```sh
install -Dm644 ~/.config/omarchy/plugins/trikoo.control-center/systemd/localsend-drop.service ~/.config/systemd/user/localsend-drop.service
systemctl --user daemon-reload
systemctl --user restart localsend-drop.service
rm -f ~/.local/share/localsend-drop/localsend_drop.py ~/.local/share/localsend-drop/localsend-drop-symbolic.svg
```

## Remove

```sh
omarchy plugin remove trikoo.control-center
```

If you enabled the optional LocalSend service and want to remove it too:

```sh
systemctl --user disable --now localsend-drop.service
rm -f ~/.config/systemd/user/localsend-drop.service
rm -rf ~/.local/share/localsend-drop ~/.config/localsend-drop ~/.local/state/localsend-drop
systemctl --user daemon-reload
```

To also remove saved layout preferences:

```sh
rm -f ~/.config/omarchy/control-center.json
```

## Dependencies

Most tools ship with a standard Omarchy install:

- **Required**: `omarchy-shell` (Quickshell), `hyprland` (`hyprctl`), `python3`, `networkmanager` (`nmcli`), `pipewire` / `wireplumber` (`wpctl`, `pw-record`), `wl-clipboard` (`wl-copy`), `bluez`
- **Optional**: `alsa-utils` (`amixer`) for USB audio interface DSP switches, `hyprsunset` for Night Light temperature control, `nvidia-utils` (`libnvidia-ml.so.1`) for NVIDIA GPU metrics, `btop` for the "Open btop" button

## License & Credits

MIT. See [LICENSE](LICENSE).

Started as a fork of [culcat/ControlCenter](https://github.com/culcat/ControlCenter) and rebuilt for Omarchy.
