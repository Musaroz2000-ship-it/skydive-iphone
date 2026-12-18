# Project memory — skydive-iphone

## Publishing blocker (2026-12-18)
The `GITHUB_TOKEN` in this environment authenticates as `Musaroz2000-ship-it` but is a GitHub App
user token whose installation is **read-only** for `Musaroz2000-ship-it/skydive-iphone`:
`git push` → 403, and `POST /git/refs`, `PUT /contents/...`, `POST /issues` all return
`Resource not accessible by integration`. The repo `permissions` field on `GET /repos/...` says
admin/push true, but that reflects the *user*, not the app installation — do not trust it.
Publishing needs a token with `contents: write` (fine-grained PAT or classic `repo` scope).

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
