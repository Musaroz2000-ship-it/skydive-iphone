import Foundation

/// Stable, dependency-free hashing used for element identities and content fingerprints.
/// FNV-1a is used deliberately: it is deterministic across platforms, which keeps element IDs
/// stable between frames and between the app and the test suite.
public enum StableHash {
    public static func fnv1a(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }

    public static func hex(_ string: String) -> String {
        String(fnv1a(string), radix: 16)
    }

    public static func elementID(label: String, x: Double, y: Double) -> String {
        let quantizedX = Int((x * 1000).rounded())
        let quantizedY = Int((y * 1000).rounded())
        return hex("\(label.lowercased())|\(quantizedX)|\(quantizedY)")
    }
}
