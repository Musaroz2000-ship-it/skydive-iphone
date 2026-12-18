import Foundation

public actor TaskHistoryStore {
    private var records: [TaskRecord] = []
    private let storage: FileStorage
    private let path: String
    private let maxRecords: Int

    public init(storage: FileStorage, path: String = "history/tasks.json", maxRecords: Int = 200) {
        self.storage = storage
        self.path = path
        self.maxRecords = maxRecords
        if let data = try? storage.read(path), let decoded = try? JSONCoding.decode([TaskRecord].self, from: data) {
            self.records = decoded
        }
    }

    public func all() -> [TaskRecord] {
        records.sorted { $0.startedAt > $1.startedAt }
    }

    public func add(_ record: TaskRecord) throws {
        records.append(record)
        if records.count > maxRecords {
            records = Array(records.sorted { $0.startedAt > $1.startedAt }.prefix(maxRecords))
        }
        try persist()
    }

    public func delete(id: String) throws {
        records.removeAll { $0.id == id }
        try persist()
    }

    public func clear() throws {
        records.removeAll()
        try persist()
    }

    private func persist() throws {
        try storage.write(try JSONCoding.encode(records), to: path)
    }
}

public actor DiagnosticsLog {
    public struct Entry: Codable, Identifiable, Sendable {
        public var id: String
        public var timestamp: Date
        public var level: LogLevel
        public var message: String

        public init(id: String = UUID().uuidString, timestamp: Date = Date(), level: LogLevel, message: String) {
            self.id = id
            self.timestamp = timestamp
            self.level = level
            self.message = message
        }
    }

    private var entries: [Entry] = []
    private let capacity: Int
    private let storage: FileStorage?
    private let path: String

    public init(storage: FileStorage? = nil, path: String = "logs/diagnostics.json", capacity: Int = 800) {
        self.storage = storage
        self.path = path
        self.capacity = capacity
        if let storage, let data = try? storage.read(path), let decoded = try? JSONCoding.decode([Entry].self, from: data) {
            self.entries = decoded
        }
    }

    public func append(_ level: LogLevel, _ message: String) {
        let entry = Entry(level: level, message: TextSanitizer.truncate(TextSanitizer.sanitize(message), limit: 2000))
        entries.append(entry)
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
        if let storage {
            try? storage.write(try JSONCoding.encode(entries), to: path)
        }
    }

    public func recent(limit: Int = 200) -> [Entry] {
        Array(entries.suffix(limit).reversed())
    }

    public func clear() {
        entries.removeAll()
        if let storage { try? storage.delete(path) }
    }

    public func export() -> String {
        entries.map { entry in
            "[\(entry.timestamp.formatted(.iso8601))] \(entry.level.rawValue.uppercased()): \(entry.message)"
        }.joined(separator: "\n")
    }
}

/// Logger protocol so the engine can report without knowing about persistence.
public protocol AgentLogging: Sendable {
    func log(_ level: LogLevel, _ message: String)
}

public struct DiagnosticsLogger: AgentLogging {
    private let diagnostics: DiagnosticsLog

    public init(diagnostics: DiagnosticsLog) {
        self.diagnostics = diagnostics
    }

    public func log(_ level: LogLevel, _ message: String) {
        Task { await diagnostics.append(level, message) }
    }
}

public struct NoopLogger: AgentLogging {
    public init() {}
    public func log(_ level: LogLevel, _ message: String) {}
}
