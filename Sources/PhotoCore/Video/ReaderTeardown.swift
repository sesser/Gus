import AVFoundation
import Dispatch
import os

/// Cancels `AVAssetReader`s that are left before their end, without letting
/// one that never stops hold up its caller.
///
/// `cancelReading` blocks until Core Media's own read-ahead has stopped. On a
/// starved Mac it has been seen never to return, though no read of ours was
/// running (issue #376): an export that waited for it never ended. So the wait
/// is limited to `grace`; a reader that has not stopped by then is left
/// behind, and logged. Until it stops, or the app quits, that costs its thread
/// and memory, and keeps the source file open.
///
/// The work runs on a Dispatch queue of its own, never on Swift's cooperative
/// pool, which has one thread per core: three readers stuck there stopped
/// every task of a process on a three-core Mac. One queue per teardown, so a
/// stuck one holds up no other.
struct ReaderTeardown: Sendable {
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "video")
    static let queueLabel = "reader.teardown"

    /// The longest wait for the readers, in seconds. Cancelling takes
    /// milliseconds; this only has to be longer than that on a busy Mac.
    var grace: Double = 5
    /// A test replaces it with one that doesn't return in time.
    var cancelReading: @Sendable (AVAssetReader) -> Void = { $0.cancelReading() }

    /// Runs `first` and waits for all of it, then cancels those of `readers`
    /// still reading and waits at most `grace` for that. No read of theirs may
    /// be running or start after this is called (`AVAssetReader.h`).
    func run(_ readers: @escaping @Sendable () -> [AVAssetReader], after first: @escaping @Sendable () -> Void = {}) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            // Taken and resumed by the readers' end or the timer, whichever is first.
            let waiting = OSAllocatedUnfairLock<CheckedContinuation<Void, Never>?>(initialState: continuation)
            let take = { @Sendable in
                waiting.withLock { waiting in
                    defer { waiting = nil }
                    return waiting
                }
            }
            DispatchQueue(label: Self.queueLabel, qos: .userInitiated).async { [self] in
                first()
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + grace) {
                    guard let continuation = take() else { return }
                    // The caller ends as usual, so this line is the only trace of it.
                    Self.log.error("A video or audio reader had not stopped \(grace, format: .fixed(precision: 1)) s after it was cancelled; left behind")
                    continuation.resume()
                }
                for reader in readers() where reader.status == .reading { cancelReading(reader) }
                take()?.resume()
            }
        }
    }
}
