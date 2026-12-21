import Foundation

enum Preferences {
    enum Key {
        static let keepDisplayOn = "keepDisplayOn"
        static let stayAwakeWithLidClosed = "stayAwakeWithLidClosed"
        static let migratedLegacyDefaults = "migratedLegacyDefaults"
    }

    /// The bundle identifier, and therefore the defaults domain, used before 2.0.
    static let legacyDomain = "local.guarana"

    static func register(in defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            Key.keepDisplayOn: true,
            Key.stayAwakeWithLidClosed: false
        ])
    }

    /// Copies settings saved under the pre-2.0 bundle identifier, once. Call this before
    /// the status item is created, since its position is one of the settings.
    ///
    /// Usage stats are left behind: no released build wrote any there, and the development
    /// builds that did counted time the Mac spent asleep.
    ///
    /// - Parameter legacy: The old settings; read from `legacyDomain` when `nil`.
    static func migrateLegacyDefaults(into defaults: UserDefaults = .standard, from legacy: [String: Any]? = nil) {
        guard !defaults.bool(forKey: Key.migratedLegacyDefaults) else { return }
        defaults.set(true, forKey: Key.migratedLegacyDefaults)

        let legacy = legacy ?? defaults.persistentDomain(forName: legacyDomain) ?? [:]
        for (key, value) in legacy where !key.hasPrefix("stats.") {
            defaults.set(value, forKey: key)
        }
    }
}
