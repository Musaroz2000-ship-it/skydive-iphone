# Project memory — skydive-iphone

## Publishing blocker (updated 2026-12-18, still open)
`GITHUB_TOKEN` is an OpenHands GitHub App **user-to-server** token (installation id 187573518,
client_id `Iv23lizrrwLGm04hszl7`). `GET /user/installations/187573518/repositories` returns
`total_count: 1` and the only repository is `Musaroz2000-ship-it/freeagent` — **skydive-iphone is not
in the installation**. Public read works through user permissions, so `GET /repos/...` misleadingly
reports `permissions.push = true`; every write (`git push`, `POST /git/refs`, `PUT /contents/...`)
fails with 403 `Resource not accessible by integration`.
Fix: install the app on `Musaroz2000-ship-it/skydive-iphone` with Contents RW **and Workflows write**
(we push `.github/workflows/*`, which plain OAuth tokens need the `workflow` scope for), or supply a
PAT with `repo` + `workflow`.
`OH_GIT_CREDENTIAL_ACCESS_TOKEN_GITHUB[_2]` are credential-helper tokens: 401 against the REST API.

## Local Swift toolchain on Debian 13 (no macOS)
```
curl -L -o /tmp/swift.tar.gz https://download.swift.org/swift-5.10.1-release/debian12/swift-5.10.1-RELEASE/swift-5.10.1-RELEASE-debian12.tar.gz
tar xzf /tmp/swift.tar.gz && sudo mv swift-5.10.1-RELEASE-debian12/* /opt/swift/
sudo apt-get install -y libncurses6 libtinfo6 libcurl4 libxml2 libsqlite3-0 libedit2 binutils-gold
export PATH=/opt/swift/usr/bin:$PATH
```
`binutils-gold` is required: SwiftPM's manifest compile passes `-fuse-ld=gold`, which Debian 13 no
longer ships by default (`clang-15: invalid linker name in argument '-fuse-ld=gold'`).
`swiftc -parse` on UIKit/SwiftUI sources works without Apple SDKs and catches syntax errors.

## swift-corelibs-foundation gaps hit here
- `URLSession.data(for:)` missing → use `HTTPTransport.data(for:session:)` (`#if canImport(Darwin)`).
- `FileManager.replaceItemAt` fails with NSCocoaErrorDomain 4 → use POSIX `rename()`.
- `Date.formatted(.iso8601)` missing → `ISO8601DateFormatter` (`Timestamp.iso8601`).
- `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)` is Darwin-only → guard it.

## Project facts
- Xcode project is generated from `project.yml` via XcodeGen; `Skydive.xcodeproj` is not committed.
- Bundle id `com.skydive.app`, extension `com.skydive.app.broadcast`, App Group `group.com.skydive.app`.
- Core library is Foundation-only so the engine runs on Linux CI; `swift test` = 84 tests.
- iOS cannot inject touches into other apps; cross-app taps go through `mac-node/skydive_node.py` (idb).
- `SWIFT_VERSION` must be `5.0`; Xcode rejects `5.9` ("unsupported Swift version").
- XcodeGen 2.43 builds on Linux (`swift build -c release --product xcodegen`, ~400 s) and is a useful
  pre-CI gate: it validates `project.yml`, writes the Info.plists and the pbxproj. It needs `LOGNAME`
  set on Linux (macOS always has it). The extension embed phase shows up as `dstSubfolderSpec = 13`
  with `SkydiveBroadcast.appex in Embed Foundation Extensions`.
- `ios-ci.yml` builds `-sdk iphoneos -destination 'generic/platform=iOS'` with
  `CODE_SIGNING_ALLOWED=NO` and zips `Payload/Skydive.app` into `Skydive-unsigned.ipa`.
