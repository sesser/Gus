import Foundation
import Observation
import Synchronization

/// Waits until `condition` holds, re-checking it each time an observed
/// property it reads changes. No clock is involved: the test proceeds at the
/// model's own change, and a condition that never comes true is ended by the
/// suite's `.timeLimit`.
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
        if Task.isCancelled { return }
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

/// A continuation resumed at most once, by whichever comes first: the
/// observed change or the task's cancellation (the suite's time limit).
private final class OneShot: Sendable {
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
