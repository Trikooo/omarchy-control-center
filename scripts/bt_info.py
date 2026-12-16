#!/usr/bin/env python3
"""Collect rich Bluetooth device metadata from BlueZ, PipeWire, and UPower."""

import json
import re
import subprocess
import sys


def run(cmd, timeout=3.0):
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return res.stdout if res.returncode == 0 else ""
    except Exception:
        return ""


def parse_pactl_bt_cards():
    """Map uppercase MAC -> {profile, codec, description} from PipeWire/PulseAudio."""
    out = run(["pactl", "list", "cards"])
    cards = {}
    if not out:
        return cards
    blocks = re.split(r"\n(?=Card #)", out)
    for block in blocks:
        if "bluez" not in block.lower():
            continue
        mac = ""
        m = re.search(r'(?:api\.bluez5\.address|device\.string)\s*=\s*"([0-9A-Fa-f:]{17})"', block)
        if m:
            mac = m.group(1).upper()
        else:
            m2 = re.search(r"bluez_card\.([0-9A-Fa-f_]{17})", block)
            if m2:
                mac = m2.group(1).replace("_", ":").upper()
        if not mac:
            continue
        profile_raw = ""
        pm = re.search(r"Active Profile:\s*(.+)", block)
        if pm:
            profile_raw = pm.group(1).strip()
        codec_raw = ""
        cm = re.search(r'api\.bluez5\.codec\s*=\s*"([^"]+)"', block)
        if cm:
            codec_raw = cm.group(1).strip()

        profile_label = ""
        pl = profile_raw.lower()
        if "a2dp" in pl:
            profile_label = "A2DP"
        elif "headset" in pl or "hfp" in pl or "hsp" in pl:
            profile_label = "HFP"
        elif "bap" in pl or "le" in pl:
            profile_label = "LE Audio"
        elif profile_raw and pl != "off":
            profile_label = profile_raw

        codec_map = {
            "sbc": "SBC",
            "sbc_xq": "SBC-XQ",
            "aac": "AAC",
            "ldac": "LDAC",
            "aptx": "aptX",
            "aptx_hd": "aptX HD",
            "aptx_ll": "aptX LL",
            "aptx_ll_duplex": "aptX LL",
            "lc3": "LC3",
            "opus_05": "Opus",
            "msbc": "mSBC",
            "cvsd": "CVSD",
        }
        codec_label = codec_map.get(codec_raw.lower(), codec_raw.upper() if codec_raw else "")
        if not codec_label and profile_raw:
            for k, v in codec_map.items():
                if k in pl:
                    codec_label = v
                    break

        cards[mac] = {
            "profile": profile_label,
            "codec": codec_label,
            "rawProfile": profile_raw,
        }
    return cards


def parse_upower_bt_batteries():
    """Map uppercase MAC -> battery percent from UPower if exposed."""
    out = run(["upower", "-d"])
    batts = {}
    if not out:
        return batts
    blocks = re.split(r"\n(?=Device: )", out)
    for block in blocks:
        m = re.search(r"([0-9A-Fa-f]{2}[:_][0-9A-Fa-f]{2}[:_][0-9A-Fa-f]{2}[:_][0-9A-Fa-f]{2}[:_][0-9A-Fa-f]{2}[:_][0-9A-Fa-f]{2})", block)
        if not m:
            continue
        mac = m.group(1).replace("_", ":").upper()
        pm = re.search(r"percentage:\s*([0-9]+(?:\.[0-9]+)?)%", block)
        if pm:
            batts[mac] = int(round(float(pm.group(1))))
    return batts


def classify_appearance(app_hex, icon_name, name, uuids):
    low = (name + " " + icon_name).lower()
    if app_hex in ("0x0940", "0x0941", "0x0942"):
        return "Earbuds" if ("bud" in low or "sleep" in low or "pod" in low) else "Audio"
    if app_hex in ("0x0943", "0x0944"):
        return "Headphones"
    if "headphone" in low or "headset" in low or "airpod" in low or "soundcore" in low or "sleep" in low or "bud" in low:
        return "Earbuds" if ("bud" in low or "pod" in low or "sleep" in low) else "Headphones"
    if "speaker" in low:
        return "Speaker"
    if "mouse" in low or "trackpad" in low:
        return "Mouse"
    if "keyboard" in low:
        return "Keyboard"
    if "gaming" in low or "gamepad" in low or "controller" in low:
        return "Controller"
    if "phone" in low:
        return "Phone"
    if "audio" in icon_name.lower() or any("a2dp" in u.lower() or "audio" in u.lower() for u in uuids):
        return "Audio"
    return "Bluetooth"


def inspect_device(mac, pactl_cards, upower_batts):
    out = run(["bluetoothctl", "info", mac])
    if not out:
        return None
    name = ""
    icon = ""
    appearance = ""
    address_type = ""
    paired = False
    bonded = False
    trusted = False
    connected = False
    le_connected = False
    rssi = None
    battery = -1
    uuids = []

    hm = re.search(r"Device\s+[0-9A-Fa-f:]{17}\s+\(([^)]+)\)", out)
    if hm:
        address_type = hm.group(1).strip()

    for line in out.splitlines():
        s = line.strip()
        if s.startswith("Name:"):
            name = s.split(":", 1)[1].strip()
        elif s.startswith("Alias:") and not name:
            name = s.split(":", 1)[1].strip()
        elif s.startswith("Icon:"):
            icon = s.split(":", 1)[1].strip()
        elif s.startswith("Appearance:"):
            appearance = s.split(":", 1)[1].strip().split()[0]
        elif s.startswith("Paired:"):
            paired = s.split(":", 1)[1].strip().lower() == "yes"
        elif s.startswith("Bonded:"):
            bonded = s.split(":", 1)[1].strip().lower() == "yes"
        elif s.startswith("Trusted:"):
            trusted = s.split(":", 1)[1].strip().lower() == "yes"
        elif s.startswith("Connected:"):
            connected = s.split(":", 1)[1].strip().lower() == "yes"
        elif s.startswith("LE.Connected:"):
            le_connected = s.split(":", 1)[1].strip().lower() == "yes"
        elif s.startswith("RSSI:"):
            rm = re.search(r"\((-?\d+)\)", s)
            if rm:
                rssi = int(rm.group(1))
        elif s.startswith("Battery Percentage:"):
            bm = re.search(r"\((\d+)\)", s)
            if bm:
                battery = int(bm.group(1))
        elif s.startswith("UUID:"):
            uuids.append(s.split(":", 1)[1].strip())

    mac_u = mac.upper()
    if battery < 0 and mac_u in upower_batts:
        battery = upower_batts[mac_u]

    card = pactl_cards.get(mac_u)
    has_classic_audio = any(
        k in u.lower() for u in uuids for k in ("audio sink", "handsfree", "headset", "a/v remote")
    )
    if le_connected and has_classic_audio:
        transport = "Dual"
    elif le_connected:
        transport = "BLE"
    elif connected:
        transport = "Classic"
    else:
        transport = "BLE" if appearance else "Classic"

    profile = ""
    codec = ""
    if card:
        profile = card.get("profile", "")
        codec = card.get("codec", "")
    elif le_connected and not has_classic_audio:
        profile = "GATT"

    return {
        "address": mac_u,
        "name": name,
        "deviceType": classify_appearance(appearance, icon, name, uuids),
        "transport": transport,
        "profile": profile,
        "codec": codec,
        "rssi": rssi,
        "battery": battery,
        "trusted": trusted,
        "bonded": bonded,
        "paired": paired,
        "connected": connected,
        "addressType": address_type,
    }


def main():
    macs = [a.strip() for a in sys.argv[1:] if re.match(r"^[0-9A-Fa-f:]{17}$", a.strip())]
    if not macs:
        out = run(["bluetoothctl", "devices", "Connected"])
        for line in out.splitlines():
            parts = line.strip().split()
            if len(parts) >= 2 and re.match(r"^[0-9A-Fa-f:]{17}$", parts[1]):
                macs.append(parts[1])

    pactl_cards = parse_pactl_bt_cards()
    upower_batts = parse_upower_bt_batteries()
    result = {}
    for mac in macs:
        info = inspect_device(mac, pactl_cards, upower_batts)
        if info:
            result[info["address"]] = info

    print(json.dumps(result))


if __name__ == "__main__":
    main()
