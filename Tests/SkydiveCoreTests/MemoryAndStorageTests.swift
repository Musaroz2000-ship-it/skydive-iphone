import XCTest
@testable import SkydiveCore

final class MemoryStoreTests: XCTestCase {
    func testAddsSearchesAndPersists() async throws {
        let storage = InMemoryStorage()
        let store = MemoryStore(storage: storage)
        try await store.add(text: "The user prefers reports in Markdown.", kind: .preference, tags: ["report"], importance: 0.9)
        try await store.add(text: "Flight SK 123 departs at 09:40.", kind: .fact, tags: ["travel"])
        let matches = await store.search(query: "markdown report", limit: 2)
        XCTAssertEqual(matches.first?.kind, .preference)

        let reloaded = MemoryStore(storage: storage)
        let all = await reloaded.all()
        XCTAssertEqual(all.count, 2)
    }

    func testRetrievalRanksRelevantRecordsHigher() async throws {
        let store = MemoryStore(storage: InMemoryStorage())
        try await store.add(text: "Quarterly revenue grew twelve percent.", kind: .fact, importance: 0.2)
        try await store.add(text: "User timezone is Europe/Berlin.", kind: .preference, importance: 0.2)
        let matches = await store.search(query: "revenue growth")
        XCTAssertEqual(matches.first?.text.contains("revenue"), true)
    }

    func testSanitizesSecretsBeforeStoring() async throws {
        let store = MemoryStore(storage: InMemoryStorage())
        let record = try await store.add(text: "key sk-abcdefghijklmnopqrstuvwxyz123456 and card 4111 1111 1111 1111", kind: .fact)
        XCTAssertFalse(record.text.contains("sk-abcdefghijklmnopqrstuvwxyz123456"))
        XCTAssertFalse(record.text.contains("4111 1111 1111 1111"))
    }

    func testDeleteAndClear() async throws {
        let store = MemoryStore(storage: InMemoryStorage())
        let record = try await store.add(text: "temporary", kind: .fact)
        try await store.delete(id: record.id)
        let remaining = await store.all()
        XCTAssertTrue(remaining.isEmpty)
        try await store.add(text: "another", kind: .fact)
        try await store.clear()
        let cleared = await store.all()
        XCTAssertTrue(cleared.isEmpty)
    }

    func testContextBlockFormatsRecords() async throws {
        let store = MemoryStore(storage: InMemoryStorage())
        try await store.add(text: "Prefers concise summaries.", kind: .preference)
        let block = await store.contextBlock(query: "summaries")
        XCTAssertTrue(block.contains("[preference]"))
    }

    func testPrunesToMaxRecordsKeepingImportantOnes() async throws {
        let store = MemoryStore(storage: InMemoryStorage(), maxRecords: 3)
        try await store.add(text: "low one", kind: .fact, importance: 0.1)
        try await store.add(text: "low two", kind: .fact, importance: 0.1)
        try await store.add(text: "low three", kind: .fact, importance: 0.1)
        try await store.add(text: "critical", kind: .fact, importance: 1.0)
        let all = await store.all()
        XCTAssertEqual(all.count, 3)
        XCTAssertTrue(all.contains { $0.text == "critical" })
    }
}

final class TaskHistoryStoreTests: XCTestCase {
    private func record(_ goal: String) -> TaskRecord {
        TaskRecord(
            id: UUID().uuidString,
            goal: goal,
            status: .completed,
            summary: "done",
            startedAt: Date(),
            finishedAt: Date(),
            steps: [],
            deliverables: []
        )
    }

    func testStoresAndReloadsHistory() async throws {
        let storage = InMemoryStorage()
        let store = TaskHistoryStore(storage: storage)
        try await store.add(record("first"))
        try await store.add(record("second"))
        let all = await store.all()
        XCTAssertEqual(all.count, 2)

        let reloaded = TaskHistoryStore(storage: storage)
        let reloadedAll = await reloaded.all()
        XCTAssertEqual(reloadedAll.count, 2)
    }

    func testDeleteRemovesRecord() async throws {
        let store = TaskHistoryStore(storage: InMemoryStorage())
        let item = record("to delete")
        try await store.add(item)
        try await store.delete(id: item.id)
        let all = await store.all()
        XCTAssertTrue(all.isEmpty)
    }
}

final class SettingsStoreTests: XCTestCase {
    func testDefaultsWhenEmpty() {
        let store = SettingsStore(store: InMemoryKeyValueStore())
        XCTAssertEqual(store.settings.provider, .openRouter)
        XCTAssertEqual(store.settings.sendScreenImages, false)
    }

    func testUpdatePersistsAndSanitizes() {
        let backing = InMemoryKeyValueStore()
        let store = SettingsStore(store: backing)
        store.update { settings in
            settings.maxSteps = 5000
            settings.temperature = 9
        }
        XCTAssertEqual(store.settings.maxSteps, 80)
        XCTAssertEqual(store.settings.temperature, 1.5)

        let reloaded = SettingsStore(store: backing)
        XCTAssertEqual(reloaded.settings.maxSteps, 80)
    }

    func testSearchEngineBuildsEncodedURL() {
        let url = AgentSettings.SearchEngine.duckduckgo.searchURL(query: "swift ui")
        XCTAssertEqual(url?.absoluteString, "https://duckduckgo.com/?q=swift%20ui&ia=web")
    }
}

final class DiagnosticsLogTests: XCTestCase {
    func testRingBufferKeepsNewestEntries() async {
        let log = DiagnosticsLog(capacity: 3)
        await log.append(.info, "one")
        await log.append(.warning, "two")
        await log.append(.error, "three")
        await log.append(.info, "four")
        let entries = await log.recent(limit: 10)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries.first?.message, "four")
    }

    func testExportRedactsSecrets() async {
        let log = DiagnosticsLog()
        await log.append(.info, "token sk-abcdefghijklmnopqrstuvwxyz123456")
        let export = await log.export()
        XCTAssertFalse(export.contains("sk-abcdefghijklmnopqrstuvwxyz123456"))
    }
}

final class TextSanitizerTests: XCTestCase {
    func testRedactsKeysCardsAndEmails() {
        let text = "key sk-abcdefghijklmnopqrstuvwxyz123456 mail a@b.com card 4111 1111 1111 1111"
        let sanitized = TextSanitizer.sanitize(text)
        XCTAssertFalse(sanitized.contains("sk-abcdefghijklmnopqrstuvwxyz123456"))
        XCTAssertFalse(sanitized.contains("a@b.com"))
        XCTAssertFalse(sanitized.contains("4111 1111 1111 1111"))
    }

    func testTruncateKeepsPrefix() {
        let truncated = TextSanitizer.truncate("abcdef", limit: 3)
        XCTAssertTrue(truncated.hasPrefix("abc"))
        XCTAssertTrue(truncated.contains("truncated"))
    }
}
