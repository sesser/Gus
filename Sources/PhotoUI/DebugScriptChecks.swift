#if DEBUG_SCRIPT
import Foundation
import PhotoCore

/// `await` and `expect` for both apps' debug scripts (issue #403), on the
/// rules in `DebugScriptCheck`. Each app gives the conditions and queries it
/// can read; `file` and `files` are shared:
///
///     await file <path>       (a file or folder is there)
///     expect file <path> yes|no
///     expect files <folder> <n>   (entries in a folder, hidden ones left out)
///
/// A failed check, an unknown command and a command that can't run end the
/// process at once (`fail`), with one line on standard error. A script with
/// none exits as before: 0 at `quit`.
@MainActor
public struct DebugScriptChecks {
    /// Something `await` can wait for: `make` reads the arguments (and may
    /// start something, such as a wait on the write chain) and returns the
    /// test that is read until it holds.
    public struct Condition {
        public var argumentCount: Int
        public var make: @MainActor (_ arguments: [String]) throws(DebugScriptCheck.Failure) -> @MainActor () -> Bool

        public init(arguments argumentCount: Int = 0,
                    _ make: @escaping @MainActor (_ arguments: [String]) throws(DebugScriptCheck.Failure) -> @MainActor () -> Bool) {
            self.argumentCount = argumentCount
            self.make = make
        }

        /// A condition without arguments.
        public static func when(_ test: @escaping @MainActor () -> Bool) -> Condition {
            Condition { _ in test }
        }
    }

    /// A value `expect` compares and `print` shows, as text.
    public struct Query {
        public var argumentCount: Int
        public var value: @MainActor (_ arguments: [String]) throws(DebugScriptCheck.Failure) -> String

        public init(arguments argumentCount: Int = 0,
                    _ value: @escaping @MainActor (_ arguments: [String]) throws(DebugScriptCheck.Failure) -> String) {
            self.argumentCount = argumentCount
            self.value = value
        }
    }

    public private(set) var conditions: [String: Condition]
    public private(set) var queries: [String: Query]

    /// The app's own conditions and queries, with the shared ones.
    public init(conditions: [String: Condition], queries: [String: Query]) {
        self.conditions = Self.sharedConditions.merging(conditions) { _, own in own }
        self.queries = Self.sharedQueries.merging(queries) { _, own in own }
    }

    /// Runs `await …` or `expect …` with `checks`, and ends the run when
    /// there are none: a script whose checks did nothing must not pass
    /// (code review L2-C4).
    public static func run(_ checks: DebugScriptChecks?, _ verb: String, _ rest: [String]) async {
        guard let checks else { fail(.usage("\(verb): checks are not available in this build")) }
        _ = await checks.run(verb, rest)
    }

    /// Runs `await …` or `expect …`; false for any other command.
    public func run(_ verb: String, _ rest: [String]) async -> Bool {
        do throws(DebugScriptCheck.Failure) {
            switch verb {
            case "await": try await wait(rest)
            case "expect": try check(rest)
            default: return false
            }
        } catch {
            Self.fail(error)
        }
        return true
    }

    /// The value of a query as `print` shows it, or nil when there is no such query.
    public func printLine(_ words: [String]) -> String? {
        guard let name = words.first, let query = queries[name] else { return nil }
        let arguments = Array(words.dropFirst().prefix(query.argumentCount))
        guard arguments.count == query.argumentCount else {
            return "debug-script: print \(name) takes \(query.argumentCount) argument\(query.argumentCount == 1 ? "" : "s")"
        }
        let words = [name] + arguments
        do throws(DebugScriptCheck.Failure) {
            return DebugScriptCheck.printLine(words, reading: .success(try query.value(arguments)))
        } catch {
            return DebugScriptCheck.printLine(words, reading: .failure(error))
        }
    }

    private func wait(_ words: [String]) async throws(DebugScriptCheck.Failure) {
        let request = try DebugScriptCheck.parseAwait(words, argumentCounts: conditions.mapValues(\.argumentCount))
        guard let condition = conditions[request.condition] else { return }
        let test = try condition.make(request.arguments)
        let name = ([request.condition] + request.arguments).joined(separator: " ")
        guard await DebugScriptCheck.wait(timeout: request.timeout, until: test) else {
            throw .timedOut(condition: name, timeout: request.timeout)
        }
    }

    private func check(_ words: [String]) throws(DebugScriptCheck.Failure) {
        let request = try DebugScriptCheck.parseExpect(words, argumentCounts: queries.mapValues(\.argumentCount))
        guard let query = queries[request.query] else { return }
        let command = (["expect", request.query] + request.arguments).joined(separator: " ")
        let actual: String
        do throws(DebugScriptCheck.Failure) {
            actual = try query.value(request.arguments)
        } catch {
            throw error.within(command)
        }
        guard DebugScriptCheck.matches(expected: request.expected, actual: actual) else {
            throw .expectation(check: ([request.query] + request.arguments).joined(separator: " "),
                               expected: request.expected, actual: actual)
        }
        Swift.print("debug-script: ok " + words.joined(separator: " "))
    }

    /// Ends the process with the failure's status and its line on standard
    /// error. `_exit`, not `exit` or `NSApp.terminate`: nothing may ask (a
    /// quit question) or run atexit handlers and C++ destructors of the
    /// renderer's frameworks while their threads still work, which can crash
    /// and turn the status into a signal. The library's lock is a `flock`,
    /// released when the process ends; SQLite's journal keeps the catalog
    /// whole, as after any crash.
    public static func fail(_ failure: DebugScriptCheck.Failure) -> Never {
        fflush(stdout)
        FileHandle.standardError.write(Data((failure.message + "\n").utf8))
        _exit(failure.exitStatus)
    }

    // MARK: Shared

    private static func path(_ word: String) -> String {
        (word as NSString).expandingTildeInPath
    }

    static let sharedConditions: [String: Condition] = [
        "file": Condition(arguments: 1) { arguments in
            let path = path(arguments[0])
            return { FileManager.default.fileExists(atPath: path) }
        },
    ]

    static let sharedQueries: [String: Query] = [
        "file": Query(arguments: 1) { arguments in
            FileManager.default.fileExists(atPath: path(arguments[0])) ? "yes" : "no"
        },
        "files": Query(arguments: 1) { arguments throws(DebugScriptCheck.Failure) in
            let folder = path(arguments[0])
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else {
                throw .usage("no folder at \(folder)")
            }
            return String(names.filter { !$0.hasPrefix(".") }.count)
        },
    ]
}
#endif
