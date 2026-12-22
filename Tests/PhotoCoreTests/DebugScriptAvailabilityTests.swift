import Foundation
import Testing
@testable import PhotoCore

@Suite("Debug script availability")
struct DebugScriptAvailabilityTests {
    static func options(_ arguments: String...) -> LaunchOptions {
        LaunchOptions(arguments: ["/path/to/executable"] + arguments)
    }

    @Test("A release build refuses --debug-script (issue #402)",
          arguments: [["--debug-script", "quit"],
                      ["--library-root", "/tmp/lib", "--debug-script", "quit"],
                      ["--debug-script", "quit", "--library-root", "/tmp/lib"],
                      // No value after it: still asked for.
                      ["--debug-script"],
                      ["--debug-script", ""]])
    func releaseRefuses(_ arguments: [String]) {
        let options = LaunchOptions(arguments: ["exe"] + arguments)
        #expect(DebugScriptAvailability.refusal(options: options, isBuiltIn: false)
            == DebugScriptAvailability.refusalMessage)
    }

    @Test("Without the switch a release build launches")
    func releaseWithoutTheSwitch() {
        for options in [Self.options(), Self.options("--library-root", "/tmp/lib"),
                        Self.options("--benchmark-scroll", "/tmp/report.json")] {
            #expect(DebugScriptAvailability.refusal(options: options, isBuiltIn: false) == nil)
        }
    }

    @Test("A development build runs the script")
    func developmentAllows() {
        #expect(DebugScriptAvailability.refusal(options: Self.options("--debug-script", "quit"), isBuiltIn: true) == nil)
    }

    @Test("A plain swift build or swift test has the commands")
    func testBuildHasTheCommands() {
        #expect(DebugScriptAvailability.isBuiltIn)
    }

    @Test("The refusal is one line, exit 64, and not mistakable for a script's output")
    func refusalShape() {
        #expect(DebugScriptAvailability.exitStatus == 64)
        #expect(!DebugScriptAvailability.refusalMessage.contains("\n"))
        // Scripts/package-release.sh takes this prefix to mean the commands are in.
        #expect(!DebugScriptAvailability.refusalMessage.contains("debug-script: "))
    }
}

/// What a release bundle is built from: the sources with every
/// `#if DEBUG_SCRIPT` block taken out. Nothing here compiles the release
/// configuration; it keeps a new script file or fake from shipping unguarded.
@Suite("Release bundle boundary")
struct ReleaseBundleBoundaryTests {
    static let condition = "DEBUG_SCRIPT"

    /// `source` as a build without `DEBUG_SCRIPT` sees it. Other conditions
    /// are left in, with both their branches.
    static func released(_ source: String) -> String {
        // One entry per open #if: whether it tests the condition, and whether
        // the line is in its #else branch.
        var open: [(isScript: Bool, inElse: Bool)] = []
        var kept: [Substring] = []
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let words = line.split(separator: " ")
            switch words.first {
            case "#if": open.append((words.dropFirst().joined(separator: " ") == condition, false))
            case "#else" where !open.isEmpty: open[open.count - 1].inElse = true
            case "#endif" where !open.isEmpty: open.removeLast()
            default:
                if !open.contains(where: { $0.isScript && !$0.inElse }) { kept.append(line) }
            }
        }
        return kept.joined(separator: "\n")
    }

    static func code(_ source: String) -> [String] {
        released(source).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") }
    }

    static func source(_ path: String) throws -> String {
        try String(contentsOf: RepositoryFiles.url(path), encoding: .utf8)
    }

    /// The Swift files of the targets the two apps are built from.
    static var appSources: [String] {
        ["PhotoCore", "PhotoUI", "PhotoApp", "PhotoImporter"]
            .flatMap { RepositoryFiles.files(under: "Sources/" + $0) }
            .filter { $0.hasSuffix(".swift") }
    }

    /// The files that exist for the debug script alone, by how they are named.
    static func isScriptFile(_ path: String) -> Bool {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return (path.hasPrefix("Sources/PhotoApp/") && name.hasPrefix("Debug"))
            || name.hasSuffix("DebugCommands.swift")
            // ActivityAnchorProbe is the app's own: it places the Activity popover.
            || (name.hasSuffix("Probe.swift") && name != "ActivityAnchorProbe.swift")
            || ["ActivityBadgeSheet.swift", "DebugScriptCheck.swift", "DebugScriptChecks.swift",
                "InspectorSegmentedWidth.swift", "SimulatedWriteFailures.swift", "WindowSnapshot.swift"].contains(name)
    }

    @Test func theFilterReadsTheCondition() {
        let source = """
            a
            #if DEBUG_SCRIPT
            b
            #if os(macOS)
            c
            #endif
            #else
            d
            #endif
            #if os(macOS)
            e
            #endif
            """
        #expect(Self.released(source) == "a\nd\ne")
    }

    @Test("Every debug-script file is compiled out whole")
    func scriptFilesAreGuarded() throws {
        let files = Self.appSources.filter(Self.isScriptFile)
        // The pattern still finds them (34 when this was written).
        #expect(files.count >= 34)
        for path in files {
            #expect(Self.code(try Self.source(path)).isEmpty,
                    "\(path) is for the debug script: wrap the whole file in #if \(Self.condition)")
        }
    }

    @Test("A release build imports no fakes and prints no script output")
    func shippedCodeHasNoFakesOrScriptOutput() throws {
        for path in Self.appSources {
            for line in Self.code(try Self.source(path)) {
                #expect(!line.contains("import PhotoFixtures"), "\(path)")
                // Scripts/package-release.sh would refuse the bundle for it.
                #expect(!line.contains("\"debug-script: "), "\(path): \(line)")
            }
        }
    }

    @Test("Both apps refuse before anything else starts")
    func entryPointsRefuse() throws {
        // The first mention of each is its call in `main`. The library app must refuse
        // before the guard and before the library is locked, opened and migrated; the
        // importer has no library, so building its app is the first thing it does.
        for (path, starts) in [("Sources/PhotoApp/AppLauncher.swift",
                                ["LibraryLaunchGuard.current", "prepareLibrary(options:", "PhotoApplication.main()"]),
                               ("Sources/PhotoImporter/ImporterApplication.swift", ["ImporterApplication.main()"])] {
            let code = Self.code(try Self.source(path)).joined(separator: "\n")
            let refusal = try #require(code.range(of: "DebugScriptAvailability.refuseLaunchIfNeeded"), "\(path)")
            for start in starts {
                let launch = try #require(code.range(of: start), "\(path): \(start)")
                #expect(refusal.upperBound < launch.lowerBound, "\(path): the refusal comes after \(start)")
            }
        }
    }

    @Test("Packaging looks for the refusal this build prints, and the release workflow asks for it")
    func releaseScriptsAgree() throws {
        let package = try Self.source("Scripts/package-release.sh")
        #expect(package.contains("'\(DebugScriptAvailability.refusalMessage)'"))
        #expect(try Self.source(".github/workflows/release.yml").contains("RELEASE_BUNDLE: \"1\""))
    }
}
