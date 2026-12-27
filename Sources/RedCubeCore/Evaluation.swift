import Foundation

public enum FailureReason: Hashable, Codable, Sendable {
    case timeout, http(Int), dns, proxy, noConnection, tls, curl(Int32), noHosts
}

/// Raw values grow with severity.
public enum Health: Int, Codable, Sendable, CaseIterable {
    case green, yellow, violet, red
}

public struct HostFailure: Codable, Sendable, Equatable {
    public let host: String
    public let reason: FailureReason
}

public struct Outcome: Codable, Sendable, Equatable {
    public let health: Health
    public var ms: Int? = nil
    public var ok: Int? = nil
    public var total: Int? = nil
    public var reason: FailureReason? = nil
    public var failures: [HostFailure] = []
}

public enum Evaluation {
    private static let tlsCodes: Set<Int32> = [35, 51, 53, 54, 58, 59, 60, 64, 66, 77, 80, 82, 83, 90, 91]

    public static func url(_ r: HostResult, slowMs: Int) -> Outcome {
        guard r.exitCode == 0, r.httpCode < 400 else { return Outcome(health: .red, reason: reason(r)) }
        return Outcome(health: r.ms < slowMs ? .green : .yellow, ms: r.ms)
    }

    /// A group checks reachability: any answer counts except 403, which means the request missed the VPN.
    public static func group(_ rs: [HostResult], slowMs: Int) -> Outcome {
        guard !rs.isEmpty else { return Outcome(health: .red, reason: .noHosts) }
        let isUp = { (r: HostResult) in r.exitCode == 0 && r.httpCode > 0 && r.httpCode != 403 }
        let up = rs.filter(isUp)
        let failures = rs.filter { !isUp($0) }.map { HostFailure(host: $0.host, reason: reason($0)) }
        guard let median = lowerMedian(up.map(\.ms)) else {
            return Outcome(health: .red, ok: 0, total: rs.count, reason: mostFrequent(failures.map(\.reason)), failures: failures)
        }
        let health: Health = !failures.isEmpty ? .violet : median < slowMs ? .green : .yellow
        return Outcome(health: health, ms: median, ok: up.count, total: rs.count, failures: failures)
    }

    public static func lowerMedian(_ xs: [Int]) -> Int? {
        xs.isEmpty ? nil : xs.sorted()[(xs.count - 1) / 2]
    }

    public static func worst(_ hs: [Health]) -> Health? {
        hs.max { $0.rawValue < $1.rawValue }
    }

    private static func reason(_ r: HostResult) -> FailureReason {
        switch r.exitCode {
        case 0: .http(r.httpCode)
        case 28: .timeout
        case 6: .dns
        case 5: .proxy
        case 97: r.proxyReachedNoTarget ? .noConnection : .proxy
        // curl reports an unreachable proxy with the same code as an unreachable host.
        case 7: r.viaProxy ? .proxy : .noConnection
        case let code where tlsCodes.contains(code): .tls
        default: .curl(r.exitCode)
        }
    }

    private static func mostFrequent(_ reasons: [FailureReason]) -> FailureReason? {
        let counts = Dictionary(reasons.map { ($0, 1) }, uniquingKeysWith: +)
        guard let top = counts.values.max() else { return nil }
        return reasons.first { counts[$0] == top }
    }
}
