import Foundation
import RedCubeCore

/// All words the user sees. Keys are read from Localizable.strings of the given bundle.
@MainActor struct Texts {
    struct Alert: Equatable { let title: String; let body: String; var health: Health? = nil; var isOutage = false; var time: String? = nil }

    static var shared = Texts(bundle: .main)
    let bundle: Bundle

    func t(_ key: String, _ args: any CVarArg...) -> String {
        let format = bundle.localizedString(forKey: key, value: nil, table: nil)
        return args.isEmpty ? format : String(format: format, arguments: args)
    }

    func reason(_ reason: FailureReason) -> String {
        switch reason {
        case .timeout: ">10s"
        case .http(let code): "HTTP \(code)"
        case .dns: "DNS"
        case .tls: "TLS"
        case .curl(let code): "curl \(code)"
        case .proxy: t("reason.proxy")
        case .noConnection: t("reason.noConnection")
        case .noHosts: t("reason.noHosts")
        }
    }

    /// `ya 120`, `grp 19/19 210`, `git >10s`
    func cell(_ cell: Cell) -> String {
        let o = cell.outcome
        return [cell.name, count(o), o.ms.map(String.init), o.reason.map(reason)].compactMap { $0 }.joined(separator: " ")
    }

    func alert(_ event: AlertEvent) -> Alert {
        switch event {
        case .down(let cells):
            if cells.count == 1 {
                return Alert(title: t("alert.down.one", cells[0].name), body: cells[0].outcome.reason.map(reason) ?? "", health: .red, isOutage: true)
            }
            let list = cells.map { item($0.name, $0.outcome.reason.map(reason) ?? "?") }
            return Alert(title: t("alert.down.many", cells.count), body: joined(list), health: .red, isOutage: true)
        case .recovered(let cells):
            let health: Health = cells.contains { $0.outcome.health == .violet } ? .violet : .green
            let partial = { (c: Cell) in c.outcome.health == .violet ? count(c.outcome) : nil }
            if cells.count == 1 {
                let title = partial(cells[0]).map { t("alert.up.partial", cells[0].name, $0) } ?? t("alert.up.one", cells[0].name)
                return Alert(title: title, body: "", health: health)
            }
            let list = cells.map { c in partial(c).map { item(c.name, $0) } ?? c.name }
            return Alert(title: t("alert.up.many", cells.count), body: joined(list), health: health)
        }
    }

    /// Name and result stay on one line.
    private func item(_ name: String, _ result: String) -> String {
        "\(name)\u{A0}(\(result.replacingOccurrences(of: " ", with: "\u{A0}")))"
    }

    /// Up to five names; the title has the whole number.
    private func joined(_ items: [String]) -> String {
        guard items.count > 5 else { return items.joined(separator: ", ") }
        return items.prefix(4).joined(separator: ", ") + " " + t("history.more", items.count - 4)
    }

    /// What is wrong right now, one target per line, or a single status line.
    func summary(_ engine: Engine) -> String {
        if engine.isPaused { return t("status.paused") }
        if !engine.config.targets.contains(where: \.enabled) { return t("status.noTargets") }
        if engine.latest.isEmpty { return t("status.checking") }
        let problems = engine.latest.compactMap { c -> String? in
            switch c.outcome.health {
            case .green: nil
            case .yellow: t("status.slow", c.name, c.outcome.ms ?? 0)
            case .violet: "\(c.name): \(count(c.outcome) ?? "")"
            case .red: "\(c.name): \(c.outcome.reason.map(reason) ?? "")"
            }
        }
        return problems.isEmpty ? t("status.allUp") : problems.joined(separator: "\n")
    }

    /// One line about a target for its settings page.
    func state(_ model: AppModel, _ target: Target) -> String {
        if !target.enabled { return t("state.off") }
        if model.engine.isPaused { return t("status.paused") }
        guard let cell = model.cell(of: target) else { return t("status.checking") }
        let hosts = count(cell.outcome).map { t("state.hosts", $0) }
        return switch cell.outcome.health {
        case .green, .yellow: [t("state.ms", cell.outcome.ms ?? 0), hosts].compactMap { $0 }.joined(separator: ", ")
        case .violet: hosts ?? ""
        case .red: t("state.down", cell.outcome.reason.map(reason) ?? "")
        }
    }

    /// "since 15:42", in the 24-hour form of the history.
    func since(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "HH:mm"
        return t("history.since", format.string(from: date))
    }

    func error(_ error: any Error) -> String {
        guard let error = error as? ConfigError else { return error.localizedDescription }
        return switch error {
        case .emptyName: t("error.emptyName")
        case .badURL(let url): t("error.badURL", url)
        case .badProxy: t("error.badProxy")
        case .badInterval: t("error.badInterval")
        case .badThreshold: t("error.badThreshold")
        case .noHosts: t("error.noHosts")
        case .badVersion(let version): t("error.badVersion", version)
        case .malformed: t("error.malformed")
        }
    }

    func commandError(_ error: CommandError) -> String {
        switch error {
        case .timeout: t("error.command.timeout")
        case .exit(let code): t("error.command.exit", code)
        case .empty: t("error.command.empty")
        }
    }

    private func count(_ o: Outcome) -> String? {
        guard let ok = o.ok, let total = o.total else { return nil }
        return "\(ok)/\(total)"
    }
}
