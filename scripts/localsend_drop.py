#!/usr/bin/env python3
"""
localsend-drop: Lightweight LocalSend v2.1 daemon & CLI for Omarchy Linux.

- Speaks official LocalSend v2.1/v2.2 protocol (UDP multicast 224.0.0.167:53317
  + HTTPS/TLS on TCP 53317 with RSA-2048 self-signed certificate).
- Uses native desktop notifications (notify-send --action) for Accept / Always Accept / Reject.
- Remembers trusted devices by their persistent SHA-256 certificate fingerprint
  for zero-click auto-accept.
- Supports sending files to discovered LocalSend peers (e.g. iPhone).
"""

from __future__ import annotations

import fcntl
import hashlib
import html
import http.client
import http.server
import io
import json
import mimetypes
import os
import re
import secrets
import select
import signal
import socket
import socketserver
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
from pathlib import Path
from typing import Any

PROTOCOL_VERSION = "2.1"
MULTICAST_GROUP = "224.0.0.167"
DEFAULT_PORT = 53317
PEER_TTL_SECONDS = 180
PROMPT_TIMEOUT_SECONDS = 60
MAX_HISTORY = 25

CONFIG_DIR = Path.home() / ".config" / "localsend-drop"
CONFIG_FILE = CONFIG_DIR / "config.json"
DATA_DIR = Path.home() / ".local" / "share" / "localsend-drop"
CERT_FILE = DATA_DIR / "cert.pem"
KEY_FILE = DATA_DIR / "key.pem"
_PLUGIN_ICON = Path(__file__).resolve().parent.parent / "localsend-symbolic.svg"
NOTIFY_ICON = str(_PLUGIN_ICON if _PLUGIN_ICON.is_file() else (DATA_DIR / "localsend-drop-symbolic.svg"))
STATE_DIR = Path.home() / ".local" / "state" / "localsend-drop"
HISTORY_FILE = STATE_DIR / "history.json"

_XDG_RUNTIME = os.environ.get("XDG_RUNTIME_DIR")
if _XDG_RUNTIME and Path(_XDG_RUNTIME).is_dir():
    RUNTIME_DIR = Path(_XDG_RUNTIME) / "localsend-drop"
else:
    RUNTIME_DIR = STATE_DIR / "runtime"
STATE_FILE = RUNTIME_DIR / "state.json"
CTL_SOCKET = RUNTIME_DIR / "ctl.sock"
LOCK_FILE = RUNTIME_DIR / "daemon.lock"
DAEMON_REV = 2

MAX_PENDING_PROMPTS = 4
MAX_ACTIVE_SESSIONS = 16
MAX_FILES_PER_SESSION = 500
SESSION_TTL_SECONDS = 1800


def ensure_dirs() -> None:
    for d in (CONFIG_DIR, DATA_DIR, STATE_DIR, RUNTIME_DIR):
        d.mkdir(parents=True, exist_ok=True, mode=0o700)
        try:
            os.chmod(d, 0o700)
        except OSError:
            pass


def atomic_write_json(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".tmp-", suffix=".json", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def default_alias() -> str:
    host = socket.gethostname().split(".")[0].strip()
    if not host or host.lower() in ("localhost", "archlinux", "sandbox"):
        return "Omarchy PC"
    return host


def default_config() -> dict[str, Any]:
    return {
        "alias": default_alias(),
        "deviceModel": "Omarchy Linux",
        "deviceType": "desktop",
        "port": DEFAULT_PORT,
        "saveDir": str(Path.home() / "Downloads"),
        "autostart": False,
        "autoAcceptAll": False,
        "copyTextToClipboard": True,
        "remembered": [],
    }


def load_config() -> dict[str, Any]:
    ensure_dirs()
    cfg = default_config()
    if CONFIG_FILE.exists():
        try:
            with open(CONFIG_FILE, "r", encoding="utf-8") as f:
                loaded = json.load(f)
            if isinstance(loaded, dict):
                cfg.update(loaded)
        except Exception:
            pass
    if not isinstance(cfg.get("remembered"), list):
        cfg["remembered"] = []
    if not cfg.get("alias"):
        cfg["alias"] = default_alias()
    if not cfg.get("saveDir"):
        cfg["saveDir"] = str(Path.home() / "Downloads")
    cfg["port"] = int(cfg.get("port") or DEFAULT_PORT)
    return cfg


def save_config(cfg: dict[str, Any]) -> None:
    ensure_dirs()
    atomic_write_json(CONFIG_FILE, cfg)


def load_history() -> list[dict[str, Any]]:
    if HISTORY_FILE.exists():
        try:
            with open(HISTORY_FILE, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, list):
                return data[:MAX_HISTORY]
        except Exception:
            pass
    return []


def save_history(items: list[dict[str, Any]]) -> None:
    ensure_dirs()
    atomic_write_json(HISTORY_FILE, items[:MAX_HISTORY])


def ensure_certificate() -> tuple[Path, Path, str]:
    """Ensure a persistent RSA-2048 self-signed cert exists and return (cert, key, sha256_der_upper)."""
    ensure_dirs()
    if not CERT_FILE.exists() or not KEY_FILE.exists():
        cmd = [
            "openssl",
            "req",
            "-x509",
            "-newkey",
            "rsa:2048",
            "-nodes",
            "-keyout",
            str(KEY_FILE),
            "-out",
            str(CERT_FILE),
            "-days",
            "3650",
            "-subj",
            "/CN=LocalSend User/O=LocalSend",
        ]
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, umask=0o077)
        os.chmod(KEY_FILE, 0o600)
        os.chmod(CERT_FILE, 0o644)

    pem_text = CERT_FILE.read_text(encoding="utf-8")
    der_bytes = ssl.PEM_cert_to_DER_cert(pem_text)
    fingerprint = hashlib.sha256(der_bytes).hexdigest().upper()
    return CERT_FILE, KEY_FILE, fingerprint


_FP_HEX_RE = re.compile(r"^[0-9A-F]{64}$")


def fetch_peer_cert_fingerprint(ip: str, port: int, timeout: float = 2.5) -> str:
    """Connect to a peer's LocalSend HTTPS listener, complete TLS handshake, and return SHA-256(DER)."""
    try:
        p = int(port)
    except (TypeError, ValueError):
        return ""
    if not ip or not (1024 <= p <= 65535):
        return ""
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    raw_sock: socket.socket | None = None
    tls_sock: ssl.SSLSocket | None = None
    try:
        raw_sock = socket.create_connection((ip, p), timeout=timeout)
        tls_sock = ctx.wrap_socket(raw_sock, server_hostname=ip, do_handshake_on_connect=False)
        _do_tls_handshake_with_deadline(tls_sock, time.monotonic() + timeout)
        der = tls_sock.getpeercert(binary_form=True)
        if not der:
            return ""
        return hashlib.sha256(der).hexdigest().upper()
    except Exception:
        return ""
    finally:
        for s in (tls_sock, raw_sock):
            if s is not None:
                try:
                    s.close()
                except OSError:
                    pass


def verify_peer_certificate(ip: str, port: int, expected_fp: str, timeout: float = 2.5) -> bool:
    """Verify via TLS handshake that (ip, port) proves possession of the private key for expected_fp."""
    fp = str(expected_fp or "").strip().upper()
    if not _FP_HEX_RE.fullmatch(fp):
        return False
    actual = fetch_peer_cert_fingerprint(ip, port, timeout=timeout)
    return bool(actual) and secrets.compare_digest(actual, fp)


def get_lan_ip() -> str:
    """Best-effort primary non-loopback IPv4 address."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.connect(("192.0.2.1", 80))
            ip = s.getsockname()[0]
            if ip and not ip.startswith("127."):
                return ip
        finally:
            s.close()
    except Exception:
        pass
    try:
        out = subprocess.check_output(["ip", "-4", "-o", "addr", "show", "scope", "global"], text=True, timeout=2)
        for line in out.splitlines():
            parts = line.split()
            for i, p in enumerate(parts):
                if p == "inet" and i + 1 < len(parts):
                    return parts[i + 1].split("/")[0]
    except Exception:
        pass
    return "127.0.0.1"


def format_size(num_bytes: int) -> str:
    n = float(max(0, int(num_bytes)))
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024.0 or unit == "TB":
            if unit == "B":
                return f"{int(n)} B"
            return f"{n:.1f} {unit}"
        n /= 1024.0
    return f"{int(num_bytes)} B"


def sanitize_filename(name: str) -> str:
    # Strip any path components and control chars
    raw = str(name or "file").replace("\\", "/")
    base = raw.split("/")[-1].strip()
    base = re.sub(r"[\x00-\x1f\x7f]", "", base)
    if not base or base in (".", ".."):
        base = f"localsend-{int(time.time())}"
    return base[:240]


def unique_dest_path(save_dir: Path, filename: str) -> Path:
    save_dir.mkdir(parents=True, exist_ok=True)
    clean = sanitize_filename(filename)
    candidate = save_dir / clean
    if not candidate.exists():
        return candidate
    stem = candidate.stem
    suffix = candidate.suffix
    # Handle compound extensions like .tar.gz
    if clean.endswith(".tar.gz"):
        stem = clean[:-7]
        suffix = ".tar.gz"
    for i in range(1, 10000):
        c = save_dir / f"{stem} ({i}){suffix}"
        if not c.exists():
            return c
    return save_dir / f"{stem}-{secrets.token_hex(4)}{suffix}"


def copy_to_clipboard(text: str) -> bool:
    try:
        proc = subprocess.Popen(
            ["wl-copy"],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        assert proc.stdin is not None
        proc.stdin.write(text.encode("utf-8"))
        proc.stdin.close()
        return True
    except Exception:
        return False


def make_client_ssl_context(cert_file: Path, key_file: Path) -> ssl.SSLContext:
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    ctx.load_cert_chain(certfile=str(cert_file), keyfile=str(key_file))
    return ctx


def http_json_request(
    ip: str,
    port: int,
    protocol: str,
    method: str,
    path: str,
    body: dict[str, Any] | None,
    cert_file: Path,
    key_file: Path,
    timeout: float = 10.0,
) -> tuple[int, dict[str, Any] | None]:
    conn: http.client.HTTPConnection
    if protocol == "https":
        ctx = make_client_ssl_context(cert_file, key_file)
        conn = http.client.HTTPSConnection(ip, port, timeout=timeout, context=ctx)
    else:
        conn = http.client.HTTPConnection(ip, port, timeout=timeout)
    try:
        headers = {"Accept": "application/json"}
        payload = None
        if body is not None:
            payload = json.dumps(body).encode("utf-8")
            headers["Content-Type"] = "application/json; charset=utf-8"
        conn.request(method, path, body=payload, headers=headers)
        resp = conn.getresponse()
        raw = resp.read()
        data = None
        if raw:
            try:
                data = json.loads(raw.decode("utf-8", errors="replace"))
            except Exception:
                data = None
        return resp.status, data
    finally:
        try:
            conn.close()
        except Exception:
            pass


def show_received_notification(sender_alias: str, saved_paths: list[Path], text_preview: str | None = None) -> None:
    """Show a desktop notification with Open / Open Folder actions in a background thread."""
    def _worker() -> None:
        try:
            if text_preview is not None and not saved_paths:
                snippet = text_preview.strip().replace("\n", " ")
                if len(snippet) > 120:
                    snippet = snippet[:117] + "…"
                subprocess.run(
                    [
                        "notify-send",
                        "-a", "LocalSend",
                        "-i", NOTIFY_ICON,
                        "--",
                        f"Text from {sender_alias}",
                        html.escape(f"Copied to clipboard: {snippet}"),
                    ],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=10,
                )
                return

            if len(saved_paths) == 1:
                p = saved_paths[0]
                size_str = format_size(p.stat().st_size) if p.exists() else ""
                body = f"{p.name} ({size_str})" if size_str else p.name
                res = subprocess.run(
                    [
                        "notify-send",
                        "-a", "LocalSend",
                        "-i", NOTIFY_ICON,
                        "--wait",
                        "--action=open=Open",
                        "--action=folder=Show Folder",
                        "--",
                        f"Received from {sender_alias}",
                        html.escape(body),
                    ],
                    capture_output=True,
                    text=True,
                    timeout=30,
                )
                action = (res.stdout or "").strip()
                if action == "open":
                    subprocess.Popen(["xdg-open", str(p)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                elif action == "folder":
                    subprocess.Popen(["xdg-open", str(p.parent)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            elif saved_paths:
                total = sum(p.stat().st_size for p in saved_paths if p.exists())
                body = f"{len(saved_paths)} files ({format_size(total)}) saved to {saved_paths[0].parent.name}"
                res = subprocess.run(
                    [
                        "notify-send",
                        "-a", "LocalSend",
                        "-i", NOTIFY_ICON,
                        "--wait",
                        "--action=folder=Open Folder",
                        "--",
                        f"Received from {sender_alias}",
                        html.escape(body),
                    ],
                    capture_output=True,
                    text=True,
                    timeout=30,
                )
                if (res.stdout or "").strip() == "folder":
                    subprocess.Popen(
                        ["xdg-open", str(saved_paths[0].parent)],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )
        except Exception:
            pass

    threading.Thread(target=_worker, daemon=True).start()


def send_simple_notification(title: str, body: str, urgency: str = "normal") -> None:
    try:
        subprocess.Popen(
            ["notify-send", "-a", "LocalSend", "-i", NOTIFY_ICON, "-u", urgency, "--", title, html.escape(body)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except Exception:
        pass


def make_progress_bar(percent: int, width: int = 20) -> str:
    pct = max(0, min(100, int(percent)))
    filled = int(round((pct / 100.0) * width))
    return ("━" * filled) + ("─" * (width - filled))


def dbus_notify(
    summary: str,
    body: str,
    replaces_id: int = 0,
    actions: list[str] | None = None,
    sticky: bool = True,
    transient: bool = True,
    timeout_ms: int = 0,
    urgency: int = 1,
) -> int:
    """Call org.freedesktop.Notifications.Notify via gdbus and return the notification id."""
    act_list = actions or []
    act_gv = "[" + ", ".join(json.dumps(str(a)) for a in act_list) + "]"
    hints_parts: list[str] = [
        f'"image-path": <{json.dumps(NOTIFY_ICON)}>',
        f'"urgency": <byte {int(urgency)}>',
    ]
    if sticky:
        hints_parts.append('"omarchy-sticky": <true>')
    else:
        hints_parts.append('"omarchy-sticky": <false>')
    if transient:
        hints_parts.append('"transient": <true>')
    else:
        hints_parts.append('"transient": <false>')
    hints_gv = "{" + ", ".join(hints_parts) + "}"
    try:
        res = subprocess.run(
            [
                "gdbus", "call", "--session",
                "--dest", "org.freedesktop.Notifications",
                "--object-path", "/org/freedesktop/Notifications",
                "--method", "org.freedesktop.Notifications.Notify",
                "--",
                "LocalSend",
                str(int(replaces_id)),
                "",
                summary,
                html.escape(body),
                act_gv,
                hints_gv,
                str(int(timeout_ms)),
            ],
            capture_output=True,
            text=True,
            timeout=3,
        )
        m = re.search(r"uint32\s+(\d+)", res.stdout or "")
        if m:
            return int(m.group(1))
    except Exception:
        pass
    return replaces_id


def dbus_close_notification(nid: int) -> None:
    if nid <= 0:
        return
    try:
        subprocess.run(
            [
                "gdbus", "call", "--session",
                "--dest", "org.freedesktop.Notifications",
                "--object-path", "/org/freedesktop/Notifications",
                "--method", "org.freedesktop.Notifications.CloseNotification",
                str(int(nid)),
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=2,
        )
    except Exception:
        pass


class NotificationDismissWatcher:
    """Watches org.freedesktop.Notifications for NotificationClosed and ActionInvoked."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._close_cbs: dict[int, Any] = {}
        self._action_cbs: dict[int, Any] = {}
        self._proc: subprocess.Popen[str] | None = None
        self._started = False

    def start(self) -> None:
        with self._lock:
            if self._started:
                return
            self._started = True
        threading.Thread(target=self._loop, daemon=True).start()

    def register(self, nid: int, on_close: Any = None, on_action: Any = None) -> None:
        if nid <= 0:
            return
        self.start()
        with self._lock:
            if on_close is not None:
                self._close_cbs[nid] = on_close
            if on_action is not None:
                self._action_cbs[nid] = on_action

    def unregister(self, nid: int) -> None:
        with self._lock:
            self._close_cbs.pop(nid, None)
            self._action_cbs.pop(nid, None)

    def stop(self) -> None:
        with self._lock:
            p = self._proc
        if p:
            try:
                p.terminate()
            except Exception:
                pass

    def _loop(self) -> None:
        re_closed = re.compile(r"NotificationClosed\s*\(uint32\s+(\d+),\s*uint32\s+(\d+)\)")
        re_action = re.compile(r"ActionInvoked\s*\(uint32\s+(\d+),\s*'([^']*)'\)")
        try:
            proc = subprocess.Popen(
                [
                    "gdbus", "monitor", "--session",
                    "--dest", "org.freedesktop.Notifications",
                    "--object-path", "/org/freedesktop/Notifications",
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
            with self._lock:
                self._proc = proc
            assert proc.stdout is not None
            for line in proc.stdout:
                m_act = re_action.search(line)
                if m_act:
                    nid = int(m_act.group(1))
                    action = m_act.group(2)
                    if action == "hide":
                        self._fire_close(nid)
                    else:
                        self._fire_action(nid, action)
                    continue
                m_cls = re_closed.search(line)
                if m_cls:
                    nid = int(m_cls.group(1))
                    self._fire_close(nid)
        except Exception:
            pass

    def _fire_close(self, nid: int) -> None:
        with self._lock:
            cb = self._close_cbs.pop(nid, None)
            self._action_cbs.pop(nid, None)
        if cb is not None:
            try:
                cb()
            except Exception:
                pass

    def _fire_action(self, nid: int, action: str) -> None:
        with self._lock:
            cb = self._action_cbs.get(nid)
        if cb is not None:
            try:
                cb(action)
            except Exception:
                pass


class TransferToast:
    """Pool-wide in-place progress notification that morphs cleanly into the completion toast."""

    def __init__(self, watcher: NotificationDismissWatcher, direction: str, peer_alias: str, show_immediately: bool = False) -> None:
        self.watcher = watcher
        self.direction = direction
        self.peer_alias = peer_alias
        self.show_immediately = show_immediately
        self.started_at = time.monotonic()
        self.last_emit = 0.0
        self.nid = 0
        self.hidden = False
        self.closed = False
        self._lock = threading.Lock()
        self._io_lock = threading.Lock()

    def _on_dismissed(self) -> None:
        with self._lock:
            self.hidden = True
            self.nid = 0

    def update(
        self,
        file_name: str,
        files_done: int,
        files_total: int,
        bytes_done: int,
        total_bytes: int,
        waiting: bool = False,
        force: bool = False,
    ) -> None:
        with self._io_lock:
            with self._lock:
                if self.hidden or self.closed:
                    return
                now = time.monotonic()
                if not self.show_immediately and self.nid == 0 and not force:
                    if total_bytes < 2 * 1024 * 1024 and (now - self.started_at) < 0.35:
                        return
                if self.nid != 0 and not force and (now - self.last_emit) < 0.4:
                    return
                self.last_emit = now
                cur_nid = self.nid

            verb = "Sending" if self.direction == "send" else "Receiving"
            if files_total > 1:
                summary = f"{verb} {files_total} files"
            else:
                short_name = file_name if len(file_name) <= 28 else (file_name[:17] + "…" + file_name[-8:])
                summary = f"{verb} {short_name}" if short_name else f"{verb} from {self.peer_alias}"

            if waiting:
                body = f"Waiting for {self.peer_alias}…"
            else:
                pct = int(min(100, round((bytes_done * 100.0) / total_bytes))) if total_bytes > 0 else 0
                body = f"{format_size(bytes_done)} / {format_size(total_bytes)} · {pct}%\n{make_progress_bar(pct)}"

            new_nid = dbus_notify(
                summary=summary,
                body=body,
                replaces_id=cur_nid,
                actions=["hide", "Hide"],
                sticky=True,
                transient=True,
                timeout_ms=0,
            )
            with self._lock:
                if self.hidden or self.closed:
                    return
                if new_nid > 0 and new_nid != self.nid:
                    self.nid = new_nid
                    self.watcher.register(new_nid, on_close=self._on_dismissed)

    def complete(
        self,
        summary: str,
        body: str,
        actions: list[str] | None = None,
        on_action: Any = None,
        timeout_ms: int = 5000,
        urgency: int = 1,
    ) -> None:
        """Replace the active progress toast in-place with a normal auto-expiring completion toast."""
        with self._io_lock:
            with self._lock:
                self.closed = True
                cur_nid = 0 if self.hidden else self.nid
                self.nid = 0
            if cur_nid > 0:
                self.watcher.unregister(cur_nid)
            final_nid = dbus_notify(
                summary=summary,
                body=body,
                replaces_id=cur_nid,
                actions=actions,
                sticky=False,
                transient=False,
                timeout_ms=timeout_ms,
                urgency=urgency,
            )
            if final_nid > 0 and on_action is not None:
                self.watcher.register(final_nid, on_action=on_action)

    def finish(self) -> None:
        with self._io_lock:
            with self._lock:
                self.closed = True
                nid = self.nid
                self.nid = 0
            if nid > 0:
                self.watcher.unregister(nid)
                dbus_close_notification(nid)


def _pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def collect_outbound_transfers() -> list[dict[str, Any]]:
    transfers: list[dict[str, Any]] = []
    if not RUNTIME_DIR.exists():
        return transfers
    for p in sorted(RUNTIME_DIR.glob("outbound-*.json")):
        try:
            data = json.loads(p.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                continue
            pid = int(data.get("pid") or 0)
            if not _pid_alive(pid):
                p.unlink(missing_ok=True)
                continue
            transfers.append(data)
        except Exception:
            continue
    return transfers


class LocalSendDaemon:
    def __init__(self) -> None:
        ensure_dirs()
        self.lock = threading.RLock()
        self.cfg = load_config()
        self.autostart = is_autostart_enabled()
        self.cert_file, self.key_file, self.fingerprint = ensure_certificate()
        self.history: list[dict[str, Any]] = load_history()
        self.peers: dict[str, dict[str, Any]] = {}
        self.sessions: dict[str, dict[str, Any]] = {}
        self.pending_prompts: dict[str, subprocess.Popen[str]] = {}
        self.notify_watcher = NotificationDismissWatcher()
        self.stop_event = threading.Event()
        self.error: str = ""
        self.httpd: ThreadingHTTPSServer | None = None
        self.mcast_sock: socket.socket | None = None
        self.ctl_sock: socket.socket | None = None

    def device_info(self, include_port: bool = True, announce: bool | None = None) -> dict[str, Any]:
        with self.lock:
            info: dict[str, Any] = {
                "alias": self.cfg["alias"],
                "version": PROTOCOL_VERSION,
                "deviceModel": self.cfg.get("deviceModel", "Omarchy Linux"),
                "deviceType": self.cfg.get("deviceType", "desktop"),
                "fingerprint": self.fingerprint,
                "protocol": "https",
                "download": False,
            }
            if include_port:
                info["port"] = self.cfg["port"]
            if announce is not None:
                info["announce"] = announce
            return info

    def is_remembered(self, fingerprint: str) -> bool:
        fp = (fingerprint or "").strip().upper()
        if not fp:
            return False
        with self.lock:
            for item in self.cfg.get("remembered", []):
                if str(item.get("fingerprint", "")).strip().upper() == fp:
                    return True
        return False

    def remember_device(self, fingerprint: str, alias: str, device_model: str = "", device_type: str = "mobile") -> None:
        fp = (fingerprint or "").strip().upper()
        if not fp:
            return
        with self.lock:
            remembered = [
                item for item in self.cfg.get("remembered", [])
                if str(item.get("fingerprint", "")).strip().upper() != fp
            ]
            remembered.insert(0, {
                "fingerprint": fp,
                "alias": alias or "Unknown Device",
                "deviceModel": device_model or "",
                "deviceType": device_type or "mobile",
                "addedAt": int(time.time()),
            })
            self.cfg["remembered"] = remembered
            save_config(self.cfg)
        self.write_state()

    def record_peer(self, info: dict[str, Any], ip: str) -> None:
        fp = str(info.get("fingerprint") or "").strip().upper()
        if not fp or fp == self.fingerprint:
            return
        now = time.time()
        with self.lock:
            existing = self.peers.get(fp, {})
            self.peers[fp] = {
                "fingerprint": fp,
                "shortFingerprint": fp[:8],
                "alias": str(info.get("alias") or existing.get("alias") or ip),
                "deviceModel": str(info.get("deviceModel") or existing.get("deviceModel") or ""),
                "deviceType": str(info.get("deviceType") or existing.get("deviceType") or "desktop"),
                "ip": ip,
                "port": int(info.get("port") or existing.get("port") or DEFAULT_PORT),
                "protocol": str(info.get("protocol") or existing.get("protocol") or "https"),
                "version": str(info.get("version") or existing.get("version") or PROTOCOL_VERSION),
                "lastSeen": int(now),
            }
            # Refresh alias in remembered list if this trusted device renamed itself
            changed = False
            for rem in self.cfg.get("remembered", []):
                if str(rem.get("fingerprint", "")).strip().upper() == fp:
                    new_alias = self.peers[fp]["alias"]
                    new_model = self.peers[fp]["deviceModel"]
                    if new_alias and rem.get("alias") != new_alias:
                        rem["alias"] = new_alias
                        changed = True
                    if new_model and not rem.get("deviceModel"):
                        rem["deviceModel"] = new_model
                        changed = True
            if changed:
                save_config(self.cfg)
        self.write_state()

    def prune_peers(self) -> None:
        cutoff = time.time() - PEER_TTL_SECONDS
        with self.lock:
            stale = [fp for fp, p in self.peers.items() if p.get("lastSeen", 0) < cutoff]
            for fp in stale:
                del self.peers[fp]
        if stale:
            self.write_state()

    def add_history(self, entry: dict[str, Any]) -> None:
        with self.lock:
            self.history.insert(0, entry)
            self.history = self.history[:MAX_HISTORY]
            save_history(self.history)
        self.write_state()

    def write_state(self) -> None:
        with self.lock:
            remembered_fps = {
                str(r.get("fingerprint", "")).strip().upper()
                for r in self.cfg.get("remembered", [])
            }
            peers_out = []
            for fp, p in sorted(self.peers.items(), key=lambda kv: -kv[1].get("lastSeen", 0)):
                row = dict(p)
                row["isRemembered"] = fp in remembered_fps
                peers_out.append(row)

            active_transfers: list[dict[str, Any]] = []
            for sid, sess in self.sessions.items():
                if sess.get("cancelled"):
                    continue
                sfiles = list(sess.get("files", {}).values())
                total_bytes = sum(int(f.get("size") or 0) for f in sfiles)
                bytes_rx = sum(int(f.get("bytesReceived") or 0) for f in sfiles)
                files_done = sum(1 for f in sfiles if f.get("done"))
                current_file = sess.get("currentFile") or (sfiles[0].get("fileName", "") if sfiles else "")
                pct = int(min(100, round((bytes_rx * 100.0) / total_bytes))) if total_bytes > 0 else 0
                active_transfers.append({
                    "id": sid,
                    "direction": "receive",
                    "peerAlias": sess.get("senderAlias", "Device"),
                    "fileName": current_file,
                    "filesDone": files_done,
                    "filesTotal": len(sfiles),
                    "bytesTransferred": bytes_rx,
                    "totalBytes": total_bytes,
                    "percent": pct,
                    "status": "transferring" if bytes_rx > 0 else "waiting",
                })
            active_transfers.extend(collect_outbound_transfers())

            state = {
                "running": not self.stop_event.is_set(),
                "autostart": self.autostart,
                "pid": os.getpid(),
                "alias": self.cfg["alias"],
                "deviceModel": self.cfg.get("deviceModel", "Omarchy Linux"),
                "ip": get_lan_ip(),
                "port": self.cfg["port"],
                "saveDir": self.cfg["saveDir"],
                "fingerprint": self.fingerprint,
                "shortFingerprint": self.fingerprint[:8],
                "autoAcceptAll": bool(self.cfg.get("autoAcceptAll", False)),
                "copyTextToClipboard": bool(self.cfg.get("copyTextToClipboard", True)),
                "peers": peers_out,
                "remembered": self.cfg.get("remembered", []),
                "recent": self.history[:10],
                "activeTransfers": active_transfers,
                "error": self.error,
                "updatedAt": int(time.time()),
            }
        try:
            atomic_write_json(STATE_FILE, state)
        except Exception:
            pass

    def reload_config(self) -> None:
        with self.lock:
            self.cfg = load_config()
            self.autostart = is_autostart_enabled()
            self.history = load_history()
        self.write_state()
        self.send_multicast_announce(announce=True)

    def send_multicast_announce(self, announce: bool = True) -> None:
        payload = json.dumps(self.device_info(include_port=True, announce=announce)).encode("utf-8")
        try:
            sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
            sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
            lan_ip = get_lan_ip()
            if lan_ip and not lan_ip.startswith("127."):
                try:
                    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(lan_ip))
                except OSError:
                    pass
            sock.sendto(payload, (MULTICAST_GROUP, self.cfg["port"]))
            sock.close()
        except Exception:
            pass

    def announce_burst(self) -> None:
        def _burst() -> None:
            for delay in (0.0, 0.25, 0.6):
                if self.stop_event.is_set():
                    return
                if delay:
                    time.sleep(delay)
                self.send_multicast_announce(announce=True)
        threading.Thread(target=_burst, daemon=True).start()

    def reply_to_peer_announce(self, peer_info: dict[str, Any], peer_ip: str) -> None:
        def _reply() -> None:
            peer_port = int(peer_info.get("port") or DEFAULT_PORT)
            peer_proto = str(peer_info.get("protocol") or "https")
            try:
                status, resp = http_json_request(
                    peer_ip,
                    peer_port,
                    peer_proto,
                    "POST",
                    "/api/localsend/v2/register",
                    self.device_info(include_port=True),
                    self.cert_file,
                    self.key_file,
                    timeout=3.0,
                )
                if status == 200 and isinstance(resp, dict):
                    merged = dict(peer_info)
                    merged.update(resp)
                    self.record_peer(merged, peer_ip)
                    return
            except Exception:
                pass
            # Fallback to UDP multicast non-announce response
            self.send_multicast_announce(announce=False)

        threading.Thread(target=_reply, daemon=True).start()

    def multicast_loop(self) -> None:
        port = self.cfg["port"]
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        if hasattr(socket, "SO_REUSEPORT"):
            try:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
            except OSError:
                pass
        try:
            sock.bind(("", port))
        except OSError as exc:
            self.error = f"UDP port {port} bind failed: {exc}"
            self.write_state()
            return

        # Join multicast group on INADDR_ANY and active LAN IP
        for iface in ("0.0.0.0", get_lan_ip()):
            try:
                mreq = struct.pack("4s4s", socket.inet_aton(MULTICAST_GROUP), socket.inet_aton(iface))
                sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
            except OSError:
                pass

        sock.settimeout(1.0)
        self.mcast_sock = sock
        last_announce = 0.0
        last_prune = 0.0

        while not self.stop_event.is_set():
            now = time.time()
            if now - last_announce >= 30.0:
                self.send_multicast_announce(announce=True)
                last_announce = now
            if now - last_prune >= 20.0:
                self.prune_peers()
                last_prune = now
            try:
                data, addr = sock.recvfrom(65535)
            except socket.timeout:
                continue
            except OSError:
                break

            try:
                msg = json.loads(data.decode("utf-8", errors="ignore"))
                if not isinstance(msg, dict):
                    continue
                fp = str(msg.get("fingerprint") or "").strip().upper()
                if not fp or fp == self.fingerprint:
                    continue
                peer_ip = addr[0]
                self.record_peer(msg, peer_ip)
                if msg.get("announce") is True or msg.get("announcement") is True:
                    self.reply_to_peer_announce(msg, peer_ip)
            except Exception:
                continue

        try:
            sock.close()
        except OSError:
            pass

    def ctl_loop(self) -> None:
        if CTL_SOCKET.exists():
            try:
                CTL_SOCKET.unlink()
            except OSError:
                pass
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.bind(str(CTL_SOCKET))
        os.chmod(CTL_SOCKET, 0o600)
        sock.listen(8)
        sock.settimeout(1.0)
        self.ctl_sock = sock

        while not self.stop_event.is_set():
            try:
                conn, _ = sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            try:
                conn.settimeout(2.0)
                raw = conn.recv(4096).decode("utf-8", errors="ignore").strip()
                cmd = json.loads(raw) if raw else {}
                action = cmd.get("action", "")
                if action == "scan":
                    self.announce_burst()
                    conn.sendall(b'{"ok":true}\n')
                elif action == "reload":
                    self.reload_config()
                    conn.sendall(b'{"ok":true}\n')
                elif action == "sync":
                    self.write_state()
                    conn.sendall(b'{"ok":true}\n')
                elif action == "ping":
                    conn.sendall(json.dumps({"ok": True, "rev": DAEMON_REV}).encode("utf-8") + b"\n")
                elif action == "stop":
                    conn.sendall(b'{"ok":true}\n')
                    self.stop_event.set()
                    if self.httpd:
                        threading.Thread(target=self.httpd.shutdown, daemon=True).start()
                else:
                    conn.sendall(b'{"ok":false,"error":"unknown"}\n')
            except Exception as exc:
                try:
                    conn.sendall(json.dumps({"ok": False, "error": str(exc)}).encode("utf-8"))
                except Exception:
                    pass
            finally:
                try:
                    conn.close()
                except OSError:
                    pass

        try:
            sock.close()
            if CTL_SOCKET.exists():
                CTL_SOCKET.unlink()
        except OSError:
            pass

    def ask_user_consent(self, sender_info: dict[str, Any], files: dict[str, Any], prompt_key: str) -> str:
        """
        Display a native Omarchy notification with Accept / Always Accept / Reject.
        Returns "accept", "always", or "reject".
        """
        alias = str(sender_info.get("alias") or "Unknown Device")
        model = str(sender_info.get("deviceModel") or "")
        sender_label = f"{alias} ({model})" if model and model.lower() not in alias.lower() else alias

        file_list = list(files.values())
        total_size = sum(int(f.get("size") or 0) for f in file_list)
        if len(file_list) == 1:
            f0 = file_list[0]
            if f0.get("fileType") == "text/plain" and f0.get("preview"):
                snippet = str(f0["preview"]).strip().replace("\n", " ")
                if len(snippet) > 90:
                    snippet = snippet[:87] + "…"
                body = f"Text: {snippet}"
            else:
                body = f"{f0.get('fileName', 'file')} ({format_size(int(f0.get('size') or 0))})"
        else:
            first_name = file_list[0].get("fileName", "file") if file_list else "files"
            body = f"{len(file_list)} files ({format_size(total_size)}) — {first_name}, …"

        cmd = [
            "notify-send",
            "-a", "LocalSend",
            "-i", NOTIFY_ICON,
            "-u", "critical",
            "--wait",
            "--action=accept=Accept",
            "--action=always=Always Accept",
            "--action=reject=Reject",
            "--",
            f"LocalSend from {sender_label}",
            html.escape(body),
        ]
        try:
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            with self.lock:
                self.pending_prompts[prompt_key] = proc
            try:
                stdout, _ = proc.communicate(timeout=PROMPT_TIMEOUT_SECONDS)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.communicate()
                return "reject"
            finally:
                with self.lock:
                    self.pending_prompts.pop(prompt_key, None)

            choice = (stdout or "").strip()
            if choice in ("accept", "always"):
                return choice
            return "reject"
        except Exception:
            return "reject"

    def run(self) -> None:
        ensure_dirs()
        lock_fd = os.open(str(LOCK_FILE), os.O_CREAT | os.O_RDWR, 0o600)
        try:
            fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            os.close(lock_fd)
            return

        port = self.cfg["port"]

        def _handle_signal(signum: int, _frame: Any) -> None:
            self.stop_event.set()
            if self.httpd:
                threading.Thread(target=self.httpd.shutdown, daemon=True).start()

        signal.signal(signal.SIGTERM, _handle_signal)
        signal.signal(signal.SIGINT, _handle_signal)

        try:
            ssl_ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            ssl_ctx.load_cert_chain(certfile=str(self.cert_file), keyfile=str(self.key_file))
            ssl_ctx.verify_mode = ssl.CERT_NONE
            self.httpd = ThreadingHTTPSServer(("0.0.0.0", port), LocalSendRequestHandler, self, ssl_ctx)
        except OSError as exc:
            self.error = f"Cannot bind TCP port {port}: {exc}"
            self.write_state()
            print(self.error, file=sys.stderr)
            os.close(lock_fd)
            sys.exit(1)

        self.write_state()
        self.notify_watcher.start()
        t_mcast = threading.Thread(target=self.multicast_loop, daemon=True)
        t_ctl = threading.Thread(target=self.ctl_loop, daemon=True)
        t_mcast.start()
        t_ctl.start()
        self.announce_burst()

        try:
            self.httpd.serve_forever(poll_interval=0.5)
        finally:
            self.stop_event.set()
            self.notify_watcher.stop()
            with self.lock:
                for p in list(self.pending_prompts.values()):
                    try:
                        p.terminate()
                    except Exception:
                        pass
            if self.httpd:
                self.httpd.server_close()
            self.write_state()
            try:
                fcntl.flock(lock_fd, fcntl.LOCK_UN)
                os.close(lock_fd)
            except OSError:
                pass


MAX_CONCURRENT_HANDLERS = 32
TLS_HANDSHAKE_TIMEOUT = 10.0
HEADER_DEADLINE = 15.0
REQUEST_IO_TIMEOUT = 30.0
UPLOAD_IO_TIMEOUT = 60.0
UPLOAD_MIN_DEADLINE = 60.0
UPLOAD_MAX_DEADLINE = 1800.0
UPLOAD_BYTES_PER_SEC_FLOOR = 1024 * 1024  # 1 MiB/s minimum budget for total upload deadline
JSON_BODY_MAX_BYTES = 2 * 1024 * 1024
JSON_BODY_DEADLINE = 15.0
MAX_CHUNK_LINE_BYTES = 1024
MAX_FILE_BYTES = 10 * 1024 * 1024 * 1024
MAX_SESSION_BYTES = 20 * 1024 * 1024 * 1024


class _PayloadTooLargeError(Exception):
    pass


def _do_tls_handshake_with_deadline(conn: ssl.SSLSocket, deadline: float) -> None:
    """Drive TLS handshake with a strict total elapsed-time deadline."""
    conn.setblocking(False)
    try:
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                raise TimeoutError("TLS handshake deadline exceeded")
            try:
                conn.do_handshake()
                return
            except ssl.SSLWantReadError:
                r, _, _ = select.select([conn], [], [], left)
                if not r:
                    raise TimeoutError("TLS handshake deadline exceeded")
            except ssl.SSLWantWriteError:
                _, w, _ = select.select([], [conn], [], left)
                if not w:
                    raise TimeoutError("TLS handshake deadline exceeded")
    finally:
        conn.setblocking(True)


class _DeadlineRawStream(io.RawIOBase):
    """Raw socket reader enforcing an absolute monotonic deadline on every recv()."""

    def __init__(self, sock: socket.socket, deadline: float, io_timeout: float) -> None:
        self._sock = sock
        self._deadline = deadline
        self._io_timeout = io_timeout

    def set_deadline(self, deadline: float, io_timeout: float) -> None:
        self._deadline = deadline
        self._io_timeout = io_timeout

    def readable(self) -> bool:
        return True

    def readinto(self, b: Any) -> int:
        left = self._deadline - time.monotonic()
        if left <= 0:
            raise TimeoutError("Request deadline exceeded")
        self._sock.settimeout(min(self._io_timeout, left))
        try:
            return self._sock.recv_into(b)
        except (TimeoutError, socket.timeout) as exc:
            if time.monotonic() >= self._deadline:
                raise TimeoutError("Request deadline exceeded") from exc
            raise


class ThreadingHTTPSServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 32

    def __init__(
        self,
        server_address: tuple[str, int],
        handler_cls: type,
        daemon: LocalSendDaemon,
        ssl_ctx: ssl.SSLContext,
    ) -> None:
        self.localsend = daemon
        self.ssl_ctx = ssl_ctx
        self._conn_sem = threading.BoundedSemaphore(MAX_CONCURRENT_HANDLERS)
        super().__init__(server_address, handler_cls)

    def process_request(self, request: Any, client_address: Any) -> None:
        # Cap concurrent worker threads so stalled peers cannot exhaust listener resources.
        if not self._conn_sem.acquire(blocking=False):
            self.shutdown_request(request)
            return
        t = threading.Thread(target=self.process_request_thread, args=(request, client_address), daemon=True)
        try:
            t.start()
        except Exception:
            self._conn_sem.release()
            self.shutdown_request(request)

    def process_request_thread(self, request: Any, client_address: Any) -> None:
        conn = request
        try:
            # Perform TLS handshake inside the worker thread with a strict total elapsed
            # deadline so slow or malicious peers never block the main accept() loop.
            conn = self.ssl_ctx.wrap_socket(request, server_side=True, do_handshake_on_connect=False)
            _do_tls_handshake_with_deadline(conn, time.monotonic() + TLS_HANDSHAKE_TIMEOUT)
            conn.settimeout(REQUEST_IO_TIMEOUT)
            self.finish_request(conn, client_address)
        except Exception:
            self.handle_error(conn, client_address)
        finally:
            self.shutdown_request(conn)
            self._conn_sem.release()


class LocalSendRequestHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    timeout = REQUEST_IO_TIMEOUT

    def setup(self) -> None:
        self.connection = self.request
        self.connection.settimeout(HEADER_DEADLINE)
        self._raw_rfile = _DeadlineRawStream(
            self.connection,
            time.monotonic() + HEADER_DEADLINE,
            min(REQUEST_IO_TIMEOUT, HEADER_DEADLINE),
        )
        self.rfile = io.BufferedReader(self._raw_rfile, buffer_size=65536)
        if self.wbufsize == 0:
            self.wfile = socketserver._SocketWriter(self.connection)
        else:
            self.wfile = self.connection.makefile("wb", self.wbufsize)
        self.close_connection = True

    def handle_one_request(self) -> None:
        # Enforce a strict elapsed deadline covering the request line and all headers,
        # and close after a single request so keep-alive cannot pin worker slots.
        self._raw_rfile.set_deadline(
            time.monotonic() + HEADER_DEADLINE,
            min(REQUEST_IO_TIMEOUT, HEADER_DEADLINE),
        )
        try:
            super().handle_one_request()
        finally:
            self.close_connection = True

    def finish(self) -> None:
        try:
            if not self.wfile.closed:
                self.wfile.flush()
        except Exception:
            pass
        for stream in (self.wfile, self.rfile):
            try:
                stream.close()
            except Exception:
                pass

    def log_message(self, format: str, *args: Any) -> None:
        # Quiet logging; uncomment for debugging
        pass

    @property
    def daemon(self) -> LocalSendDaemon:
        return self.server.localsend  # type: ignore[attr-defined]

    def send_json(self, code: int, data: Any | None = None) -> None:
        if data is None:
            self.send_response(code)
            self.send_header("Content-Length", "0")
            self.send_header("Connection", "close")
            self.end_headers()
            return
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def read_json_body(self) -> dict[str, Any] | None:
        raw_len = self.headers.get("Content-Length", "0")
        try:
            length = int(raw_len or 0)
        except ValueError:
            return None
        if length <= 0 or length > JSON_BODY_MAX_BYTES:
            return None
        deadline = time.monotonic() + JSON_BODY_DEADLINE
        self._raw_rfile.set_deadline(deadline, REQUEST_IO_TIMEOUT)
        chunks: list[bytes] = []
        remaining = length
        try:
            while remaining > 0:
                if time.monotonic() >= deadline:
                    return None
                buf = self.rfile.read(min(65536, remaining))
                if not buf:
                    return None
                chunks.append(buf)
                remaining -= len(buf)
        except (TimeoutError, socket.timeout, OSError):
            return None
        try:
            parsed = json.loads(b"".join(chunks).decode("utf-8"))
            return parsed if isinstance(parsed, dict) else None
        except Exception:
            return None

    def do_GET(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path in ("/api/localsend/v2/info", "/api/localsend/v1/info"):
            self.send_json(200, self.daemon.device_info(include_port=False))
            return
        self.send_json(404, {"message": "Not found"})

    def do_POST(self) -> None:
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path
        qs = urllib.parse.parse_qs(parsed.query)

        if path in ("/api/localsend/v2/register", "/api/localsend/v1/register"):
            body = self.read_json_body()
            if body:
                self.daemon.record_peer(body, self.client_address[0])
            self.send_json(200, self.daemon.device_info(include_port=False))
            return

        if path == "/api/localsend/v2/prepare-upload":
            self.handle_prepare_upload()
            return

        if path == "/api/localsend/v2/upload":
            self.handle_upload(qs)
            return

        if path == "/api/localsend/v2/cancel":
            self.handle_cancel(qs)
            return

        self.send_json(404, {"message": "Not found"})

    def handle_prepare_upload(self) -> None:
        body = self.read_json_body()
        if not body or not isinstance(body.get("info"), dict) or not isinstance(body.get("files"), dict):
            self.send_json(400, {"message": "Invalid body"})
            return

        sender_info: dict[str, Any] = body["info"]
        files: dict[str, Any] = body["files"]
        if not files:
            self.send_json(400, {"message": "No files"})
            return
        if len(files) > MAX_FILES_PER_SESSION:
            self.send_json(413, {"message": "Too many files in transfer"})
            return

        # Prune expired sessions and enforce concurrent session / consent prompt caps.
        now_ts = time.time()
        with self.daemon.lock:
            expired = [
                sid for sid, sess in self.daemon.sessions.items()
                if now_ts - float(sess.get("createdAt") or 0) > SESSION_TTL_SECONDS
            ]
            for sid in expired:
                self.daemon.sessions.pop(sid, None)
            if len(self.daemon.sessions) >= MAX_ACTIVE_SESSIONS:
                self.send_json(429, {"message": "Too many active transfers"})
                return
            pending_count = len(self.daemon.pending_prompts)

        # Validate declared file sizes before prompting the user so accepted byte limits are exact.
        total_declared = 0
        for fmeta in files.values():
            if not isinstance(fmeta, dict):
                self.send_json(400, {"message": "Invalid file entry"})
                return
            try:
                fsize = int(fmeta.get("size") or 0)
            except (TypeError, ValueError):
                self.send_json(400, {"message": "Invalid file size"})
                return
            if fsize < 0 or fsize > MAX_FILE_BYTES:
                self.send_json(413, {"message": "File size exceeds limit"})
                return
            total_declared += fsize
            if total_declared > MAX_SESSION_BYTES:
                self.send_json(413, {"message": "Transfer size exceeds limit"})
                return

        client_ip = self.client_address[0]
        self.daemon.record_peer(sender_info, client_ip)

        sender_fp = str(sender_info.get("fingerprint") or "").strip().upper()
        sender_alias = str(sender_info.get("alias") or client_ip)
        sender_model = str(sender_info.get("deviceModel") or "")
        sender_type = str(sender_info.get("deviceType") or "mobile")

        with self.daemon.lock:
            auto_all = bool(self.daemon.cfg.get("autoAcceptAll", False))
            known_peer = self.daemon.peers.get(sender_fp)
        try:
            peer_port = int(sender_info.get("port") or (known_peer.get("port") if known_peer else DEFAULT_PORT) or DEFAULT_PORT)
        except (TypeError, ValueError):
            peer_port = DEFAULT_PORT

        # Never bypass confirmation from an unauthenticated JSON fingerprint alone:
        # require cryptographic TLS proof (either incoming client cert or verified TLS
        # handshake back to the peer's LocalSend HTTPS server) matching the remembered cert.
        trusted = False
        if self.daemon.is_remembered(sender_fp) and _FP_HEX_RE.fullmatch(sender_fp):
            peer_der = None
            try:
                if isinstance(self.connection, ssl.SSLSocket):
                    peer_der = self.connection.getpeercert(binary_form=True)
            except Exception:
                peer_der = None
            if peer_der:
                conn_fp = hashlib.sha256(peer_der).hexdigest().upper()
                trusted = secrets.compare_digest(conn_fp, sender_fp)
            if not trusted:
                trusted = verify_peer_certificate(client_ip, peer_port, sender_fp)

        if not (trusted or auto_all):
            if pending_count >= MAX_PENDING_PROMPTS:
                self.send_json(429, {"message": "Too many pending transfer prompts"})
                return
            prompt_key = f"{client_ip}:{secrets.token_hex(4)}"
            choice = self.daemon.ask_user_consent(sender_info, files, prompt_key)
            if choice == "reject":
                self.send_json(403, {"message": "Rejected"})
                return
            if choice == "always":
                verified_fp = fetch_peer_cert_fingerprint(client_ip, peer_port)
                if verified_fp and (not sender_fp or secrets.compare_digest(verified_fp, sender_fp)):
                    self.daemon.remember_device(verified_fp, sender_alias, sender_model, sender_type)

        # Check if this is a pure text/preview transfer (LocalSend sends text via preview)
        all_preview_text = True
        for fmeta in files.values():
            if not isinstance(fmeta, dict):
                all_preview_text = False
                break
            ftype = str(fmeta.get("fileType") or "")
            preview = fmeta.get("preview")
            if ftype != "text/plain" or not isinstance(preview, str):
                all_preview_text = False
                break
            if int(fmeta.get("size") or 0) > len(preview.encode("utf-8")):
                all_preview_text = False
                break

        if all_preview_text:
            combined = "\n".join(str(f["preview"]) for f in files.values())
            with self.daemon.lock:
                do_clip = bool(self.daemon.cfg.get("copyTextToClipboard", True))
            if do_clip:
                copy_to_clipboard(combined)
            self.daemon.add_history({
                "id": secrets.token_hex(6),
                "fileName": combined.strip().splitlines()[0][:60] if combined.strip() else "Text message",
                "path": "",
                "text": combined[:2000],
                "isText": True,
                "size": len(combined.encode("utf-8")),
                "sender": sender_alias,
                "senderFingerprint": sender_fp,
                "timestamp": int(time.time()),
            })
            show_received_notification(sender_alias, [], text_preview=combined)
            self.send_json(204, None)
            return

        session_id = secrets.token_urlsafe(18)
        file_tokens: dict[str, str] = {}
        session_files: dict[str, dict[str, Any]] = {}
        for fid, fmeta in files.items():
            if not isinstance(fmeta, dict):
                continue
            tok = secrets.token_urlsafe(18)
            file_tokens[str(fid)] = tok
            session_files[str(fid)] = {
                "id": str(fid),
                "token": tok,
                "fileName": str(fmeta.get("fileName") or f"file-{fid}"),
                "size": int(fmeta.get("size") or 0),
                "fileType": str(fmeta.get("fileType") or ""),
                "sha256": fmeta.get("sha256"),
                "bytesReceived": 0,
                "inProgress": False,
                "done": False,
                "savedPath": None,
            }

        first_fname = next(iter(session_files.values()))["fileName"] if session_files else ""
        with self.daemon.lock:
            self.daemon.sessions[session_id] = {
                "id": session_id,
                "ip": client_ip,
                "senderAlias": sender_alias,
                "senderFingerprint": sender_fp,
                "files": session_files,
                "acceptedTotalBytes": total_declared,
                "totalBytesReceived": 0,
                "currentFile": first_fname,
                "cancelled": False,
                "notified": False,
                "createdAt": time.time(),
            }
        self.daemon.write_state()

        self.send_json(200, {"sessionId": session_id, "files": file_tokens})

    def handle_upload(self, qs: dict[str, list[str]]) -> None:
        session_id = (qs.get("sessionId") or [""])[0]
        file_id = (qs.get("fileId") or [""])[0]
        token = (qs.get("token") or [""])[0]
        if not session_id or not file_id or not token:
            self.send_json(400, {"message": "Missing parameters"})
            return

        with self.daemon.lock:
            session = self.daemon.sessions.get(session_id)
            if not session or session.get("cancelled"):
                self.send_json(403, {"message": "Invalid session"})
                return
            if session["ip"] != self.client_address[0]:
                self.send_json(403, {"message": "IP mismatch"})
                return
            finfo = session["files"].get(file_id)
            if not finfo or not secrets.compare_digest(finfo["token"], token):
                self.send_json(403, {"message": "Invalid token"})
                return
            if finfo.get("done") or finfo.get("inProgress"):
                self.send_json(409, {"message": "File already uploaded or in progress"})
                return
            finfo["inProgress"] = True
            declared_size = int(finfo.get("size") or 0)
            max_allowed = min(max(0, declared_size), MAX_FILE_BYTES)
            accepted_session_bytes = min(int(session.get("acceptedTotalBytes") or declared_size), MAX_SESSION_BYTES)
            save_dir = Path(os.path.expanduser(self.daemon.cfg["saveDir"]))
            copy_text = bool(self.daemon.cfg.get("copyTextToClipboard", True))

        content_length_hdr = self.headers.get("Content-Length")
        transfer_encoding = (self.headers.get("Transfer-Encoding") or "").lower()
        if content_length_hdr is not None and "chunked" not in transfer_encoding:
            try:
                declared_cl = int(content_length_hdr)
            except ValueError:
                with self.daemon.lock:
                    finfo["inProgress"] = False
                self.send_json(400, {"message": "Invalid Content-Length"})
                return
            if declared_cl < 0 or declared_cl > max_allowed:
                with self.daemon.lock:
                    finfo["inProgress"] = False
                self.send_json(413, {"message": "File exceeds accepted size"})
                return

        # Total elapsed-time deadline for this file upload (60s base + 1s/MiB, capped at 30 min).
        upload_deadline_secs = min(
            UPLOAD_MAX_DEADLINE,
            max(UPLOAD_MIN_DEADLINE, (max_allowed / UPLOAD_BYTES_PER_SEC_FLOOR) + UPLOAD_MIN_DEADLINE),
        )
        upload_deadline = time.monotonic() + upload_deadline_secs
        self._raw_rfile.set_deadline(upload_deadline, UPLOAD_IO_TIMEOUT)
        save_dir.mkdir(parents=True, exist_ok=True)
        fd, tmp_name = tempfile.mkstemp(prefix=".localsend-", suffix=".part", dir=str(save_dir))
        tmp_path = Path(tmp_name)
        hasher = hashlib.sha256()
        written = 0
        last_progress_emit = 0.0

        with self.daemon.lock:
            session["currentFile"] = finfo["fileName"]
        self.daemon.write_state()

        def _update_rx_progress(n_bytes: int) -> None:
            nonlocal last_progress_emit
            now = time.monotonic()
            if now - last_progress_emit >= 0.2:
                with self.daemon.lock:
                    finfo["bytesReceived"] = n_bytes
                self.daemon.write_state()
                last_progress_emit = now

        def _write_checked(out_f: Any, buf: bytes) -> None:
            nonlocal written
            if time.monotonic() >= upload_deadline:
                raise TimeoutError("Upload deadline exceeded")
            next_written = written + len(buf)
            if next_written > max_allowed:
                raise _PayloadTooLargeError("File exceeds accepted size")
            with self.daemon.lock:
                if session.get("cancelled"):
                    raise IOError("Session cancelled")
                if int(session.get("totalBytesReceived") or 0) + len(buf) > accepted_session_bytes:
                    raise _PayloadTooLargeError("Session exceeds accepted size")
                session["totalBytesReceived"] = int(session.get("totalBytesReceived") or 0) + len(buf)
            out_f.write(buf)
            hasher.update(buf)
            written = next_written
            _update_rx_progress(written)

        try:
            with os.fdopen(fd, "wb") as out_f:
                if "chunked" in transfer_encoding:
                    while True:
                        line = self.rfile.readline(MAX_CHUNK_LINE_BYTES + 1)
                        if not line:
                            break
                        if len(line) > MAX_CHUNK_LINE_BYTES or not line.endswith(b"\n"):
                            raise ValueError("Invalid chunk header line")
                        chunk_size_str = line.split(b";", 1)[0].strip()
                        chunk_size = int(chunk_size_str, 16)
                        if chunk_size < 0:
                            raise ValueError("Negative chunk size")
                        if chunk_size == 0:
                            # Consume trailing CRLF
                            self.rfile.readline(MAX_CHUNK_LINE_BYTES)
                            break
                        if written + chunk_size > max_allowed:
                            raise _PayloadTooLargeError("Chunk exceeds accepted file size")
                        rem = chunk_size
                        while rem > 0:
                            buf = self.rfile.read(min(65536, rem))
                            if not buf:
                                raise IOError("Unexpected EOF in chunked upload")
                            _write_checked(out_f, buf)
                            rem -= len(buf)
                        self.rfile.read(2)  # trailing CRLF
                elif content_length_hdr is not None:
                    rem = int(content_length_hdr)
                    while rem > 0:
                        buf = self.rfile.read(min(65536, rem))
                        if not buf:
                            raise IOError("Unexpected EOF during upload")
                        _write_checked(out_f, buf)
                        rem -= len(buf)
                else:
                    while True:
                        remaining_budget = max_allowed - written
                        # Read up to 1 byte past max_allowed so excess data is detected and rejected.
                        read_n = min(65536, remaining_budget + 1)
                        buf = self.rfile.read(read_n)
                        if not buf:
                            break
                        _write_checked(out_f, buf)
                out_f.flush()

            expected_sha = finfo.get("sha256")
            if expected_sha and hasher.hexdigest().lower() != str(expected_sha).strip().lower():
                tmp_path.unlink(missing_ok=True)
                with self.daemon.lock:
                    finfo["inProgress"] = False
                self.send_json(422, {"message": "SHA-256 mismatch"})
                return

            with self.daemon.lock:
                if session.get("cancelled"):
                    tmp_path.unlink(missing_ok=True)
                    finfo["inProgress"] = False
                    self.send_json(403, {"message": "Cancelled"})
                    return
                dest = unique_dest_path(save_dir, finfo["fileName"])
                os.replace(tmp_path, dest)
                finfo["bytesReceived"] = written
                finfo["inProgress"] = False
                finfo["done"] = True
                finfo["savedPath"] = dest
                finfo["actualSize"] = written

                self.daemon.add_history({
                    "id": secrets.token_hex(6),
                    "fileName": dest.name,
                    "path": str(dest),
                    "isText": finfo.get("fileType") == "text/plain",
                    "size": written,
                    "sender": session["senderAlias"],
                    "senderFingerprint": session["senderFingerprint"],
                    "timestamp": int(time.time()),
                })

                all_done = all(f["done"] for f in session["files"].values())
                should_notify = all_done and not session["notified"]
                if should_notify:
                    session["notified"] = True
                    saved_paths = [f["savedPath"] for f in session["files"].values() if f["savedPath"]]
                    sender_alias = session["senderAlias"]
                else:
                    saved_paths = []
                    sender_alias = ""

            if copy_text and finfo.get("fileType") == "text/plain" and written <= 65536:
                try:
                    copy_to_clipboard(dest.read_text(encoding="utf-8", errors="ignore"))
                except Exception:
                    pass

            self.send_json(200, None)

            if should_notify:
                with self.daemon.lock:
                    self.daemon.sessions.pop(session_id, None)
                self.daemon.write_state()
                if saved_paths:
                    if len(saved_paths) == 1:
                        p0 = saved_paths[0]
                        size_str = format_size(p0.stat().st_size) if p0.exists() else ""
                        body = f"{p0.name} ({size_str})" if size_str else p0.name
                        acts = ["open", "Open", "folder", "Show Folder"]
                        def _on_act(act: str, path: Path = p0) -> None:
                            if act == "open":
                                subprocess.Popen(["xdg-open", str(path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            elif act == "folder":
                                subprocess.Popen(["xdg-open", str(path.parent)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        nid = dbus_notify(f"Received from {sender_alias}", body, actions=acts, sticky=False, transient=False, timeout_ms=5000)
                        if nid > 0:
                            self.daemon.notify_watcher.register(nid, on_action=_on_act)
                    else:
                        total_sz = sum(p.stat().st_size for p in saved_paths if p.exists())
                        folder = saved_paths[0].parent
                        body = f"{len(saved_paths)} files ({format_size(total_sz)}) saved to {folder.name}"
                        def _on_multi(act: str, d: Path = folder) -> None:
                            if act == "folder":
                                subprocess.Popen(["xdg-open", str(d)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        nid = dbus_notify(f"Received from {sender_alias}", body, actions=["folder", "Open Folder"], sticky=False, transient=False, timeout_ms=5000)
                        if nid > 0:
                            self.daemon.notify_watcher.register(nid, on_action=_on_multi)
        except _PayloadTooLargeError as exc:
            tmp_path.unlink(missing_ok=True)
            with self.daemon.lock:
                finfo["inProgress"] = False
                session["cancelled"] = True
                self.daemon.sessions.pop(session_id, None)
            self.daemon.write_state()
            dbus_notify("Transfer rejected", str(exc), sticky=False, transient=False, timeout_ms=4000, urgency=2)
            self.send_json(413, {"message": str(exc)})
        except (TimeoutError, socket.timeout) as exc:
            tmp_path.unlink(missing_ok=True)
            with self.daemon.lock:
                finfo["inProgress"] = False
                session["cancelled"] = True
                self.daemon.sessions.pop(session_id, None)
            self.daemon.write_state()
            self.send_json(408, {"message": "Upload timed out"})
        except ValueError as exc:
            tmp_path.unlink(missing_ok=True)
            with self.daemon.lock:
                finfo["inProgress"] = False
                session["cancelled"] = True
                self.daemon.sessions.pop(session_id, None)
            self.daemon.write_state()
            self.send_json(400, {"message": str(exc)})
        except Exception as exc:
            tmp_path.unlink(missing_ok=True)
            with self.daemon.lock:
                finfo["inProgress"] = False
                session["cancelled"] = True
                self.daemon.sessions.pop(session_id, None)
            self.daemon.write_state()
            dbus_notify("Transfer failed", str(exc), sticky=False, transient=False, timeout_ms=4000, urgency=2)
            self.send_json(500, {"message": str(exc)})

    def handle_cancel(self, qs: dict[str, list[str]]) -> None:
        session_id = (qs.get("sessionId") or [""])[0]
        with self.daemon.lock:
            session = self.daemon.sessions.pop(session_id, None)
            if session:
                session["cancelled"] = True
        self.daemon.write_state()
        self.send_json(200, None)


# =============================================================================
# CLIENT / CLI HELPERS
# =============================================================================

def send_ctl_json(action: str) -> dict[str, Any] | None:
    if not CTL_SOCKET.exists():
        return None
    try:
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(2.0)
        sock.connect(str(CTL_SOCKET))
        sock.sendall(json.dumps({"action": action}).encode("utf-8"))
        raw = sock.recv(1024).decode("utf-8", errors="ignore").strip()
        sock.close()
        parsed = json.loads(raw) if raw else {}
        return parsed if isinstance(parsed, dict) else {"ok": True}
    except Exception:
        return None


def send_ctl(action: str) -> bool:
    return send_ctl_json(action) is not None


def probe_daemon_rev() -> int:
    """Return running daemon revision (>=1), 0 if legacy (no rev), or -1 if stopped."""
    res = send_ctl_json("ping")
    if res is None:
        return -1
    try:
        return int(res.get("rev") or 0)
    except (TypeError, ValueError):
        return 0


def is_service_running() -> bool:
    return probe_daemon_rev() >= 0


def is_autostart_enabled() -> bool:
    return bool(load_config().get("autostart", False))


def _spawn_detached_daemon() -> None:
    subprocess.Popen(
        [sys.executable, str(Path(__file__).resolve()), "daemon"],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def _stop_running_daemon() -> None:
    if send_ctl("stop"):
        for _ in range(25):
            if not send_ctl("ping"):
                break
            time.sleep(0.08)


def get_status() -> dict[str, Any]:
    cfg = load_config()
    _, _, fp = ensure_certificate()
    rev = probe_daemon_rev()
    running = rev >= 0
    legacy_warning = (
        "Old localsend-drop.service is still running. Disable it (see README Update) and restart the shell."
        if (running and rev < DAEMON_REV)
        else ""
    )
    autostart = is_autostart_enabled()

    if running and STATE_FILE.exists():
        try:
            with open(STATE_FILE, "r", encoding="utf-8") as f:
                state = json.load(f)
            if isinstance(state, dict):
                state["running"] = True
                state["autostart"] = autostart
                if legacy_warning and not state.get("error"):
                    state["error"] = legacy_warning
                rx_transfers = [
                    t for t in (state.get("activeTransfers") or [])
                    if t.get("direction") == "receive"
                ]
                state["activeTransfers"] = rx_transfers + collect_outbound_transfers()
                return state
        except Exception:
            pass

    return {
        "running": running,
        "autostart": autostart,
        "alias": cfg["alias"],
        "deviceModel": cfg.get("deviceModel", "Omarchy Linux"),
        "ip": get_lan_ip(),
        "port": cfg["port"],
        "saveDir": cfg["saveDir"],
        "fingerprint": fp,
        "shortFingerprint": fp[:8],
        "autoAcceptAll": bool(cfg.get("autoAcceptAll", False)),
        "copyTextToClipboard": bool(cfg.get("copyTextToClipboard", True)),
        "peers": [],
        "remembered": cfg.get("remembered", []),
        "recent": load_history()[:10],
        "activeTransfers": collect_outbound_transfers(),
        "error": legacy_warning,
        "updatedAt": int(time.time()),
    }


def cmd_send(target: str, file_paths: list[str]) -> int:
    paths = [Path(os.path.expanduser(p)).resolve() for p in file_paths if p]
    paths = [p for p in paths if p.is_file()]
    if not paths:
        print("No valid files selected", file=sys.stderr)
        return 1

    status = get_status()
    peer: dict[str, Any] | None = None
    target_up = target.strip().upper()
    for p in status.get("peers", []):
        if (
            str(p.get("fingerprint", "")).upper() == target_up
            or str(p.get("shortFingerprint", "")).upper() == target_up
            or str(p.get("ip", "")) == target.strip()
            or str(p.get("alias", "")).lower() == target.strip().lower()
        ):
            peer = p
            break

    if peer is None:
        # Allow direct ip[:port]
        if re.match(r"^\d+\.\d+\.\d+\.\d+(:\d+)?$", target.strip()):
            parts = target.strip().split(":")
            peer = {
                "ip": parts[0],
                "port": int(parts[1]) if len(parts) > 1 else DEFAULT_PORT,
                "protocol": "https",
                "alias": parts[0],
            }
        else:
            send_simple_notification("LocalSend", f"Device '{target}' is not currently visible on the network.", "normal")
            print(f"Peer not found: {target}", file=sys.stderr)
            return 1

    cfg = load_config()
    cert_file, key_file, fp = ensure_certificate()
    my_info = {
        "alias": cfg["alias"],
        "version": PROTOCOL_VERSION,
        "deviceModel": cfg.get("deviceModel", "Omarchy Linux"),
        "deviceType": cfg.get("deviceType", "desktop"),
        "fingerprint": fp,
        "port": cfg["port"],
        "protocol": "https",
        "download": False,
    }

    files_meta: dict[str, dict[str, Any]] = {}
    id_to_path: dict[str, Path] = {}
    for idx, p in enumerate(paths):
        fid = f"f{idx}-{secrets.token_hex(4)}"
        mime, _ = mimetypes.guess_type(str(p))
        size = p.stat().st_size
        # Compute SHA-256
        h = hashlib.sha256()
        with open(p, "rb") as f:
            while True:
                chunk = f.read(1024 * 1024)
                if not chunk:
                    break
                h.update(chunk)
        files_meta[fid] = {
            "id": fid,
            "fileName": p.name,
            "size": size,
            "fileType": mime or "application/octet-stream",
            "sha256": h.hexdigest(),
        }
        id_to_path[fid] = p

    peer_alias = peer.get("alias") or peer["ip"]
    total_bytes = sum(p.stat().st_size for p in paths)
    transfer_id = f"out-{secrets.token_hex(6)}"
    outbound_file = RUNTIME_DIR / f"outbound-{transfer_id}.json"

    def _write_outbound(status_str: str, file_name: str, files_done: int, bytes_sent: int) -> None:
        pct = int(min(100, round((bytes_sent * 100.0) / total_bytes))) if total_bytes > 0 else 0
        try:
            atomic_write_json(outbound_file, {
                "id": transfer_id,
                "pid": os.getpid(),
                "direction": "send",
                "peerAlias": peer_alias,
                "fileName": file_name,
                "filesDone": files_done,
                "filesTotal": len(paths),
                "bytesTransferred": bytes_sent,
                "totalBytes": total_bytes,
                "percent": pct,
                "status": status_str,
            })
            send_ctl("sync")
        except Exception:
            pass

    _write_outbound("waiting", paths[0].name, 0, 0)

    try:
        try:
            code, resp = http_json_request(
                peer["ip"],
                int(peer.get("port") or DEFAULT_PORT),
                str(peer.get("protocol") or "https"),
                "POST",
                "/api/localsend/v2/prepare-upload",
                {"info": my_info, "files": files_meta},
                cert_file,
                key_file,
                timeout=90.0,
            )
        except Exception as exc:
            dbus_notify("LocalSend Send Failed", f"Could not reach {peer_alias}: {exc}", sticky=False, transient=False, timeout_ms=5000, urgency=2)
            print(f"prepare-upload failed: {exc}", file=sys.stderr)
            return 1

        if code == 204:
            dbus_notify("Sent via LocalSend", f"Sent to {peer_alias}.", sticky=False, transient=False, timeout_ms=4000)
            return 0
        if code == 403:
            dbus_notify("LocalSend", f"{peer_alias} declined the transfer.", sticky=False, transient=False, timeout_ms=4000)
            return 1
        if code != 200 or not isinstance(resp, dict):
            dbus_notify("LocalSend Send Failed", f"{peer_alias} returned HTTP {code}.", sticky=False, transient=False, timeout_ms=5000, urgency=2)
            return 1

        session_id = str(resp.get("sessionId") or "")
        accepted_tokens = resp.get("files") or {}
        if not session_id or not isinstance(accepted_tokens, dict):
            dbus_notify("LocalSend Send Failed", f"Invalid response from {peer_alias}.", sticky=False, transient=False, timeout_ms=5000, urgency=2)
            return 1

        sent_count = 0
        bytes_sent_total = 0
        last_emit = 0.0
        for fid, token in accepted_tokens.items():
            p = id_to_path.get(fid)
            if not p:
                continue
            _write_outbound("transferring", p.name, sent_count, bytes_sent_total)
            q = urllib.parse.urlencode({"sessionId": session_id, "fileId": fid, "token": token})
            upload_path = f"/api/localsend/v2/upload?{q}"
            try:
                proto = str(peer.get("protocol") or "https")
                if proto == "https":
                    ctx = make_client_ssl_context(cert_file, key_file)
                    conn: http.client.HTTPConnection = http.client.HTTPSConnection(
                        peer["ip"], int(peer.get("port") or DEFAULT_PORT), timeout=300.0, context=ctx
                    )
                else:
                    conn = http.client.HTTPConnection(peer["ip"], int(peer.get("port") or DEFAULT_PORT), timeout=300.0)
                try:
                    size = p.stat().st_size
                    conn.putrequest("POST", upload_path)
                    conn.putheader("Content-Type", "application/octet-stream")
                    conn.putheader("Content-Length", str(size))
                    conn.endheaders()
                    with open(p, "rb") as f:
                        while True:
                            chunk = f.read(256 * 1024)
                            if not chunk:
                                break
                            conn.send(chunk)
                            bytes_sent_total += len(chunk)
                            now = time.monotonic()
                            if now - last_emit >= 0.2:
                                _write_outbound("transferring", p.name, sent_count, bytes_sent_total)
                                last_emit = now
                    uresp = conn.getresponse()
                    uresp.read()
                    if uresp.status != 200:
                        raise RuntimeError(f"HTTP {uresp.status}")
                    sent_count += 1
                    _write_outbound("transferring", p.name, sent_count, bytes_sent_total)
                finally:
                    conn.close()
            except Exception as exc:
                dbus_notify("LocalSend Send Failed", f"Failed sending {p.name}: {exc}", sticky=False, transient=False, timeout_ms=5000, urgency=2)
                return 1

        label = paths[0].name if sent_count == 1 else f"{sent_count} files ({format_size(total_bytes)})"
        dbus_notify("Sent via LocalSend", f"Sent {label} to {peer_alias}", sticky=False, transient=False, timeout_ms=5000)
        return 0
    finally:
        outbound_file.unlink(missing_ok=True)
        send_ctl("sync")


def cmd_pick_and_send(target: str) -> int:
    try:
        res = subprocess.run(
            [
                "zenity",
                "--file-selection",
                "--multiple",
                "--separator=\n",
                "--title=Send files via LocalSend",
            ],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0 or not res.stdout.strip():
            return 0
        files = [line.strip() for line in res.stdout.splitlines() if line.strip()]
        return cmd_send(target, files)
    except Exception as exc:
        send_simple_notification("LocalSend", f"File picker failed: {exc}", "critical")
        return 1


def cmd_pick_dir() -> int:
    cfg = load_config()
    try:
        res = subprocess.run(
            [
                "zenity",
                "--file-selection",
                "--directory",
                f"--filename={cfg['saveDir'].rstrip('/')}/",
                "--title=Choose LocalSend save folder",
            ],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0 or not res.stdout.strip():
            return 0
        chosen = res.stdout.strip()
        cfg["saveDir"] = chosen
        save_config(cfg)
        send_ctl("reload")
        return 0
    except Exception:
        return 1


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(json.dumps(get_status(), indent=2))
        return 0

    cmd = argv[1]
    args = argv[2:]

    if cmd == "daemon":
        LocalSendDaemon().run()
        return 0

    if cmd == "status":
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "on":
        if not is_service_running():
            _spawn_detached_daemon()
            for _ in range(25):
                if send_ctl("ping"):
                    break
                time.sleep(0.1)
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "off":
        _stop_running_daemon()
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "toggle":
        if is_service_running():
            _stop_running_daemon()
        else:
            _spawn_detached_daemon()
            for _ in range(25):
                if send_ctl("ping"):
                    break
                time.sleep(0.1)
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "autostart":
        val = (args[0] if args else "toggle").lower()
        cfg = load_config()
        if val == "toggle":
            cfg["autostart"] = not bool(cfg.get("autostart", False))
        else:
            cfg["autostart"] = val in ("on", "true", "1", "yes")
        save_config(cfg)
        send_ctl("reload")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "scan":
        send_ctl("scan")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "set-alias":
        new_alias = " ".join(args).strip()
        if not new_alias:
            return 1
        cfg = load_config()
        cfg["alias"] = new_alias[:60]
        save_config(cfg)
        send_ctl("reload")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "set-dir":
        if not args:
            return 1
        new_dir = str(Path(os.path.expanduser(args[0])).resolve())
        Path(new_dir).mkdir(parents=True, exist_ok=True)
        cfg = load_config()
        cfg["saveDir"] = new_dir
        save_config(cfg)
        send_ctl("reload")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "pick-dir":
        return cmd_pick_dir()

    if cmd == "set-auto-accept":
        val = (args[0] if args else "toggle").lower()
        cfg = load_config()
        if val == "toggle":
            cfg["autoAcceptAll"] = not bool(cfg.get("autoAcceptAll", False))
        else:
            cfg["autoAcceptAll"] = val in ("on", "true", "1", "yes")
        save_config(cfg)
        send_ctl("reload")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "remember":
        if len(args) < 1:
            return 1
        fp = args[0].strip().upper()
        alias = args[1] if len(args) > 1 else fp[:8]
        model = args[2] if len(args) > 2 else ""
        dtype = args[3] if len(args) > 3 else "mobile"
        cfg = load_config()
        cfg["remembered"] = [
            r for r in cfg.get("remembered", [])
            if str(r.get("fingerprint", "")).strip().upper() != fp
        ]
        cfg["remembered"].insert(0, {
            "fingerprint": fp,
            "alias": alias,
            "deviceModel": model,
            "deviceType": dtype,
            "addedAt": int(time.time()),
        })
        save_config(cfg)
        send_ctl("reload")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "forget":
        if len(args) < 1:
            return 1
        fp = args[0].strip().upper()
        cfg = load_config()
        cfg["remembered"] = [
            r for r in cfg.get("remembered", [])
            if str(r.get("fingerprint", "")).strip().upper() != fp
        ]
        save_config(cfg)
        send_ctl("reload")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    if cmd == "send":
        if len(args) < 2:
            print("Usage: localsend-drop send <target> <file...>", file=sys.stderr)
            return 1
        return cmd_send(args[0], args[1:])

    if cmd == "pick-and-send":
        if len(args) < 1:
            return 1
        return cmd_pick_and_send(args[0])

    if cmd == "open":
        if not args:
            return 1
        p = Path(os.path.expanduser(args[0])).resolve()
        if not p.is_file():
            return 1
        subprocess.Popen(["xdg-open", str(p)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return 0

    if cmd == "open-folder":
        if not args:
            return 1
        p = Path(os.path.expanduser(args[0])).resolve()
        target_dir = p.parent if p.is_file() else p
        if not target_dir.is_dir():
            return 1
        subprocess.Popen(["xdg-open", str(target_dir)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return 0

    if cmd == "open-dir":
        cfg = load_config()
        Path(os.path.expanduser(cfg["saveDir"])).mkdir(parents=True, exist_ok=True)
        subprocess.Popen(["xdg-open", os.path.expanduser(cfg["saveDir"])], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return 0

    if cmd == "clear-recent":
        save_history([])
        send_ctl("reload")
        print(json.dumps(get_status(), ensure_ascii=False))
        return 0

    print(f"Unknown command: {cmd}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
