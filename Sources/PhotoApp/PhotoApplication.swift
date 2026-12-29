import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// Started by `AppLauncher` once `LibraryLaunchGuard` allows the launch.
struct PhotoApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var library = LibraryLoader()

    var body: some Scene {
        Window(String(localized: "Library", comment: "The library window, in the Window menu; also a sidebar section"), id: "library") {
            Group {
                switch library.state {
                case .ready(let model):
                    MainView(model: model)
                        .onAppear {
                            ScrollBenchmark.startIfRequested(model: model)
#if DEBUG_SCRIPT
                            DebugScript.startIfRequested(model: model)
#endif
                        }
                case .failed(let message):
                    LibraryErrorView(message: message)
                }
            }
            .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 1320, height: 860)
        .commands {
            LibraryCommands()
            ImportCommands(includesLibraryItems: true, includesOptionsItem: false, includesSharedItems: false)
            // About ‹name› in the app menu, in place of the system's panel; the Help menu's
            // items (‹name› Help, About) are in `HelpCommands`, and its search field stays.
            AboutCommands(appName: AppBranding.displayName)
            HelpCommands(appName: AppBranding.displayName)
        }

        Window(String(localized: "Import"), id: "import") {
            if let model = library.model {
                ImportWindow(model: model.cardImport)
            }
        }
        .defaultSize(width: 1200, height: 780)

        AboutScenes(appName: AppBranding.displayName)

        Settings {
            if let model = library.model {
                SettingsView(model: model)
            }
        }
    }
}

/// Opens the catalog once at launch.
@MainActor
@Observable
final class LibraryLoader {
    enum State {
        case ready(LibraryModel)
        case failed(String)
    }

    let state: State

    /// The first loader's state: the library is opened once per launch,
    /// should SwiftUI build the loader again.
    private static var loaded: State?

    init() {
        if let loaded = Self.loaded {
            state = loaded
            return
        }
        switch AppLauncher.takePreparedLibrary() {
        case .success(let prepared):
            let model = LibraryModel.open(prepared)
            state = .ready(model)
            AppDelegate.library = model
        case .failure(let error):
            state = .failed(error.localizedDescription)
        case nil:
            // Only when PhotoApplication is started without AppLauncher.
            state = .failed(String(localized: "Can't Open the Library",
                                   comment: "Title when the library isn't opened: the catalog failure view, and the alerts when a test copy is started without --library-root or the library is in use, can't be locked, is newer, is damaged, or can't be backed up before an update"))
        }
        Self.loaded = state
    }

    var model: LibraryModel? {
        if case .ready(let model) = state { model } else { nil }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The open library, for files opened from the Finder.
    @MainActor static weak var library: LibraryModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run as a bare executable (swift run) rather than an app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    /// Preset files opened from the Finder (double-click, or dropped on the
    /// Dock icon) are imported into the library, with the usual summary.
    func application(_ application: NSApplication, open urls: [URL]) {
        let presets = urls.filter { PresetFile.fileExtensions.contains($0.pathExtension.lowercased()) }
        guard !presets.isEmpty, let library = Self.library else { return }
        Task { _ = await library.presetLibrary.importPresets(presets) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// The quit alert's text; an Apple Photos publish has its own message
    /// (issue #299, design §5). The debug script prints it (D12).
    @MainActor static func quitText(for confirmation: QuitConfirmation, library: LibraryModel) -> QuitGuard.Text {
        var text = QuitGuard.text(for: confirmation)
        if case .publishing = confirmation, library.publish.jobIsPhotoLibrary {
            text.message = PublishText.photoLibraryQuitMessage
        }
        return text
    }

    /// ⌘Q while an import, an export or a merge runs asks first (section 8, "Quitting
    /// while copying"); closing the Import window keeps copying.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let library = Self.library, !QuitGuard.allowsQuit else { return .terminateNow }
        guard let confirmation = QuitConfirmation.needed(app: .library, trigger: .quit,
                                                         isCopying: library.cardImport.isImporting,
                                                         isAddingFolders: library.folderImport.isImporting,
                                                         isExporting: library.export.isExporting,
                                                         isMerging: library.merge.isMerging,
                                                         isPublishing: library.publish.isPublishing
                                                             && !library.publish.isEnding)
        else {
            // A publish already ending asks nothing: the app waits out what
            // remains of its bound, records what was accepted, then quits
            // (publishing design §9).
            guard library.publish.isPublishing else { return .terminateNow }
            Task { @MainActor in
                await library.publish.waitUntilDone(timeout: .seconds(15))
                QuitGuard.allowsQuit = true
                NSApp.terminate(nil)
            }
            return .terminateCancel
        }
        Task { @MainActor in
            // The window ⌘Q came from, a visible one if none is key; the
            // library window (or the sheet on it) rather than the About or
            // a license window, brought forward by `ask`.
            let stop = await QuitGuard.ask(Self.quitText(for: confirmation, library: library),
                                           in: QuitGuard.confirmationWindow)
            guard stop else { return }
            // Nothing more is said: the app quits before the jobs report.
            library.cardImport.cancelImport()
            library.folderImport.cancel()
            library.export.cancel()
            library.merge.cancel()
            library.publish.cancel()
            // A stopped merge removes its hidden partial file, or finishes the
            // photo it already put beside the masters (design §7.1), before the
            // app goes: at most one band or the catalog step (code review C2).
            await library.merge.waitUntilDone(timeout: .seconds(10))
            // A stopped server import removes its hidden partial download, or
            // finishes cataloging the photo it verified, before the app goes
            // (code review C7).
            // With a backup folder a card's import finishes both copies of its
            // shot, for as long as it writes (issue #97, R9).
            await library.cardImport.waitUntilStopped()
            // A stopped publish waits for answers to fully sent files, at most
            // its bound from when it began to end, records accepted uploads and
            // removes its rendered files (R17, R24). The bound is its own.
            await library.publish.waitUntilDone(timeout: .seconds(15))
            NSApp.terminate(nil)
        }
        // Cancelled now and asked again after Stop and Quit: with
        // .terminateLater the app waits in a run loop mode in which the
        // alert's task never runs.
        return .terminateCancel
    }
}

private struct LibraryErrorView: View {
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Can't Open the Library",
                     comment: "Title when the library isn't opened: the catalog failure view, and the alerts when a test copy is started without --library-root or the library is in use, can't be locked, is newer, is damaged, or can't be backed up before an update")
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        } description: {
            Text(message)
                .textSelection(.enabled)
        }
    }
}

enum ColorLabelText {
    static func name(_ label: ColorLabel) -> String {
        switch label {
        case .none: String(localized: "No Label")
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .gray: String(localized: "Gray")
        }
    }
}

extension LibraryModel {
    func resizeThumbnails(by factor: Double) {
        let range = Self.thumbnailSizeRange
        thumbnailSize = min(max(thumbnailSize * factor, range.lowerBound), range.upperBound)
    }
}
