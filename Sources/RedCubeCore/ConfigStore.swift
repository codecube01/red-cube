import Foundation

public struct ConfigStore: Sendable {
    public let directory: URL
    public var file: URL { directory.appending(path: "config.json") }

    public init(directory: URL) { self.directory = directory }

    /// A damaged file is moved aside, never overwritten; its new place is returned in `corruptBackup`.
    public func load() throws -> (config: Config, corruptBackup: URL?) {
        guard FileManager.default.fileExists(atPath: file.path) else { return (.default, nil) }
        let data = try Data(contentsOf: file)
        do {
            let config = try Self.decode(data)
            try config.validate()
            return (config, nil)
        } catch {
            let backup = backupURL()
            try FileManager.default.moveItem(at: file, to: backup)
            return (.default, backup)
        }
    }

    public func save(_ config: Config) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encode(config).write(to: file, options: .atomic)
        // A proxy address may hold a password.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    public static func decode(_ data: Data) throws -> Config {
        do {
            let version = try JSONDecoder().decode(FileVersion.self, from: data).version
            guard version == 1 else { throw ConfigError.badVersion(version) }
            return try JSONDecoder().decode(FileConfig.self, from: data).config()
        } catch let error as ConfigError {
            throw error
        } catch {
            throw ConfigError.malformed
        }
    }

    public static func encode(_ config: Config) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(FileConfig(config))
    }

    private func backupURL() -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = "config.corrupt-\(formatter.string(from: Date()))"
        var url = directory.appending(path: "\(base).json")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appending(path: "\(base)-\(number).json")
            number += 1
        }
        return url
    }
}

private struct FileVersion: Decodable { let version: Int }

private struct FileConfig: Codable {
    var version = 1
    let intervalSeconds: Int
    let slowThresholdMs: Int
    let alertStyle: AlertStyle?
    let checkOnLaunch: Bool?
    let autoUpdate: Bool?
    let targets: [FileTarget]

    init(_ config: Config) {
        intervalSeconds = config.intervalSeconds
        slowThresholdMs = config.slowThresholdMs
        alertStyle = config.alertStyle
        checkOnLaunch = config.checkOnLaunch
        autoUpdate = config.autoUpdate
        targets = config.targets.map(FileTarget.init)
    }

    func config() throws -> Config {
        Config(intervalSeconds: intervalSeconds, slowThresholdMs: slowThresholdMs, targets: try targets.map { try $0.target() },
               alertStyle: alertStyle ?? .popup, checkOnLaunch: checkOnLaunch ?? true, autoUpdate: autoUpdate ?? true)
    }
}

private struct FileTarget: Codable {
    enum Kind: String, Codable { case url, group }
    let name: String
    let enabled: Bool?
    let type: Kind
    var url: String?
    var hosts: [String]?
    var command: String?
    let proxy: String?

    init(_ target: Target) {
        name = target.name
        enabled = target.enabled
        proxy = target.proxy
        switch target.kind {
        case .url(let text): type = .url; url = text
        case .hosts(let list): type = .group; hosts = list
        case .command(let text): type = .group; command = text
        }
    }

    func target() throws -> Target {
        let kind: TargetKind
        switch (type, url, hosts, command) {
        case (.url, let url?, nil, nil): kind = .url(url)
        case (.group, nil, let hosts?, nil): kind = .hosts(hosts)
        case (.group, nil, nil, let command?): kind = .command(command)
        case (.group, nil, nil, nil): throw ConfigError.noHosts
        default: throw ConfigError.malformed
        }
        let cleanProxy = proxy.flatMap { $0.isBlank ? nil : $0 }
        return Target(name: name, enabled: enabled ?? true, kind: kind, proxy: cleanProxy)
    }
}
