# Skydive for iPhone

An autonomous AI operator for iOS 17+, written in Swift and SwiftUI. You give it a goal in text or
by voice; it plans, observes the screen, acts with the mechanisms iOS actually exposes, verifies the
result, and replans when something fails.

Built for iPhone 15 Pro Max. No jailbreak, no private APIs, no paid services required.

```
«Открой Safari, найди информацию, сравни результаты, сохрани нужные данные и подготовь отчёт»
```

## What it really does

| Capability | How | Status |
|---|---|---|
| Chat with streaming answers | Any OpenAI-compatible provider (OpenRouter, NVIDIA NIM, custom) | works |
| Voice input and spoken replies | Speech framework + `AVSpeechSynthesizer` | works |
| Web research: search, open, read, click, fill, scroll | Own `WKWebView` driven by a fixed, validated JS library | works |
| Screen observation | ReplayKit broadcast extension → Vision OCR → elements | works (user starts the broadcast) |
| Multi-step tasks | PLAN → OBSERVE → ANALYZE → ACT → VERIFY → REPLAN engine | works |
| Verification before claiming success | Model verdict + deterministic screen-diff fallback | works |
| File output | Documents directory, reported as deliverables | works |
| Open apps / run Shortcuts | URL schemes and `shortcuts://run-shortcut` | works, always confirmed |
| Long-term memory | Local TF-IDF store with redaction | works |
| Task history and diagnostics | Local JSON logs with export | works |
| Background runs | `BGTaskScheduler` queue (best effort) | works, OS-scheduled |
| Siri / Shortcuts entry point | App Intents (`Run a Skydive task`) | works |
| Taps inside **other** apps | Optional Mac node (`idb` over USB) | works with a Mac |
| Taps inside other apps **without** a Mac | — | impossible on iOS |

## What iOS does not allow

There is no public API for a third-party app to tap, swipe or type into another app. Voice Control,
Switch Control and AssistiveTouch are user-driven accessibility features with no automation API;
`ScreenCaptureKit` is macOS-only; ReplayKit can observe but never inject; Shortcuts cannot tap
arbitrary UI. Skydive is built around that reality instead of pretending otherwise.

Read the full analysis: [docs/RESEARCH-IOS-CAPABILITIES.md](docs/RESEARCH-IOS-CAPABILITIES.md).
Remaining gaps: [docs/LIMITATIONS.md](docs/LIMITATIONS.md).

## Screens

* **Chat** — voice orb, text field, live plan with per-step status, screen observation card,
  confirmation cards, STOP.
* **Browser** — the agent's `WKWebView` with back/forward/reload and a visible URL.
* **Models** — provider, live model list, key management, temperature and token budget.
* **Agent settings** — step limits, image sharing, search engine, speech, Mac node.
* **Permissions** — microphone, speech, screen broadcast with frame age.
* **Memory** — stored facts with importance, search and delete.
* **History** — finished tasks with steps and deliverables.
* **Automation** — background queue and scheduling.
* **Diagnostics** — structured logs with export.

## Quick start

```bash
brew install xcodegen
git clone https://github.com/Musaroz2000-ship-it/skydive-iphone.git
cd skydive-iphone
xcodegen generate
open Skydive.xcodeproj
```

Then: set your bundle id and App Group, run on the device, open **Models**, paste an API key
(OpenRouter free tier works), pick a model. Full instructions: [docs/SETUP.md](docs/SETUP.md).

## How the agent works

1. **Plan** — the model returns JSON steps with an expected observable outcome per step.
2. **Observe** — a ReplayKit frame goes through Vision OCR into normalized elements, or the
   in-app browser DOM is used when that is the active surface.
3. **Analyze** — the model picks exactly one action from `allowed_actions`, a list computed from
   the live capability snapshot. It cannot request an action the device cannot perform. The prompt
   carries the full parameter contract for those actions, and `ActionNormalizer` folds the aliases
   models invent (`label`, `element`, `css`, `arguments`…) into the canonical keys before the
   security policy and the executor see the action.
4. **Act** — the app executes it: JS in its own page, a URL scheme, a Shortcut, a file write, a
   confirmed tap on the Mac node.
5. **Verify** — the model judges the expected outcome against the new observation; if it fails, a
   deterministic screen-diff check runs. "No error" is never accepted as success.
6. **Replan** — after a retry, the model gets the failure and the screen and produces a new plan.
   Budgets (`maxSteps`, `maxReplans`) stop runaway loops.

Architecture and guarantees: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Язык интерфейса

Приложение по умолчанию полностью на русском: экраны, статусы, ошибки, план задачи, подсказки
Siri, распознавание речи и озвучка (`ru-RU`). Системный промпт требует отвечать по-русски и
сохранять без изменений код, URL, JSON и имена API. Если провайдер всё равно ответил по-английски,
`LanguageGuard` это замечает и один короткий запрос переводит ответ — переключатель находится в
**Настройки агента → Язык**. Английский интерфейс остаётся доступен там же.

## Performance

Every model call is measured: first-token latency, total time, prompt and answer size. The numbers
appear in **Diagnostics → Model speed** and in the log, so a slow provider is visible instead of
guessed.

What the app does to keep answers fast:

* one shared `URLSession` for the whole process, so TLS connections are reused between messages;
* screen analysis raced against a 1.5 s deadline and memory lookup in parallel — a slow OCR pass can
  no longer delay the first token;
* streamed deltas coalesced into ~25 UI updates per second instead of one SwiftUI pass per token;
* explicit statuses (`подключение` → `генерация` → `печатаю` → `готово`) so the screen never looks
  frozen;
* no duplicate or retried requests: one user message produces exactly one streamed completion (plus
  one optional translation when the answer ignored the language directive).

## Models

Any OpenAI-compatible endpoint. Providers are data, not code:

| Provider | Base URL | Notes |
|---|---|---|
| OpenRouter | `https://openrouter.ai/api/v1` | many `:free` models, some with vision |
| NVIDIA NIM | `https://integrate.api.nvidia.com/v1` | free tier |
| Custom | your URL | llama.cpp, Ollama, LM Studio, vLLM |

The model list is fetched live and merged with a curated fallback, so switching models never
requires a new build. Vision models are flagged; screen images are only attached when you allow it.

## Safety

* STOP is always available and cancels the task immediately.
* Purchases, deletions, publishing, sending and shortcuts require an explicit confirmation card.
* Passwords, card numbers, CVVs and one-time codes are refused and redacted from observations.
* API keys live in the Keychain and never appear in prompts, logs or the repository.
* Screen frames leave the device only with explicit consent.
* Details: [docs/SECURITY.md](docs/SECURITY.md).

## Verification status

* `Core CI` (Linux, official `swift:5.10` container) — green: `swift build --target SkydiveCore` and
  **116 tests, 0 failures**.
* `iOS CI` (`macos-15`) — green on run
  [`50419809629`](../../actions/runs/50419809629): `swift test`, `xcodegen generate`, then a
  Release device build (`-sdk iphoneos`, `CODE_SIGNING_ALLOWED=NO`) packaged into
  `Skydive-unsigned.ipa` with `Payload/Skydive.app` (1.4 MB artifact `Skydive-unsigned-ipa`).
* The packaged app contains `PlugIns/SkydiveBroadcast.appex`
  (`NSExtensionPointIdentifier = com.apple.broadcast-services-upload`). The job asserts the embedded
  extension, the bundle-id prefix rule and `group.com.skydive.app` in both entitlements before it
  uploads the IPA, so a broken bundle never reaches the artifact.
* Workflows: [Core CI](../../actions/workflows/core-ci.yml) · [iOS CI](../../actions/workflows/ios-ci.yml)
  (artifacts `Skydive-unsigned-ipa` and `build-logs`).
* Not yet validated on a physical device: signing, App Group, broadcast extension, speech
  permissions. The setup guide covers each step.

## Repository layout

```
Package.swift                 SkydiveCore + SkydiveVision libraries
Sources/SkydiveCore           Models, AI, Engine, Memory, Persistence, Web (no UIKit)
Sources/SkydiveVision         Vision OCR, element inference, screen diff
Sources/SkydiveApp            SwiftUI app, services, intents
Sources/SkydiveBroadcast      ReplayKit broadcast upload extension
Tests/SkydiveCoreTests        116 unit tests (run on Linux and macOS)
Tests/SkydiveVisionTests      element inference tests (macOS)
mac-node/                     optional Python bridge for real taps via idb
project.yml                   XcodeGen definition (app + extension + entitlements + plist)
docs/                         research, architecture, security, limitations, setup
.github/workflows/            Core CI (Linux) and iOS CI (macOS)
```

## Troubleshooting

**«Заблокировано политикой безопасности: некорректное действие: нужен один из параметров: text,
selector или element_id»** — this was a real bug: the prompt listed action names without their
parameters, so models invented keys and the validator rejected the call. Fixed in `ActionSchema`
(published contract), `ActionNormalizer` (aliases and element ids) and the DOM scripts (selector
support). If you still see it, the model returned an action with no usable target at all — the app
now says exactly which id or selector was missing.

**Пустой ответ или таймаут** — check **Diagnostics**: the log shows the HTTP status and the measured
first-token time. Free provider tiers queue during peak hours; switching the model does not require
a new build.

## Docs

* [Research: what iOS allows](docs/RESEARCH-IOS-CAPABILITIES.md)
* [Architecture](docs/ARCHITECTURE.md)
* [Security model](docs/SECURITY.md)
* [Limitations](docs/LIMITATIONS.md)
* [Setup](docs/SETUP.md)
* [Mac node](mac-node/README.md)

## License

Personal project, no license file yet. Ask the repository owner before redistributing.
