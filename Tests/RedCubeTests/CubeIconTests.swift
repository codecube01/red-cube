import AppKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

@Suite struct CubeIconTests {
    private let all: [Health?] = [nil, .green, .yellow, .violet, .red]

    private func pixels(_ health: Health?) throws -> Data {
        try #require(CubeIcon.image(health).tiffRepresentation)
    }

    @Test func statesLookDifferent() throws {
        #expect(Set(try [nil, .green, .yellow, .red].map(pixels)).count == 4)
        #expect(try pixels(.violet) == pixels(.yellow))
    }

    /// A template image takes the color of the neighboring menu bar icons.
    @Test func onlyIdleCubeIsPlain() {
        #expect(CubeIcon.image(nil).isTemplate)
        for health in [Health.green, .yellow, .violet, .red] { #expect(!CubeIcon.image(health).isTemplate) }
    }

    @Test func onlyIdleCubeIsHollow() throws {
        // A point inside the left face, away from every edge.
        func alpha(_ health: Health?) throws -> CGFloat {
            let tiff = try #require(CubeIcon.image(health, size: 72).tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: tiff))
            return try #require(bitmap.colorAt(x: bitmap.pixelsWide * 31 / 100, y: bitmap.pixelsHigh * 58 / 100)).alphaComponent
        }
        for health in [Health.green, .yellow, .red] { #expect(try alpha(health) == 1) }
        #expect(try alpha(nil) == 0)
    }

    /// What the menu bar does with a template image.
    private func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        guard image.isTemplate else { return image }
        let result = NSImage(size: image.size)
        result.lockFocus()
        image.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        NSRect(origin: .zero, size: image.size).fill(using: .sourceIn)
        result.unlockFocus()
        return result
    }

    /// Set REDCUBE_ICON_SHEET=<file.png> to look at all states on light and dark bars.
    @Test func iconSheet() throws {
        guard let path = ProcessInfo.processInfo.environment["REDCUBE_ICON_SHEET"] else { return }
        let sheet = NSImage(size: NSSize(width: 520, height: 200), flipped: false) { rect in
            NSColor(white: 0.95, alpha: 1).setFill()
            rect.fill()
            NSColor(white: 0.12, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 520, height: 100).fill()
            for (i, health) in all.enumerated() {
                for y in [10.0, 110.0] {
                    for (size, x) in [(72.0, 8.0), (18, 82)] {
                        tinted(CubeIcon.image(health, size: size), y > 100 ? .black : .white)
                            .draw(at: NSPoint(x: x + Double(i) * 104, y: y), from: .zero, operation: .sourceOver, fraction: 1)
                    }
                }
            }
            return true
        }
        let tiff = try #require(sheet.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }
}
