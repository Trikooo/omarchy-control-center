#!/usr/bin/env python3
"""Zero-fork streaming system telemetry engine (NVML + /proc) for trikoo.control-center."""

from __future__ import annotations

import ctypes
import json
import os
import re
import select
import subprocess
import sys
import time
from pathlib import Path

_RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR")
if _RUNTIME_DIR and Path(_RUNTIME_DIR).is_dir():
    PREV_CPU_FILE = Path(_RUNTIME_DIR) / "trikoo-cc-cpu.json"
else:
    _FALLBACK_STATE = Path.home() / ".local" / "state" / "omarchy"
    _FALLBACK_STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    PREV_CPU_FILE = _FALLBACK_STATE / "trikoo-cc-cpu.json"


class _NvmlUtilization(ctypes.Structure):
    _fields_ = [("gpu", ctypes.c_uint), ("memory", ctypes.c_uint)]


class _NvmlMemory(ctypes.Structure):
    _fields_ = [
        ("total", ctypes.c_ulonglong),
        ("free", ctypes.c_ulonglong),
        ("used", ctypes.c_ulonglong),
    ]


class NvmlReader:
    def __init__(self) -> None:
        self._lib = None
        self._dev = ctypes.c_void_p()
        self._name = ""
        self._power_limit_w = 0
        try:
            lib = ctypes.CDLL("libnvidia-ml.so.1")
            lib.nvmlInit_v2.argtypes = []
            lib.nvmlInit_v2.restype = ctypes.c_int
            lib.nvmlShutdown.argtypes = []
            lib.nvmlShutdown.restype = ctypes.c_int
            lib.nvmlDeviceGetHandleByIndex_v2.argtypes = [ctypes.c_uint, ctypes.POINTER(ctypes.c_void_p)]
            lib.nvmlDeviceGetHandleByIndex_v2.restype = ctypes.c_int
            lib.nvmlDeviceGetName.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint]
            lib.nvmlDeviceGetName.restype = ctypes.c_int
            lib.nvmlDeviceGetEnforcedPowerLimit.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint)]
            lib.nvmlDeviceGetEnforcedPowerLimit.restype = ctypes.c_int
            lib.nvmlDeviceGetUtilizationRates.argtypes = [ctypes.c_void_p, ctypes.POINTER(_NvmlUtilization)]
            lib.nvmlDeviceGetUtilizationRates.restype = ctypes.c_int
            lib.nvmlDeviceGetTemperature.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_uint)]
            lib.nvmlDeviceGetTemperature.restype = ctypes.c_int
            lib.nvmlDeviceGetMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(_NvmlMemory)]
            lib.nvmlDeviceGetMemoryInfo.restype = ctypes.c_int
            lib.nvmlDeviceGetPowerUsage.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint)]
            lib.nvmlDeviceGetPowerUsage.restype = ctypes.c_int
            lib.nvmlDeviceGetClockInfo.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_uint)]
            lib.nvmlDeviceGetClockInfo.restype = ctypes.c_int

            if lib.nvmlInit_v2() != 0:
                return
            if lib.nvmlDeviceGetHandleByIndex_v2(0, ctypes.byref(self._dev)) != 0:
                lib.nvmlShutdown()
                return
            buf = ctypes.create_string_buffer(96)
            if lib.nvmlDeviceGetName(self._dev, buf, 96) == 0:
                raw = buf.value.decode("utf-8", errors="ignore").strip()
                self._name = raw.replace("NVIDIA GeForce ", "").replace("NVIDIA ", "")
            plim = ctypes.c_uint()
            if lib.nvmlDeviceGetEnforcedPowerLimit(self._dev, ctypes.byref(plim)) == 0:
                self._power_limit_w = int(round(plim.value / 1000.0))
            self._lib = lib
        except Exception:
            self._lib = None

    def close(self) -> None:
        lib = self._lib
        if lib is not None:
            self._lib = None
            try:
                lib.nvmlShutdown()
            except Exception:
                pass

    def __del__(self) -> None:
        try:
            self.close()
        except Exception:
            pass

    def read(self) -> dict:
        if not self._lib:
            return {
                "available": False,
                "name": "",
                "percent": 0,
                "temp": -1,
                "vramUsedGb": 0.0,
                "vramTotalGb": 0.0,
                "vramPercent": 0,
                "powerW": 0,
                "powerLimitW": 0,
                "clockMhz": 0,
            }
        try:
            util = _NvmlUtilization()
            gpu_pct = 0
            if self._lib.nvmlDeviceGetUtilizationRates(self._dev, ctypes.byref(util)) == 0:
                gpu_pct = max(0, min(100, int(util.gpu)))

            temp_c = ctypes.c_uint()
            temp_val = -1
            if self._lib.nvmlDeviceGetTemperature(self._dev, 0, ctypes.byref(temp_c)) == 0:
                temp_val = int(temp_c.value)

            mem = _NvmlMemory()
            v_used = 0.0
            v_tot = 0.0
            v_pct = 0
            if self._lib.nvmlDeviceGetMemoryInfo(self._dev, ctypes.byref(mem)) == 0 and mem.total > 0:
                v_used = round(mem.used / (1024.0 ** 3), 1)
                v_tot = round(mem.total / (1024.0 ** 3), 1)
                v_pct = max(0, min(100, int(round((mem.used / mem.total) * 100.0))))

            pwr = ctypes.c_uint()
            pwr_w = 0
            if self._lib.nvmlDeviceGetPowerUsage(self._dev, ctypes.byref(pwr)) == 0:
                pwr_w = int(round(pwr.value / 1000.0))

            clk = ctypes.c_uint()
            clk_mhz = 0
            if self._lib.nvmlDeviceGetClockInfo(self._dev, 0, ctypes.byref(clk)) == 0:
                clk_mhz = int(clk.value)

            return {
                "available": True,
                "name": self._name,
                "percent": gpu_pct,
                "temp": temp_val,
                "vramUsedGb": v_used,
                "vramTotalGb": v_tot,
                "vramPercent": v_pct,
                "powerW": pwr_w,
                "powerLimitW": self._power_limit_w,
                "clockMhz": clk_mhz,
            }
        except Exception:
            return {
                "available": False,
                "name": "",
                "percent": 0,
                "temp": -1,
                "vramUsedGb": 0.0,
                "vramTotalGb": 0.0,
                "vramPercent": 0,
                "powerW": 0,
                "powerLimitW": 0,
                "clockMhz": 0,
            }


def _find_cpu_temp_path() -> Path | None:
    preferred = ("coretemp", "k10temp", "zenpower", "macsmc_soc_die", "macsmc_hwmon", "cpu_thermal", "acpitz")
    found: dict[str, Path] = {}
    hwmon_root = Path("/sys/class/hwmon")
    if not hwmon_root.exists():
        return None
    for hdir in hwmon_root.iterdir():
        try:
            name = (hdir / "name").read_text(encoding="utf-8").strip().lower()
        except Exception:
            continue
        if name not in preferred:
            continue
        best: Path | None = None
        for tfile in sorted(hdir.glob("temp*_input")):
            lbl_file = tfile.with_name(tfile.name.replace("_input", "_label"))
            lbl = ""
            try:
                lbl = lbl_file.read_text(encoding="utf-8").strip().lower()
            except Exception:
                pass
            if "package" in lbl or "tctl" in lbl or "tdie" in lbl or "soc die" in lbl:
                best = tfile
                break
            if best is None:
                best = tfile
        if best is not None:
            found[name] = best
    for key in preferred:
        if key in found:
            return found[key]
    return None


def _read_cpu_model() -> str:
    try:
        with open("/proc/cpuinfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("model name"):
                    raw = line.split(":", 1)[1].strip()
                    for token in (
                        "12th Gen ", "13th Gen ", "14th Gen ", "11th Gen ",
                        "Intel(R) Core(TM) ", "AMD ", " Processor", "(R)", "(TM)",
                    ):
                        raw = raw.replace(token, "")
                    return " ".join(raw.split())
    except Exception:
        pass
    return ""


_WHOLE_DISK_RE = re.compile(r"^(nvme\d+n\d+|sd[a-z]+|vd[a-z]+|mmcblk\d+)$")
_SKIP_IFACE_PREFIXES = ("lo", "docker", "br-", "veth", "virbr", "podman")
_SKIP_FS_TYPES = {
    "proc", "sysfs", "devtmpfs", "devpts", "tmpfs", "cgroup", "cgroup2",
    "pstore", "bpf", "tracefs", "debugfs", "securityfs", "hugetlbfs",
    "mqueue", "fusectl", "configfs", "ramfs", "autofs", "efivarfs",
    "squashfs", "overlay", "nsfs", "rpc_pipefs", "binfmt_misc",
    "fuse.portal", "fuse.gvfsd-fuse", "fuse.doc",
}


def _find_disk_temp_path() -> Path | None:
    try:
        for hw in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
            name_p = hw / "name"
            if not name_p.is_file():
                continue
            name = name_p.read_text(encoding="utf-8", errors="ignore").strip().lower()
            if name in ("nvme", "drivetemp"):
                t1 = hw / "temp1_input"
                if t1.is_file():
                    return t1
    except Exception:
        pass
    return None


def _read_primary_disk_model() -> str:
    try:
        for blk in sorted(Path("/sys/block").iterdir()):
            if not _WHOLE_DISK_RE.match(blk.name):
                continue
            model_p = blk / "device" / "model"
            if model_p.is_file():
                raw = " ".join(model_p.read_text(encoding="utf-8", errors="ignore").split())
                if raw:
                    return raw
    except Exception:
        pass
    return ""


class TelemetrySampler:
    def __init__(self) -> None:
        self._nvml = NvmlReader()
        self._cpu_temp_path = _find_cpu_temp_path()
        self._disk_temp_path = _find_disk_temp_path()
        self._disk_model = _read_primary_disk_model()
        self._cpu_model = _read_cpu_model()
        self._freq_paths = sorted(Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cpufreq/scaling_cur_freq"))
        self._prev_cpu: dict[str, tuple[int, int]] = {}
        self._prev_net: tuple[float, int, int] | None = None
        self._prev_disk: tuple[float, int, int, int, int, int, int, int] | None = None
        # Prime deltas once for streaming
        self._read_cpu_raw()
        self._read_net_raw()
        self._read_disk_io_raw()

    def _read_cpu_raw(self) -> tuple[int, list[int]]:
        agg_pct = 0
        cores: list[int] = []
        try:
            with open("/proc/stat", "r", encoding="utf-8") as f:
                for line in f:
                    if not line.startswith("cpu"):
                        break
                    parts = line.split()
                    if len(parts) < 8:
                        continue
                    key = parts[0]
                    vals = [int(x) for x in parts[1:9]]
                    idle = vals[3] + vals[4]
                    total = sum(vals)
                    prev = self._prev_cpu.get(key)
                    self._prev_cpu[key] = (idle, total)
                    pct = 0
                    if prev is not None:
                        dt = total - prev[1]
                        di = idle - prev[0]
                        if dt > 0:
                            pct = max(0, min(100, int(round((1.0 - (di / dt)) * 100.0))))
                    elif key == "cpu":
                        # First one-shot fallback from persisted state or loadavg
                        if PREV_CPU_FILE.exists():
                            try:
                                saved = json.loads(PREV_CPU_FILE.read_text(encoding="utf-8"))
                                dt = total - int(saved.get("total", 0))
                                di = idle - int(saved.get("idle", 0))
                                if dt > 0 and int(saved.get("total", 0)) > 0:
                                    pct = max(0, min(100, int(round((1.0 - (di / dt)) * 100.0))))
                            except Exception:
                                pass
                        if pct == 0:
                            c = os.cpu_count() or 1
                            pct = max(0, min(100, int(round((os.getloadavg()[0] / c) * 100.0))))
                    if key == "cpu":
                        agg_pct = pct
                        try:
                            PREV_CPU_FILE.write_text(json.dumps({"idle": idle, "total": total}), encoding="utf-8")
                        except Exception:
                            pass
                    else:
                        cores.append(pct)
        except Exception:
            pass
        return agg_pct, cores

    def _read_cpu_temp(self) -> int:
        if not self._cpu_temp_path:
            return -1
        try:
            val = int(round(int(self._cpu_temp_path.read_text(encoding="utf-8").strip()) / 1000.0))
            return val if 0 < val <= 150 else -1
        except Exception:
            return -1

    def _read_cpu_freq_ghz(self) -> float:
        if not self._freq_paths:
            return 0.0
        vals: list[int] = []
        for p in self._freq_paths:
            try:
                vals.append(int(p.read_text(encoding="utf-8").strip()))
            except Exception:
                continue
        if not vals:
            return 0.0
        # Average of active cores (top half avoids idle E-cores dragging readout too low)
        vals.sort(reverse=True)
        top = vals[: max(1, len(vals) // 2)]
        return round((sum(top) / len(top)) / 1_000_000.0, 2)

    def _read_memory(self) -> dict:
        info: dict[str, int] = {}
        try:
            with open("/proc/meminfo", "r", encoding="utf-8") as f:
                for line in f:
                    parts = line.split()
                    if len(parts) >= 2:
                        info[parts[0].rstrip(":")] = int(parts[1])
            total_kb = info.get("MemTotal", 0)
            avail_kb = info.get("MemAvailable", info.get("MemFree", 0))
            free_kb = info.get("MemFree", 0)
            used_kb = max(0, total_kb - avail_kb)
            cached_kb = max(0, avail_kb - free_kb)
            used_pct = int(round((used_kb / total_kb) * 100.0)) if total_kb > 0 else 0
            cached_pct = int(round((cached_kb / total_kb) * 100.0)) if total_kb > 0 else 0
            return {
                "usedGb": round(used_kb / (1024.0 * 1024.0), 1),
                "cachedGb": round(cached_kb / (1024.0 * 1024.0), 1),
                "totalGb": round(total_kb / (1024.0 * 1024.0), 1),
                "percent": max(0, min(100, used_pct)),
                "cachedPercent": max(0, min(100 - used_pct, cached_pct)),
            }
        except Exception:
            return {"usedGb": 0.0, "cachedGb": 0.0, "totalGb": 0.0, "percent": 0, "cachedPercent": 0}

    def _read_net_raw(self) -> tuple[float, float]:
        now = time.monotonic()
        rx_total = 0
        tx_total = 0
        try:
            with open("/proc/net/dev", "r", encoding="utf-8") as f:
                for line in f:
                    if ":" not in line:
                        continue
                    iface, rest = line.split(":", 1)
                    iface = iface.strip()
                    if not iface or iface.startswith(_SKIP_IFACE_PREFIXES):
                        continue
                    cols = rest.split()
                    if len(cols) >= 9:
                        rx_total += int(cols[0])
                        tx_total += int(cols[8])
        except Exception:
            return 0.0, 0.0

        prev = self._prev_net
        self._prev_net = (now, rx_total, tx_total)
        if prev is None:
            return 0.0, 0.0
        dt = now - prev[0]
        if dt <= 0.05:
            return 0.0, 0.0
        rx_kbps = max(0.0, (rx_total - prev[1]) / dt / 1024.0)
        tx_kbps = max(0.0, (tx_total - prev[2]) / dt / 1024.0)
        return round(rx_kbps, 1), round(tx_kbps, 1)

    def _read_disk_temp(self) -> float:
        if self._disk_temp_path is None:
            return -1.0
        try:
            raw = int(self._disk_temp_path.read_text(encoding="utf-8").strip())
            c = raw / 1000.0 if raw > 200 else float(raw)
            if 0.0 < c < 130.0:
                return round(c, 1)
        except Exception:
            pass
        return -1.0

    def _read_disk_io_raw(self) -> dict:
        now = time.monotonic()
        r_ops = 0
        r_sec = 0
        r_ms = 0
        w_ops = 0
        w_sec = 0
        w_ms = 0
        in_flight = 0
        io_ms = 0
        try:
            with open("/proc/diskstats", "r", encoding="utf-8") as f:
                for line in f:
                    cols = line.split()
                    if len(cols) < 13:
                        continue
                    dev = cols[2]
                    if not _WHOLE_DISK_RE.match(dev):
                        continue
                    r_ops += int(cols[3])
                    r_sec += int(cols[5])
                    r_ms += int(cols[6])
                    w_ops += int(cols[7])
                    w_sec += int(cols[9])
                    w_ms += int(cols[10])
                    in_flight += int(cols[11])
                    io_ms += int(cols[12])
        except Exception:
            return {
                "readKbps": 0.0, "writeKbps": 0.0,
                "readMbps": 0.0, "writeMbps": 0.0,
                "readIops": 0, "writeIops": 0, "iops": 0,
                "readLatencyMs": 0.0, "writeLatencyMs": 0.0, "latencyMs": 0.0,
                "busyPercent": 0, "queueDepth": 0,
            }

        prev = self._prev_disk
        self._prev_disk = (now, r_ops, r_sec, r_ms, w_ops, w_sec, w_ms, io_ms)
        if prev is None:
            return {
                "readKbps": 0.0, "writeKbps": 0.0,
                "readMbps": 0.0, "writeMbps": 0.0,
                "readIops": 0, "writeIops": 0, "iops": 0,
                "readLatencyMs": 0.0, "writeLatencyMs": 0.0, "latencyMs": 0.0,
                "busyPercent": 0, "queueDepth": max(0, in_flight),
            }
        dt = now - prev[0]
        if dt <= 0.05:
            return {
                "readKbps": 0.0, "writeKbps": 0.0,
                "readMbps": 0.0, "writeMbps": 0.0,
                "readIops": 0, "writeIops": 0, "iops": 0,
                "readLatencyMs": 0.0, "writeLatencyMs": 0.0, "latencyMs": 0.0,
                "busyPercent": 0, "queueDepth": max(0, in_flight),
            }

        dr_ops = max(0, r_ops - prev[1])
        dr_sec = max(0, r_sec - prev[2])
        dr_ms = max(0, r_ms - prev[3])
        dw_ops = max(0, w_ops - prev[4])
        dw_sec = max(0, w_sec - prev[5])
        dw_ms = max(0, w_ms - prev[6])
        dio_ms = max(0, io_ms - prev[7])

        # Sectors are 512 bytes
        r_kbps = (dr_sec * 512.0) / dt / 1024.0
        w_kbps = (dw_sec * 512.0) / dt / 1024.0
        r_mbps = r_kbps / 1024.0
        w_mbps = w_kbps / 1024.0
        r_iops = int(round(dr_ops / dt))
        w_iops = int(round(dw_ops / dt))
        r_lat = (dr_ms / dr_ops) if dr_ops > 0 else 0.0
        w_lat = (dw_ms / dw_ops) if dw_ops > 0 else 0.0
        tot_ops = dr_ops + dw_ops
        avg_lat = ((dr_ms + dw_ms) / tot_ops) if tot_ops > 0 else 0.0
        busy_pct = max(0, min(100, int(round((dio_ms / (dt * 1000.0)) * 100.0))))

        return {
            "readKbps": round(r_kbps, 1),
            "writeKbps": round(w_kbps, 1),
            "readMbps": round(r_mbps, 1),
            "writeMbps": round(w_mbps, 1),
            "readIops": r_iops,
            "writeIops": w_iops,
            "iops": r_iops + w_iops,
            "readLatencyMs": round(r_lat, 2 if r_lat < 10.0 else 1),
            "writeLatencyMs": round(w_lat, 2 if w_lat < 10.0 else 1),
            "latencyMs": round(avg_lat, 2 if avg_lat < 10.0 else 1),
            "busyPercent": busy_pct,
            "queueDepth": max(0, in_flight),
        }

    def _read_mounts(self) -> list[dict]:
        mounts: list[dict] = []
        seen_devs: set[str] = set()
        try:
            with open("/proc/mounts", "r", encoding="utf-8") as f:
                lines = f.readlines()
        except Exception:
            return mounts

        candidates: list[tuple[str, str, str]] = []
        for line in lines:
            parts = line.split()
            if len(parts) < 3:
                continue
            dev, mnt, fstype = parts[0], parts[1].replace("\\040", " "), parts[2]
            if fstype in _SKIP_FS_TYPES or not dev.startswith("/dev/"):
                continue
            if mnt.startswith(("/snap/", "/var/lib/docker", "/var/lib/containers")):
                continue
            candidates.append((dev, mnt, fstype))

        # Prioritize "/" first, then shorter mount paths so btrfs subvolumes collapse cleanly
        candidates.sort(key=lambda t: (0 if t[1] == "/" else 1, len(t[1]), t[1]))
        for dev, mnt, fstype in candidates:
            if dev in seen_devs:
                continue
            try:
                st = os.statvfs(mnt)
                total = st.f_blocks * st.f_frsize
                if total < 64 * 1024 * 1024:
                    continue
                avail = st.f_bavail * st.f_frsize
                used = max(0, total - avail)
                pct = max(0, min(100, int(round((used / total) * 100.0))))
                seen_devs.add(dev)
                mounts.append({
                    "mount": mnt,
                    "fsType": fstype,
                    "usedGb": round(used / (1024.0 ** 3), 1),
                    "availGb": round(avail / (1024.0 ** 3), 1),
                    "totalGb": round(total / (1024.0 ** 3), 1),
                    "percent": pct,
                })
                if len(mounts) >= 4:
                    break
            except OSError:
                continue
        return mounts

    def _read_disk(self) -> dict:
        io = self._read_disk_io_raw()
        mounts = self._read_mounts()
        temp = self._read_disk_temp()
        root_mnt = next((m for m in mounts if m["mount"] == "/"), mounts[0] if mounts else None)
        if root_mnt is not None:
            return {
                "usedGb": round(root_mnt["usedGb"], 0),
                "availGb": root_mnt["availGb"],
                "totalGb": round(root_mnt["totalGb"], 0),
                "percent": root_mnt["percent"],
                "fsType": root_mnt["fsType"],
                "model": self._disk_model,
                "temp": temp,
                "mounts": mounts,
                **io,
            }
        try:
            st = os.statvfs("/")
            total = st.f_blocks * st.f_frsize
            avail = st.f_bavail * st.f_frsize
            used = max(0, total - avail)
            pct = int(round((used / total) * 100.0)) if total > 0 else 0
            return {
                "usedGb": round(used / (1024.0 ** 3), 0),
                "availGb": round(avail / (1024.0 ** 3), 1),
                "totalGb": round(total / (1024.0 ** 3), 0),
                "percent": max(0, min(100, pct)),
                "fsType": "",
                "model": self._disk_model,
                "temp": temp,
                "mounts": mounts,
                **io,
            }
        except Exception:
            return {
                "usedGb": 0, "availGb": 0, "totalGb": 0, "percent": 0,
                "fsType": "", "model": self._disk_model, "temp": temp, "mounts": mounts,
                **io,
            }

    def _read_uptime(self) -> str:
        try:
            secs = int(float(Path("/proc/uptime").read_text(encoding="utf-8").split()[0]))
            days, rem = divmod(secs, 86400)
            hours, rem = divmod(rem, 3600)
            mins = rem // 60
            if days > 0:
                return f"{days}d {hours}h"
            if hours > 0:
                return f"{hours}h {mins}m"
            return f"{mins}m"
        except Exception:
            return ""

    @staticmethod
    def _read_proc_identity(pid: int) -> tuple[str, str, int] | None:
        try:
            raw = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8", errors="replace")
            lpar = raw.find("(")
            rpar = raw.rfind(")")
            if lpar < 0 or rpar <= lpar:
                return None
            comm = raw[lpar + 1 : rpar]
            rest = raw[rpar + 2 :].split()
            if len(rest) <= 19 or not rest[19].isdigit():
                return None
            starttime = rest[19]
            uid = os.stat(f"/proc/{pid}").st_uid
            return comm, starttime, uid
        except OSError:
            return None

    def _read_top_processes(self, sort_by: str = "-pcpu", limit: int = 6) -> list[dict]:
        my_pid = os.getpid()
        my_uid = os.getuid()
        try:
            out = subprocess.check_output(
                ["ps", "-eo", "pid,pcpu,pmem", f"--sort={sort_by}", "--no-headers"],
                text=True,
                stderr=subprocess.DEVNULL,
                timeout=1.5,
            )
            rows = []
            for line in out.splitlines():
                parts = line.split()
                if len(parts) < 3:
                    continue
                try:
                    pid = int(parts[0])
                except ValueError:
                    continue
                if pid <= 1 or pid == my_pid:
                    continue
                ident = self._read_proc_identity(pid)
                if ident is None:
                    continue
                comm, starttime, uid = ident
                if comm in ("ps", "sys_metrics.py"):
                    continue
                try:
                    cpu = round(float(parts[1]), 1)
                    mem = round(float(parts[2]), 1)
                except ValueError:
                    continue
                rows.append({
                    "pid": pid,
                    "startTime": starttime,
                    "name": comm,
                    "own": uid == my_uid,
                    "cpu": cpu,
                    "mem": mem,
                })
                if len(rows) >= limit:
                    break
            return rows
        except Exception:
            return []

    def sample(self, include_procs: bool = False) -> dict:
        cpu_pct, cores = self._read_cpu_raw()
        rx_kbps, tx_kbps = self._read_net_raw()
        try:
            load1 = round(os.getloadavg()[0], 2)
        except Exception:
            load1 = 0.0
        payload = {
            "cpu": {
                "percent": cpu_pct,
                "temp": self._read_cpu_temp(),
                "freqGhz": self._read_cpu_freq_ghz(),
                "load1": load1,
                "cores": cores,
            },
            "gpu": self._nvml.read(),
            "ram": self._read_memory(),
            "disk": self._read_disk(),
            "net": {
                "rxKbps": rx_kbps,
                "txKbps": tx_kbps,
            },
            "uptime": self._read_uptime(),
            "cpuModel": self._cpu_model,
        }
        if include_procs:
            top_cpu = self._read_top_processes("-pcpu", 6)
            top_mem = self._read_top_processes("-pmem", 6)
            payload["topProcesses"] = top_cpu
            payload["topProcessesMem"] = top_mem
        return payload


def run_stream() -> int:
    sampler = TelemetrySampler()
    mode = "idle"  # "idle" (2.5s) | "open" (1.0s) | "full" (1.0s + topProcesses)
    # Wait briefly after constructor priming so first emitted CPU/net delta is real
    time.sleep(0.15)
    sys.stdout.write(json.dumps(sampler.sample(False), ensure_ascii=False) + "\n")
    sys.stdout.flush()

    next_tick = time.monotonic() + 2.5
    stdin_fd = sys.stdin.fileno()

    while True:
        wait = max(0.05, next_tick - time.monotonic())
        try:
            readable, _, _ = select.select([stdin_fd], [], [], wait)
        except Exception:
            break

        force_now = False
        if readable:
            raw = os.read(stdin_fd, 4096)
            if not raw:
                # Parent closed stdin -> exit cleanly
                break
            for line in raw.decode("utf-8", errors="ignore").splitlines():
                cmd = line.strip().lower()
                if cmd in ("idle", "open", "full"):
                    if cmd != mode:
                        prev_mode = mode
                        mode = cmd
                        if cmd == "full" or (prev_mode == "idle" and cmd == "open"):
                            force_now = True

        now = time.monotonic()
        if force_now or now >= next_tick:
            try:
                data = sampler.sample(include_procs=(mode == "full"))
                sys.stdout.write(json.dumps(data, ensure_ascii=False) + "\n")
                sys.stdout.flush()
            except BrokenPipeError:
                break
            except Exception:
                pass
            interval = 2.5 if mode == "idle" else 1.0
            next_tick = time.monotonic() + interval

    return 0


def main() -> int:
    if "--stream" in sys.argv[1:]:
        return run_stream()
    full = "--full" in sys.argv[1:]
    sampler = TelemetrySampler()
    time.sleep(0.12)
    print(json.dumps(sampler.sample(full), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
