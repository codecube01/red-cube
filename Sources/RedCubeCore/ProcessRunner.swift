import Foundation

public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: String, timedOut: Bool) {
        self.exitCode = exitCode; self.stdout = stdout; self.timedOut = timedOut
    }
}

/// Runs child processes in their own process groups, so a timeout or cancellation also stops everything they started.
public final class ProcessRunner: Sendable {
    private static let outputLimit = 1 << 20
    private let slots: Slots
    private let running = Mutexed<[ObjectIdentifier: Child]>([:])

    public init(maxConcurrent: Int = 32) {
        slots = Slots(maxConcurrent)
    }

    /// Throws `CancellationError` when the task is cancelled and `POSIXError` when the process cannot start.
    public func run(_ path: String, _ args: [String], env: [String: String], timeout: Duration) async throws -> ProcessResult {
        try await slots.acquire()
        let child = Child()
        running.with { all in all[ObjectIdentifier(child)] = child }
        let result: Result<ProcessResult, any Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // A thread, not a dispatch queue: it blocks for as long as the process lives.
                Thread.detachNewThread {
                    continuation.resume(returning: Result { try child.execute(path, args, env, timeout, Self.outputLimit) })
                }
            }
        } onCancel: {
            child.kill()
        }
        running.with { all in all[ObjectIdentifier(child)] = nil }
        await slots.release()
        try Task.checkCancellation()
        return try result.get()
    }

    public func killAll() {
        for child in running.with({ all in Array(all.values) }) { child.kill() }
    }
}

private final class Mutexed<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func with<T>(_ body: (inout Value) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

private actor Slots {
    private var free: Int
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []

    init(_ count: Int) { free = count }

    func acquire() async throws {
        try Task.checkCancellation()
        if free > 0 {
            free -= 1
            return
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func release() {
        if waiters.isEmpty { free += 1 } else { waiters.removeFirst().continuation.resume() }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}

private final class Child: Sendable {
    private struct State { var pid: pid_t = 0; var killed = false }
    private let state = Mutexed(State())

    /// Safe at any moment: the pid is forgotten before the process is reaped, so it cannot belong to someone else.
    func kill() {
        state.with {
            $0.killed = true
            if $0.pid > 0 { _ = Darwin.kill(-$0.pid, SIGKILL) }
        }
    }

    func execute(_ path: String, _ args: [String], _ env: [String: String], _ timeout: Duration, _ limit: Int) throws -> ProcessResult {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw Self.error(errno) }
        let (readEnd, writeEnd) = (fds[0], fds[1])
        defer { close(readEnd) }
        _ = fcntl(readEnd, F_SETFL, O_NONBLOCK)

        let queue = kqueue()
        guard queue >= 0 else {
            let code = errno
            close(writeEnd)
            throw Self.error(code)
        }
        defer { close(queue) }

        let pid: pid_t
        do {
            defer { close(writeEnd) }
            pid = try Self.spawn(path, args, env, stdout: writeEnd)
        }

        // The child starts suspended, so its exit cannot be missed before the queue is listening.
        var changes = [
            kevent(ident: UInt(pid), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD), fflags: NOTE_EXIT, data: 0, udata: nil),
            kevent(ident: UInt(readEnd), filter: Int16(EVFILT_READ), flags: UInt16(EV_ADD), fflags: 0, data: 0, udata: nil),
        ]
        kevent(queue, &changes, 2, nil, 0, nil)
        state.with {
            $0.pid = pid
            _ = Darwin.kill(-pid, $0.killed ? SIGKILL : SIGCONT)
        }

        var output = Data()
        var timedOut = false
        var exited = false
        let deadline = ContinuousClock.now + timeout
        while !exited {
            var wait = timespec(tv_sec: 5, tv_nsec: 0)
            if !timedOut {
                let left = max(.zero, deadline - ContinuousClock.now).components
                wait = timespec(tv_sec: Int(left.seconds), tv_nsec: Int(left.attoseconds / 1_000_000_000))
            }
            var event = kevent()
            let count = kevent(queue, nil, 0, &event, 1, &wait)
            if count == 0, !timedOut {
                timedOut = true
                kill()
            } else if count > 0, event.filter == Int16(EVFILT_PROC) {
                exited = true
            } else if count > 0 {
                let closed = Self.drain(readEnd, into: &output, limit)
                if closed {
                    var remove = kevent(ident: UInt(readEnd), filter: Int16(EVFILT_READ), flags: UInt16(EV_DELETE), fflags: 0, data: 0, udata: nil)
                    kevent(queue, &remove, 1, nil, 0, nil)
                }
            }
        }
        // Stop leftovers of the group while the unreaped leader still reserves its id.
        state.with {
            _ = Darwin.kill(-pid, SIGKILL)
            $0.pid = 0
        }
        _ = Self.drain(readEnd, into: &output, limit)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        let signal = status & 0x7f
        return ProcessResult(exitCode: signal == 0 ? (status >> 8) & 0xff : 128 + signal,
                             stdout: String(decoding: output, as: UTF8.self), timedOut: timedOut)
    }

    /// Reads what is available, keeps at most `limit` bytes. Returns true at end of file.
    private static func drain(_ fd: Int32, into output: inout Data, _ limit: Int) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 65536)
        // Bounded, so a writer that never stops cannot hold the loop past its deadline.
        for _ in 0..<64 {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { return n == 0 }
            output.append(contentsOf: buffer.prefix(min(n, limit - output.count)))
        }
        return false
    }

    private static func spawn(_ path: String, _ args: [String], _ env: [String: String], stdout: Int32) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, stdout, 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // The app ignores some signals; children must get the default handling back.
        var signals = sigset_t()
        sigfillset(&signals)
        posix_spawnattr_setsigdefault(&attributes, &signals)
        var mask = sigset_t()
        sigemptyset(&mask)
        posix_spawnattr_setsigmask(&attributes, &mask)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT
            | POSIX_SPAWN_START_SUSPENDED | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

        var argv = ([path] + args).map { strdup($0) } + [nil]
        var envp = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        let code = posix_spawn(&pid, path, &actions, &attributes, &argv, &envp)
        guard code == 0 else { throw error(code) }
        return pid
    }

    private static func error(_ code: Int32) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
}
