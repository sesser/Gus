import Testing

/// Runs the tests that encode or decode video one at a time, across suites
/// (issue #369, code review C1). Run side by side, the video suites'
/// writers, exports and frame reads made VideoToolbox fail at random, about
/// one run in ten: a writer with no pixel buffer pool, a frame read that gave
/// nothing, AVFoundation -11800 and -12902. The cause is the load (hardware
/// encoder and decoder sessions), not any one test, so the cure is one gate
/// that every such test case passes, whichever suite it is in.
///
/// Apply `.videoWork` to a suite (it reaches every test in it) or to a test.
/// The gate is an actor whose waiters are suspended, never blocked: Swift
/// Testing runs tests on the cooperative pool (three threads on CI), and a
/// lock that blocked a thread would stop the rest of the run. Other suites
/// keep running in parallel. Each test's own work still goes through
/// `Deadline` as before.
struct VideoWorkTrait: TestTrait, SuiteTrait, TestScoping {
    var isRecursive: Bool { true }

    /// One gate per test case: a suite or a test function's set of cases
    /// takes none of its own, or its cases would wait for it.
    func scopeProvider(for test: Test, testCase: Test.Case?) -> VideoWorkTrait? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        await VideoWorkGate.shared.enter()
        do {
            try await function()
        } catch {
            await VideoWorkGate.shared.leave()
            throw error
        }
        await VideoWorkGate.shared.leave()
    }
}

extension Trait where Self == VideoWorkTrait {
    /// The test (or every test of the suite) does video work: one at a time.
    static var videoWork: VideoWorkTrait { VideoWorkTrait() }
}

/// A first-come, first-served gate for one test case at a time. `leave`
/// hands the gate straight to the next waiter, so no test overtakes one
/// that was already waiting.
actor VideoWorkGate {
    static let shared = VideoWorkGate()

    private var isTaken = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        guard isTaken else {
            isTaken = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// For `VideoWorkTests`: whether a test case holds the gate, and how
    /// many wait for it.
    var isBusy: Bool { isTaken }
    var waiters: Int { waiting.count }

    func leave() {
        if waiting.isEmpty {
            isTaken = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}
