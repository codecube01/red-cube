import Foundation

public struct HostResult: Sendable, Equatable {
    public let host: String
    public let httpCode: Int
    public let ms: Int
    public let exitCode: Int32
    public let viaProxy: Bool

    public init(host: String, httpCode: Int, ms: Int, exitCode: Int32, viaProxy: Bool) {
        self.host = host; self.httpCode = httpCode; self.ms = ms; self.exitCode = exitCode; self.viaProxy = viaProxy
    }
}

public enum CurlCheck {
    public static let path = "/usr/bin/curl"

    /// `-q` must stay first: curl ignores it anywhere else and would read ~/.curlrc.
    public static func arguments(url: String, proxy: String?) -> [String] {
        var args = ["-q", "-s", "-o", "/dev/null", "-L", "--connect-timeout", "10", "--max-time", "10"]
        if let proxy { args += ["--proxy", proxy] }
        return args + ["-w", "%{http_code} %{time_total}", url]
    }

    /// An empty proxy field means a direct connection, so inherited proxy variables are dropped.
    public static func environment(_ base: [String: String]) -> [String: String] {
        var env = base.filter { !$0.key.lowercased().hasSuffix("_proxy") }
        env["LC_ALL"] = "C"
        return env
    }

    public static func parse(host: String, output: String, exitCode: Int32, viaProxy: Bool) -> HostResult {
        let parts = output.split(separator: " ")
        let code = parts.first.flatMap { Int($0) } ?? 0
        let seconds = parts.count > 1 ? Double(parts[1]) ?? 0 : 0
        return HostResult(host: host, httpCode: code, ms: Int((seconds * 1000).rounded()), exitCode: exitCode, viaProxy: viaProxy)
    }
}
