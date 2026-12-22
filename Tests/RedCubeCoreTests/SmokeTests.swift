import Foundation
import Testing
@testable import RedCubeCore

@Test func bundleIDMatchesInfoPlist() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appending(path: "Resources/Info.plist"))
    let plist = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    #expect(plist["CFBundleIdentifier"] as? String == RedCubeCore.bundleID)
    #expect(plist["LSUIElement"] as? Bool == true)
}
