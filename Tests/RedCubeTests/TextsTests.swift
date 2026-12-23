import Foundation
import Testing
@testable import RedCube
@testable import RedCubeCore

private let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appending(path: "Resources")

private func strings(_ language: String) throws -> [String: String] {
    let data = try Data(contentsOf: resources.appending(path: "\(language).lproj/Localizable.strings"))
    return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
}

private func cell(_ name: String, _ outcome: Outcome) -> Cell { Cell(targetID: UUID(), name: name, outcome: outcome) }

@MainActor @Suite struct TextsTests {
    private let ru: Texts
    private let en: Texts

    init() throws {
        ru = Texts(bundle: try #require(Bundle(url: resources.appending(path: "ru.lproj"))))
        en = Texts(bundle: try #require(Bundle(url: resources.appending(path: "en.lproj"))))
    }

    @Test func languagesHaveTheSameKeys() throws {
        let (r, e) = (try strings("ru"), try strings("en"))
        #expect(Set(r.keys) == Set(e.keys))
        for (key, text) in r {
            let count = { (s: String) in s.ranges(of: /%(\d\$)?[@d]/).count }
            #expect(count(text) == count(e[key] ?? ""), "\(key)")
        }
    }

    @Test func everyUsedKeyExists() throws {
        let known = Set(try strings("en").keys)
        let sources = resources.deletingLastPathComponent().appending(path: "Sources/RedCube")
        for file in try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil) {
            for match in try String(contentsOf: file, encoding: .utf8).matches(of: /\bt\("([^"]+)"/) {
                #expect(known.contains(String(match.1)), "\(match.1) in \(file.lastPathComponent)")
            }
        }
    }

    @Test func reasons() {
        let all: [(FailureReason, String)] = [
            (.timeout, ">10s"), (.http(502), "HTTP 502"), (.dns, "DNS"), (.proxy, "прокси"), (.noConnection, "нет связи"),
            (.tls, "TLS"), (.curl(52), "curl 52"), (.noHosts, "не получен список хостов"),
        ]
        for (reason, text) in all { #expect(ru.reason(reason) == text) }
    }

    @Test func cells() {
        #expect(ru.cell(cell("ya", Outcome(health: .green, ms: 120))) == "ya 120")
        #expect(ru.cell(cell("grp", Outcome(health: .green, ms: 210, ok: 19, total: 19))) == "grp 19/19 210")
        #expect(ru.cell(cell("git", Outcome(health: .red, reason: .timeout))) == "git >10s")
        #expect(ru.cell(cell("grp", Outcome(health: .red, ok: 0, total: 19, reason: .dns))) == "grp 0/19 DNS")
    }

    @Test func alerts() {
        let git = cell("git", Outcome(health: .red, reason: .timeout))
        let ya = cell("ya", Outcome(health: .red, reason: .dns))
        let up = cell("git", Outcome(health: .green, ms: 100))
        let part = cell("grp", Outcome(health: .violet, ms: 100, ok: 16, total: 19))
        #expect(ru.alert(.down([git])) == .init(title: "git не отвечает", body: ">10s", health: .red, isOutage: true))
        #expect(ru.alert(.down([git, ya])) == .init(title: "Не отвечают: 2", body: "git\u{A0}(>10s), ya\u{A0}(DNS)", health: .red, isOutage: true))
        #expect(ru.alert(.recovered([up])) == .init(title: "git снова отвечает", body: "", health: .green))
        #expect(ru.alert(.recovered([part])) == .init(title: "grp отвечает частично, 16/19", body: "", health: .violet))
        #expect(ru.alert(.recovered([up, part])) == .init(title: "Снова отвечают: 2", body: "git, grp\u{A0}(16/19)", health: .violet))
        let many = (1...7).map { cell("t\($0)", Outcome(health: .red, reason: .dns)) }
        #expect(ru.alert(.down(Array(many.prefix(5)))).body.hasSuffix("t5\u{A0}(DNS)"))
        #expect(ru.alert(.down(many)).title == "Не отвечают: 7")
        #expect(ru.alert(.down(many)).body.hasSuffix("t4\u{A0}(DNS) и ещё 3"))
        #expect(en.alert(.down([git])) == .init(title: "git is not responding", body: ">10s", health: .red, isOutage: true))
    }
}
