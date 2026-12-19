import Foundation

/// One measured model round trip. `firstTokenMilliseconds` is the number the user feels: how long
/// the screen stays empty after they hit send.
public struct LLMTiming: Sendable, Equatable, Identifiable {
    public let id: UUID
    public var stage: String
    public var firstTokenMilliseconds: Int?
    public var totalMilliseconds: Int
    public var promptCharacters: Int
    public var outputCharacters: Int

    public init(
        stage: String,
        firstTokenMilliseconds: Int?,
        totalMilliseconds: Int,
        promptCharacters: Int = 0,
        outputCharacters: Int = 0,
        id: UUID = UUID()
    ) {
        self.id = id
        self.stage = stage
        self.firstTokenMilliseconds = firstTokenMilliseconds
        self.totalMilliseconds = totalMilliseconds
        self.promptCharacters = promptCharacters
        self.outputCharacters = outputCharacters
    }

    public var diagnosticLine: String {
        let first = firstTokenMilliseconds.map { "\($0)" } ?? "—"
        return "LLM \(stage): первый токен \(first) мс, всего \(totalMilliseconds) мс, промпт \(promptCharacters) симв., ответ \(outputCharacters) симв."
    }
}

/// Collects timings for the diagnostics screen without blocking the run loop.
public final class TimingCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [LLMTiming] = []
    private let limit: Int

    public init(limit: Int = 40) {
        self.limit = limit
    }

    public func record(_ timing: LLMTiming) {
        lock.lock()
        items.append(timing)
        if items.count > limit { items.removeFirst(items.count - limit) }
        lock.unlock()
    }

    public var recent: [LLMTiming] {
        lock.lock(); defer { lock.unlock() }
        return items
    }

    public func averageFirstTokenMilliseconds() -> Int? {
        let values = recent.compactMap(\.firstTokenMilliseconds)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / values.count
    }

    public func reset() {
        lock.lock()
        items.removeAll()
        lock.unlock()
    }
}
