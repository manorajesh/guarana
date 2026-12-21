import AppKit

/// The menu bar icon in each of its states. Images are drawn once and cached.
@MainActor
enum StatusIcon {
    enum Style: Hashable, Sendable {
        /// Outlined berry: Guarana is off.
        case off
        /// Filled berry: Guarana is keeping the Mac awake.
        case on
        /// Filled berry with a red seed: the Mac will also stay awake with the lid closed.
        case onLidAwake(darkMenuBar: Bool)
    }

    private static var cache: [Style: NSImage] = [:]

    static func image(_ style: Style) -> NSImage {
        if let cached = cache[style] {
            return cached
        }

        // Explicitly @Sendable: AppKit may call this from wherever it renders the image.
        let drawingHandler: @Sendable (NSRect) -> Bool = { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(style, in: context)
            return true
        }
        let image = NSImage(size: GuaranaGlyph.size, flipped: false, drawingHandler: drawingHandler)
        // A template image follows the menu bar's colours by itself but can't carry the red
        // seed, so that one state is drawn in explicit colours instead.
        image.isTemplate = style.isMonochrome
        cache[style] = image
        return image
    }

    /// Draws into `context`, which must be the current graphics context. The circles are
    /// `NSBezierPath` ovals on purpose: Core Graphics approximates an ellipse with slightly
    /// different curves, which shifts the antialiasing at this size.
    private nonisolated static func draw(_ style: Style, in context: CGContext) {
        let bounds = CGRect(origin: .zero, size: GuaranaGlyph.size)
        let leaves = GuaranaGlyph.leaves()
        let ink = style.ink

        switch style {
        case .off:
            // Every line lies inside the shape it outlines, so the outline has exactly the
            // silhouette of the filled icon. Lines centred on the edges would make it about
            // 1.3pt wider, and the icon would seem to shrink when Guarana is switched on.
            context.saveGState()
            context.addRect(bounds)
            context.addEllipse(in: GuaranaGlyph.fruit)
            context.clip(using: .evenOdd) // The fruit hides the leaves behind it,

            context.saveGState()
            context.addRect(bounds)
            context.addPath(leaves.front)
            context.clip(using: .evenOdd) // and the front leaf hides the back one.
            strokeInside(leaves.back, width: 1.25, color: ink.copy(alpha: 0.62) ?? ink, in: context)
            context.restoreGState()

            strokeInside(leaves.front, width: 1.25, color: ink.copy(alpha: 0.34) ?? ink, in: context)
            context.restoreGState()

            context.setFillColor(ink)
            for rect in [GuaranaGlyph.fruit, GuaranaGlyph.seed] {
                let outline = NSBezierPath(ovalIn: rect)
                outline.append(NSBezierPath(ovalIn: rect.insetBy(dx: 1.35, dy: 1.35)))
                outline.windingRule = .evenOdd
                outline.fill()
            }

        case .on, .onLidAwake:
            // Filled leaves and fruit, with a transparent ring cut out around the seed. They
            // are composited as one layer so that the opacity applies to the finished
            // shape, not to each overlapping part.
            context.saveGState()
            context.setAlpha(style.inkOpacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.addRect(bounds)
            context.addEllipse(in: GuaranaGlyph.ring)
            context.clip(using: .evenOdd)
            for (leaf, alpha) in [(leaves.back, 0.68), (leaves.front, 0.34)] {
                context.setFillColor(ink.copy(alpha: alpha) ?? ink)
                context.addPath(leaf)
                context.fillPath()
            }
            context.setFillColor(ink)
            NSBezierPath(ovalIn: GuaranaGlyph.fruit).fill()
            context.endTransparencyLayer()
            context.restoreGState()

            context.setFillColor(style.seed)
            NSBezierPath(ovalIn: GuaranaGlyph.seed).fill()
        }
    }

    /// Strokes along the inside of a closed path, leaving its outer edge where a fill of
    /// the same path would put it.
    private nonisolated static func strokeInside(_ path: CGPath, width: CGFloat, color: CGColor, in context: CGContext) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.addPath(path)
        context.setLineWidth(width * 2) // The outer half is clipped away.
        context.setLineJoin(.round)
        context.setStrokeColor(color)
        context.strokePath()
        context.restoreGState()
    }
}

private extension StatusIcon.Style {
    var isMonochrome: Bool {
        switch self {
        case .off, .on: true
        case .onLidAwake: false
        }
    }

    /// Template images only use the alpha channel, so black is as good as any colour.
    var ink: CGColor {
        switch self {
        case .onLidAwake(darkMenuBar: true): CGColor(gray: 1, alpha: 1)
        case .off, .on, .onLidAwake(darkMenuBar: false): CGColor(gray: 0, alpha: 1)
        }
    }

    /// macOS draws template images in the menu bar at 90% opacity. The explicitly coloured
    /// state does the same, so the icon keeps its brightness when the seed turns red.
    var inkOpacity: CGFloat {
        isMonochrome ? 1 : 0.9
    }

    var seed: CGColor {
        switch self {
        case .off, .on: ink
        case .onLidAwake: CGColor(srgbRed: 1.0, green: 0.41, blue: 0.38, alpha: 1) // pastel red
        }
    }
}
