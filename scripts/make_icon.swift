// Redraws Resources/AppIcon.icns: swift scripts/make_icon.swift
import AppKit

func draw(_ size: CGFloat) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let u = size / 1024
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * u, y: y * u) }
    func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    // The standard macOS plate: 824 points inside 1024 with a soft shadow.
    let plate = NSBezierPath(roundedRect: NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u), xRadius: 186 * u, yRadius: 186 * u)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 22 * u
    shadow.shadowOffset = NSSize(width: 0, height: -10 * u)
    shadow.set()
    NSColor.white.setFill()
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: rgb(0xE6E7EB), ending: rgb(0xFFFFFF))!.draw(in: plate, angle: 90)

    // The same cube as in the menu bar during an outage: solid red with the edges cut out.
    let top = p(512, 772), left = p(287, 642), right = p(737, 642), center = p(512, 512)
    let lowLeft = p(287, 382), lowRight = p(737, 382), bottom = p(512, 252)
    let cube = NSBezierPath()
    cube.move(to: top)
    for point in [right, lowRight, bottom, lowLeft, left] { cube.line(to: point) }
    cube.close()
    cube.lineJoinStyle = .round
    cube.lineWidth = 44 * u
    rgb(0xE62E29).set()
    cube.fill()
    cube.stroke()
    // The plate color shows through, not pure white, which would look painted on.
    let edges = NSBezierPath()
    for end in [left, right, bottom] {
        edges.move(to: center)
        // Past the corner, so the cut goes through the thick outline.
        edges.line(to: NSPoint(x: center.x + (end.x - center.x) * 1.12, y: center.y + (end.y - center.y) * 1.12))
    }
    edges.lineWidth = 34 * u
    edges.lineCapStyle = .round
    edges.lineJoinStyle = .round
    rgb(0xF3F3F6).setStroke()
    edges.stroke()
    return bitmap.representation(using: .png, properties: [:])!
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appending(path: "RedCube-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try draw(CGFloat(points)).write(to: set.appending(path: "icon_\(points)x\(points).png"))
    try draw(CGFloat(points * 2)).write(to: set.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let tool = try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", root.appending(path: "Resources/AppIcon.icns").path])
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
