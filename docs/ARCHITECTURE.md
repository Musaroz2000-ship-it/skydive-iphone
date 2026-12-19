# Architecture

## Modules

```
Package.swift
├── SkydiveCore        Foundation-only. Builds and tests on macOS and Linux.
│   ├── Models         Action, Observation, PlanStep, TaskOutcome, Capability, AgentEvent
│   ├── AI             LLMClient (OpenRouter/NVIDIA/custom), SSEParser, PromptBuilder, LLM planner
│   ├── Engine         TaskEngine, SecurityPolicy, CapabilityRegistry, executor protocols
│   ├── Memory         MemoryStore (local TF-IDF retrieval)
│   ├── Persistence    FileStorage, SettingsStore, TaskHistoryStore, DiagnosticsLog
│   └── Web            BrowserScript (JS), BrowserPageParser, ExternalNodeClient, BroadcastFrameStore
├── SkydiveVision      Apple-only. Vision OCR → elements → observation.
└── Sources/SkydiveApp SwiftUI app, services, intents.
    Sources/SkydiveBroadcast  ReplayKit broadcast upload extension.
```

The engine has no dependency on UIKit or SwiftUI, so the whole decision loop is testable on a
Linux runner (`swift test` with 84 tests) and on macOS (including Vision tests).

## The loop

```
        ┌──────────────────────────────────────────────────────┐
        │                       TaskEngine                     │
        │                                                      │
 goal → PLAN ──► OBSERVE ──► ANALYZE ──► ACT ──► VERIFY ──┐    │
        ▲          (screen,     (model     (action  (model   │    │
        │           DOM or       picks      executor)  checks  │    │
        │           external)    action)               result) │    │
        │              │                                    │    │
        │              └────────────── failure ◄─────────────┘    │
        │                                 │                       │
        └────────── REPLAN ◄───────────────┘                       │
                        (maxReplans, then fail with a reason)      │
        └──────────────────────────────────────────────────────┘
```

Guarantees:

* Every step has a goal, a status, an attempt counter, a result and a verification string.
* A step only becomes `succeeded` after verification. The fallback verifier requires either a
  screen change or concrete output — "no error" is never enough.
* `STOP` cancels the Swift task and flips an actor flag that is checked between phases.
* Replanning has a budget. When it runs out the task fails with the actual reason.
* The engine emits `AgentEvent`s for the UI; it never touches UI state directly.

## Action model

`ActionKind` is a closed enum. Every kind has a parameter contract (`ActionSchema`), a validator
(`validationError()`), a risk level and a real implementation in `AppActionExecutor`. The model
cannot request an action that is not in `allowed_actions`, and `CapabilityRegistry` computes that
list from a live snapshot:

### Parameter contract, normalization and validation

Three components read the same source of truth, which is what keeps them from drifting apart:

1. `ActionSchema.parameters(for:)` declares canonical names, aliases and hints per action, and
   `ActionSchema.promptContract(for:)` renders it into the plan, decision and replan prompts. The
   model is told exactly which keys to use.
2. `ActionNormalizer` folds everything else into those keys: `label`/`element`/`css`/`id`,
   `arguments`/`args` bags, flat action fields, schemeless URLs (`example.com` → `https://…`),
   Russian or English scroll directions, and observation element ids resolved to visible labels.
   Unknown keys are preserved but ignored.
3. `ActionRequest.validationError()` runs on the normalized action and reports the exact missing
   key. `TaskEngine` normalizes **before** `SecurityPolicy`, so the policy always inspects canonical
   parameters and normalization can never widen what is allowed.

`browserClick` and `browserFill` accept `text`, `selector` or `element_id`; the injected DOM
scripts match by CSS selector first and fall back to a visible-label match, so a model that knows
either the DOM shape or the visible text succeeds.

### Latency path

```
user message
  ├─ memory lookup (actor, off the main actor)      ─┐
  ├─ screen analysis raced with a 1.5 s deadline     ├─ parallel
  └─ request build + shared URLSession               ─┘
        ↓ SSE stream (shared TLS connection)
     deltas coalesced to ~25 UI updates/s
        ↓
     LanguageGuard → optional one-shot translation
```

`LLMTiming` records first-token and total time per call (`plan`, `decide`, `verify`, `replan`,
`answer`, `chat`); `TimingCollector` keeps the last 40 samples for the Diagnostics screen.

| Capability | Backing API | Availability probe |
|---|---|---|
| In-app browser | `WKWebView` + injected JS | always |
| Screen capture | ReplayKit broadcast extension + App Group frame | app-group container exists + frame age < 5 s |
| OCR | Vision | always on iOS 17 |
| Deep links | `UIApplication.open` / `canOpenURL` | scheme allow-list |
| Shortcuts | `shortcuts://run-shortcut` | `canOpenURL("shortcuts://")` |
| Speech in | Speech + AVAudioSession | both permissions granted |
| Speech out | AVSpeechSynthesizer | always |
| Files | Documents directory | always |
| Clipboard | UIPasteboard | always |
| Mac node | HTTP bridge (`idb`) | `/health` with token |
| Background | BGTaskScheduler | enabled + task submitted |

## Model protocol

All planning calls are JSON-only. Example decision:

```json
{
  "done": false,
  "reasoning": "The results page is loaded; open the first organic result.",
  "expected_outcome": "Article page with a heading about battery life",
  "action": {"kind": "browserClick", "parameters": {"text": "iPhone 15 Pro Max battery"}, "rationale": "first result"}
}
```

Parsing is deliberately tolerant (`JSONObject`, `ModelOutputParser`): code fences, prose around
JSON, trailing commas, numeric values where strings are expected, and bare arrays are all handled.
A malformed answer triggers a replan instead of a crash.

## Observation model

`Observation` carries a normalized element list (id, label, role, frame, confidence, secure flag),
page text, a context line and an optional downscaled JPEG. `promptDescription()` renders a compact
text form for the model and **redacts** password/payment/one-time-code elements and lines.

Sources, in priority order:

1. ReplayKit frame → Vision OCR → element inference (`screenCapture`).
2. In-app browser DOM → `BrowserPageParser` (`inAppBrowser`).
3. Mac node screenshot (optional, not used for OCR in this build).
4. Nothing (`none`) with an explanation of why.

## Memory

`MemoryStore` keeps JSON records with kind, tags, importance and timestamp. Retrieval is TF-IDF
over a simple tokenizer plus recency and importance boosts. It is fully local, deterministic and
testable. Secrets are sanitized before storage (`TextSanitizer`).

## Persistence

Everything lives in the app's Documents directory:

```
Documents/
├── memory/records.json
├── history/tasks.json
├── logs/diagnostics.json
└── reports/…            (agent-written deliverables)
```

API keys and the Mac node token live only in the Keychain (`kSecClassGenericPassword`, device-only
accessibility). Settings live in `UserDefaults` and never contain credentials.

## Concurrency

* `TaskEngine`, `MemoryStore`, `TaskHistoryStore`, `DiagnosticsLog` are actors.
* `AppEnvironment`, `AgentCoordinator`, `BrowserController`, `SpeechService` are `@MainActor`.
* `AppActionExecutor` is a thin `@unchecked Sendable` adapter that hops to the main actor for
  UIKit work.
* Engine events are delivered to the UI through a `@Sendable` closure that hops to the main actor.

## Failure handling

| Failure | Behaviour |
|---|---|
| Missing API key | Chat error, task not started, Models screen points at the key field |
| HTTP 4xx/5xx | `LLMError.http` with sanitized body, surfaced in chat |
| Malformed JSON | Tolerant parser; if unusable → replan |
| Action fails | Retry once, then replan, then fail with the reason |
| Verification fails | Retry, replan, then fail — never reported as success |
| Policy denial | `blocked` outcome with the policy reason |
| User declines | `cancelled` outcome |
| No network | `LLMError.transport` shown; local features (memory, history, browser) still work |

## Tests

* `Tests/SkydiveCoreTests` — 84 tests: SSE parsing, tolerant JSON, action validation, security
  policy, capability registry, prompt construction, JS escaping and injection safety, page parsing,
  LLM request/stream/error handling with a stubbed `URLProtocol`, memory retrieval, history,
  settings, diagnostics, frame store, and the full engine loop with deterministic fakes
  (happy path, verification failure, replan, budget exhaustion, policy block, decline, stop, limits).
* `Tests/SkydiveVisionTests` — element inference, dedupe, sensitive-field redaction, screen diff.
* CI: `.github/workflows/core-ci.yml` (Linux) and `.github/workflows/ios-ci.yml` (macOS build).
