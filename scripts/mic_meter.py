#!/usr/bin/env python3
"""Lightweight real-time PipeWire microphone VU meter streamer (~25 FPS) for AudioPage."""

from __future__ import annotations

import json
import math
import signal
import struct
import subprocess
import sys


def main() -> int:
    device = sys.argv[1].strip() if len(sys.argv) > 1 and sys.argv[1].strip() else ""
    cmd = [
        "parec",
        "--format=s16le",
        "--channels=1",
        "--rate=16000",
        "--latency-msec=40",
        "--client-name=trikoo-vu-meter",
    ]
    if device:
        cmd.append(f"--device={device}")

    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    def _cleanup(*_args):
        try:
            proc.terminate()
        except Exception:
            pass
        sys.exit(0)

    signal.signal(signal.SIGTERM, _cleanup)
    signal.signal(signal.SIGINT, _cleanup)

    chunk_bytes = 1280  # 640 samples = 40ms @ 16kHz -> 25 Hz
    min_db = -54.0

    try:
        assert proc.stdout is not None
        while True:
            buf = proc.stdout.read(chunk_bytes)
            if not buf:
                break
            n = len(buf) // 2
            if n == 0:
                continue
            vals = struct.unpack(f"<{n}h", buf[: n * 2])
            peak_int = 0
            sum_sq = 0
            for v in vals:
                av = -v if v < 0 else v
                if av > peak_int:
                    peak_int = av
                sum_sq += v * v

            peak_lin = peak_int / 32768.0
            rms_lin = math.sqrt(sum_sq / n) / 32768.0

            peak_db = 20.0 * math.log10(peak_lin) if peak_lin > 1e-6 else -90.0
            rms_db = 20.0 * math.log10(rms_lin) if rms_lin > 1e-6 else -90.0

            # Map [-54 dBFS .. 0 dBFS] -> [0.0 .. 1.0]
            peak_norm = max(0.0, min(1.0, (peak_db - min_db) / (-min_db)))
            rms_norm = max(0.0, min(1.0, (rms_db - min_db) / (-min_db)))
            clip = peak_db >= -1.5

            payload = {
                "rms": round(rms_norm, 3),
                "peak": round(peak_norm, 3),
                "db": round(peak_db, 1) if peak_db > -80.0 else -90.0,
                "clip": clip,
            }
            sys.stdout.write(json.dumps(payload) + "\n")
            sys.stdout.flush()
    except (BrokenPipeError, KeyboardInterrupt):
        pass
    finally:
        try:
            proc.terminate()
            proc.wait(timeout=1.0)
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
