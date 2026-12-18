import Foundation

/// `Date.formatted(.iso8601)` is unavailable in some swift-corelibs builds, so formatting goes
/// through a shared formatter that works on every supported platform.
public enum Timestamp {
    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    public static func iso8601(_ date: Date) -> String {
        formatter.string(from: date)
    }
}
