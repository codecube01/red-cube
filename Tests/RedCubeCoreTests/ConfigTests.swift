import Foundation
import Testing
@testable import RedCubeCore

private let example = """
{
  "version": 1,
  "intervalSeconds": 10,
  "slowThresholdMs": 1500,
  "alertStyle": "system",
  "checkOnLaunch": false,
  "autoUpdate": false,
  "targets": [
    { "name": "ya", "enabled": true, "type": "url", "url": "https://ya.ru" },
    { "name": "git", "enabled": true, "type": "url", "url": "https://git.example.com", "proxy": "socks5h://127.0.0.1:1080" },
    { "name": "grp", "enabled": true, "type": "group", "command": "/usr/local/bin/list-hosts" },
    { "name": "grp2", "enabled": false, "type": "group", "hosts": ["a.example.com", "b.example.com"] }
  ]
}
"""

private func decode(_ json: String) throws -> Config { try ConfigStore.decode(Data(json.utf8)) }

private func config(_ target: Target) -> Config {
    Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: [target])
}

private func json(target: String) -> String {
    #"{"version":1,"intervalSeconds":10,"slowThresholdMs":1500,"targets":[\#(target)]}"#
}

@Suite struct ConfigTests {
    @Test func readsSpecExample() throws {
        let c = try decode(example)
        try c.validate()
        #expect(c.intervalSeconds == 10)
        #expect(c.slowThresholdMs == 1500)
        #expect(c.targets.map(\.name) == ["ya", "git", "grp", "grp2"])
        #expect(c.targets.map(\.enabled) == [true, true, true, false])
        #expect(c.targets.map(\.kind) == [
            .url("https://ya.ru"), .url("https://git.example.com"),
            .command("/usr/local/bin/list-hosts"), .hosts(["a.example.com", "b.example.com"]),
        ])
        #expect(c.targets.map(\.proxy) == [nil, "socks5h://127.0.0.1:1080", nil, nil])
        #expect(c.commands == ["/usr/local/bin/list-hosts"])
    }

    @Test func roundTripKeepsContent() throws {
        let c = try decode(example)
        let data = try ConfigStore.encode(c)
        let again = try ConfigStore.decode(data)
        #expect(zip(c.targets, again.targets).allSatisfy { $0.sameContent(as: $1) })
        #expect(again.targets.count == 4)
        let written = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let source = try #require(JSONSerialization.jsonObject(with: Data(example.utf8)) as? NSDictionary)
        #expect(written == source)
    }

    @Test func checkOnLaunchIsOnUnlessTurnedOff() throws {
        #expect(Config.default.checkOnLaunch)
        #expect(try decode(json(target: #"{"name":"a","type":"url","url":"https://ya.ru"}"#)).checkOnLaunch)
        var config = Config.default
        config.checkOnLaunch = false
        #expect(try !ConfigStore.decode(ConfigStore.encode(config)).checkOnLaunch)
        #expect(try decode(json(target: #"{"name":"a","type":"url","url":"https://ya.ru"}"#)).autoUpdate)
    }

    @Test func alertStyleIsOptional() throws {
        #expect(try decode(example).alertStyle == .system)
        #expect(try decode(json(target: #"{"name":"a","type":"url","url":"https://ya.ru"}"#)).alertStyle == .popup)
        #expect(Config.default.alertStyle == .popup)
        #expect(throws: ConfigError.malformed) {
            try decode(#"{"version":1,"intervalSeconds":10,"slowThresholdMs":1500,"alertStyle":"smoke","targets":[]}"#)
        }
    }

    @Test func enabledDefaultsToTrue() throws {
        #expect(try decode(json(target: #"{"name":"a","type":"url","url":"https://ya.ru"}"#)).targets[0].enabled)
    }

    @Test func emptyProxyMeansNone() throws {
        #expect(try decode(json(target: #"{"name":"a","type":"url","url":"https://ya.ru","proxy":" "}"#)).targets[0].proxy == nil)
    }

    @Test func defaults() throws {
        let c = Config.default
        try c.validate()
        #expect(c.intervalSeconds == 10)
        #expect(c.slowThresholdMs == 1500)
        #expect(c.targets.map(\.kind) == [.url("https://www.google.com")])
        #expect(c.targets.map(\.name) == ["google"])
    }

    @Test(arguments: ["", "  \n"])
    func rejectsEmptyName(name: String) {
        #expect(throws: ConfigError.emptyName) { try config(Target(name: name, kind: .url("https://ya.ru"))).validate() }
    }

    @Test(arguments: ["ftp://example.com", "ya.ru", "https://", "", "https://exa mple.com", "https://example.com/{a,b}"])
    func rejectsBadURL(url: String) {
        #expect(throws: ConfigError.badURL(url)) { try config(Target(name: "a", kind: .url(url))).validate() }
    }

    @Test(arguments: ["socks4://127.0.0.1:1080", "127.0.0.1:1080", "http://"])
    func rejectsBadProxy(proxy: String) {
        #expect(throws: ConfigError.badProxy(proxy)) {
            try config(Target(name: "a", kind: .url("https://ya.ru"), proxy: proxy)).validate()
        }
    }

    @Test(arguments: ["http", "https", "socks5", "socks5h"])
    func acceptsProxySchemes(scheme: String) throws {
        try config(Target(name: "a", kind: .url("https://ya.ru"), proxy: "\(scheme)://user:pass@127.0.0.1:1080")).validate()
    }

    @Test func intervalLimits() throws {
        for ok in [5, 3600] { try Config(intervalSeconds: ok, slowThresholdMs: 1, targets: []).validate() }
        for bad in [4, 3601] {
            #expect(throws: ConfigError.badInterval) { try Config(intervalSeconds: bad, slowThresholdMs: 1, targets: []).validate() }
        }
    }

    @Test func thresholdMustBePositive() {
        #expect(throws: ConfigError.badThreshold) { try Config(intervalSeconds: 10, slowThresholdMs: 0, targets: []).validate() }
    }

    @Test func groupNeedsASource() throws {
        #expect(throws: ConfigError.noHosts) { try config(Target(name: "g", kind: .hosts([]))).validate() }
        #expect(throws: ConfigError.noHosts) { try config(Target(name: "g", kind: .command("  "))).validate() }
        #expect(throws: ConfigError.noHosts) { try decode(json(target: #"{"name":"g","type":"group"}"#)) }
        #expect(throws: ConfigError.malformed) {
            try decode(json(target: #"{"name":"g","type":"group","hosts":["a.example.com"],"command":"x"}"#))
        }
    }

    @Test func rejectsBadHostInList() {
        #expect(throws: ConfigError.badURL("a b")) { try config(Target(name: "g", kind: .hosts(["a.example.com", "a b"]))).validate() }
    }

    @Test func rejectsForeignFiles() {
        #expect(throws: ConfigError.badVersion(2)) { try decode(#"{"version":2,"something":"new"}"#) }
        #expect(throws: ConfigError.malformed) { try decode("not json") }
        #expect(throws: ConfigError.malformed) { try decode("{}") }
        #expect(throws: ConfigError.malformed) { try decode(json(target: #"{"name":"a","type":"ping"}"#)) }
    }

    @Test func targetsKeepTheirIDs() {
        let a = Target(name: "a", kind: .url("https://ya.ru"))
        let b = Target(name: "b", kind: .url("https://example.com"))
        let old = Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: [a, b, a.withNewID()])
        var edited = b
        edited.name = "b2"
        // An edited target keeps its id; imported ones take the ids of equal targets that are still free.
        let new = Config(intervalSeconds: 10, slowThresholdMs: 1500, targets: [edited, a.withNewID(), a.withNewID(), a.withNewID()])
            .adoptingIDs(from: old)
        #expect(new.targets[0].id == b.id)
        #expect(Set(new.targets[1...2].map(\.id)) == Set([old.targets[0].id, old.targets[2].id]))
        #expect(Set(new.targets.map(\.id)).count == 4)
    }
}
