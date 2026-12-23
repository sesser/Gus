import Foundation

/// Preferences held in memory, for a model that takes a `UserDefaults`
/// (`PublishModel(defaults:)`), so its writes leave no file in
/// `~/Library/Preferences`. (A `UserDefaults(suiteName:)` suite left an empty
/// plist behind on every run, even after `removePersistentDomain(forName:)`:
/// cfprefsd keeps the file.)
///
/// Overridden, and so held here only: `object(forKey:)`, `set(_:forKey:)`
/// (for `Any?`, `Bool`, `Int` and `Double`), `removeObject(forKey:)`, and the
/// typed readers `string`, `data`, `array`, `stringArray`, `dictionary`,
/// `bool`, `integer` and `double(forKey:)`. That covers everything
/// `PublishModel` and `CardImportModel` call.
///
/// Not overridden, and so still `UserDefaults`' own behavior on the standard
/// search list this instance is made with (`init(suiteName: nil)`):
/// `register(defaults:)` writes the process-wide registration domain,
/// `dictionaryRepresentation()` reads the standard domains, not these
/// values, and `setPersistentDomain` and `removePersistentDomain` reach
/// cfprefsd. Also not overridden: `url` and `float(forKey:)`, and `set(_:forKey:)` for `Float` and `URL`; whether Foundation routes
/// them through the overrides above is its own detail, not checked here. A
/// model that starts using any of these needs an override here first.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    // @unchecked: `UserDefaults` is Sendable; this subclass's state is the
    // dictionary below, guarded by its lock.
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    init() {
        // nil: the standard search list, as `UserDefaults.standard` has. The
        // overridden reads and writes below never reach it; the methods named
        // in the type's comment do.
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
    override func stringArray(forKey defaultName: String) -> [String]? { object(forKey: defaultName) as? [String] }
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
