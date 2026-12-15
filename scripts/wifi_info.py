#!/usr/bin/env python3
"""Comprehensive per-Wi-Fi network inspector & mutator via NetworkManager (nmcli)."""

from __future__ import annotations

import json
import re
import subprocess
import sys

_UUID_RE = re.compile(r"^[0-9a-fA-F-]{8,64}$")


def _run(cmd: list[str], timeout: float = 2.0) -> str:
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=timeout)
    except Exception:
        return ""


def _parse_kv_lines(raw: str) -> dict[str, list[str]]:
    out: dict[str, list[str]] = {}
    for line in raw.splitlines():
        if ":" not in line:
            continue
        k, v = line.split(":", 1)
        k = k.strip()
        v = v.strip()
        if not k or v in ("--", ""):
            continue
        out.setdefault(k, []).append(v)
    return out


def _first(d: dict[str, list[str]], key: str, default: str = "") -> str:
    vals = d.get(key)
    return vals[0] if vals else default


def _split_nmcli_escaped(line: str) -> list[str]:
    fields: list[str] = []
    cur: list[str] = []
    esc = False
    for ch in line:
        if esc:
            cur.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            fields.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    fields.append("".join(cur))
    return fields


def _find_profile_name(ssid: str) -> tuple[str, str]:
    """Return (connection_name, uuid) matching this Wi-Fi SSID if saved."""
    if not ssid:
        return "", ""
    raw = _run(["nmcli", "-t", "-f", "NAME,UUID,TYPE", "connection", "show"])
    candidates: list[tuple[str, str]] = []
    for line in raw.splitlines():
        parts = _split_nmcli_escaped(line)
        if len(parts) < 3:
            continue
        name, uuid, ctype = parts[0], parts[1], parts[2]
        if ctype != "802-11-wireless":
            continue
        if name == ssid:
            return name, uuid
        candidates.append((name, uuid))
    # Fallback: check 802-11-wireless.ssid on each wireless profile
    for name, uuid in candidates:
        if not _UUID_RE.fullmatch(uuid):
            continue
        s = _run(["nmcli", "-g", "802-11-wireless.ssid", "connection", "show", "--", uuid]).strip()
        if s == ssid:
            return name, uuid
    return "", ""


def _find_live_ap(ssid: str) -> dict:
    raw = _run([
        "nmcli", "-t", "-f",
        "IN-USE,SSID,BSSID,MODE,CHAN,FREQ,RATE,SIGNAL,BARS,SECURITY",
        "device", "wifi", "list", "--rescan", "no",
    ])
    best = None
    for line in raw.splitlines():
        parts = _split_nmcli_escaped(line)
        if len(parts) < 10:
            continue
        in_use, row_ssid, bssid, mode, chan, freq, rate, sig, _bars, sec = parts[:10]
        if row_ssid != ssid:
            continue
        rec = {
            "inUse": in_use.strip() == "*",
            "bssid": bssid.strip(),
            "mode": mode.strip(),
            "channel": chan.strip(),
            "freq": freq.strip(),
            "rate": rate.strip(),
            "signal": int(sig) if sig.strip().isdigit() else 0,
            "security": sec.strip() or "Open",
        }
        if best is None or rec["inUse"] or (not best["inUse"] and rec["signal"] > best["signal"]):
            best = rec
    return best or {}


def inspect_wifi(ssid: str) -> dict:
    profile_name, uuid = _find_profile_name(ssid)
    ap = _find_live_ap(ssid)

    res = {
        "ssid": ssid,
        "saved": bool(uuid),
        "profileName": profile_name,
        "uuid": uuid,
        "connected": bool(ap.get("inUse")),
        "autoConnect": True,
        "metered": False,
        "meteredRaw": "unknown",
        "security": ap.get("security", ""),
        "keyMgmt": "",
        "hasPassword": False,
        "bssid": ap.get("bssid", ""),
        "band": "",
        "channel": ap.get("channel", ""),
        "freq": ap.get("freq", ""),
        "rate": ap.get("rate", ""),
        "signal": ap.get("signal", 0),
        "signalDbm": "",
        "iface": "",
        "hwMac": "",
        "ipv4": "",
        "gateway": "",
        "dns": [],
        "ipv6": "",
        "lastConnected": "",
    }

    if res["freq"]:
        try:
            mhz = int(res["freq"].split()[0])
            if mhz >= 5900:
                res["band"] = "6 GHz"
            elif mhz >= 4900:
                res["band"] = "5 GHz"
            elif mhz >= 2400:
                res["band"] = "2.4 GHz"
        except Exception:
            pass

    if uuid and _UUID_RE.fullmatch(uuid):
        raw_conn = _run(["nmcli", "connection", "show", "--", uuid])
        kv = _parse_kv_lines(raw_conn)
        res["autoConnect"] = _first(kv, "connection.autoconnect", "yes").lower() == "yes"
        metered_raw = _first(kv, "connection.metered", "unknown").lower()
        res["meteredRaw"] = metered_raw
        res["metered"] = metered_raw == "yes"
        res["keyMgmt"] = _first(kv, "802-11-wireless-security.key-mgmt")
        res["hasPassword"] = res["keyMgmt"].lower() in ("wpa-psk", "sae")
        if not res["security"] and res["keyMgmt"]:
            km = res["keyMgmt"].lower()
            res["security"] = {
                "wpa-psk": "WPA2-PSK",
                "sae": "WPA3-SAE",
                "wpa-eap": "WPA-Enterprise",
                "owe": "OWE",
            }.get(km, res["keyMgmt"].upper())

        iface = _first(kv, "GENERAL.DEVICES")
        if iface:
            res["iface"] = iface
            res["connected"] = True
        ip4 = _first(kv, "IP4.ADDRESS[1]")
        if ip4:
            res["ipv4"] = ip4
        gw = _first(kv, "IP4.GATEWAY")
        if gw:
            res["gateway"] = gw
        dns_list: list[str] = []
        for idx in range(1, 5):
            dval = _first(kv, f"IP4.DNS[{idx}]")
            if dval and dval not in dns_list:
                dns_list.append(dval)
        res["dns"] = dns_list
        ip6 = _first(kv, "IP6.ADDRESS[1]")
        if ip6:
            res["ipv6"] = ip6

        # Human-readable last connected timestamp
        ts_raw = _run(["nmcli", "-g", "TIMESTAMP-REAL", "connection", "show", "--", uuid]).strip()
        if ts_raw and ts_raw.lower() != "never":
            res["lastConnected"] = ts_raw

        if iface and re.fullmatch(r"[A-Za-z0-9._-]{1,32}", iface):
            dev_raw = _run(["nmcli", "device", "show", "--", iface])
            dkv = _parse_kv_lines(dev_raw)
            res["hwMac"] = _first(dkv, "GENERAL.HWADDR")
            # Pull live dBm / bitrate if active
            if not res["ipv4"]:
                res["ipv4"] = _first(dkv, "IP4.ADDRESS[1]")
            if not res["gateway"]:
                res["gateway"] = _first(dkv, "IP4.GATEWAY")
            if not res["dns"]:
                for idx in range(1, 5):
                    dval = _first(dkv, f"IP4.DNS[{idx}]")
                    if dval:
                        res["dns"].append(dval)

    return res


def get_psk(uuid: str) -> dict:
    clean = str(uuid or "").strip()
    if not _UUID_RE.fullmatch(clean):
        return {"uuid": "", "psk": ""}
    psk = _run(["nmcli", "-s", "-g", "802-11-wireless-security.psk", "connection", "show", "--", clean]).strip()
    return {"uuid": clean, "psk": psk}


def main() -> int:
    args = sys.argv[1:]
    if not args:
        print("{}")
        return 0
    action = args[0]
    if action == "inspect" and len(args) >= 2:
        print(json.dumps(inspect_wifi(args[1]), ensure_ascii=False))
        return 0
    if action == "get-psk" and len(args) >= 2:
        print(json.dumps(get_psk(args[1]), ensure_ascii=False))
        return 0
    if action == "set-autoconnect" and len(args) >= 3:
        uuid, val = args[1].strip(), args[2].strip()
        if _UUID_RE.fullmatch(uuid):
            _run(["nmcli", "connection", "modify", "--", uuid, "connection.autoconnect", "yes" if val == "yes" else "no"])
        ssid = args[3] if len(args) >= 4 else ""
        print(json.dumps(inspect_wifi(ssid) if ssid else {}, ensure_ascii=False))
        return 0
    if action == "set-metered" and len(args) >= 3:
        uuid, val = args[1].strip(), args[2].strip()
        if _UUID_RE.fullmatch(uuid):
            _run(["nmcli", "connection", "modify", "--", uuid, "connection.metered", "yes" if val == "yes" else "no"])
        ssid = args[3] if len(args) >= 4 else ""
        print(json.dumps(inspect_wifi(ssid) if ssid else {}, ensure_ascii=False))
        return 0
    print(json.dumps(inspect_wifi(action), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
