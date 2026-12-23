import Foundation
import Testing
@testable import PhotoCore

/// The debug script's `await` and `expect` (issue #403): how a command is
/// read, how values compare, how a wait ends, and what a failure prints and
/// exits with. Deterministic: the waits below either hold at a given read
/// (counted, not timed) or never hold, so only their duration varies.
///
/// A wait's time limit only decides a wait that fails, so a test that expects
/// one to hold sets a limit no stalled run reaches (issue #410: on CI nearly
/// every test starts at once and the first minutes pass without any finishing,
/// so a 1 ms sleep came back after the 30 s limit). The suite's own limit, which
/// cancels the wait (it then reads once more and returns), ends a wait that
/// never holds.
@MainActor
@Suite("Debug script checks", .timeLimit(.minutes(10)))
struct DebugScriptCheckTests {
    private let conditions = ["grid": 0, "file": 1]
    private let queries = ["items": 0, "rating": 1, "undo": 0]

    @Test("A script splits into trimmed commands, line breaks after a ; included, empty ones dropped")
    func commandsAreSplitAndTrimmed() {
        #expect(DebugScriptCheck.commands(in: " await grid ;expect items 3;; quit ") == ["await grid", "expect items 3", "quit"])
        #expect(DebugScriptCheck.commands(in: " ; ").isEmpty)
        // A long script breaks its lines after a ";".
        #expect(DebugScriptCheck.commands(in: "await grid;\n    key 3;\n\tquit\n") == ["await grid", "key 3", "quit"])
    }

    @Test("await reads its condition, arguments and an optional time limit")
    func awaitParses() throws {
        let plain = try DebugScriptCheck.parseAwait(["grid"], argumentCounts: conditions)
        #expect(plain == .init(condition: "grid", arguments: [], timeout: DebugScriptCheck.defaultTimeout))
        let timed = try DebugScriptCheck.parseAwait(["grid", "2.5"], argumentCounts: conditions)
        #expect(timed.timeout == .milliseconds(2500))
        // The argument comes first, so a file named like a number is still a file.
        let file = try DebugScriptCheck.parseAwait(["file", "12", "5"], argumentCounts: conditions)
        #expect(file == .init(condition: "file", arguments: ["12"], timeout: .seconds(5)))
        let day = try DebugScriptCheck.parseAwait(["grid", "86400"], argumentCounts: conditions)
        #expect(day.timeout == .seconds(86_400))
    }

    @Test("await refuses an unknown condition, a missing argument and a time limit that isn't one",
          arguments: [[], ["nope"], ["file"], ["grid", "soon"], ["grid", "0"], ["grid", "-1"], ["grid", "1", "2"],
                      // Over a day; 1e16 s and more trapped converting to milliseconds (code review L2-C5).
                      ["grid", "86400.5"], ["grid", "1e16"], ["grid", "1e300"], ["grid", "inf"], ["grid", "nan"]])
    func awaitRefuses(_ words: [String]) {
        #expect(throws: DebugScriptCheck.Failure.self) {
            try DebugScriptCheck.parseAwait(words, argumentCounts: conditions)
        }
        do {
            _ = try DebugScriptCheck.parseAwait(words, argumentCounts: conditions)
        } catch {
            #expect(error.exitStatus == EX_USAGE)
        }
    }

    @Test("expect reads its query and arguments; the rest is the value, spaces kept")
    func expectParses() throws {
        #expect(try DebugScriptCheck.parseExpect(["items", "3"], argumentCounts: queries)
            == .init(query: "items", arguments: [], expected: "3"))
        #expect(try DebugScriptCheck.parseExpect(["rating", "IMG_00001", "4"], argumentCounts: queries)
            == .init(query: "rating", arguments: ["IMG_00001"], expected: "4"))
        #expect(try DebugScriptCheck.parseExpect(["undo", "Set", "Color", "Label"], argumentCounts: queries).expected
            == "Set Color Label")
    }

    @Test("expect refuses an unknown query and a missing value",
          arguments: [[], ["nope", "1"], ["items"], ["rating", "IMG_00001"]])
    func expectRefuses(_ words: [String]) {
        #expect(throws: DebugScriptCheck.Failure.self) {
            try DebugScriptCheck.parseExpect(words, argumentCounts: queries)
        }
    }

    @Test("Numbers compare as numbers, everything else as exact text")
    func comparison() {
        #expect(DebugScriptCheck.matches(expected: "0.5", actual: "0.50"))
        #expect(DebugScriptCheck.matches(expected: "0", actual: "-0.0"))
        #expect(DebugScriptCheck.matches(expected: "3", actual: "3.0000001"))
        #expect(!DebugScriptCheck.matches(expected: "3", actual: "3.01"))
        #expect(!DebugScriptCheck.matches(expected: "0.5", actual: "0"))
        #expect(DebugScriptCheck.matches(expected: "Set Rating", actual: "Set Rating"))
        #expect(!DebugScriptCheck.matches(expected: "Set Rating", actual: "set rating"))
        #expect(!DebugScriptCheck.matches(expected: "yes", actual: "no"))
        #expect(!DebugScriptCheck.matches(expected: "1", actual: "one"))
    }

    @Test("A condition that holds at once returns without waiting")
    func holdsAtOnce() async {
        var reads = 0
        let held = await DebugScriptCheck.wait(timeout: .seconds(30)) { reads += 1; return true }
        #expect(held)
        #expect(reads == 1)
    }

    @Test("A condition that comes true on a later read ends the wait then")
    func comesTrueLater() async {
        var reads = 0
        // The limit is never reached when the test passes: the fourth read holds, however late it comes.
        let held = await DebugScriptCheck.wait(timeout: .seconds(3600), pollInterval: .milliseconds(1)) {
            reads += 1
            return reads == 4
        }
        #expect(held)
        #expect(reads == 4)
    }

    @Test("A condition that never holds ends at its time limit, read again at the limit")
    func neverHolds() async {
        var reads = 0
        let clock = ContinuousClock()
        let start = clock.now
        let held = await DebugScriptCheck.wait(timeout: .milliseconds(100), pollInterval: .milliseconds(10)) {
            reads += 1
            return false
        }
        #expect(!held)
        #expect(clock.now - start >= .milliseconds(100))
        #expect(reads >= 2)
    }

    @Test("Failures name what failed and exit non-zero, each with its own status")
    func failureMessages() {
        let expectation = DebugScriptCheck.Failure.expectation(check: "rating IMG_00001", expected: "3", actual: "0")
        #expect(expectation.message == "debug-script: FAILED expect rating IMG_00001: expected '3', actual '0'")
        #expect(expectation.exitStatus == 1)
        let timeout = DebugScriptCheck.Failure.timedOut(condition: "loupe", timeout: .seconds(30))
        #expect(timeout.message == "debug-script: FAILED await loupe: not true after 30 s")
        #expect(timeout.exitStatus == 2)
        #expect(DebugScriptCheck.Failure.timedOut(condition: "grid", timeout: .milliseconds(2500)).message
            == "debug-script: FAILED await grid: not true after 2.5 s")
        let unknown = DebugScriptCheck.Failure.unknownCommand("wiat")
        #expect(unknown.message == "debug-script: FAILED unknown command 'wiat'")
        #expect(unknown.exitStatus == EX_USAGE)
        // A query's usage failure takes the command's words; the others keep their own.
        let missing = DebugScriptCheck.Failure.usage("no photo 'IMG_99' in the list of 6")
        #expect(missing.within("expect rating IMG_99").message
            == "debug-script: FAILED expect rating IMG_99: no photo 'IMG_99' in the list of 6")
        #expect(missing.within("expect rating IMG_99").exitStatus == EX_USAGE)
        #expect(expectation.within("expect rating IMG_00001") == expectation)
    }

    @Test("print shows the value expect reads, or what kept it from reading one, never a FAILED line (QA L2-Q2)")
    func printLines() {
        #expect(DebugScriptCheck.printLine(["rating", "IMG_00001"], reading: .success("3"))
            == "debug-script: rating IMG_00001 = 3")
        let missing = DebugScriptCheck.printLine(["rating", "IMG_99"],
                                                 reading: .failure(.usage("no photo 'IMG_99' in the list of 6")))
        #expect(missing == "debug-script: print rating IMG_99: no photo 'IMG_99' in the list of 6")
        #expect(!missing.contains("FAILED"))
        let unknown = DebugScriptCheck.printLine(["adjust", "bogus"],
                                                 reading: .failure(.usage("unknown adjustment 'bogus'")))
        #expect(unknown == "debug-script: print adjust bogus: unknown adjustment 'bogus'")
    }
}
