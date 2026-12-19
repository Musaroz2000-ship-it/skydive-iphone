# Limitations (honest list)

## Hard platform limits

1. **No touch injection into other apps.** iOS exposes no public API for a third-party app to tap,
   swipe or type into another app. Voice Control, Switch Control and AssistiveTouch are user-driven
   accessibility features without an automation API. This is why Skydive drives its own browser for
   web work and offers the Mac node for real cross-app taps.
2. **No silent screen capture.** ReplayKit requires the user to start a broadcast (or records only
   the app's own content). There is no background screen-reading API.
3. **No access to Safari tabs.** `SFSafariViewController` and Safari itself are opaque to the app.
   The in-app `WKWebView` is a different browser session with its own cookies.
4. **No guaranteed background schedule.** `BGTaskScheduler` is opportunistic; iOS may run the task
   minutes or hours later, or not at all under Low Power Mode.
5. **No cross-app accessibility tree.** OCR plus geometry is a heuristic: it can misclassify a
   label as a button, and it cannot see icons without text.
6. **App Store distribution of the Mac node is irrelevant but the node itself needs a Mac.** It is a
   developer tool, not part of the app bundle.

## What this build does not include

| Missing | Why | Workaround |
|---|---|---|
| Safari Web Extension | Requires a second target, user opt-in in Settings, and only helps Safari pages | In-app browser covers the same use case more reliably |
| Full WebDriverAgent/Appium client | The `idb` bridge is smaller and sufficient; WDA would add a second dependency | `ExternalNodeClient` speaks a simple HTTP contract; a WDA adapter can be added |
| On-device LLM | Quality and memory constraints; would need a multi-GB download | Any OpenAI-compatible endpoint, including a local llama.cpp server via *Custom* provider |
| Speech-to-speech | Not needed; STT + LLM + TTS is simpler and cheaper | Existing voice input/output |
| Jailbreak/private APIs | Unsupported, insecure, undistributable | Not attempted |
| iCloud sync of memory/history | Out of scope for the first version | Files are local; export manually |

## Known rough edges

* Vision OCR is tuned for Latin script; Cyrillic works but confidence is lower. Set recognition
  languages in `TextRecognizer` if needed.
* `ElementDetector` role inference is heuristic; a compact long label may be classified as a
  button. The model can always use the raw text and the in-app browser instead.
* Search engines sometimes show consent walls. The agent can click "Accept" (a normal click, not a
  destructive one) but the page layout may need an extra scroll step.
* Long pages are truncated to keep the context window manageable; the agent can scroll and extract
  again.
* `BGTaskScheduler` cannot show UI, so background runs use a deny-all confirmer: anything that would
  need confirmation is blocked and reported in the notification.
* The Mac node's `/swipe` uses screen dimensions from `--width/--height` (defaults for iPhone 15 Pro
  Max). Adjust for other devices.
* The app has no App Store packaging: no privacy manifest file yet and no App Store screenshots.
  UI localization is in code (`L10n.t(ru:en:)`) with Russian as the default, not `.strings` files.
* The automatic translation fallback costs one extra short request and only fires when a model
  ignores the language directive. It is a setting (`Настройки агента → Язык`), not a guarantee of
  perfect translation of technical terms.

## Verification status

* `swift build --target SkydiveCore` and `swift test --filter SkydiveCoreTests` pass on Linux with
  Swift 6.0.3 (114 tests).
* Vision and app targets require Apple SDKs. The repository ships a macOS GitHub Actions workflow
  (`iOS CI`) that runs `swift test` and an `xcodebuild` simulator build; run it in your fork/CI to
  verify the Apple-only code on your machine.
* No build was executed on a physical iPhone in this environment; device signing, App Group
  provisioning and the broadcast extension must be validated on your device.
