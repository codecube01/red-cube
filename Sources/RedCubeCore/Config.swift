import Foundation

public enum RedCubeCore {
    public static let bundleID = "io.github.codecube01.red-cube"
}

public enum TargetKind: Hashable, Sendable {
    case url(String)
    case hosts([String])
    case command(String)
}

public struct Target: Identifiable, Sendable {
    /// Lives only in memory and is never written to the file.
    public private(set) var id: UUID
    public var name: String
    public var enabled: Bool
    public var kind: TargetKind
    public var proxy: String?

    public init(id: UUID = UUID(), name: String, enabled: Bool = true, kind: TargetKind, proxy: String? = nil) {
        self.id = id; self.name = name; self.enabled = enabled; self.kind = kind; self.proxy = proxy
    }

    public func sameContent(as other: Target) -> Bool {
        name == other.name && enabled == other.enabled && kind == other.kind && proxy == other.proxy
    }
    public func withNewID() -> Target { withID(UUID()) }
    func withID(_ id: UUID) -> Target {
        var copy = self
        copy.id = id
        return copy
    }
}

public enum ConfigError: Error, Equatable {
    case emptyName, badURL(String), badProxy(String), badInterval, badThreshold, noHosts, badVersion(Int), malformed
}

public enum AlertStyle: String, Codable, Sendable, CaseIterable {
    case popup, system
}

public struct Config: Sendable {
    public var intervalSeconds: Int
    public var slowThresholdMs: Int
    public var targets: [Target]
    public var alertStyle: AlertStyle
    /// Off means the app starts paused.
    public var checkOnLaunch: Bool
    public var autoUpdate: Bool

    public init(intervalSeconds: Int, slowThresholdMs: Int, targets: [Target], alertStyle: AlertStyle = .popup,
                checkOnLaunch: Bool = true, autoUpdate: Bool = true) {
        self.alertStyle = alertStyle; self.checkOnLaunch = checkOnLaunch; self.autoUpdate = autoUpdate
        self.intervalSeconds = intervalSeconds; self.slowThresholdMs = slowThresholdMs; self.targets = targets
    }

    public static var `default`: Config {
        Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: [
            Target(name: "google", kind: .url("https://www.google.com")),
        ])
    }

    /// Shell commands this config would run, for the confirmation before an import.
    public var commands: [String] {
        targets.compactMap { if case .command(let text) = $0.kind { text } else { nil } }
    }

    public func validate() throws {
        guard (5...3600).contains(intervalSeconds) else { throw ConfigError.badInterval }
        guard slowThresholdMs > 0 else { throw ConfigError.badThreshold }
        try targets.forEach { try $0.validate() }
    }

    /// Targets known by id keep it, also after an edit. Others, for example imported ones, take over
    /// the ids of old targets with the same content.
    public func adoptingIDs(from old: Config) -> Config {
        let known = Set(old.targets.map(\.id))
        let claimed = Set(targets.map(\.id)).intersection(known)
        var free = old.targets.filter { !claimed.contains($0.id) }
        var copy = self
        copy.targets = targets.map { target in
            guard !known.contains(target.id), let index = free.firstIndex(where: { $0.sameContent(as: target) }) else { return target }
            return free.remove(at: index)
        }
        return copy
    }
}

extension Target {
    public func validate() throws {
        guard !name.isBlank else { throw ConfigError.emptyName }
        switch kind {
        case .url(let url):
            guard Self.isValid(url, schemes: ["http", "https"]) else { throw ConfigError.badURL(url) }
        case .hosts(let hosts):
            guard !hosts.isEmpty else { throw ConfigError.noHosts }
            for host in hosts where !Self.isValid(HostSource.url(for: host), schemes: ["http", "https"]) {
                throw ConfigError.badURL(host)
            }
        case .command(let command):
            guard !command.isBlank else { throw ConfigError.noHosts }
        }
        if let proxy, !Self.isValid(proxy, schemes: ["http", "https", "socks5", "socks5h"]) {
            throw ConfigError.badProxy(proxy)
        }
    }

    private static func isValid(_ text: String, schemes: Set<String>) -> Bool {
        guard let parts = URLComponents(string: text, encodingInvalidCharacters: false),
              let scheme = parts.scheme?.lowercased(), let host = parts.host else { return false }
        return schemes.contains(scheme) && !host.isEmpty
    }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
