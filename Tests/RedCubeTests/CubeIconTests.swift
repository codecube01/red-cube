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

    @Test func everyStateLooksDifferent() throws {
        #expect(Set(try all.map(pixels)).count == all.count)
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
                    CubeIcon.image(health, size: 72).draw(at: NSPoint(x: 8 + Double(i) * 104, y: y), from: .zero, operation: .sourceOver, fraction: 1)
                    CubeIcon.image(health).draw(at: NSPoint(x: 82 + Double(i) * 104, y: y), from: .zero, operation: .sourceOver, fraction: 1)
                }
            }
            return true
        }
        let tiff = try #require(sheet.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }
}
