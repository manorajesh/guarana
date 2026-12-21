import Foundation

enum DurationFormat {
    private static let units: [(seconds: Int, suffix: String)] = [
        (86_400, "d"), (3_600, "h"), (60, "m"), (1, "s")
    ]

    /// The two most significant units of a duration: "42s", "5m 3s", "4h 12m", "2d 3h".
    ///
    /// - Parameter showsSeconds: Pass `false` for text that is only refreshed once a minute.
    static func compact(_ duration: TimeInterval, showsSeconds: Bool = true) -> String {
        var total = duration.isFinite ? max(0, Int(duration.rounded(.down))) : 0
        if !showsSeconds {
            guard total >= 60 else { return "under 1m" }
            total -= total % 60
        }

        guard let first = units.firstIndex(where: { total >= $0.seconds }) else { return "0s" }
        var parts = ["\(total / units[first].seconds)\(units[first].suffix)"]

        if units.indices.contains(first + 1) {
            let next = units[first + 1]
            let value = (total % units[first].seconds) / next.seconds
            if value > 0 {
                parts.append("\(value)\(next.suffix)")
            }
        }
        return parts.joined(separator: " ")
    }
}
