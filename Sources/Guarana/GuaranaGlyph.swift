import CoreGraphics

/// The guarana berry glyph, in a 22pt y-up coordinate space.
///
/// Shared by the menu bar icon (`StatusIcon`) and the app icon generator
/// (`scripts/generate-icon.swift`), so the two can't drift apart.
enum GuaranaGlyph {
    static let size = CGSize(width: 22, height: 22)

    static let fruit = CGRect(x: 3.0, y: 2.2, width: 16.0, height: 16.0)
    static let ring = CGRect(x: 6.1, y: 5.3, width: 9.8, height: 9.8)
    static let seed = CGRect(x: 8.6, y: 7.8, width: 4.8, height: 4.8)

    /// The two leaves behind the fruit. The front leaf is the back leaf rotated about its
    /// centre and nudged to the right.
    static func leaves() -> (back: CGPath, front: CGPath) {
        let leaf = CGMutablePath()
        leaf.move(to: CGPoint(x: 6.0, y: 13.6))
        leaf.addCurve(
            to: CGPoint(x: 9.4, y: 21.0),
            control1: CGPoint(x: 5.6, y: 16.6),
            control2: CGPoint(x: 6.7, y: 20.8)
        )
        leaf.addCurve(
            to: CGPoint(x: 13.2, y: 17.1),
            control1: CGPoint(x: 12.0, y: 21.2),
            control2: CGPoint(x: 13.7, y: 19.5)
        )
        leaf.addCurve(
            to: CGPoint(x: 6.0, y: 13.6),
            control1: CGPoint(x: 11.1, y: 15.9),
            control2: CGPoint(x: 8.7, y: 14.5)
        )
        leaf.closeSubpath()

        let pivot = CGPoint(x: 9.6, y: 17.4)
        var transform = CGAffineTransform(translationX: pivot.x + 4.2, y: pivot.y - 0.2)
            .rotated(by: -42.0 * .pi / 180)
            .translatedBy(x: -pivot.x, y: -pivot.y)
        return (leaf, leaf.copy(using: &transform) ?? leaf)
    }
}
