import Foundation
import RedCubeCore

/// Text fields of the target form.
struct TargetDraft: Equatable {
    enum Kind: CaseIterable { case url, hosts, command }

    var name = "", kind = Kind.url, url = "", hosts = "", command = "", proxy = "", enabled = true

    init() {}

    init(_ target: Target) {
        name = target.name
        enabled = target.enabled
        proxy = target.proxy ?? ""
        switch target.kind {
        case .url(let text): kind = .url; url = text
        case .hosts(let list): kind = .hosts; hosts = list.joined(separator: "\n")
        case .command(let text): kind = .command; command = text
        }
    }

    /// Throws `ConfigError` with the first problem of the form.
    func target() throws -> Target {
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let source: TargetKind = switch kind {
        case .url: .url(trim(url))
        case .hosts: .hosts(HostSource.parse(hosts))
        case .command: .command(trim(command))
        }
        let target = Target(name: trim(name), enabled: enabled, kind: source, proxy: trim(proxy).isEmpty ? nil : trim(proxy))
        try target.validate()
        return target
    }
}
