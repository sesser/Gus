import PhotoCore
import SwiftUI

/// The import window's menu items, shared by the library app and the
/// standalone importer and on only while an import window is key (section 6
/// of docs/UI_REDESIGN.md). Edit ▸ Select All (⌘A) is the system item: the
/// grid answers `selectAll(_:)` while it has the focus, and text fields keep
/// theirs.
public struct ImportCommands: Commands {
    /// The library app also offers Show Photos Already in Library.
    let includesLibraryItems: Bool
    /// Off in the library app, whose Show / Hide Inspector item (⌥⌘I too)
    /// toggles the options while an import window is key: AppKit stops at the
    /// first item with a key equivalent, even a disabled one.
    let includesOptionsItem: Bool
    /// Off in the library app, whose own Deselect All (⇧⌘A) and Stop (⌘.)
    /// act for the import window while it is key (design.md P3, I4, I5), for
    /// the same reason.
    let includesSharedItems: Bool
    @FocusedValue(\.importMenu) private var menu

    public init(includesLibraryItems: Bool, includesOptionsItem: Bool = true, includesSharedItems: Bool = true) {
        self.includesLibraryItems = includesLibraryItems
        self.includesOptionsItem = includesOptionsItem
        self.includesSharedItems = includesSharedItems
    }

    private var model: CardImportModel? { menu?.model }

    private func can(_ test: (ImportMenuState) -> Bool) -> Bool {
        menu.map { test($0.state) } ?? false
    }

    private var importTitle: String {
        if case .backUp? = menu?.state.action { return String(localized: "Back Up Photos", comment: "File menu: nothing new to import, library photos to back up") }
        return String(localized: "Import Selected Photos")
    }

    public var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Choose Folder…") { model?.chooseFolder() }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(!can { !$0.holdsSource })
            if includesLibraryItems {
                // Servers (issue #271, design §7): no shortcuts.
                Button("Add Server…") { model?.showAddServer() }
                    .disabled(!can { !$0.holdsSource })
                Button("Edit Server…") { model?.showEditServer() }
                    .disabled(!can { $0.isServer && !$0.isImporting && !$0.serverIsBusyPublishing })
                Button("Remove Server…") { model?.askToRemoveServer() }
                    .disabled(!can { $0.isServer && !$0.isImporting && !$0.serverIsBusyPublishing })
            }
            Button("Rescan") { model?.rescanSource() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!can { $0.hasSource && !$0.holdsSource })
            Button(importTitle) { model?.startImport() }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!can(\.canImport))
            if includesSharedItems {
                Button("Stop Import") { menu?.stopImport() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!(menu?.canStopImport ?? false))
            }
            Button("Show Import Summary") { model?.showsImportSummary = true }
                .disabled(!can { $0.canShowSummary })
            Divider()
        }
        CommandGroup(after: .pasteboard) {
            if includesSharedItems {
                Button("Deselect All") { menu?.deselectAll() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(!(menu?.canDeselectAll ?? false))
            }
        }
        CommandGroup(after: .sidebar) {
            if includesOptionsItem {
                Button(menu?.optionsTitle ?? String(localized: "Hide Options")) { menu?.toggleOptions() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(menu == nil)
            }
            // Dimmed for a server (design §4.5, D8).
            Toggle("Show Videos", isOn: Binding(
                get: { menu?.state.includesVideos ?? false },
                set: { model?.includesVideos = $0 }
            ))
            .disabled(!can { !$0.holdsSource && !$0.isServer })
            if includesLibraryItems {
                Toggle("Show Photos Already in Library", isOn: Binding(
                    get: { menu?.state.showsDuplicates ?? false },
                    set: { model?.showsDuplicates = $0 }
                ))
                .disabled(!can { !$0.copiesOnly && !$0.isServer })
                Menu("Album") {
                    Picker(selection: Binding(get: { menu?.state.albumID }, set: { model?.chooseAlbum($0) })) {
                        Text(ServerText.allPhotos).tag(String?.none)
                        ForEach(menu?.albums ?? []) { album in
                            Text(ServerText.album(album)).tag(String?.some(album.id))
                        }
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .disabled(!can { $0.isServer && $0.albumsLoaded && !$0.isImporting })
                Button("Date Range…") { model?.browse?.showsDateRange = true }
                    .disabled(!can { $0.isServer && !$0.isImporting })
            }
            Divider()
        }
    }
}

/// What the import menus read from the import window, published with
/// `focusedSceneValue` so the menus follow it.
public struct ImportMenuContext: Equatable {
    let model: CardImportModel
    let state: ImportMenuState

    /// The server's albums, for View ▸ Album.
    @MainActor var albums: [RemoteAlbum] { model.browse?.albums ?? [] }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.state == rhs.state
    }

    /// Show Options / Hide Options.
    public var optionsTitle: String {
        state.showsOptions ? String(localized: "Hide Options") : String(localized: "Show Options")
    }

    @MainActor
    public func toggleOptions() {
        model.showsOptions.toggle()
    }

    /// Edit ▸ Deselect All (⇧⌘A) for the import window.
    public var canDeselectAll: Bool { state.canDeselectAll }

    @MainActor
    public func deselectAll() {
        model.selectNone()
    }

    /// File ▸ Stop Import (⌘.) for the import window.
    public var canStopImport: Bool { state.isImporting && !state.isStopping }

    @MainActor
    public func stopImport() {
        model.cancelImport()
    }
}

struct ImportMenuState: Equatable {
    var hasSource: Bool
    var selectedCount: Int
    /// What Import does now: import the chosen photos, or only back up.
    var action: ImportAction
    var isStopping: Bool
    var canShowSummary: Bool
    var isImporting: Bool
    /// The source, what is listed and what is chosen can't change.
    var holdsSource: Bool
    var includesVideos: Bool
    var showsDuplicates: Bool
    var copiesOnly: Bool
    var showsOptions: Bool
    var canDeselectAll: Bool
    var isServer: Bool
    /// The chosen server is being published to (publishing design §4).
    var serverIsBusyPublishing: Bool
    var albumsLoaded: Bool
    var albumID: String?
    var albumCount: Int

    /// Import Selected Photos. Not while the backup folder is checked or asked
    /// about: Return, which that alert leaves unused, would start a second Import.
    var canImport: Bool { hasSource && action.isEnabled && !holdsSource }

    @MainActor
    init(_ model: CardImportModel) {
        hasSource = model.hasSource
        isServer = model.browse != nil
        serverIsBusyPublishing = model.serverIsBusyPublishing
        albumsLoaded = model.browse?.albumsLoaded == true
        albumID = model.browse?.albumID
        albumCount = model.browse?.albums.count ?? 0
        selectedCount = model.selectedShots.count
        action = model.importAction
        isStopping = model.isStopping
        canShowSummary = model.canShowImportSummary
        // `progress` is observed and set with the import task, which is not.
        isImporting = model.progress != nil || model.isImporting
        holdsSource = model.holdsSource
        includesVideos = model.includesVideos
        showsDuplicates = model.showsDuplicates
        copiesOnly = model.copiesOnly
        showsOptions = model.showsOptions
        canDeselectAll = model.canDeselectAll
    }
}

extension FocusedValues {
    @Entry public var importMenu: ImportMenuContext?
}

/// Publishes the import menu context from a view of its own.
struct ImportMenuPublisher: View {
    let model: CardImportModel

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .focusedSceneValue(\.importMenu, ImportMenuContext(model: model, state: ImportMenuState(model)))
    }
}
