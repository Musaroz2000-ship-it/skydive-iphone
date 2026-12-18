#!/usr/bin/env python3
"""Skydive Mac execution node.

The iPhone app cannot tap inside other apps: iOS has no public API for it. This bridge runs on a
Mac with the iPhone connected over USB and executes explicit, user-confirmed gestures through
idb (Facebook's open-source iOS Development Bridge).

Security notes:
  * Every request must carry the shared token (X-Skydive-Token). The token is stored in the iOS
    Keychain and passed with --token here.
  * The server binds to 127.0.0.1 by default. Use --host 0.0.0.0 only on a trusted network.
  * There is no "run arbitrary command" endpoint. Only tap/type/swipe/launch/screenshot.
"""

import argparse
import base64
import hmac
import json
import os
import shutil
import subprocess
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATE = {
    "token": "",
    "udid": None,
    "width": 1290,
    "height": 2796,
    "dry_run": False,
}


def run_idb(args, timeout=25):
    command = ["idb"]
    if STATE["udid"]:
        command += ["--udid", STATE["udid"]]
    command += args
    if STATE["dry_run"]:
        print("[dry-run]", " ".join(command))
        return ""
    if shutil.which("idb") is None:
        raise RuntimeError("idb is not installed. Run: brew tap facebook/fb && brew install idb-companion && pip3 install fb-idb")
    result = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or "idb failed: " + " ".join(command))
    return result.stdout


class Handler(BaseHTTPRequestHandler):
    server_version = "SkydiveNode/1.0"

    def log_message(self, fmt, *args):
        print("%s - %s" % (self.address_string(), fmt % args))

    def _send(self, status, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _authorized(self):
        expected = STATE["token"]
        provided = self.headers.get("X-Skydive-Token", "")
        return bool(expected) and hmac.compare_digest(provided, expected)

    def _read_json(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0:
            return {}
        raw = self.rfile.read(length)
        try:
            return json.loads(raw.decode("utf-8"))
        except json.JSONDecodeError as error:
            raise RuntimeError("invalid JSON body: %s" % error)

    def do_GET(self):
        if self.path.rstrip("/") != "/health":
            return self._send(404, {"ok": False, "error": "unknown path"})
        if not self._authorized():
            return self._send(401, {"ok": False, "error": "missing or invalid token"})
        targets = ""
        if not STATE["dry_run"]:
            try:
                targets = run_idb(["list-targets"], timeout=15)
            except Exception as error:  # noqa: BLE001 - report to the app
                return self._send(503, {"ok": False, "error": str(error)})
        return self._send(200, {
            "ok": True,
            "idb": shutil.which("idb") is not None,
            "dry_run": STATE["dry_run"],
            "targets": targets.strip(),
            "screen": {"width": STATE["width"], "height": STATE["height"]},
        })

    def do_POST(self):
        if not self._authorized():
            return self._send(401, {"ok": False, "error": "missing or invalid token"})
        try:
            body = self._read_json()
            path = self.path.rstrip("/")
            if path == "/launch":
                bundle_id = body.get("bundle_id") or "com.apple.mobilesafari"
                run_idb(["launch", bundle_id])
                return self._send(200, {"ok": True, "bundle_id": bundle_id})
            if path == "/tap":
                x = float(body["x"])
                y = float(body["y"])
                run_idb(["ui", "tap", str(int(round(x))), str(int(round(y)))])
                return self._send(200, {"ok": True, "x": x, "y": y})
            if path == "/type":
                text = body.get("text") or ""
                run_idb(["ui", "text", text])
                return self._send(200, {"ok": True, "characters": len(text)})
            if path == "/swipe":
                direction = (body.get("direction") or "up").lower()
                width, height = STATE["width"], STATE["height"]
                cx, cy = width // 2, height // 2
                if direction == "up":
                    start, end = (cx, int(height * 0.75)), (cx, int(height * 0.25))
                elif direction == "down":
                    start, end = (cx, int(height * 0.25)), (cx, int(height * 0.75))
                elif direction == "left":
                    start, end = (int(width * 0.8), cy), (int(width * 0.2), cy)
                else:
                    start, end = (int(width * 0.2), cy), (int(width * 0.8), cy)
                run_idb(["ui", "swipe", str(start[0]), str(start[1]), str(end[0]), str(end[1]), "--duration", "0.25"])
                return self._send(200, {"ok": True, "direction": direction})
            if path == "/screenshot":
                with tempfile.NamedTemporaryFile(suffix=".jpg", delete=False) as handle:
                    target = handle.name
                try:
                    run_idb(["screenshot", "--type", "jpeg", target])
                    with open(target, "rb") as handle:
                        payload = base64.b64encode(handle.read()).decode("ascii")
                finally:
                    try:
                        os.unlink(target)
                    except OSError:
                        pass
                return self._send(200, {"ok": True, "image_base64": payload})
            return self._send(404, {"ok": False, "error": "unknown path"})
        except KeyError as error:
            return self._send(400, {"ok": False, "error": "missing field %s" % error})
        except Exception as error:  # noqa: BLE001 - surface the failure to the app
            return self._send(500, {"ok": False, "error": str(error)})


def main():
    parser = argparse.ArgumentParser(description="Skydive Mac execution node")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8100)
    parser.add_argument("--token", default=os.environ.get("SKYDIVE_NODE_TOKEN", ""))
    parser.add_argument("--udid", default=None, help="device UDID when several are connected")
    parser.add_argument("--width", type=int, default=1290, help="device screen width in points")
    parser.add_argument("--height", type=int, default=2796, help="device screen height in points")
    parser.add_argument("--dry-run", action="store_true", help="log idb commands without running them")
    args = parser.parse_args()

    if not args.token:
        parser.error("--token (or SKYDIVE_NODE_TOKEN) is required; use the same value in the app")
    if args.host != "127.0.0.1":
        print("WARNING: listening on %s exposes device control to your network." % args.host)

    STATE.update({
        "token": args.token,
        "udid": args.udid,
        "width": args.width,
        "height": args.height,
        "dry_run": args.dry_run,
    })

    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print("Skydive node on http://%s:%d (idb=%s, dry_run=%s)" % (
        args.host, args.port, shutil.which("idb") is not None, args.dry_run))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("stopping")
        server.shutdown()


if __name__ == "__main__":
    main()
