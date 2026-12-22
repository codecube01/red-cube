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
    func fill(_ points: [NSPoint], _ top: Int, _ bottom: Int) {
        let path = NSBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.line(to: $0) }
        path.close()
        NSGradient(starting: rgb(bottom), ending: rgb(top))!.draw(in: path, angle: 90)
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

    let top = p(512, 792), left = p(270, 652), right = p(754, 652), center = p(512, 512)
    let lowLeft = p(270, 372), lowRight = p(754, 372), bottom = p(512, 232)
    // The cube is clipped to a rounded outline, so its corners stay soft.
    let outline = CGMutablePath()
    let corners = [top, right, lowRight, bottom, lowLeft, left]
    outline.move(to: NSPoint(x: (left.x + top.x) / 2, y: (left.y + top.y) / 2))
    for i in corners.indices { outline.addArc(tangent1End: corners[i], tangent2End: corners[(i + 1) % 6], radius: 40 * u) }
    outline.closeSubpath()
    NSBezierPath(cgPath: outline).addClip()
    fill([top, right, center, left], 0xFF8A7A, 0xFF6A5C)
    fill([left, center, bottom, lowLeft], 0xF0392F, 0xD9261F)
    fill([right, lowRight, bottom, center], 0xC4211C, 0x9E1613)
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
