import Foundation
import Observation
import Synchronization
import Testing

/// Waits until `condition` holds, re-checking it each time an observed
/// property it reads changes. No clock is involved: the test proceeds at the
/// model's own change. A condition that never comes true is ended by the
/// suite's `.timeLimit`: it cancels the test's task, the wait returns at once
/// and records an issue, so the test fails instead of hanging the run.
///
/// `condition` must read at least one property the Observation framework
/// tracks (a stored property of an `@Observable` type that is not
/// `@ObservationIgnored`); otherwise nothing ever wakes the wait. Reading
/// ignored properties beside a tracked one is fine: they are re-read with it.
///
/// The change handler runs as a property is about to change (`willSet`); the
/// condition is checked again once the main actor runs this task, by which
/// time the setter has finished, because every change it observes is made
/// on the main actor.
@MainActor
func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
    while !condition() {
        if Task.isCancelled {
            Issue.record("Cancelled (the time limit?) while waiting for a condition")
            return
        }
        let resume = OneShot()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                resume.set(continuation)
                withObservationTracking {
                    _ = condition()
                } onChange: {
                    resume.fire()
                }
            }
        } onCancel: {
            resume.fire()
        }
    }
}

/// Waits for `start` to call its argument, or for the task's cancellation,
/// whichever comes first, and returns false on cancellation (after recording
/// an issue), so a completion that never comes fails the test at its time
/// limit instead of hanging the run.
@MainActor
func awaitCompletion(_ what: String, _ start: (@escaping @Sendable () -> Void) -> Void) async -> Bool {
    let resume = OneShot()
    await withTaskCancellationHandler {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            resume.set(continuation)
            start { resume.fire() }
        }
    } onCancel: {
        resume.fire()
    }
    guard !Task.isCancelled else {
        Issue.record("Cancelled (the time limit?) while waiting for \(what)")
        return false
    }
    return true
}

/// A continuation resumed at most once, by whichever comes first: the
/// awaited event or the task's cancellation (the suite's time limit).
final class OneShot: Sendable {
    private let state = Mutex<(continuation: CheckedContinuation<Void, Never>?, fired: Bool)>((nil, false))

    func set(_ continuation: CheckedContinuation<Void, Never>) {
        let resumeNow = state.withLock { state -> Bool in
            if state.fired { return true }
            state.continuation = continuation
            return false
        }
        if resumeNow { continuation.resume() }
    }

    func fire() {
        let continuation = state.withLock { state -> CheckedContinuation<Void, Never>? in
            guard !state.fired else { return nil }
            state.fired = true
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume()
    }
}

/// Yields until `condition` holds, for state the Observation framework does
/// not track (so `waitUntil` can't wait on it). No clock: each turn lets the
/// main actor run whatever is queued. A condition that never comes true is
/// ended by the suite's `.timeLimit`, which records an issue.
@MainActor
func pollUntil(_ condition: @MainActor () -> Bool) async {
    while !condition() {
        if Task.isCancelled {
            Issue.record("Cancelled (the time limit?) while polling for a condition")
            return
        }
        await Task.yield()
    }
}

/// Holds one waiter until the test opens it: a write on the chain that
/// awaits it keeps every later write, and anything waiting for the chain,
/// waiting for as long as the test chooses. Open it in a `defer` too, so a
/// failing test never leaves the chain held.
final class Gate: Sendable {
    private let shot = OneShot()

    func wait() async {
        await withCheckedContinuation { shot.set($0) }
    }

    func open() { shot.fire() }
}

/// A signal a test's closure sets on the main actor, for `pollUntil`.
@MainActor
final class Signal {
    var isSet = false
}
