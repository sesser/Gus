#if DEBUG_SCRIPT
import Foundation

/// The checking half of `--debug-script` (issue #403): splitting a script
/// into commands, `await <condition>` with a time limit, `expect <query> …
/// <value>`, and the failures that end a scripted run at once with a
/// non-zero exit status. The apps name the conditions and queries and read
/// them from their own state (`DebugScriptChecks` in PhotoUI, filled by
/// PhotoApp's `DebugCheckCommands` and the importer's script); this part has
/// no AppKit, so PhotoCoreTests covers it.
///
///     await <condition> [<argument>…] [<seconds>]   (default 30 s)
///     expect <query> [<argument>…] <value>
///
/// Each condition and query takes a fixed number of one-word arguments; the
/// rest of an `expect` is the expected value, so it may hold spaces
/// (`expect undo Set Rating`). A value compares as a number when both sides
/// read as one (`0.5` matches `0.50`), otherwise as exact text.
public enum DebugScriptCheck {
    /// How long `await` waits when the script gives no time.
    public static let defaultTimeout: Duration = .seconds(30)
    /// The longest time limit an `await` takes, in seconds: a day.
    public static let longestTimeout: Double = 86_400
    /// How often `await` reads its condition again. Most conditions read
    /// state that isn't observed (the write chain, AppKit views), so it polls.
    public static let pollInterval: Duration = .milliseconds(20)

    /// The commands of a script: split at ";", trimmed of spaces and line
    /// breaks (so a long script can break its lines after a ";"), empty ones
    /// dropped.
    public static func commands(in script: String) -> [String] {
        script.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    public struct Await: Equatable, Sendable {
        public var condition: String
        public var arguments: [String]
        public var timeout: Duration
    }

    public struct Expect: Equatable, Sendable {
        public var query: String
        public var arguments: [String]
        public var expected: String
    }

    /// Reads the words after `await`. `argumentCounts` holds each known
    /// condition and how many arguments it takes.
    public static func parseAwait(_ words: [String], argumentCounts: [String: Int]) throws(Failure) -> Await {
        guard let condition = words.first else {
            throw .usage("await needs a condition: " + known(argumentCounts))
        }
        guard let count = argumentCounts[condition] else {
            throw .usage("await: unknown condition '\(condition)'; known: " + known(argumentCounts))
        }
        let rest = Array(words.dropFirst())
        guard rest.count >= count else {
            throw .usage("await \(condition) takes \(count) argument\(count == 1 ? "" : "s") before the time limit")
        }
        let extra = rest.dropFirst(count)
        var timeout = defaultTimeout
        if let word = extra.first {
            // A day at most: far beyond any wait, and far inside what a Duration's milliseconds hold.
            guard extra.count == 1, let seconds = Double(word), seconds.isFinite, seconds > 0,
                  seconds <= longestTimeout else {
                throw .usage("await \(condition): '\(extra.joined(separator: " "))' is not a time limit"
                             + " in seconds (more than 0, at most \(Int(longestTimeout)))")
            }
            timeout = .milliseconds(Int64((seconds * 1000).rounded()))
        }
        return Await(condition: condition, arguments: Array(rest.prefix(count)), timeout: timeout)
    }

    /// Reads the words after `expect`. `argumentCounts` holds each known
    /// query and how many arguments it takes before the expected value.
    public static func parseExpect(_ words: [String], argumentCounts: [String: Int]) throws(Failure) -> Expect {
        guard let query = words.first else {
            throw .usage("expect needs a query: " + known(argumentCounts))
        }
        guard let count = argumentCounts[query] else {
            throw .usage("expect: unknown query '\(query)'; known: " + known(argumentCounts))
        }
        let rest = Array(words.dropFirst())
        guard rest.count > count else {
            throw .usage("expect \(query) takes \(count) argument\(count == 1 ? "" : "s"), then the expected value")
        }
        return Expect(query: query, arguments: Array(rest.prefix(count)),
                      expected: rest.dropFirst(count).joined(separator: " "))
    }

    /// Whether `actual` is what was expected: numerically when both read as
    /// finite numbers (within a millionth of the expected value, or of 1 for
    /// values below 1), otherwise as exact text.
    public static func matches(expected: String, actual: String) -> Bool {
        if let wanted = Double(expected), let found = Double(actual), wanted.isFinite, found.isFinite {
            return abs(wanted - found) <= 1e-6 * max(1, abs(wanted))
        }
        return expected == actual
    }

    /// Waits until `condition` holds, reading it every `pollInterval`, at most
    /// `timeout`. Reads it once more at the time limit; true when it held.
    /// Returns what it reads then when the task is cancelled.
    @MainActor
    public static func wait(timeout: Duration, pollInterval: Duration = pollInterval,
                            until condition: () -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if condition() { return true }
            if Task.isCancelled || clock.now >= deadline { return false }
            let remaining = clock.now.duration(to: deadline)
            try? await clock.sleep(for: min(pollInterval, max(remaining, .zero)))
        }
    }

    /// Why a scripted run ended early. Each ends the run at once: what a
    /// failed check would leave behind (a wrong selection, a render not
    /// done) makes later checks meaningless.
    public enum Failure: Error, Equatable, Sendable {
        /// An `expect` found another value.
        case expectation(check: String, expected: String, actual: String)
        /// An `await` condition was not true within its time limit.
        case timedOut(condition: String, timeout: Duration)
        /// The script names a command neither app knows.
        case unknownCommand(String)
        /// A command's words don't fit it (an unknown condition or query, a
        /// missing argument, a photo that isn't there).
        case usage(String)

        /// The process's exit status: 1 for a failed expectation, 2 for a
        /// condition that didn't come true, 64 (`EX_USAGE`) for a script
        /// that can't run.
        public var exitStatus: Int32 {
            switch self {
            case .expectation: 1
            case .timedOut: 2
            case .unknownCommand, .usage: EX_USAGE
            }
        }

        /// One line for standard error.
        public var message: String { "debug-script: FAILED " + detail }

        /// What failed, without the `FAILED` prefix.
        public var detail: String {
            switch self {
            case .expectation(let check, let expected, let actual):
                "expect \(check): expected '\(expected)', actual '\(actual)'"
            case .timedOut(let condition, let timeout):
                "await \(condition): not true after \(DebugScriptCheck.seconds(timeout)) s"
            case .unknownCommand(let verb):
                "unknown command '\(verb)'"
            case .usage(let detail):
                detail
            }
        }

        /// A query's usage failure, in the words of the command that read
        /// it (`expect adjust: unknown adjustment 'x'`); other failures name
        /// their command already.
        public func within(_ command: String) -> Failure {
            guard case .usage(let detail) = self else { return self }
            return .usage("\(command): \(detail)")
        }
    }

    /// What `print <query> [<argument>]` shows: the value as `expect` reads
    /// it, or what kept it from reading one. `print` never ends the run (it
    /// has always gone on after a line), so its line never says `FAILED`.
    public static func printLine(_ words: [String], reading value: Result<String, Failure>) -> String {
        let command = words.joined(separator: " ")
        return switch value {
        case .success(let value): "debug-script: \(command) = \(value)"
        case .failure(let failure): "debug-script: print \(command): \(failure.detail)"
        }
    }

    private static func known(_ counts: [String: Int]) -> String {
        counts.keys.sorted().joined(separator: ", ")
    }

    static func seconds(_ duration: Duration) -> String {
        let value = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        return value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}
#endif
