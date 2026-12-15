# Omarchy Control Center

A macOS-style Control Center for Omarchy with smooth, AirDrop-like LocalSend built right in.

![Omarchy Control Center and LocalSend](preview.png)

## Built-in LocalSend (like AirDrop)

Send and receive files between your PC and phone without opening a separate app every time:

- Turn LocalSend on or off in one click right from the Control Center, or set it to start automatically on login.
- Get native desktop Accept / Reject notifications when someone sends you something.
- Remember trusted devices (like your iPhone or Mac) so their transfers are accepted automatically with zero clicks.
- Track active transfers in a clean floating progress bar, or send files straight back to nearby devices from the panel.

## Everything else included

![Display and Sound controls](assets/preview-details.png)

- **Make it yours**: Drag widgets to reorder them, hide anything you don't use, and choose when the media player shows up.
- **Live system monitor**: See CPU, GPU, memory, disk, and network activity at a glance, sort top apps by CPU or RAM, and close misbehaving ones right from the panel.
- **Smart display & HDR controls**: Detects your monitor's physical size and suggests the sharpest scaling and text size with one click. Also lets you change resolution, refresh rate, Night Light warmth, and HDR (including fullscreen Auto-HDR and brightness tuning so desktop apps never look dim or washed out).
- **Better sound controls**: Clean device names, per-app volume sliders, a live mic level meter, a one-click mic mute button on the main screen, and hardware switches (like +48V phantom power, AIR, and direct monitor) when you plug in a USB audio interface.
- **Full Wi-Fi & network panel**: Live ping, speed, and IP info, one-click Wi-Fi QR sharing and speed tests, quick DNS switching (DHCP, Cloudflare, Google, Custom), and a details page for any network where you can reveal or copy saved passwords, toggle auto-connect, or forget it.
- **Cleaner Bluetooth**: Splits devices into Connected (with battery bars), Paired, and Nearby so finding and managing devices is fast.
- **Fast navigation**: Use your mouse's back and forward side buttons just like a browser, or jump around with keyboard shortcuts (`w`, `b`, `l`, `s`, `d`, `a`, `n`, `m`, `,`, `Esc`, `Alt+Left`/`Alt+Right`).

## Install

```sh
omarchy plugin add https://github.com/Trikooo/omarchy-control-center.git --enable
```

## Update

```sh
omarchy plugin update trikoo.control-center
```

If you previously installed the old `localsend-drop.service` user unit from an earlier version, stop and remove it before using the built-in receiver:

```sh
systemctl --user disable --now localsend-drop.service
rm -f ~/.config/systemd/user/localsend-drop.service ~/.local/share/localsend-drop/localsend_drop.py ~/.local/share/localsend-drop/localsend-drop-symbolic.svg
systemctl --user daemon-reload
omarchy restart shell
```

## Remove

```sh
omarchy plugin remove trikoo.control-center
```

To also remove saved plugin config and LocalSend data:

```sh
rm -f ~/.config/omarchy/control-center.json
rm -rf ~/.config/localsend-drop ~/.local/share/localsend-drop ~/.local/state/localsend-drop
```

## Dependencies

Most of these come with a standard Omarchy install:

- **Required**: `omarchy-shell`, `hyprland`, `python3`, `networkmanager`, `pipewire` / `wireplumber`, `wl-clipboard`, `bluez`
- **Optional**: `alsa-utils` (USB audio interface switches), `hyprsunset` (Night Light warmth), `nvidia-utils` (NVIDIA GPU stats), `btop` ("Open btop" button)

## License & Credits

MIT. See [LICENSE](LICENSE).

Started as a fork of [culcat/ControlCenter](https://github.com/culcat/ControlCenter) and rebuilt for Omarchy.
