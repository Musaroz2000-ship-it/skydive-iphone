# iOS automation research: what actually works in 2026

This document is the technical basis for the architecture. Every claim below is about **public,
documented iOS behaviour**. Where something is impossible, the document says so instead of
inventing an API.

## Summary

| Mechanism | Can do | Third-party app can use it | Can control other apps | Runs in background | Key limit |
|---|---|---|---|---|---|
| Own `WKWebView` | Full DOM read/click/type via JavaScript | Yes, always | Only pages the app loads | Only while app is active | Not Safari's tabs |
| Safari Web Extension | Inject content scripts into Safari pages | Yes, with user enabling it | Safari pages only | Extension runs while Safari is open | Cannot tap native UI; needs user opt-in |
| ReplayKit in-app capture | Record own app's screen | Yes | No | Limited | Own content only |
| ReplayKit broadcast extension | Receive whole-screen frames while a broadcast runs | Yes | No (observation only) | Yes, while broadcasting | ~50 MB extension budget, user starts it |
| Apple Vision (OCR) | Read text from frames | Yes | No | Yes | Text only, no control tree |
| Accessibility (`UIAccessibility`) | Expose/read **own** UI | Yes | No | n/a | No cross-app tree |
| XCUITest / WebDriverAgent | Real taps and typing in any app | Yes, but from a **Mac** | Yes | While test session runs | Developer machine, device pairing |
| Shortcuts | Run user-authored flows, open apps, HTTP, files | Yes, run by name | Only actions Shortcuts offers | Via automations, OS-scheduled | Cannot tap arbitrary UI |
| App Intents | Expose **own** actions to Siri/Shortcuts | Yes | No | Via Shortcuts | Cannot call other apps' intents |
| URL schemes / Universal Links | Open another app at a known screen | Yes | Launch only | No | `canOpenURL` allow-list |
| Voice Control | User speaks UI commands | **No API** | Yes, by the user's voice | n/a | User-created commands only |
| Switch Control | Switch-driven navigation | **No API** | Yes, by the user | n/a | User-created recipes only |
| AssistiveTouch | On-screen pointer + custom gestures | **No API** | Yes, by the user | n/a | Manual gestures |
| ScreenCaptureKit | Screen capture on macOS | macOS only | macOS | Yes | Not available on iOS |
| Bluetooth HID | Use external keyboard/mouse with iPhone | Host side only | No | n/a | iPhone cannot inject HID into itself |
| Jailbreak + private APIs | Anything | Only on jailbroken devices | Yes | Yes | Unsupported, insecure, out of scope |

## Per-mechanism findings

### Voice Control
Voice Control is a user-facing accessibility feature. The user creates custom commands in
Settings; a command can run a Shortcut, open an app, or tap a visible label. The system draws
numbered overlays so the user can say "tap 3". There is **no public API** for an app to read,
create, or trigger Voice Control commands, and no way to run it programmatically.

Consequence for Skydive: the app can *generate a ready-to-paste command list* and instructions,
but the user must add those commands once. That is a user-assisted path, not remote control.

### Switch Control and AssistiveTouch
Both are user-driven. Recipes and custom gestures are created by the user in Settings. Neither
exposes an automation API. They can be combined with Shortcuts (a switch can trigger a shortcut),
but a third-party app still cannot drive them.

### Shortcuts
`shortcuts://run-shortcut?name=...` is a documented URL scheme, and `canOpenURL` confirms the
Shortcuts app is installed. Shortcuts can open apps, call HTTP endpoints, read/write files, and
chain app intents. Shortcuts **cannot** tap arbitrary UI inside another app — there is no "tap at
coordinate" action. Personal Automations are scheduled by iOS, not by the app.

Skydive therefore treats Shortcuts as a first-class action (`runShortcut`) with mandatory user
confirmation, because a shortcut can do anything the user built into it.

### App Intents
App Intents expose **this app's** actions to Siri, Shortcuts, Spotlight and widgets. There is no
API to invoke another app's intents directly; you can only ask Shortcuts to run a shortcut that
contains them. Skydive ships one intent (`Run a Skydive task`) so Siri and shortcuts can start the
agent.

### ReplayKit
Two different things share the name:

* `RPScreenRecorder` records the app's own screen and audio. It does not see other apps.
* A **Broadcast Upload Extension** (`RPBroadcastSampleHandler`) receives the whole device screen
  while the user has started a broadcast from Control Center or `RPSystemBroadcastPickerView`.
  Frames arrive as `CMSampleBuffer`s. The extension has a tight memory budget (roughly 50 MB), so
  frames must be downscaled and written out immediately.

Neither path can inject touches. Capture is observation only. iOS also shows a red recording
indicator, which is correct behaviour and cannot be hidden.

### ScreenCaptureKit
macOS 12.3+ only. It is not available on iOS and is not used by this project.

### Vision framework
`VNRecognizeTextRequest` gives on-device OCR with bounding boxes. It is fast enough for
~1 frame/second on an iPhone 15 Pro Max. Bounding boxes are normalized with a bottom-left origin;
Skydive flips them to top-left.

Limitation: OCR gives text and geometry, not roles. Skydive infers buttons/fields/links from text
shape and box geometry (see `ElementDetector`). This is a heuristic and is documented as such.

### Accessibility APIs
`UIAccessibility` describes the app's own views. Reading another app's accessibility tree requires
private APIs or a test runner. `XCUIApplication` from XCTest can query and tap any app, but it runs
under `xcodebuild test` from a Mac, not inside a shipped app.

### Safari Web Extensions
A Safari Web Extension can inject content scripts into pages the user visits, with the user
enabling the extension in Settings. It can read and modify the DOM of Safari pages and talk to the
containing app through `SafariWebExtensionHandler`. It cannot tap native UI, and it only runs while
Safari is in use.

Skydive does not ship a Safari extension in this build. Instead the agent drives its **own**
`WKWebView`, where it has full, reliable DOM control without asking the user to enable anything.
The extension route is documented in `LIMITATIONS.md` as a possible future addition.

### URL schemes and Universal Links
`UIApplication.open` plus `canOpenURL` (with `LSApplicationQueriesSchemes`) can open another app at
a known entry point: `safari://`, `shortcuts://`, `maps://`, `shareddocuments://`, `mobilenotes://`,
`googlechrome://`, and so on. The app cannot read what happens inside the target app, and many apps
have no documented scheme at all.

### Background tasks
`BGAppRefreshTask` and `BGProcessingTask` are scheduled by the system based on usage patterns,
charging state and Low Power Mode. There is no cron. Skydive queues goals and processes them when
iOS grants a refresh, with all risky actions blocked (no UI is available to confirm).

### Siri
Siri reaches apps through App Intents and Shortcuts only. There is no "Siri, tap that button"
surface for third-party apps.

### Bluetooth HID and external devices
iOS is a HID **host**: it accepts input from keyboards, mice and switches. A third-party app cannot
synthesise HID events into the system, and an iPhone cannot act as a HID peripheral to itself. An
external BLE keyboard plus Voice Control is a real workflow, but it is user-driven.

### External execution node (Mac)
The one supported way to send real taps into other apps is to run a test automation agent on a
connected Mac: WebDriverAgent (Appium) or `idb` (Facebook's iOS Development Bridge). Both are open
source and free. The Mac talks to the device over USB (or Wi-Fi for WDA) and injects touches at the
system level.

Skydive implements this as an **optional** node (`mac-node/skydive_node.py`) with a token-
authenticated HTTP API, and the iPhone app remains the UI and the decision maker. Every tap is
confirmed in the app first.

### Jailbreak
A jailbroken device with private APIs or root could do anything. That path is explicitly out of
scope: it is unsupported, insecure, and cannot be distributed. It is not implemented.

## Hybrid architecture chosen

No single mechanism covers the whole task, so the agent picks per action from a capability
registry that reflects the real device state:

1. **Web tasks** → in-app `WKWebView` (search, extract, click, fill, scroll). Fully reliable.
2. **Observation** → ReplayKit broadcast frames + Vision OCR, or the in-app DOM when the browser
   is the active surface. Frames go to a vision model only with explicit consent.
3. **Opening other apps** → documented URL schemes and Universal Links, with confirmation.
4. **Complex multi-step flows in other apps** → user-authored Shortcuts, with confirmation.
5. **Real taps inside other apps** → optional Mac node, per-tap confirmation.
6. **Hands-free control** → Speech recognition for input, `AVSpeechSynthesizer` for output, plus
   generated Voice Control command lists for users who prefer system-level voice control.
7. **Scheduled work** → `BGTaskScheduler` best-effort queue, documented as non-deterministic.

The model never invents a capability: `CapabilityRegistry` produces the list of allowed actions
from a live snapshot, and that list is embedded in the system prompt for every planning call.
If a capability is unavailable, the agent must say so and propose an alternative.
