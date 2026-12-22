import Testing
@testable import RedCubeCore

@Suite struct CurlCheckTests {
    @Test func argumentsWithoutProxy() {
        #expect(CurlCheck.arguments(url: "https://ya.ru", proxy: nil) == [
            "-q", "-s", "-o", "/dev/null", "-L", "--connect-timeout", "10", "--max-time", "10",
            "-w", "%{http_code} %{time_total} %{errormsg}", "https://ya.ru",
        ])
    }

    @Test func argumentsWithProxy() {
        #expect(CurlCheck.arguments(url: "https://ya.ru", proxy: "socks5h://127.0.0.1:1080") == [
            "-q", "-s", "-o", "/dev/null", "-L", "--connect-timeout", "10", "--max-time", "10",
            "--proxy", "socks5h://127.0.0.1:1080",
            "-w", "%{http_code} %{time_total} %{errormsg}", "https://ya.ru",
        ])
    }

    @Test func environmentDropsProxyVariables() {
        let env = CurlCheck.environment(["HTTPS_PROXY": "x", "all_proxy": "y", "No_Proxy": "z", "PATH": "/bin"])
        #expect(env == ["PATH": "/bin", "LC_ALL": "C"])
    }

    @Test func parsesCodeAndTime() {
        let r = CurlCheck.parse(host: "h", output: "200 0.1204", exitCode: 0, viaProxy: false)
        #expect(r.httpCode == 200)
        #expect(r.ms == 120)
        #expect(r.exitCode == 0)
        #expect(r.host == "h")
    }

    @Test(arguments: [
        ("(3)", FailureReason.noConnection), ("(4)", .noConnection), ("(5)", .noConnection), ("(6)", .noConnection),
        ("(1)", .proxy), ("(2)", .proxy), ("", .proxy),
    ])
    func workingProxyIsNotBlamedForDeadTarget(reply: String, expected: FailureReason) {
        let output = "000 0.0012 cannot complete SOCKS5 connection to git.example.com. \(reply)"
        let r = CurlCheck.parse(host: "h", output: output, exitCode: 97, viaProxy: true)
        #expect(r.ms == 1)
        #expect(Evaluation.url(r, slowMs: 1500).reason == expected)
    }

    @Test func emptyOutputMeansNoCode() {
        let r = CurlCheck.parse(host: "h", output: "", exitCode: 6, viaProxy: true)
        #expect(r.httpCode == 0)
        #expect(r.exitCode == 6)
        #expect(r.viaProxy)
    }
}
