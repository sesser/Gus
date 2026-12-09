import Testing

/// The gate that keeps video tests from running side by side (code review
/// C1 of issue #369; `Support/VideoWork.swift`).
@Suite("Video work gate")
struct VideoWorkTests {
    /// A test with the trait holds the shared gate while it runs.
    @Test(.videoWork) func aVideoTestHoldsTheGate() async {
        #expect(await VideoWorkGate.shared.isBusy)
    }

    /// A second comer waits, suspended, until the first leaves, then gets
    /// the gate; the gate is free after both. A gate of its own, so no
    /// running video test is involved.
    @Test func aSecondComerWaitsForTheFirst() async {
        let gate = VideoWorkGate()
        await gate.enter()
        let second = Task {
            await gate.enter()
            await gate.leave()
        }
        // The second task queues itself; this ends once it has.
        while await gate.waiters == 0 { await Task.yield() }
        #expect(await gate.isBusy)
        await gate.leave()
        await second.value
        #expect(await !gate.isBusy)
        #expect(await gate.waiters == 0)
    }
}
