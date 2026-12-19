# Setup

## Requirements

* macOS with Xcode 15.4 or newer (iOS 17 SDK).
* An iPhone running iOS 17+ (developed against iPhone 15 Pro Max).
* An Apple ID for free provisioning, or a paid developer account for the broadcast extension.
* Optional: a Mac with `idb` for cross-app taps (`brew tap facebook/fb && brew install idb-companion && pip3 install fb-idb`).

## 1. Generate the Xcode project

```bash
brew install xcodegen
cd skydive-iphone
xcodegen generate
open Skydive.xcodeproj
```

`project.yml` is the source of truth. Edit it, then re-run `xcodegen generate`. Do not commit
`Skydive.xcodeproj`.

## 2. Configure signing

In Xcode, select the `Skydive` target → *Signing & Capabilities*:

1. Choose your team. Replace `com.example.skydive` with your own bundle identifier
   (`project.yml` → `settings` → `PRODUCT_BUNDLE_IDENTIFIER`, then regenerate).
2. Add **App Groups** and create `group.com.skydive.app` (or your own id). If you change it, update
   `AppEnvironment`/`BroadcastFrameStore.defaultAppGroup` and the `SkydiveBroadcast` plist.
3. Repeat for the `SkydiveBroadcast` target. The extension must use the same App Group.

Free Apple IDs can sign the app; broadcast extensions usually require a paid account.

## 2b. Language

The app ships Russian-first. **Настройки агента → Язык** switches the interface and the model
answers between Russian and English, and toggles the automatic translation of answers that ignore
the language directive. Nothing else needs to be configured: speech recognition and speech output
follow the same setting.

## 2c. Installing on an iPhone without a Mac (eSign)

`iOS CI` uploads `Skydive-unsigned-ipa` on every push. To install it on your own device:

1. Download the artifact from the workflow run, unpack `Skydive-unsigned.ipa`.
2. Open eSign → *Sign* → pick the IPA → choose your certificate and provisioning profile →
   sign. The bundle id in the profile must match the app's bundle id.
3. Install the signed IPA. If the app was signed with a wildcard profile, the broadcast extension
   and the App Group may be unavailable; the app then reports screen capture as missing instead of
   failing silently.

## 3. Add an API key

Launch the app → **Models**:

1. Pick a provider: OpenRouter, NVIDIA NIM, or Custom (any OpenAI-compatible base URL).
2. Paste the key and tap **Save key**. It goes straight into the Keychain.
3. Tap **Refresh** to load the live model list, then pick a model. Vision-capable models are
   marked with an eye icon.

Free options that work:

* OpenRouter `:free` models (rate-limited; pick one with vision if you want screenshots).
* NVIDIA NIM free tier (`https://integrate.api.nvidia.com/v1`).
* Any local llama.cpp / Ollama / LM Studio server exposed over HTTP (use *Custom*; note that
  plain-HTTP endpoints need `NSAllowsLocalNetworking`, which is already enabled).

## 4. Enable screen observation (optional)

1. Open **Permissions** → *Start broadcast*.
2. In the ReplayKit sheet choose *Skydive Broadcast* and start it. A red indicator appears; this is
   iOS behaviour and cannot be hidden.
3. Return to the app. The Permissions screen shows frame age; the agent can now see the screen.
4. Enable *Send screen frames to the model* in **Settings** if you want frames attached to model
   requests (off by default).

Without a broadcast the agent still works: it observes the in-app browser DOM instead.

## 5. Voice

**Permissions** → allow microphone and speech recognition. Hold the orb in the chat screen to talk;
the transcript is editable before sending. Replies are spoken when *Speak replies* is on.

## 6. Background automation (optional)

**Automation** → enable background runs, add goals to the queue, and tap *Schedule*. iOS decides
when the refresh actually happens; expect it to be irregular. Background runs cannot confirm
anything, so risky actions are blocked and reported in a notification.

## 7. Mac node (optional, for taps inside other apps)

On the Mac:

```bash
python3 mac-node/skydive_node.py --token "$(openssl rand -hex 24)" --port 8100
```

On the phone: **Settings** → *Mac node* → enable, set `http://<mac-ip>:8100`, paste the same token,
tap **Save**, then **Test connection**. Use `--host 0.0.0.0` on the Mac if the phone must reach it
over the LAN, and keep that network trusted.

## 8. Tests and CI

```bash
swift test                      # core + vision (vision only on macOS)
swift test --filter SkydiveCoreTests
```

CI:

* `Core CI` runs `swift build --target SkydiveCore` and the core tests in the official
  `swift:5.10` Linux container.
* `iOS CI` runs on `macos-15`: `swift test`, `xcodegen generate`, an unsigned Release device build
  (`-sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO`), then packs
  `Payload/Skydive.app` into `Skydive-unsigned.ipa` and uploads it together with `build-logs`
  (`build.log`, `package-tests.log`, `xcodegen.log`, `project-structure.log`, `verification.log`).
  The job fails before uploading when the ReplayKit extension is missing, its bundle id is not
  prefixed by the app id, or `group.com.skydive.app` is absent from either entitlements file.

Download the build: Actions → *iOS CI* → latest run → Artifacts → `Skydive-unsigned-ipa`.
The archive is unsigned on purpose: eSign (or any other signer) applies the certificate and
provisioning profile on the device.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| “Add your API key” | No key for the selected provider | Models → Save key |
| Model list is empty | Key invalid or provider unreachable | Check the key, tap Refresh; curated fallback is used |
| Screen capture unavailable | Broadcast not started | Permissions → Start broadcast |
| Frames are stale | iOS suspended the extension | Restart the broadcast |
| `shortcuts://` unavailable | Shortcuts deleted | Reinstall Shortcuts |
| Mac node 401 | Token mismatch | Use the same token in app and node |
| Mac node 500 with “idb is not installed” | idb missing | Install idb-companion and fb-idb |
| Build error about App Group | Entitlement missing | Add App Groups to both targets |
| “Заблокировано политикой безопасности: некорректное действие … text, selector или element_id” | The model produced an action with no usable target | Fixed in the current build; if it reappears, Diagnostics shows the exact action and the screen state |
| Answer arrives in English | The model ignored the language directive | Check that *Переводить ответы на русский* is on; the log shows the translation request |
| Answer takes long to start | Provider queue, not the app | Diagnostics → *Скорость модели* shows first-token time; try another free model |
