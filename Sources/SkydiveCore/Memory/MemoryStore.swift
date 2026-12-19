import Foundation

public enum MemoryKind: String, Codable, Sendable {
    case fact
    case preference
    case taskSummary
    case deliverable
}

public struct MemoryRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var text: String
    public var kind: MemoryKind
    public var createdAt: Date
    public var tags: [String]
    public var importance: Double
    public var taskID: String?

    public init(
        id: String = UUID().uuidString,
        text: String,
        kind: MemoryKind,
        createdAt: Date = Date(),
        tags: [String] = [],
        importance: Double = 0.5,
        taskID: String? = nil
    ) {
        self.id = id
        self.text = text
        self.kind = kind
        self.createdAt = createdAt
        self.tags = tags
        self.importance = importance
        self.taskID = taskID
    }
}

/// Small, dependency-free long-term memory. Retrieval is lexical (TF-IDF with recency and
/// importance boosts) which is fully local, deterministic and testable — no embeddings service.
public actor MemoryStore {
    private var records: [MemoryRecord] = []
    private let storage: FileStorage
    private let path: String
    private let maxRecords: Int

    public init(storage: FileStorage, path: String = "memory/records.json", maxRecords: Int = 500) {
        self.storage = storage
        self.path = path
        self.maxRecords = maxRecords
        if let data = try? storage.read(path), let decoded = try? JSONCoding.decode([MemoryRecord].self, from: data) {
            self.records = decoded
        }
    }

    public func all() -> [MemoryRecord] {
        records.sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    public func add(
        text: String,
        kind: MemoryKind,
        tags: [String] = [],
        importance: Double = 0.5,
        taskID: String? = nil
    ) throws -> MemoryRecord {
        let cleaned = TextSanitizer.truncate(TextSanitizer.sanitize(text), limit: 4000)
        let record = MemoryRecord(
            text: cleaned,
            kind: kind,
            tags: tags,
            importance: min(max(importance, 0), 1),
            taskID: taskID
        )
        records.append(record)
        try pruneIfNeeded()
        try persist()
        return record
    }

    public func delete(id: String) throws {
        records.removeAll { $0.id == id }
        try persist()
    }

    public func clear() throws {
        records.removeAll()
        try persist()
    }

    public func search(query: String, limit: Int = 5) -> [MemoryRecord] {
        let queryTokens = Set(Tokenizer.tokens(query))
        guard !queryTokens.isEmpty, !records.isEmpty else {
            return records.sorted { $0.importance > $1.importance }.prefix(limit).map { $0 }
        }
        let documentTokens = records.map { Set(Tokenizer.tokens($0.text + " " + $0.tags.joined(separator: " "))) }
        let documentCount = Double(records.count)
        var documentFrequency: [String: Int] = [:]
        for tokens in documentTokens {
            for token in queryTokens where tokens.contains(token) {
                documentFrequency[token, default: 0] += 1
            }
        }
        let now = Date()
        var scored: [(MemoryRecord, Double)] = []
        for (index, record) in records.enumerated() {
            var score = 0.0
            for token in queryTokens where documentTokens[index].contains(token) {
                let df = Double(documentFrequency[token] ?? 1)
                score += log(1 + documentCount / max(df, 1))
            }
            guard score > 0 else { continue }
            let ageDays = max(0, now.timeIntervalSince(record.createdAt) / 86_400)
            let recency = 1.0 / (1.0 + ageDays / 14.0)
            score *= 0.6 + 0.4 * recency
            score *= 0.7 + 0.6 * record.importance
            scored.append((record, score))
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(limit).map { $0.0 }
    }

    /// Compact block injected into the planning prompt.
    public func contextBlock(query: String, limit: Int = 5) -> String {
        let matches = search(query: query, limit: limit)
        guard !matches.isEmpty else { return "" }
        let lines = matches.map { "- [\($0.kind.rawValue)] \(TextSanitizer.truncate($0.text, limit: 300))" }
        return lines.joined(separator: "\n")
    }

    private func pruneIfNeeded() throws {
        guard records.count > maxRecords else { return }
        let keep = records.sorted { lhs, rhs in
            if lhs.importance == rhs.importance { return lhs.createdAt > rhs.createdAt }
            return lhs.importance > rhs.importance
        }.prefix(maxRecords)
        records = Array(keep)
    }

    private func persist() throws {
        let data = try JSONCoding.encode(records)
        try storage.write(data, to: path)
    }
}

public enum Tokenizer {
    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "that", "this", "from", "into", "about", "then", "than",
        "и", "в", "на", "с", "по", "для", "что", "это", "как", "не", "из", "или", "мне", "все"
    ]

    public static func tokens(_ text: String) -> [String] {
        var current = ""
        var result: [String] = []
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result.filter { $0.count > 2 && !stopwords.contains($0) }
    }
}
