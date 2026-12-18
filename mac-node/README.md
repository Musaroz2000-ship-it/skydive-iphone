# Skydive Mac node

Optional bridge that gives the iPhone app real touch injection into other apps. iOS has no public
API for this, so the node drives the device from a Mac over USB using
[idb](https://github.com/facebook/idb) (open source, free).

The iPhone remains the brain and the UI. The node is a dumb executor: it only performs the exact
gesture it is asked for, after the app has asked the user to confirm it.

## Install

```bash
brew tap facebook/fb
brew install idb-companion
pip3 install fb-idb

# trust the device
idb list-targets
```

## Run

```bash
python3 mac-node/skydive_node.py --token "$(openssl rand -hex 24)" --port 8100
```

Options:

| Flag | Default | Meaning |
|---|---|---|
| `--host` | `127.0.0.1` | Bind address. Use `0.0.0.0` only on a trusted network |
| `--port` | `8100` | HTTP port |
| `--token` | `$SKYDIVE_NODE_TOKEN` | Shared secret; required |
| `--udid` | auto | Device UDID when several are connected |
| `--width` / `--height` | `1290` / `2796` | Screen size used to compute swipe coordinates |
| `--dry-run` | off | Log the `idb` commands without executing them |

## API

All requests need `X-Skydive-Token`.

| Method | Path | Body | Effect |
|---|---|---|---|
| GET | `/health` | – | `{ok, idb, dry_run, targets, screen}` |
| POST | `/launch` | `{"bundle_id": "com.apple.mobilesafari"}` | Launch an app |
| POST | `/tap` | `{"x": 200, "y": 640}` | Tap in device points |
| POST | `/type` | `{"text": "hello"}` | Type text |
| POST | `/swipe` | `{"direction": "up"}` | Swipe up/down/left/right |
| POST | `/screenshot` | – | Base64 JPEG of the screen |

Errors return `{"ok": false, "error": "..."}` with 4xx/5xx.

## Security

* Token compared in constant time; no token → 401.
* Loopback bind by default; a warning is printed if you expose it.
* No shell execution: arguments are passed as a list to `idb`.
* Only the six endpoints above exist. There is no “run this script” endpoint.
