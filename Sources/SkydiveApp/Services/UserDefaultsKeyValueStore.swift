import Foundation
import SkydiveCore

final class UserDefaultsKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func data(forKey key: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return defaults.data(forKey: key)
    }

    func set(_ data: Data?, forKey key: String) {
        lock.lock(); defer { lock.unlock() }
        defaults.set(data, forKey: key)
    }
}
