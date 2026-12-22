import AppKit
import RedCubeCore

/// An isometric cube. Mid-tone colors and a dark edge keep it readable on light and dark menu bars.
enum CubeIcon {
    static func color(_ health: Health?) -> NSColor {
        switch health {
        case .green: NSColor(srgbRed: 0.18, green: 0.70, blue: 0.32, alpha: 1)
        case .yellow: NSColor(srgbRed: 0.93, green: 0.68, blue: 0.05, alpha: 1)
        case .violet: NSColor(srgbRed: 0.62, green: 0.36, blue: 0.90, alpha: 1)
        case .red: NSColor(srgbRed: 0.90, green: 0.18, blue: 0.16, alpha: 1)
        case nil: NSColor(srgbRed: 0.55, green: 0.55, blue: 0.57, alpha: 1)
        }
    }

    static func image(_ health: Health?, size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(health, in: rect)
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func draw(_ health: Health?, in rect: NSRect) {
        let s = rect.width / 18
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        func path(_ points: [NSPoint]) -> NSBezierPath {
            let path = NSBezierPath()
            path.move(to: points[0])
            points.dropFirst().forEach { path.line(to: $0) }
            path.close()
            path.lineJoinStyle = .round
            return path
        }
        let top = p(9, 17), upLeft = p(2, 13), upRight = p(16, 13), center = p(9, 9)
        let downLeft = p(2, 5), downRight = p(16, 5), bottom = p(9, 1)
        let base = color(health)
        let light = base.blended(withFraction: 0.35, of: .white) ?? base
        let dark = base.blended(withFraction: 0.28, of: .black) ?? base

        if health == .red {
            // A different shape, not only a color: one flat face with an exclamation mark cut out.
            base.setFill()
            path([top, upRight, downRight, bottom, downLeft, upLeft]).fill()
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(origin: p(7.9, 7.4), size: NSSize(width: 2.2 * s, height: 6.4 * s)), xRadius: 1.1 * s, yRadius: 1.1 * s).fill()
            NSBezierPath(ovalIn: NSRect(origin: p(7.8, 3.9), size: NSSize(width: 2.4 * s, height: 2.4 * s))).fill()
        } else {
            for (color, points) in [(light, [top, upRight, center, upLeft]), (base, [upLeft, center, bottom, downLeft]),
                                    (dark, [upRight, downRight, bottom, center])] {
                color.setFill()
                path(points).fill()
            }
        }
        let outline = path([top, upRight, downRight, bottom, downLeft, upLeft])
        outline.lineWidth = 0.8 * s
        dark.setStroke()
        outline.stroke()
    }
}
