import Foundation

public protocol FileStorage: Sendable {
    func read(_ relativePath: String) throws -> Data?
    func write(_ data: Data, to relativePath: String) throws
    func delete(_ relativePath: String) throws
    func list(_ relativeDirectory: String) throws -> [String]
    func exists(_ relativePath: String) -> Bool
}

public struct FileManagerStorage: FileStorage {
    public let root: URL
    private let fileManager: FileManager

    public init(root: URL, fileManager: FileManager = .default) {
        self.root = root
        self.fileManager = fileManager
    }

    public func url(for relativePath: String) -> URL {
        root.appendingPathComponent(relativePath)
    }

    public func read(_ relativePath: String) throws -> Data? {
        let url = url(for: relativePath)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func write(_ data: Data, to relativePath: String) throws {
        let url = url(for: relativePath)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    public func delete(_ relativePath: String) throws {
        let url = url(for: relativePath)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    public func list(_ relativeDirectory: String) throws -> [String] {
        let url = url(for: relativeDirectory)
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        return try fileManager.contentsOfDirectory(atPath: url.path).sorted()
    }

    public func exists(_ relativePath: String) -> Bool {
        fileManager.fileExists(atPath: url(for: relativePath).path)
    }
}

public final class InMemoryStorage: FileStorage, @unchecked Sendable {
    private var files: [String: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func read(_ relativePath: String) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return files[relativePath]
    }

    public func write(_ data: Data, to relativePath: String) throws {
        lock.lock(); defer { lock.unlock() }
        files[relativePath] = data
    }

    public func delete(_ relativePath: String) throws {
        lock.lock(); defer { lock.unlock() }
        files.removeValue(forKey: relativePath)
    }

    public func list(_ relativeDirectory: String) throws -> [String] {
        lock.lock(); defer { lock.unlock() }
        let prefix = relativeDirectory.hasSuffix("/") ? relativeDirectory : relativeDirectory + "/"
        return files.keys.filter { $0.hasPrefix(prefix) }.sorted()
    }

    public func exists(_ relativePath: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return files[relativePath] != nil
    }
}

public enum JSONCoding {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decoder().decode(type, from: data)
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        try encoder().encode(value)
    }
}
