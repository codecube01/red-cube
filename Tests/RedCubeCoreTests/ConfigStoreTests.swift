import Foundation
import Testing
@testable import RedCubeCore

@Suite final class ConfigStoreTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "redcube-\(UUID().uuidString)/nested")
    var file: URL { dir.appending(path: "config.json") }
    var store: ConfigStore { ConfigStore(directory: dir) }

    deinit { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

    @Test func missingFileGivesDefaults() throws {
        let loaded = try store.load()
        #expect(loaded.corruptBackup == nil)
        #expect(loaded.config.targets.map(\.name) == ["ya", "fb"])
    }

    @Test func savesAndLoads() throws {
        var c = Config.default
        c.intervalSeconds = 42
        try store.save(c)
        #expect(try store.load().config.intervalSeconds == 42)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test(arguments: [
        "{ broken",
        #"{"version":1,"intervalSeconds":1,"slowThresholdMs":1500,"targets":[]}"#,
    ])
    func keepsCorruptFile(text: String) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for _ in 0..<2 {
            // Twice within a second: the second backup must not replace the first.
            try Data(text.utf8).write(to: file)
            let loaded = try store.load()
            let backup = try #require(loaded.corruptBackup)
            #expect(try Data(contentsOf: backup) == Data(text.utf8))
            #expect(backup.lastPathComponent.wholeMatch(of: /config\.corrupt-\d{8}-\d{6}(-\d+)?\.json/) != nil)
            #expect(loaded.config.targets.map(\.name) == ["ya", "fb"])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 2)
    }
}
