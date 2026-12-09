import Dispatch
import Foundation
import os

/// Bounds a test's wait on AVFoundation work that can hang, so a hang fails
/// the test that hit it, names the operation and prints every thread's stack,
/// instead of holding the whole run until CI's step limit kills it with
/// nothing said (PR #377: three runs on the macOS 26 runner went silent with
/// every video test started and none finished; issue #373, status.md, "CI hang").
enum Deadline {
    /// Long enough for one export or read of a short synthetic clip on a busy
    /// 3-core runner (develop's whole video tests took up to 235 s there,
    /// several exports each, most of it waiting for a thread), short enough
    /// to fail well inside the Test step's 30 minutes.
    static let seconds: Double = 240

    struct Exceeded: Error, CustomStringConvertible {
        let label: String
        let seconds: Double
        var description: String { "\(label) did not finish within \(Int(seconds)) s (stacks on stderr)" }
    }

    /// Runs `body` in a task of its own and waits at most `seconds` for it.
    /// On time, its result; past it, the task is cancelled, `onTimeout` runs
    /// (to cancel a reader, say), every thread's stack goes to stderr (once
    /// per run) and `Exceeded` is thrown. The wait is a continuation resumed
    /// by whichever comes first, so a body that never returns is left behind
    /// rather than waited for; the timer is a Dispatch timer, so it fires
    /// even when every cooperative thread is blocked. Cancelling the caller
    /// cancels the body. `stacks` false skips the stacks (`DeadlineTests`).
    static func run<T: Sendable>(_ label: String, seconds: Double = seconds, stacks: Bool = true,
                                 onTimeout: @escaping @Sendable () -> Void = {},
                                 _ body: @escaping @Sendable () async throws -> T) async throws -> T {
        let running = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
                let once = ResumeOnce(continuation)
                let task = Task {
                    let result: Result<T, any Error>
                    do { result = .success(try await body()) } catch { result = .failure(error) }
                    once.take()?.resume(with: result)
                }
                running.withLock { $0 = task }
                // A cancellation that came before the task was stored.
                if Task.isCancelled { task.cancel() }
                DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                    guard let continuation = once.take() else { return }
                    task.cancel()
                    onTimeout()
                    if stacks { printStacks(label, seconds: seconds) }
                    continuation.resume(throwing: Exceeded(label: label, seconds: seconds))
                }
            }
        } onCancel: {
            running.withLock { $0 }?.cancel()
        }
    }

    /// `work` (synchronous, blocking: an `AVAssetReader` loop) on a Dispatch
    /// thread of its own, never a cooperative pool thread, under `run`'s
    /// deadline. Swift Testing runs tests on the cooperative pool, three
    /// threads on the CI runners: three tests blocked there stop every other
    /// test (`BlockingWork.swift`).
    static func blocking<T: Sendable>(_ label: String, seconds: Double = seconds, stacks: Bool = true,
                                      onTimeout: @escaping @Sendable () -> Void = {},
                                      _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await run(label, seconds: seconds, stacks: stacks, onTimeout: onTimeout) {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue(label: "tests.deadline.blocking", qos: .userInitiated).async {
                    continuation.resume(with: Result { try work() })
                }
            }
        }
    }

    private static let printed = OSAllocatedUnfairLock(initialState: false)

    /// Every thread of this process, by `/usr/bin/sample` (one second), to
    /// stderr: the first deadline only, since one hang usually trips several.
    private static func printStacks(_ label: String, seconds: Double) {
        let first = printed.withLock { printed in
            defer { printed = true }
            return !printed
        }
        let header = "Deadline: \(label) did not finish within \(Int(seconds)) s"
        guard first else {
            FileHandle.standardError.write(Data("\(header); stacks printed at the first deadline\n".utf8))
            return
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "deadline-\(UUID().uuidString).sample.txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let sample = Process()
        sample.executableURL = URL(filePath: "/usr/bin/sample")
        sample.arguments = ["\(ProcessInfo.processInfo.processIdentifier)", "1", "10", "-mayDie", "-file", file.path]
        sample.standardOutput = FileHandle.nullDevice
        sample.standardError = FileHandle.nullDevice
        var report = "\(header). Every thread:\n"
        do {
            try sample.run()
            sample.waitUntilExit()
            report += (try? String(contentsOf: file, encoding: .utf8)) ?? "(sample wrote nothing, status \(sample.terminationStatus))"
        } catch {
            report += "(sample could not run: \(error))"
        }
        FileHandle.standardError.write(Data("\n\(report)\nEnd of stacks\n".utf8))
    }
}

/// A continuation resumed once, by the body or by the timer, whichever
/// takes it first.
private final class ResumeOnce<T: Sendable>: Sendable {
    private let state: OSAllocatedUnfairLock<CheckedContinuation<T, any Error>?>

    init(_ continuation: CheckedContinuation<T, any Error>) {
        state = OSAllocatedUnfairLock(initialState: continuation)
    }

    /// The continuation, the first time only.
    func take() -> CheckedContinuation<T, any Error>? {
        state.withLock { continuation in
            defer { continuation = nil }
            return continuation
        }
    }
}
