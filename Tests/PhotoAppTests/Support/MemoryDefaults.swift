import Foundation

/// Preferences that live in memory only, for a model that takes a
/// `UserDefaults` (`PublishModel(defaults:)`): nothing is read from or written
/// to disk, so a test leaves no file in `~/Library/Preferences`. (A
/// `UserDefaults(suiteName:)` suite left an empty plist behind on every run,
/// even after `removePersistentDomain(forName:)`: cfprefsd keeps the file.)
///
/// Every read goes through `object(forKey:)` and every write through
/// `set(_:forKey:)` or `removeObject(forKey:)`, which hold the values here;
/// the typed accessors a model might use are routed to them as well. Nothing
/// falls back to the process's standard domains.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    // @unchecked: `UserDefaults` is Sendable; this subclass's state is the
    // dictionary below, guarded by its lock.
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    init() {
        // A suite named after nothing on disk; it is never written, because
        // every write is overridden below.
        super.init(suiteName: nil)!
    }

    override func object(forKey defaultName: String) -> Any? {
        lock.withLock { values[defaultName] }
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock { values[defaultName] = value }
    }

    override func removeObject(forKey defaultName: String) {
        lock.withLock { values[defaultName] = nil }
    }

    override func string(forKey defaultName: String) -> String? { object(forKey: defaultName) as? String }
    override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
    override func array(forKey defaultName: String) -> [Any]? { object(forKey: defaultName) as? [Any] }
    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        object(forKey: defaultName) as? [String: Any]
    }
    override func bool(forKey defaultName: String) -> Bool { (object(forKey: defaultName) as? Bool) ?? false }
    override func integer(forKey defaultName: String) -> Int { (object(forKey: defaultName) as? Int) ?? 0 }
    override func double(forKey defaultName: String) -> Double { (object(forKey: defaultName) as? Double) ?? 0 }
    override func set(_ value: Bool, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Int, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Double, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
}
