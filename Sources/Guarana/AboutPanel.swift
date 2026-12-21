import AppKit

/// The standard About panel, filled in with the build details the Makefile stamps into
/// Info.plist and with the usage stats.
@MainActor
enum AboutPanel {
    static let repositoryURL = URL(string: "https://github.com/manorajesh/guarana")!
    private static let repositoryLabel = "github.com/manorajesh/guarana"

    static func show(statLines: [String]) {
        // A menu bar app is never frontmost by itself; without this the panel can open
        // behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: options(statLines: statLines))
    }

    static func options(
        statLines: [String],
        info: [String: Any] = Bundle.main.infoDictionary ?? [:]
    ) -> [NSApplication.AboutPanelOptionKey: Any] {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationIcon: icon,
            .credits: credits(statLines: statLines, info: info)
        ]
        if let version = info["CFBundleShortVersionString"] as? String {
            options[.applicationVersion] = version
        }
        if let build = info["CFBundleVersion"] as? String {
            options[.version] = "Build \(build)"
        }
        return options
    }

    /// The usage stats in two lines: "Awake for 2d 3h over 41 sessions" and
    /// "Longest: 6h 12m · 1h 4m with lid sleep off".
    static func statLines(
        totalAwake: TimeInterval,
        sessions: Int,
        longestAwake: TimeInterval,
        longestLidAwake: TimeInterval
    ) -> [String] {
        guard sessions > 0 else { return ["No awake sessions yet"] }

        let count = "\(sessions.formatted()) \(sessions == 1 ? "session" : "sessions")"
        var longest = "Longest: \(DurationFormat.compact(longestAwake))"
        if longestLidAwake >= 1 {
            longest += " · \(DurationFormat.compact(longestLidAwake)) with lid sleep off"
        }
        return ["Awake for \(DurationFormat.compact(totalAwake)) over \(count)", longest]
    }

    /// "hi there :)", the stats, where the build came from, and a link to the source.
    ///
    /// Keep this short: once the credits need more than 140pt of height, AppKit puts them
    /// in a bordered scroll view. Two stat lines leave room for the build line to wrap.
    static func credits(statLines: [String], info: [String: Any]) -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        centred.lineSpacing = 3
        centred.paragraphSpacing = 9

        func paragraph(_ text: String, color: NSColor = .secondaryLabelColor, link: URL? = nil) -> NSAttributedString {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: color, .paragraphStyle: centred
            ]
            if let link {
                attributes[.link] = link
            }
            return NSAttributedString(string: text, attributes: attributes)
        }

        var paragraphs = [paragraph("hi there :)", color: .labelColor)]
        if !statLines.isEmpty {
            // Line separators keep the stats together as one paragraph.
            paragraphs.append(paragraph(statLines.joined(separator: "\u{2028}")))
        }
        if let built = builtLine(info: info) {
            paragraphs.append(paragraph(built))
        }
        paragraphs.append(paragraph(repositoryLabel, color: .linkColor, link: repositoryURL))

        let credits = NSMutableAttributedString()
        for (index, paragraph) in paragraphs.enumerated() {
            if index > 0 {
                credits.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: centred]))
            }
            credits.append(paragraph)
        }
        return credits
    }

    /// "Built Dec 21, 2026 at 13:06 · d9716fa", or `nil` for a build the Makefile
    /// didn't stamp.
    static func builtLine(info: [String: Any]) -> String? {
        guard let stamp = info["GuaranaBuildDate"] as? String,
              let date = ISO8601DateFormatter().date(from: stamp) else { return nil }

        let commit = info["GuaranaGitCommit"] as? String ?? "unknown"
        return "Built \(date.formatted(date: .abbreviated, time: .shortened)) · \(commit)"
    }

    /// The app icon as the system renders it, sharp at the size the panel shows it.
    private static var icon: NSImage {
        let image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        image.size = NSSize(width: 512, height: 512)
        return image
    }
}
