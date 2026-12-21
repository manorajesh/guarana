import Foundation

/// Lifetime usage statistics, persisted in UserDefaults. All durations are time spent awake.
struct UsageStats {
    private enum Key {
        static let longestAwake = "stats.longestAwakeSession"
        static let totalAwake = "stats.totalAwakeTime"
        static let sessions = "stats.awakeSessionCount"
        static let longestLidAwake = "stats.longestLidAwake"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var longestAwake: TimeInterval { defaults.double(forKey: Key.longestAwake) }
    var totalAwake: TimeInterval { defaults.double(forKey: Key.totalAwake) }
    var sessions: Int { defaults.integer(forKey: Key.sessions) }
    var longestLidAwake: TimeInterval { defaults.double(forKey: Key.longestLidAwake) }

    /// Keeps the record current while a session is still running, so a crash doesn't lose it.
    func noteAwakeProgress(_ duration: TimeInterval) {
        raise(Key.longestAwake, to: duration)
    }

    func recordAwakeSession(_ duration: TimeInterval) {
        noteAwakeProgress(duration)
        defaults.set(totalAwake + duration, forKey: Key.totalAwake)
        defaults.set(sessions + 1, forKey: Key.sessions)
    }

    /// Records a stretch with lid sleep disabled, finished or still running.
    func noteLidAwake(_ duration: TimeInterval) {
        raise(Key.longestLidAwake, to: duration)
    }

    private func raise(_ key: String, to value: TimeInterval) {
        if value > defaults.double(forKey: key) {
            defaults.set(value, forKey: key)
        }
    }
}
