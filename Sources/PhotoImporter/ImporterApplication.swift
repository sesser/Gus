import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// The importer's entry point: a release bundle refuses `--debug-script`
/// before the SwiftUI app exists (issue #402), so no window is shown.
@main
enum ImporterLauncher {
    @MainActor static func main() {
        DebugScriptAvailability.refuseLaunchIfNeeded()
        ImporterApplication.main()
    }
}

/// The import window as an app of its own: copies from cards and folders into
/// folders, with no library. The library app can import the copies later.
/// The window, its model and the copying are the library app's, from PhotoUI
/// and PhotoCore, so the two cannot drift apart.
struct ImporterApplication: App {
    @NSApplicationDelegateAdaptor(ImporterDelegate.self) private var appDelegate
    @State private var model = ImporterApplication.makeModel()

    var body: some Scene {
        Window(AppBranding.importerDisplayName, id: "import") {
            ImportWindow(model: model)
                .onAppear {
                    ImporterDelegate.model = model
                    model.followCards()
#if DEBUG_SCRIPT
                    ImporterDebugScript.startIfRequested(model: model)
#endif
                }
        }
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
            ImportCommands(includesLibraryItems: false)
            // About ‹name› in the app menu, in place of the system's panel; the Help menu's
            // items (‹name› Help, About) are in `HelpCommands`, and its search field stays.
            AboutCommands(appName: AppBranding.importerDisplayName)
            HelpCommands(appName: AppBranding.importerDisplayName)
        }

        // The window's title and header name this app; its dedication and
        // free-software statement name the project (the default).
        AboutScenes(appName: AppBranding.importerDisplayName)
    }

    /// No catalog: presets and remembered options live in this app's preferences.
    @MainActor
    static func makeModel() -> CardImportModel {
        CardImportModel(metadataReader: MetadataReaders.makeDefault(), presets: DefaultsMetadataPresetStore())
    }
}

final class ImporterDelegate: NSObject, NSApplicationDelegate {
    @MainActor static weak var model: CardImportModel?

    /// ⌘Q while a copy runs asks first (closing the window asks too, in
    /// `ImportWindow`).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model, !QuitGuard.allowsQuit, model.isImporting else { return .terminateNow }
        // Cancelled now and asked again after Stop and Quit: with
        // .terminateLater the app waits in a run loop mode in which the
        // alert's task never runs.
        Task { @MainActor in
            if await model.confirmQuit(.quit) { NSApp.terminate(nil) }
        }
        return .terminateCancel
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run as a bare executable (swift run) rather than an app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

#if DEBUG_SCRIPT
/// `--debug-script "<commands>"` for the importer, separated by ";":
///
///     wait <seconds>    snapshot <file.png>    helpmenu (the Help menu and its items)    quit
///     import …          (the library app's import commands, see ImportDebugCommands)
///     about …           (the About window and its license windows, see AboutDebugCommands)
///     await import|file <path> [<seconds>]   (a copy has finished; a file is there)
///     expect file <path> yes|no | files <folder> <n>   (see DebugScriptChecks)
///     print file <path> | files <folder>                (the values `expect` reads; never fails the run)
///
/// A failed `expect`, an `await` that times out and an unknown command end the
/// run at once, as in the library app (`DebugScriptCheck.Failure`).
@MainActor
enum ImporterDebugScript {
    private static var started = false
    private static var checks: DebugScriptChecks?

    static func startIfRequested(model: CardImportModel) {
        guard let script = LaunchOptions.current.debugScript, !started else { return }
        started = true
        setvbuf(stdout, nil, _IOLBF, 0)
        let commands = DebugScriptCheck.commands(in: script)
        checks = DebugScriptChecks(conditions: ["import": .when { !model.isImporting && !model.isCheckingBackup }], queries: [:])
        Task {
            try? await Task.sleep(for: .seconds(1))
            for command in commands {
                await run(command, model: model)
            }
        }
    }

    private static var window: NSWindow? {
        // The import window, not the About window or a license window.
        NSApp.windows.first { $0.isVisible && $0.contentView != nil && $0.className.contains("Window")
            && !AboutWindowRegistry.owns($0) }
    }

    private static func run(_ command: String, model: CardImportModel) async {
        let parts = command.split(separator: " ").map(String.init)
        guard let verb = parts.first else { return }
        let rest = Array(parts.dropFirst())
        switch verb {
        case "wait":
            try? await Task.sleep(for: .seconds(Double(rest.first ?? "1") ?? 1))
        case "await", "expect":
            await DebugScriptChecks.run(checks, verb, rest)
        case "print":
            print(checks?.printLine(rest) ?? "debug-script: nothing to print for \(rest.first ?? "")")
        case "snapshot":
            if let window, let path = rest.first {
                WindowSnapshot.write(window, to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
            }
        case "import":
            if !(await ImportDebugCommands.run(rest, model: model, window: window)) {
                print("debug-script: unknown import command")
            }
        case "helpmenu":
            HelpMenuProbe.print()
        case "about":
            await AboutDebugCommands.run(rest, appName: AppBranding.importerDisplayName)
        case "quit":
            // An open sheet would keep the app from quitting.
            model.showsImportSummary = false
            try? await Task.sleep(for: .milliseconds(600))
            QuitGuard.allowsQuit = true
            NSApp.terminate(nil)
        default:
            DebugScriptChecks.fail(.unknownCommand(verb))
        }
    }
}
#endif
