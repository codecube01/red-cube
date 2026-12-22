import AppKit
import RedCubeCore

/// A cube filled with the color of the worst state: green, yellow or red. When idle, only its plain edges are left.
enum CubeIcon {
    static func color(_ health: Health?) -> NSColor {
        switch health {
        case .green: NSColor(srgbRed: 0.16, green: 0.78, blue: 0.35, alpha: 1)
        case .yellow: NSColor(srgbRed: 0.93, green: 0.68, blue: 0.05, alpha: 1)
        case .violet: NSColor(srgbRed: 0.62, green: 0.36, blue: 0.90, alpha: 1)
        case .red: NSColor(srgbRed: 0.90, green: 0.18, blue: 0.16, alpha: 1)
        case nil: NSColor(srgbRed: 0.55, green: 0.55, blue: 0.57, alpha: 1)
        }
    }

    /// The idle cube is a template image: macOS paints it like the neighboring icons.
    static func image(_ health: Health?, size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(health, in: rect)
            return true
        }
        image.isTemplate = health == nil
        return image
    }

    private static func draw(_ health: Health?, in rect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let s = rect.width / 18
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        let top = p(9, 16.6), upLeft = p(2.4, 12.8), upRight = p(15.6, 12.8), center = p(9, 9)
        let downLeft = p(2.4, 5.2), downRight = p(15.6, 5.2), bottom = p(9, 1.4)
        let ink: NSColor = switch health {
        case nil: .black
        case .green: color(.green)
        // The menu bar needs one "look here" color; the history tells slow from partial.
        case .yellow, .violet: color(.yellow)
        case .red: color(.red)
        }

        // One layer, so crossing lines do not add up and the cut-out edges do not reach the background.
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.setLineWidth(1.4 * s)
        context.setStrokeColor(ink.cgColor)
        context.setFillColor(ink.cgColor)
        context.addLines(between: [top, upRight, downRight, bottom, downLeft, upLeft])
        context.closePath()
        context.drawPath(using: health == nil ? .stroke : .fillStroke)
        if health != nil { context.setBlendMode(.clear) }
        for end in [upLeft, upRight, bottom] {
            context.move(to: center)
            context.addLine(to: end)
        }
        context.strokePath()
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
