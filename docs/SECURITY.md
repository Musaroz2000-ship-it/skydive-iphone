# Security model

## Principles

1. **The user can always stop.** The STOP control cancels the running Swift task, flips an engine
   flag checked between phases, stops speech and declines any pending confirmation.
2. **Nothing leaves the device without consent.** Screen frames are only attached to model
   requests when *Send screen frames to the model* is enabled, and only to the provider the user
   configured.
3. **No secrets in the repository or logs.** API keys and the Mac node token live in the Keychain.
   `TextSanitizer` strips keys, bearer tokens, card numbers and e-mail addresses from logs, memory
   and error messages.
4. **No password or payment entry.** `SecurityPolicy` denies `browserFill` into fields whose label
   matches password / card / CVV / OTP / security-code keywords, and sensitive lines are removed
   from every observation sent to a model.
5. **Least authority.** The app requests microphone and speech permissions only when voice is used.
   The Mac node is off by default and token-authenticated.

## Confirmation gates

| Action | Gate |
|---|---|
| `runShortcut` | always confirmed (a shortcut can do anything the user built) |
| `openApp`, `openURL` | confirmed (leaves the app) |
| `externalLaunchApp`, `externalTap`, `externalType`, `externalSwipe` | always confirmed, and denied outright unless the node is enabled |
| `browserClick` with destructive label (buy, pay, delete, send, publish, …) | confirmed |
| Any action while the goal mentions purchase/deletion/publication | confirmed |
| `browserFill` into a sensitive field | denied |
| `writeFile` outside the sandbox, with `..`, or absolute | denied |
| Unknown/invalid parameters | denied before execution |

Confirmation is a blocking UI card with the action summary and the reason. Declining returns a
`cancelled` outcome — the agent does not retry behind the user's back.

## Threat model

| Threat | Mitigation |
|---|---|
| Malicious page text tries to make the model call a dangerous action | Closed action set, per-action policy, confirmations, no raw JS from the model |
| Prompt injection asks for the API key | The key is never in any prompt; the model only sees sanitized observations |
| Model tries to type a password | Policy denies sensitive fields; observation redaction hides them |
| Runaway loop / cost | `maxSteps`, `maxReplans`, token caps, STOP |
| Stolen phone reads keys | Keychain items use `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` |
| LAN attacker drives the Mac node | Token required (`X-Skydive-Token`, constant-time compare), loopback bind by default, no shell endpoint |
| Oversized page blows the context window | Text truncation at every boundary, element caps |
| Logs leak personal data | Sanitizer runs on every log write and every memory write |

## What the app deliberately does not do

* It does not hide the ReplayKit recording indicator.
* It does not bypass iOS permission prompts or use private APIs.
* It does not read other apps' data, keychain items or network traffic.
* It does not store raw screenshots: only the latest frame exists in the App Group container and it
  is overwritten continuously; `Clear` removes it.
* It does not auto-approve medium or high risk actions, even in background mode (background runs use
  a deny-all confirmer).

## Mac node hardening

`mac-node/skydive_node.py`:

* Requires a shared token; requests without it get `401`.
* Binds to `127.0.0.1` unless `--host` is given, and prints a warning when it is.
* Exposes only `/health`, `/launch`, `/tap`, `/type`, `/swipe`, `/screenshot`.
* Never executes shell commands from the request body: arguments are passed as a list to `idb`.

Recommended: run it on a trusted network, keep the token long and random, and stop the node when
you are not using cross-app control.

## Reporting

This is a personal project without a security team. If you find a problem, open an issue with a
reproduction and avoid including real credentials or personal data.
