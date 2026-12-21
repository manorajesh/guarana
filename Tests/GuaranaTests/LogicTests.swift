import AppKit
import Testing
@testable import Guarana

/// Throwaway defaults, stored in a temporary folder that is deleted with them.
///
/// A plain suite name would put them in ~/Library/Preferences, where the preferences
/// daemon writes an empty file back even after the domain is removed.
private final class ScratchDefaults {
    let defaults: UserDefaults
    private let folder: URL
    private let name: String

    init() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("guarana.tests.\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        name = folder.appendingPathComponent("defaults").path
        defaults = UserDefaults(suiteName: name)!
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
        defaults.synchronize()
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite struct DurationFormatTests {
    @Test(arguments: [
        (0.0, "0s"),
        (0.9, "0s"),
        (42.0, "42s"),
        (60.0, "1m"),
        (303.0, "5m 3s"),
        (3_600.0, "1h"),
        (3_605.0, "1h"),
        (15_120.0, "4h 12m"),
        (86_400.0, "1d"),
        (183_600.0, "2d 3h"),
        (-5.0, "0s"),
        (Double.infinity, "0s")
    ])
    func compact(duration: TimeInterval, expected: String) {
        #expect(DurationFormat.compact(duration) == expected)
    }

    @Test(arguments: [
        (0.0, "under 1m"),
        (59.9, "under 1m"),
        (60.0, "1m"),
        (119.0, "1m"),
        (3_659.0, "1h"),
        (15_179.0, "4h 12m")
    ])
    func compactWithoutSeconds(duration: TimeInterval, expected: String) {
        #expect(DurationFormat.compact(duration, showsSeconds: false) == expected)
    }
}

@Suite struct UsageStatsTests {
    @Test func startsEmpty() {
        let scratch = ScratchDefaults()
        let stats = UsageStats(defaults: scratch.defaults)

        #expect(stats.sessions == 0)
        #expect(stats.totalAwake == 0)
        #expect(stats.longestAwake == 0)
        #expect(stats.longestLidAwake == 0)
    }

    @Test func recordsSessions() {
        let scratch = ScratchDefaults()
        let stats = UsageStats(defaults: scratch.defaults)

        stats.recordAwakeSession(100)
        stats.recordAwakeSession(40)

        #expect(stats.sessions == 2)
        #expect(stats.totalAwake == 140)
        #expect(stats.longestAwake == 100)
    }

    @Test func progressOnlyRaisesTheRecord() {
        let scratch = ScratchDefaults()
        let stats = UsageStats(defaults: scratch.defaults)

        stats.noteAwakeProgress(50)
        stats.noteAwakeProgress(20)
        #expect(stats.longestAwake == 50)
        // Progress is a checkpoint of a running session, not a finished one.
        #expect(stats.sessions == 0)
        #expect(stats.totalAwake == 0)

        stats.noteLidAwake(30)
        stats.noteLidAwake(10)
        #expect(stats.longestLidAwake == 30)
    }

    @Test func persistsAcrossInstances() {
        let scratch = ScratchDefaults()
        UsageStats(defaults: scratch.defaults).recordAwakeSession(75)

        #expect(UsageStats(defaults: scratch.defaults).longestAwake == 75)
    }
}

@Suite struct PreferencesTests {
    @Test func migratesSettingsButNotStats() {
        let scratch = ScratchDefaults()
        let legacy: [String: Any] = [
            Preferences.Key.keepDisplayOn: false,
            "NSStatusItem Preferred Position Item-0": 520,
            "stats.totalAwakeTime": 1_993_499.0
        ]

        Preferences.migrateLegacyDefaults(into: scratch.defaults, from: legacy)
        Preferences.register(in: scratch.defaults)

        #expect(scratch.defaults.bool(forKey: Preferences.Key.keepDisplayOn) == false)
        #expect(scratch.defaults.integer(forKey: "NSStatusItem Preferred Position Item-0") == 520)
        #expect(scratch.defaults.object(forKey: "stats.totalAwakeTime") == nil)
    }

    @Test func migratesOnlyOnce() {
        let scratch = ScratchDefaults()

        Preferences.migrateLegacyDefaults(into: scratch.defaults, from: [:])
        scratch.defaults.set(true, forKey: Preferences.Key.keepDisplayOn)
        Preferences.migrateLegacyDefaults(into: scratch.defaults, from: [Preferences.Key.keepDisplayOn: false])

        #expect(scratch.defaults.bool(forKey: Preferences.Key.keepDisplayOn) == true)
    }

    @Test func defaultsToDisplayOnAndLidSleepUntouched() {
        let scratch = ScratchDefaults()
        Preferences.register(in: scratch.defaults)

        #expect(scratch.defaults.bool(forKey: Preferences.Key.keepDisplayOn) == true)
        #expect(scratch.defaults.bool(forKey: Preferences.Key.stayAwakeWithLidClosed) == false)
    }
}

@MainActor
@Suite struct AboutPanelTests {
    private let stamped: [String: Any] = [
        "CFBundleShortVersionString": "2.0",
        "CFBundleVersion": "2",
        "GuaranaBuildDate": "2026-12-21T21:06:00Z",
        "GuaranaGitCommit": "abc1234"
    ]

    @Test func creditsGreetThenShowStatsBuildAndLink() throws {
        let credits = AboutPanel.credits(statLines: ["Sessions: 3", "Total awake time: 2h"], info: stamped)
        let paragraphs = credits.string.components(separatedBy: "\n")

        try #require(paragraphs.count == 4)
        #expect(paragraphs[0] == "hi there :)")
        // The stats stay together as one paragraph, on separate lines.
        #expect(paragraphs[1] == "Sessions: 3\u{2028}Total awake time: 2h")
        #expect(paragraphs[2].hasPrefix("Built "))
        #expect(paragraphs[2].hasSuffix(" · abc1234"))
        #expect(paragraphs[3] == "github.com/manorajesh/guarana")
    }

    @Test func statLinesSummariseUsage() {
        #expect(AboutPanel.statLines(totalAwake: 183_600, sessions: 41, longestAwake: 22_320, longestLidAwake: 3_840)
            == ["Awake for 2d 3h over 41 sessions", "Longest: 6h 12m · 1h 4m with lid sleep off"])
        #expect(AboutPanel.statLines(totalAwake: 60, sessions: 1, longestAwake: 60, longestLidAwake: 0)
            == ["Awake for 1m over 1 session", "Longest: 1m"])
        #expect(AboutPanel.statLines(totalAwake: 0, sessions: 0, longestAwake: 0, longestLidAwake: 0)
            == ["No awake sessions yet"])
    }

    @Test func onlyTheRepositoryLineIsALink() {
        let credits = AboutPanel.credits(statLines: ["Sessions: 3"], info: stamped)
        let text = credits.string as NSString

        var linked: [String: URL] = [:]
        credits.enumerateAttribute(.link, in: NSRange(location: 0, length: credits.length)) { value, range, _ in
            if let url = value as? URL {
                linked[text.substring(with: range)] = url
            }
        }

        #expect(linked == ["github.com/manorajesh/guarana": AboutPanel.repositoryURL])
    }

    @Test func unstampedBuildLeavesOutTheBuiltLine() {
        let credits = AboutPanel.credits(statLines: [], info: [:])

        #expect(credits.string == "hi there :)\ngithub.com/manorajesh/guarana")
        #expect(AboutPanel.builtLine(info: ["GuaranaBuildDate": "not a date"]) == nil)
    }

    @Test func showsVersionAndBuildNumber() {
        let options = AboutPanel.options(statLines: [], info: stamped)

        #expect(options[.applicationVersion] as? String == "2.0")
        #expect(options[.version] as? String == "Build 2")
    }
}
