import Dispatch
import Foundation
import Testing

/// Runs a test body that blocks for a long time (synchronous Core Image renders
/// that wait for the GPU, comparisons of millions of values in a debug build) on
/// Dispatch threads outside Swift concurrency's cooperative pool.
///
/// The cooperative pool has one thread per core, three on the CI runners, and
/// Swift Testing runs every test on it in parallel. A test that blocks a pool
/// thread for seconds holds back every other test's continuations; with all
/// three blocked, none runs. `WorkLaneTests.cancellingTheLastWaiterCancelsTheJob`
/// needed its cancellation to arrive within the 10 s its job slept, and on CI it
/// did not while the full-size decode tests blocked the pool (bug #253,
/// docs/features/core-image-split-render/status.md, "CI"); trivial tests took
/// minutes from start to end (#259, docs/features/ci-wall-time-tests/status.md).
///
/// The body stays in the same task, so `#expect` and `#require` report to its
/// test as before; only the threads its nonisolated code runs on change (code
/// isolated to an actor, the main actor included, still runs there).
///
/// A whole suite's tests take the same with the `.offCooperativePool` trait.
func offCooperativePool<T, Failure: Error>(_ body: () async throws(Failure) -> T) async throws(Failure) -> T {
    try await withTaskExecutorPreference(BlockingWorkExecutor.shared, operation: body)
}

/// A task executor on Dispatch threads: a job that blocks occupies one of them,
/// never a cooperative pool thread.
///
/// At most `width` jobs run at once (one per active core, as the pool), so the
/// suites moved here render no more at a time than they did on the pool and
/// need no more memory; the pool is left to every other test. A job only holds
/// its place while it runs: one that suspends gives it up.
final class BlockingWorkExecutor: TaskExecutor {
    static let shared = BlockingWorkExecutor(width: ProcessInfo.processInfo.activeProcessorCount)
    static let label = "tests.blocking-work"

    let width: Int
    private let queue = DispatchQueue(label: label, qos: .userInitiated, attributes: .concurrent)
    private let slots = OperationQueue()

    init(width: Int) {
        self.width = max(1, width)
        slots.underlyingQueue = queue
        slots.maxConcurrentOperationCount = self.width
        slots.qualityOfService = .userInitiated
    }

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let executor = asUnownedTaskExecutor()
        slots.addOperation { job.runSynchronously(on: executor) }
    }
}

/// Runs each test of the suite (each case of a parameterized test) through
/// `offCooperativePool`: for suites whose tests block for seconds in
/// synchronous renders, Vision requests, large comparisons or file scans (#259).
struct OffCooperativePoolTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        try await withTaskExecutorPreference(BlockingWorkExecutor.shared) { try await function() }
    }
}

extension Trait where Self == OffCooperativePoolTrait {
    /// Runs the suite's or test's bodies on `BlockingWorkExecutor`, off the
    /// cooperative pool (#259).
    static var offCooperativePool: Self { Self() }
}
