import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct BroadcastFrameMeta: Codable, Sendable {
    public var timestamp: Date
    public var width: Int
    public var height: Int
    public var sequence: Int

    public init(timestamp: Date = Date(), width: Int, height: Int, sequence: Int) {
        self.timestamp = timestamp
        self.width = width
        self.height = height
        self.sequence = sequence
    }
}

/// Shared container used by the ReplayKit broadcast extension (writer) and the app (reader).
/// Frames are written to a temporary file and then atomically replaced, so the reader never sees a
/// half-written JPEG.
public struct BroadcastFrameStore: Sendable {
    public static let defaultAppGroup = "group.com.skydive.app"
    public static let frameName = "latest.jpg"
    public static let metaName = "latest.json"

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static func appGroup(_ identifier: String = defaultAppGroup) -> BroadcastFrameStore? {
        #if canImport(Darwin)
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            return nil
        }
        return BroadcastFrameStore(directory: url.appendingPathComponent("broadcast", isDirectory: true))
        #else
        return nil
        #endif
    }

    public func writeFrame(jpeg: Data, width: Int, height: Int) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let frameURL = directory.appendingPathComponent(Self.frameName)
        let temporaryURL = directory.appendingPathComponent("latest-\(UUID().uuidString).jpg")
        try jpeg.write(to: temporaryURL, options: .atomic)
        // POSIX rename is atomic and replaces the destination, unlike FileManager.replaceItemAt
        // which is not implemented on every platform.
        guard rename(temporaryURL.path, frameURL.path) == 0 else {
            let code = errno
            try? FileManager.default.removeItem(at: temporaryURL)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSLocalizedDescriptionKey: "Could not publish the frame (errno \(code))"])
        }
        let meta = BroadcastFrameMeta(width: width, height: height, sequence: Int(Date().timeIntervalSince1970 * 10))
        try JSONCoding.encode(meta).write(to: directory.appendingPathComponent(Self.metaName), options: .atomic)
    }

    public func readLatest() -> (jpeg: Data, meta: BroadcastFrameMeta)? {
        let frameURL = directory.appendingPathComponent(Self.frameName)
        let metaURL = directory.appendingPathComponent(Self.metaName)
        guard let data = try? Data(contentsOf: frameURL),
              let metaData = try? Data(contentsOf: metaURL),
              let meta = try? JSONCoding.decode(BroadcastFrameMeta.self, from: metaData) else {
            return nil
        }
        return (data, meta)
    }

    public func age() -> TimeInterval? {
        guard let meta = readLatest()?.meta else { return nil }
        return Date().timeIntervalSince(meta.timestamp)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: directory)
    }
}
