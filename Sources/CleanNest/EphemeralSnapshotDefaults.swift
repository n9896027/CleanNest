import Foundation

/// Strictly in-memory `UserDefaults` subclass used for snapshot, demo, and benchmark runs.
/// Never writes to `cfprefsd`, never touches `com.zone.cleannest`, and never creates new domains.
final class EphemeralSnapshotDefaults: UserDefaults {
    private let lock = NSLock()
    private var storage: [String: Any] = [:]

    override init?(suiteName suitename: String?) {
        super.init(suiteName: nil)
    }

    convenience init(initialValues: [String: Any] = [:]) {
        self.init(suiteName: nil)!
        if !initialValues.isEmpty {
            lock.lock()
            storage = initialValues
            lock.unlock()
        }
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

    override func removeObject(forKey defaultName: String) {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: defaultName)
    }

    override func bool(forKey defaultName: String) -> Bool {
        let value = object(forKey: defaultName)
        if let flag = value as? Bool { return flag }
        if let number = value as? NSNumber { return number.boolValue }
        return false
    }

    override func set(_ value: Bool, forKey defaultName: String) {
        set(value as Any?, forKey: defaultName)
    }

    override func integer(forKey defaultName: String) -> Int {
        let value = object(forKey: defaultName)
        if let num = value as? Int { return num }
        if let number = value as? NSNumber { return number.intValue }
        return 0
    }

    override func set(_ value: Int, forKey defaultName: String) {
        set(value as Any?, forKey: defaultName)
    }

    override func float(forKey defaultName: String) -> Float {
        let value = object(forKey: defaultName)
        if let num = value as? Float { return num }
        if let number = value as? NSNumber { return number.floatValue }
        return 0
    }

    override func set(_ value: Float, forKey defaultName: String) {
        set(value as Any?, forKey: defaultName)
    }

    override func double(forKey defaultName: String) -> Double {
        let value = object(forKey: defaultName)
        if let num = value as? Double { return num }
        if let number = value as? NSNumber { return number.doubleValue }
        return 0
    }

    override func set(_ value: Double, forKey defaultName: String) {
        set(value as Any?, forKey: defaultName)
    }

    override func string(forKey defaultName: String) -> String? {
        object(forKey: defaultName) as? String
    }

    override func data(forKey defaultName: String) -> Data? {
        object(forKey: defaultName) as? Data
    }

    override func array(forKey defaultName: String) -> [Any]? {
        object(forKey: defaultName) as? [Any]
    }

    override func stringArray(forKey defaultName: String) -> [String]? {
        object(forKey: defaultName) as? [String]
    }

    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        object(forKey: defaultName) as? [String: Any]
    }

    override func url(forKey defaultName: String) -> URL? {
        if let url = object(forKey: defaultName) as? URL { return url }
        if let str = object(forKey: defaultName) as? String { return URL(string: str) }
        return nil
    }

    override func set(_ url: URL?, forKey defaultName: String) {
        set(url as Any?, forKey: defaultName)
    }

    override func register(defaults registrationDictionary: [String: Any]) {
        lock.lock()
        defer { lock.unlock() }
        for (key, value) in registrationDictionary where storage[key] == nil {
            storage[key] = value
        }
    }

    override func dictionaryRepresentation() -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    override func setPersistentDomain(_ domain: [String: Any], forName domainName: String) {
        lock.lock()
        defer { lock.unlock() }
        storage = domain
    }

    override func removePersistentDomain(forName domainName: String) {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }

    override func synchronize() -> Bool {
        true
    }
}
