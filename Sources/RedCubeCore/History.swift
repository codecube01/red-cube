import Foundation

/// One target in one round. The name is copied, so later edits do not rewrite history.
public struct Cell: Codable, Sendable {
    public let targetID: UUID
    public let name: String
    public let outcome: Outcome
}

public struct Round: Codable, Sendable, Identifiable {
    private enum CodingKeys: CodingKey { case finishedAt, cells }

    public let id = UUID()
    public let finishedAt: Date
    public let cells: [Cell]
}

public struct History: Sendable {
    /// Newest first.
    public private(set) var rounds: [Round] = []
    public mutating func add(_ round: Round) {
        rounds.insert(round, at: 0)
        rounds.removeAll { round.finishedAt.timeIntervalSince($0.finishedAt) > 3600 }
    }
}
