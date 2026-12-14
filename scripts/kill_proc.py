#!/usr/bin/env python3
"""Race-free process signaling using pidfd + kernel starttime/comm/UID verification."""

from __future__ import annotations

import os
import signal
import sys


def _read_proc_stat(pid: int) -> tuple[str, str] | None:
    try:
        raw = open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace").read()
    except OSError:
        return None
    lpar = raw.find("(")
    rpar = raw.rfind(")")
    if lpar < 0 or rpar <= lpar:
        return None
    comm = raw[lpar + 1 : rpar]
    rest = raw[rpar + 2 :].split()
    # Field 22 (1-based) in /proc/<pid>/stat is starttime -> index 19 after comm + ') '.
    if len(rest) <= 19:
        return None
    starttime = rest[19]
    if not starttime.isdigit():
        return None
    return comm, starttime


def _read_proc_uid(pid: int) -> int | None:
    try:
        with open(f"/proc/{pid}/status", "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith("Uid:"):
                    parts = line.split()
                    if len(parts) >= 2:
                        return int(parts[1])
                    break
    except (OSError, ValueError):
        return None
    return None


def main() -> int:
    if len(sys.argv) != 4:
        return 2
    try:
        pid = int(sys.argv[1])
    except ValueError:
        return 2
    expected_start = sys.argv[2].strip()
    expected_comm = sys.argv[3]

    if pid <= 1 or pid == os.getpid() or not expected_start.isdigit() or not expected_comm:
        return 2

    my_uid = os.getuid()
    pidfd = -1
    try:
        # Pin the exact kernel process instance before inspecting its identity.
        pidfd = os.pidfd_open(pid, 0)
        ident = _read_proc_stat(pid)
        uid = _read_proc_uid(pid)
        if ident is None or uid is None:
            return 1
        comm, starttime = ident
        if uid != my_uid or starttime != expected_start or comm != expected_comm:
            return 1
        signal.pidfd_send_signal(pidfd, signal.SIGTERM)
        return 0
    except OSError:
        return 1
    finally:
        if pidfd >= 0:
            try:
                os.close(pidfd)
            except OSError:
                pass


if __name__ == "__main__":
    raise SystemExit(main())
