import Foundation

public enum HostSource {
    /// One host per line; blank lines and repeats are skipped, order is kept.
    public static func parse(_ output: String) -> [String] {
        var seen = Set<String>()
        return output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public static func url(for host: String) -> String {
        host.contains("://") ? host : "https://\(host)/"
    }
}
