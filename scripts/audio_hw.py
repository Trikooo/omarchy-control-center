#!/usr/bin/env python3
"""Generic ALSA USB Audio Interface DSP inspector & controller for trikoo.control-center."""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

_CARD_HEADER_RE = re.compile(r"^\s*(\d+)\s+\[([^\]]+)\]:\s+(\S+)\s+-\s+(.+)$")
_NUMID_RE = re.compile(r"^numid=(\d+),iface=([^,]+),name='([^']+)'$")
_ITEM_RE = re.compile(r"^\s*;\s*Item\s+#(\d+)\s+'([^']+)'")


def _find_usb_cards() -> list[dict]:
    cards: list[dict] = []
    try:
        lines = Path("/proc/asound/cards").read_text(encoding="utf-8", errors="ignore").splitlines()
    except Exception:
        return cards

    i = 0
    while i < len(lines):
        m = _CARD_HEADER_RE.match(lines[i])
        if m:
            idx = int(m.group(1))
            cid = m.group(2).strip()
            driver = m.group(3).strip()
            short_name = m.group(4).strip()
            long_desc = lines[i + 1].strip() if i + 1 < len(lines) else ""
            if "usb" in driver.lower() or "usb" in long_desc.lower():
                # Prefer clean friendly name (drop "at usb-..." tail)
                friendly = re.sub(r"\s+at\s+usb-.*$", "", long_desc).strip() or short_name
                cards.append({
                    "index": idx,
                    "id": cid,
                    "shortName": short_name,
                    "name": friendly,
                })
            i += 2
            continue
        i += 1
    return cards


def _parse_amixer_contents(raw: str) -> list[dict]:
    blocks: list[dict] = []
    cur: dict | None = None
    for line in raw.splitlines():
        m = _NUMID_RE.match(line.strip())
        if m:
            if cur is not None:
                blocks.append(cur)
            cur = {
                "numid": int(m.group(1)),
                "iface": m.group(2).strip(),
                "name": m.group(3).strip(),
                "type": "",
                "access": "",
                "items": [],
                "value": "",
            }
            continue
        if cur is None:
            continue
        s = line.strip()
        if s.startswith("; type="):
            tm = re.search(r"type=([^,]+)", s)
            am = re.search(r"access=([^,]+)", s)
            if tm:
                cur["type"] = tm.group(1).strip()
            if am:
                cur["access"] = am.group(1).strip()
        elif s.startswith("; Item #"):
            im = _ITEM_RE.match(line)
            if im:
                cur["items"].append(im.group(2))
        elif s.startswith(": values="):
            cur["value"] = s.split("=", 1)[1].strip()
    if cur is not None:
        blocks.append(cur)
    return blocks


def _classify_control(blk: dict) -> dict | None:
    if blk.get("iface") != "MIXER":
        return None
    if "w" not in blk.get("access", ""):
        return None

    name = blk["name"]
    nl = name.lower()

    # Ignore non-everyday / persistence / internal routing controls
    if "persistence" in nl or "validity" in nl or "sync" in nl or "clock" in nl or "channel map" in nl:
        return None

    ctype = blk.get("type", "")
    numid = blk["numid"]

    if ctype == "BOOLEAN":
        is_on = blk.get("value", "").lower() in ("on", "true", "1")
        if "air" in nl:
            return {"key": "air", "numid": numid, "label": "AIR", "kind": "bool", "value": is_on, "warn": False, "order": 1}
        if "direct monitor" in nl:
            return {"key": "direct_monitor", "numid": numid, "label": "Direct Mon", "kind": "bool", "value": is_on, "warn": False, "order": 2}
        if "phantom" in nl or "48v" in nl:
            return {"key": "phantom", "numid": numid, "label": "+48V", "kind": "bool", "value": is_on, "warn": True, "order": 3}
        if "pad" in nl:
            return {"key": "pad", "numid": numid, "label": "Pad", "kind": "bool", "value": is_on, "warn": False, "order": 4}
        if "safe" in nl:
            return {"key": "safe", "numid": numid, "label": "Safe", "kind": "bool", "value": is_on, "warn": False, "order": 5}
        return None

    if ctype == "ENUMERATED":
        items = blk.get("items", [])
        if not items:
            return None
        try:
            idx = int(blk.get("value", "0").split(",")[0])
        except ValueError:
            idx = 0
        cur_item = items[idx] if 0 <= idx < len(items) else items[0]
        if ("level" in nl or "inst" in nl or "impedance" in nl) and any(x.lower() in ("line", "inst") for x in items):
            in_num = re.search(r"(\d+)", name)
            lbl = f"In {in_num.group(1)}" if in_num else "Level"
            return {
                "key": f"in{in_num.group(1)}_level" if in_num else "level",
                "numid": numid,
                "label": lbl,
                "kind": "enum",
                "value": cur_item,
                "items": items,
                "warn": False,
                "order": 6,
            }
        if "direct monitor" in nl:
            return {
                "key": "direct_monitor",
                "numid": numid,
                "label": "Direct Mon",
                "kind": "enum",
                "value": cur_item,
                "items": items,
                "warn": False,
                "order": 2,
            }
        if "air" in nl:
            return {
                "key": "air",
                "numid": numid,
                "label": "AIR",
                "kind": "enum",
                "value": cur_item,
                "items": items,
                "warn": False,
                "order": 1,
            }
    return None


def probe() -> dict:
    cards = _find_usb_cards()
    for card in cards:
        try:
            raw = subprocess.check_output(
                ["amixer", "-c", str(card["index"]), "contents"],
                text=True,
                stderr=subprocess.DEVNULL,
                timeout=1.5,
            )
        except Exception:
            continue
        blocks = _parse_amixer_contents(raw)
        controls = []
        seen_keys = set()
        for blk in blocks:
            c = _classify_control(blk)
            if c and c["key"] not in seen_keys:
                seen_keys.add(c["key"])
                controls.append(c)
        if controls:
            controls.sort(key=lambda x: (x.get("order", 99), x["numid"]))
            for c in controls:
                c.pop("order", None)
            # Clean vendor name slightly for compact display
            display_name = card["name"].replace("Focusrite ", "")
            return {
                "present": True,
                "cardIndex": card["index"],
                "cardId": card["id"],
                "name": display_name,
                "controls": controls,
            }

    return {"present": False, "cardIndex": -1, "cardId": "", "name": "", "controls": []}


def main() -> int:
    args = sys.argv[1:]
    if len(args) >= 4 and args[0] == "set":
        card_idx = args[1].strip()
        numid = args[2].strip()
        val = args[3].strip()
        if re.fullmatch(r"[0-9]+", card_idx) and re.fullmatch(r"[0-9]+", numid) and re.fullmatch(r"[A-Za-z0-9_. +-]{1,32}", val):
            try:
                subprocess.run(
                    ["amixer", "-c", card_idx, "cset", f"numid={numid}", "--", val],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=1.5,
                    check=False,
                )
            except Exception:
                pass
    print(json.dumps(probe(), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
