import CryptoKit
import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

@Suite struct AppVersionTests {
    @Test func comparesNumbers() throws {
        #expect(try #require(AppVersion("0.10.0")) > #require(AppVersion("0.9.9")))
        #expect(try #require(AppVersion("1.0.0")) == #require(AppVersion("1.0.0")))
        for text in ["", "1", "1.2", "1.2.3.4", "1.2.x", "1..2", "-1.2.3", "1.2.3/"] { #expect(AppVersion(text) == nil) }
    }
}

/// A small fake app and a feed of files.
@MainActor @Suite final class UpdaterTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "redcube-\(UUID().uuidString)")
    private let suite = "redcube-\(UUID().uuidString)"
    private let key = Curve25519.Signing.PrivateKey()
    private let runner = ProcessRunner()
    private var app: URL { root.appending(path: "installed/RedCube.app") }
    private var feed: URL { root.appending(path: "feed/update.json") }
    private var restarted: [StagedUpdate] = []

    init() throws { try makeApp(app, "0.2.0") }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func makeApp(_ app: URL, _ version: String, id: String = "test.app") throws {
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        let info: NSDictionary = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version]
        try info.write(to: app.appending(path: "Contents/Info.plist"))
    }

    private func installed() -> String? {
        NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    private func publish(_ version: String, inside: String? = nil, id: String = "test.app", system: String = "14.0.0",
                         signer: Curve25519.Signing.PrivateKey? = nil, damaged: Bool = false) async throws {
        let source = root.appending(path: "source-\(UUID().uuidString)/RedCube.app"), zip = root.appending(path: "feed/app.zip")
        try makeApp(source, inside ?? version, id: id)
        try FileManager.default.createDirectory(at: root.appending(path: "feed"), withIntermediateDirectories: true)
        _ = try await runner.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", source.path, zip.path], env: [:], timeout: .seconds(20))
        var data = try Data(contentsOf: zip)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let payload = try JSONEncoder().encode(UpdateManifest(version: version, file: "app.zip", size: data.count, sha256: hash, minimumSystem: system))
        try JSONEncoder().encode(["payload": payload, "signature": (signer ?? key).signature(for: payload)]).write(to: feed)
        if damaged {
            data[data.count / 2] ^= 1
            try data.write(to: zip)
        }
    }

    private func updater(restart: (@MainActor (StagedUpdate) throws -> Void)? = nil) -> Updater {
        Updater(version: AppVersion("0.2.0")!, feed: .init(url: feed, key: key.publicKey.rawRepresentation), app: app,
                defaults: UserDefaults(suiteName: suite)!, runner: runner,
                host: .init(isAutomatic: { true }, isQuiet: { true }, restart: restart ?? { self.restarted.append($0) }))
    }

    @Test func findsAndInstallsANewVersion() async throws {
        try await publish("0.10.0")
        let updater = updater()
        await updater.check()
        #expect(updater.phase == .ready("0.10.0"))
        updater.install()
        let update = try #require(restarted.first)
        try update.swap(with: app)
        #expect(installed() == "0.10.0")
        try update.swap(with: app)
        #expect(installed() == "0.2.0")
        try? FileManager.default.removeItem(at: update.folder)
    }

    @Test(arguments: ["0.2.0", "0.1.9"]) func ignoresTheSameAndOlder(version: String) async throws {
        try await publish(version)
        let updater = updater()
        await updater.check()
        #expect(updater.phase == .current)
    }

    @Test func ignoresAVersionForANewerSystem() async throws {
        try await publish("0.3.0", system: "99.0.0")
        let updater = updater()
        await updater.check()
        #expect(updater.phase == .current)
    }

    @Test func refusesWhatIsNotFromUs() async throws {
        let updater = updater()
        await updater.check()
        #expect(updater.phase == .failed)
        try await publish("0.3.0", signer: .init())
        await updater.check()
        #expect(updater.phase == .failed)
        try await publish("0.3.0", damaged: true)
        await updater.check()
        #expect(updater.phase == .failed)
        try await publish("0.3.0", id: "other.app")
        await updater.check()
        #expect(updater.phase == .failed)
        try await publish("0.3.0", inside: "0.1.0")
        await updater.check()
        #expect(updater.phase == .failed)
        updater.install()
        #expect(restarted.isEmpty)
    }

    @Test func failedVersionWaitsForTheUserOrTheNextOne() async throws {
        try await publish("0.3.0")
        let updater = updater { _ in throw UpdateError.posix(1) }
        await updater.check()
        updater.install()
        #expect(updater.phase == .failed)
        await updater.check()
        #expect(updater.phase == .current)
        await updater.check(byUser: true)
        #expect(updater.phase == .ready("0.3.0"))
        try await publish("0.3.1")
        await updater.check()
        #expect(updater.phase == .ready("0.3.1"))
    }
}
