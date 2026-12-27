import CryptoKit
import Foundation

public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    private let parts: [Int]
    public var description: String { parts.map(String.init).joined(separator: ".") }

    /// Only `1.2.3`: the version also becomes a part of file names.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.count < 7 && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        self.parts = parts.compactMap { Int($0) }
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

public enum UpdateError: Error, Equatable {
    case badSignature, badManifest, badArchive, badResponse(Int), notWritable, posix(Int32)
}

/// What a release says about itself. It is read only after its signature is checked, and it pins the archive by hash.
public struct UpdateManifest: Codable, Sendable, Equatable {
    public let version: String
    public let file: String
    public let size: Int
    public let sha256: String
    public let minimumSystem: String

    private struct Envelope: Decodable { let payload: Data, signature: Data }

    public static func open(_ data: Data, key: Data) throws -> UpdateManifest {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { throw UpdateError.badManifest }
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
              key.isValidSignature(envelope.signature, for: envelope.payload) else { throw UpdateError.badSignature }
        guard let manifest = try? JSONDecoder().decode(UpdateManifest.self, from: envelope.payload),
              AppVersion(manifest.version) != nil, AppVersion(manifest.minimumSystem) != nil,
              !manifest.file.contains("/") else { throw UpdateError.badManifest }
        return manifest
    }

    public func matches(_ archive: Data) -> Bool {
        archive.count == size && SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined() == sha256
    }
}

/// An unpacked new version in a temporary folder on the disk of the app.
public struct StagedUpdate: Sendable, Equatable {
    public let version: AppVersion
    public let folder: URL
    public let app: URL

    public static func unpack(_ archive: Data, _ manifest: UpdateManifest, replacing current: URL, runner: ProcessRunner) async throws -> StagedUpdate {
        guard manifest.matches(archive), let version = AppVersion(manifest.version) else { throw UpdateError.badArchive }
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current, create: true)
        do {
            let zip = folder.appending(path: "update.zip"), content = folder.appending(path: "new")
            try archive.write(to: zip)
            let result = try await runner.run("/usr/bin/ditto", ["-x", "-k", zip.path, content.path], env: [:], timeout: .seconds(60))
            try FileManager.default.removeItem(at: zip)
            let names = try FileManager.default.contentsOfDirectory(atPath: content.path).filter { $0.hasSuffix(".app") }
            guard result.exitCode == 0, names.count == 1 else { throw UpdateError.badArchive }
            let app = content.appending(path: names[0])
            guard let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")),
                  let old = NSDictionary(contentsOf: current.appending(path: "Contents/Info.plist")),
                  info["CFBundleIdentifier"] as? String == old["CFBundleIdentifier"] as? String,
                  info["CFBundleShortVersionString"] as? String == manifest.version else { throw UpdateError.badArchive }
            return StagedUpdate(version: version, folder: folder, app: app)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Exchanges the two apps in one step, so there is a working app in its place at any moment. A second call undoes it.
    public func swap(with current: URL) throws {
        guard renamex_np(app.path, current.path, UInt32(RENAME_SWAP)) == 0 else { throw UpdateError.posix(errno) }
    }
}

/// Outlives the app: waits for it to quit, opens the new version and puts the old one back when the new one
/// does not remove the handoff file, which it does after a few seconds of work.
public enum Relauncher {
    static let script = """
    pid=$1 app=$2 old=$3 folder=$4 handoff=$5 patience=$6; shift 6
    program="$app/Contents/MacOS/$(/usr/bin/defaults read "$app/Contents/Info" CFBundleExecutable)"
    waitFor() { i=0; while "$@" && [ $i -lt $((patience * 10)) ]; do sleep 0.1; i=$((i + 1)); done; }
    alive() { kill -0 "$pid" 2>/dev/null; }
    pending() { [ -e "$handoff" ]; }
    waitFor alive
    alive && kill -9 "$pid"
    /usr/bin/open -g -n "$app" "$@"
    waitFor pending
    if pending; then
      for p in $(/usr/bin/pgrep -x "$(basename "$program")"); do
        [ "$(/bin/ps -o comm= -p "$p")" = "$program" ] && kill -9 "$p"
      done
      mv "$app" "$folder/failed" && mv "$old" "$app"
      /usr/bin/open -g -n "$app" "$@"
    fi
    rm -rf "$folder"
    """

    /// `environment` is what the new process should get besides the usual.
    public static func start(app: URL, update: StagedUpdate, handoff: URL, environment: [String: String], patience: Int = 30) throws {
        let extra = environment.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        let args = ["/bin/sh", "-c", script, "sh", "\(getpid())", app.path, update.app.path, update.folder.path, handoff.path, "\(patience)"] + extra

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var signals = sigset_t()
        sigfillset(&signals)
        posix_spawnattr_setsigdefault(&attributes, &signals)
        // A session of its own: whatever stops the app does not stop the helper.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF))
        var argv = args.map { strdup($0) } + [nil]
        var envp = [strdup("PATH=/usr/bin:/bin"), strdup("HOME=\(NSHomeDirectory())"), nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        let code = posix_spawn(&pid, "/bin/sh", &actions, &attributes, &argv, &envp)
        guard code == 0 else { throw UpdateError.posix(code) }
    }
}

/// What the running version leaves for the next one, so that the restart does not show.
public struct Handoff: Codable, Sendable {
    /// The version that is being started.
    public let version: String
    public let isPopupDismissed: Bool
    public let engine: EngineState

    public init(version: String, isPopupDismissed: Bool, engine: EngineState) {
        self.version = version; self.isPopupDismissed = isPopupDismissed; self.engine = engine
    }

    public static func file(in directory: URL) -> URL { directory.appending(path: "handoff.json") }

    public func write(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    public static func read(_ file: URL) -> Handoff? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Handoff.self, from: $0) }
    }
}
