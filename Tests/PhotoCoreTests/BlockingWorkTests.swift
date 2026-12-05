import Dispatch
import Foundation
import Testing

/// `offCooperativePool` (Support/BlockingWork.swift): without it working, the
/// suites that use it would block the cooperative pool again and nothing would
/// say so until CI starved (bug #253, docs/features/core-image-split-render/status.md).
@Suite("Blocking test work")
struct BlockingWorkTests {
    @Test("A body run off the cooperative pool runs on the blocking-work queue, in the test's own task")
    func runsOffTheCooperativePool() async throws {
        let label = await offCooperativePool { String(cString: __dispatch_queue_get_label(nil)) }
        #expect(label == BlockingWorkExecutor.label)
        // Across an await inside the body too.
        let afterAwait = await offCooperativePool {
            await Task.yield()
            return String(cString: __dispatch_queue_get_label(nil))
        }
        #expect(afterAwait == BlockingWorkExecutor.label)
        // The same task: the test's task-locals, which `#expect` reports through.
        let test = await offCooperativePool { Test.current?.id }
        #expect(test != nil && test == Test.current?.id)
        // Errors pass through.
        struct Expected: Error {}
        await #expect(throws: Expected.self) { try await offCooperativePool { throw Expected() } }
    }

    @Test("No more than the executor's width of jobs run at once (#259)")
    func widthIsBounded() async {
        let executor = BlockingWorkExecutor(width: 2)
        // `Locked`, not a local `Mutex`: Swift 6.2 rejects capturing one in a task's closure.
        let running = Locked((now: 0, most: 0))
        await withTaskExecutorPreference(executor) {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<8 {
                    group.addTask {
                        running.withLock { $0.now += 1; $0.most = max($0.most, $0.now) }
                        // Blocks its thread, as the suites run here do.
                        usleep(20_000)
                        running.withLock { $0.now -= 1 }
                    }
                }
            }
        }
        #expect(running.withLock { $0.most } <= 2)
        #expect(running.withLock { $0.now } == 0)
    }

    /// The suite trait: every test of a suite marked `.offCooperativePool` runs
    /// its body on the blocking-work queue, in its own task.
    @Suite("Blocking test work: the suite trait", .offCooperativePool)
    struct TraitTests {
        @Test("A test of a marked suite runs on the blocking-work queue")
        func runsOffThePool() async {
            #expect(String(cString: __dispatch_queue_get_label(nil)) == BlockingWorkExecutor.label)
            await Task.yield()
            #expect(String(cString: __dispatch_queue_get_label(nil)) == BlockingWorkExecutor.label)
        }

        @Test("Each case of a parameterized test does too", arguments: [1, 2])
        func eachCase(_ value: Int) {
            #expect(String(cString: __dispatch_queue_get_label(nil)) == BlockingWorkExecutor.label)
            #expect(Test.Case.current != nil)
        }
    }
}
