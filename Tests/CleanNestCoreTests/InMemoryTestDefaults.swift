import Foundation

/// Thread-safe, strictly in-memory `UserDefaults` subclass for unit and integration tests.
///
/// Unlike `UserDefaults(suiteName:)`, this subclass never registers a persistent domain
/// with `cfprefsd` and never writes `.plist` files into `~/Library/Preferences/`.
final class InMemoryTestDefaults: UserDefaults, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Any] = [:]

    override init?(suiteName suitename: String?) {
        super.init(suiteName: nil)
    }

    convenience init() {
        self.init(suiteName: nil)!
    }

    override func object(forKey defaultName: String) -> Any? {
        lock.lock()
        defer { lock.unlock() }
        return storage[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.lock()
        defer { lock.unlock() }
        if let value {
            storage[defaultName] = value
        } else {
            storage.removeValue(forKey: defaultName)
        }
    }

    override func set(_ value: Bool, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override func set(_ value: Int, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override func set(_ value: Double, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override func removeObject(forKey defaultName: String) {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: defaultName)
    }

    override func bool(forKey defaultName: String) -> Bool {
        if let value = object(forKey: defaultName) as? Bool { return value }
        if let number = object(forKey: defaultName) as? NSNumber { return number.boolValue }
        return false
    }

    override func integer(forKey defaultName: String) -> Int {
        if let value = object(forKey: defaultName) as? Int { return value }
        if let number = object(forKey: defaultName) as? NSNumber { return number.intValue }
        return 0
    }

    override func double(forKey defaultName: String) -> Double {
        if let value = object(forKey: defaultName) as? Double { return value }
        if let number = object(forKey: defaultName) as? NSNumber { return number.doubleValue }
        return 0
    }

    override func string(forKey defaultName: String) -> String? {
        object(forKey: defaultName) as? String
    }

    override func data(forKey defaultName: String) -> Data? {
        object(forKey: defaultName) as? Data
    }

    override func stringArray(forKey defaultName: String) -> [String]? {
        object(forKey: defaultName) as? [String]
    }

    override func dictionaryRepresentation() -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    override func removePersistentDomain(forName domainName: String) {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }

    @discardableResult
    override func synchronize() -> Bool {
        true
    }
}
