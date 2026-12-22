import Foundation

public enum AlertEvent: Sendable {
    case down([Cell])
    case recovered([Cell])
}

public struct AlertPolicy: Sendable {
    public private(set) var downSince: [UUID: Date] = [:]

    /// Alerts only on a change into or out of red; everything else is silent.
    public mutating func process(_ round: Round) -> [AlertEvent] {
        let down = round.cells.filter { $0.outcome.health == .red && downSince[$0.targetID] == nil }
        let recovered = round.cells.filter { $0.outcome.health != .red && downSince[$0.targetID] != nil }
        for cell in down { downSince[cell.targetID] = round.finishedAt }
        for cell in recovered { downSince[cell.targetID] = nil }
        return (down.isEmpty ? [] : [.down(down)]) + (recovered.isEmpty ? [] : [.recovered(recovered)])
    }

    /// Forgets all other targets without an alert.
    public mutating func keepOnly(_ ids: Set<UUID>) {
        downSince = downSince.filter { ids.contains($0.key) }
    }
}
