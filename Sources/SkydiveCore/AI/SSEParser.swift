import Foundation

public struct SSEEvent: Equatable, Sendable {
    public var event: String?
    public var data: String

    public init(event: String? = nil, data: String) {
        self.event = event
        self.data = data
    }
}

/// Incremental Server-Sent Events parser. Providers split JSON payloads across arbitrary TCP
/// chunks, so partial lines must be buffered until the blank-line event terminator arrives.
public struct SSEParser {
    private var buffer = ""

    public init() {}

    public mutating func feed(_ chunk: String) -> [SSEEvent] {
        buffer.append(chunk.replacingOccurrences(of: "\r\n", with: "\n"))
        var events: [SSEEvent] = []
        while let range = buffer.range(of: "\n\n") {
            let block = String(buffer[buffer.startIndex..<range.lowerBound])
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            if let event = Self.parse(block) { events.append(event) }
        }
        return events
    }

    public mutating func feed(_ data: Data) -> [SSEEvent] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return feed(text)
    }

    /// Flushes a trailing event that arrived without the final blank line.
    public mutating func finish() -> [SSEEvent] {
        let remaining = buffer
        buffer = ""
        guard !remaining.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return Self.parse(remaining).map { [$0] } ?? []
    }

    static func parse(_ block: String) -> SSEEvent? {
        var eventName: String?
        var dataLines: [String] = []
        for line in block.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("event:") {
                eventName = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                var value = String(line.dropFirst(5))
                if value.hasPrefix(" ") { value.removeFirst() }
                dataLines.append(value)
            }
        }
        guard !dataLines.isEmpty else { return nil }
        return SSEEvent(event: eventName, data: dataLines.joined(separator: "\n"))
    }
}
