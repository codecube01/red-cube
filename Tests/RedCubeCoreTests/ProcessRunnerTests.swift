import Foundation
import Testing
@testable import RedCubeCore

private func sh(_ script: String, on runner: ProcessRunner = ProcessRunner(), timeout: Duration = .seconds(10)) async throws -> ProcessResult {
    try await runner.run("/bin/zsh", ["-c", script], env: ["PATH": "/bin:/usr/bin"], timeout: timeout)
}

private func isAlive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

private func waitUntil(_ limit: Duration = .seconds(3), _ condition: () -> Bool) async throws -> Bool {
    let end = ContinuousClock.now + limit
    while ContinuousClock.now < end {
        if condition() { return true }
        try await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

private func tempFile() -> URL { FileManager.default.temporaryDirectory.appending(path: "redcube-\(UUID().uuidString)") }

private func pids(in file: URL) -> [pid_t] {
    ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { pid_t($0) }
}

@Suite struct ProcessRunnerTests {
    let clock = ContinuousClock()

    @Test func capturesOutput() async throws {
        #expect(try await sh("echo hi") == ProcessResult(exitCode: 0, stdout: "hi\n", timedOut: false))
    }

    @Test func reportsExitCode() async throws {
        #expect(try await sh("exit 3").exitCode == 3)
    }

    @Test func missingBinaryThrows() async {
        await #expect(throws: (any Error).self) {
            try await ProcessRunner().run("/nonexistent", [], env: [:], timeout: .seconds(1))
        }
    }

    @Test func timesOut() async throws {
        let start = clock.now
        let r = try await sh("sleep 30", timeout: .milliseconds(300))
        #expect(r.timedOut)
        #expect(clock.now - start < .seconds(2))
    }

    @Test func backgroundChildHoldingStdoutDoesNotBlock() async throws {
        let start = clock.now
        let r = try await sh("sleep 30 & echo a")
        #expect(r.stdout == "a\n")
        #expect(!r.timedOut)
        #expect(clock.now - start < .seconds(2))
    }

    @Test func cancellationKillsWholeTree() async throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let task = Task { try await sh("sleep 30 & echo $! >> \(file.path); echo $$ >> \(file.path); wait") }
        #expect(try await waitUntil { pids(in: file).count == 2 })
        let started = pids(in: file)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await waitUntil { !started.contains(where: isAlive) })
    }

    @Test func killAllStopsRunningProcesses() async throws {
        let runner = ProcessRunner()
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let task = Task { try await sh("echo $$ > \(file.path); sleep 30", on: runner) }
        #expect(try await waitUntil { pids(in: file).count == 1 })
        runner.killAll()
        #expect(try await task.value.exitCode == 128 + SIGKILL)
        #expect(!isAlive(pids(in: file)[0]))
    }

    @Test func largeOutputDoesNotDeadlock() async throws {
        let r = try await sh("head -c 3000000 /dev/zero | tr '\\0' x")
        #expect(r.exitCode == 0)
        #expect(r.stdout.utf8.count == 1 << 20)
    }

    @Test func limitsConcurrency() async throws {
        let runner = ProcessRunner(maxConcurrent: 2)
        let start = clock.now
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 { group.addTask { _ = try await sh("sleep 0.3", on: runner) } }
            try await group.waitForAll()
        }
        #expect(clock.now - start >= .milliseconds(600))
    }

    @Test func cancelledWaiterFreesNothingItDoesNotHold() async throws {
        let runner = ProcessRunner(maxConcurrent: 1)
        let first = Task { try await sh("sleep 0.5; echo first", on: runner) }
        try await Task.sleep(for: .milliseconds(100))
        let waiting = Task { try await sh("echo never", on: runner) }
        try await Task.sleep(for: .milliseconds(50))
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        #expect(try await first.value.stdout == "first\n")
        #expect(try await sh("echo next", on: runner).stdout == "next\n")
    }
}
