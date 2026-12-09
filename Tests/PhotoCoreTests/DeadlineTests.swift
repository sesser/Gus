import Dispatch
import Foundation
import os
import Testing

/// `Deadline` (Support/Deadline.swift): a wait on work that hangs ends at the
/// deadline with the operation's name, and work that finishes in time is
/// returned as it is.
@Suite("Deadlines on work that can hang")
struct DeadlineTests {
    /// Work blocked on a Dispatch thread past its deadline: the call throws
    /// `Exceeded` naming it, and `onTimeout` runs (it is what lets the work go
    /// here, so the work cannot finish first: no timing involved).
    @Test func blockedWorkEndsAtTheDeadlineWithItsName() async throws {
        let release = DispatchSemaphore(value: 0)
        let timedOut = OSAllocatedUnfairLock(initialState: false)
        do {
            _ = try await Deadline.blocking("the blocked read", seconds: 0.2, stacks: false,
                                            onTimeout: { timedOut.withLock { $0 = true }; release.signal() }) {
                release.wait()
                return 1
            }
            Issue.record("the call returned")
        } catch let error as Deadline.Exceeded {
            #expect(error.label == "the blocked read")
            #expect("\(error)".contains("the blocked read did not finish within"))
        }
        #expect(timedOut.withLock { $0 })
    }

    /// An async body that does not finish (and ignores cancellation) is left
    /// behind: the wait still ends at the deadline. The body is let go after
    /// the check, so nothing is leaked.
    @Test func aBodyThatNeverFinishesIsLeftBehind() async throws {
        let held = OSAllocatedUnfairLock<CheckedContinuation<Void, Never>?>(initialState: nil)
        await #expect(throws: Deadline.Exceeded.self) {
            try await Deadline.run("the stuck export", seconds: 0.2, stacks: false) {
                await withCheckedContinuation { continuation in held.withLock { $0 = continuation } }
            }
        }
        // The body may store its continuation after the deadline; let it go once it has.
        var body: CheckedContinuation<Void, Never>?
        while body == nil {
            body = held.withLock { continuation in
                defer { continuation = nil }
                return continuation
            }
            await Task.yield()
        }
        body?.resume()
    }

    /// Work that finishes gives its value or its error, and nothing else
    /// happens at the deadline.
    @Test func workOnTimeGivesItsResult() async throws {
        let timedOut = OSAllocatedUnfairLock(initialState: false)
        let value = try await Deadline.blocking("a quick read", onTimeout: { timedOut.withLock { $0 = true } }) { 42 }
        #expect(value == 42)
        await #expect(throws: CocoaError.self) {
            try await Deadline.run("a failing export") { throw CocoaError(.fileWriteUnknown) }
        }
        #expect(!timedOut.withLock { $0 })
    }

    /// Cancelling the caller cancels the body, as an export's Stop needs:
    /// the body waits for its own cancellation, so it can only end through it.
    @Test func cancellingTheCallerCancelsTheBody() async throws {
        let started = AsyncStream<Void>.makeStream()
        let caller = Task {
            try await Deadline.run("a cancellable export", stacks: false) {
                started.continuation.yield()
                try await Task.sleep(for: .seconds(3_600))
            }
        }
        var events = started.stream.makeAsyncIterator()
        await events.next()
        caller.cancel()
        await #expect(throws: CancellationError.self) { try await caller.value }
    }
}
