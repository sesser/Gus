import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

struct MainView: View {
    @Bindable var model: LibraryModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(get: { model.showsSidebar ? .all : .detailOnly },
                                                      set: { model.showsSidebar = $0 != .detailOnly })) {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 320)
        } detail: {
            BrowserView(model: model)
                .inspector(isPresented: $model.showsInspector) {
                    InspectorView(model: model)
                        .inspectorColumnWidth(min: InspectorMetrics.minimumColumnWidth, ideal: 300, max: 420)
                }
        }
        .navigationTitle(model.windowTitle)
        .navigationSubtitle(model.windowSubtitle)
        .toolbar(id: "library") { LibraryToolbar(model: model) }
        .background { LibraryMenuPublisher(model: model) }
        // The library window only (SwiftUI sets this window's NSWindow.appearance):
        // photos are judged against neutral dark surroundings; Import and
        // Settings follow the system.
        .preferredColorScheme(.dark)
        // Review: the toolbar shows only while the pointer is at the top.
        .windowToolbarFullScreenVisibility(model.isReviewing ? .onHover : .automatic)
        .task { await model.start() }
        .onChange(of: model.requestsImportWindow) {
            guard model.requestsImportWindow else { return }
            model.requestsImportWindow = false
            openWindow(id: "import")
        }
        // One sheet at a time (section 8, "The rule").
        // Every sheet, dialog and alert here and in the sidebar is a `LibraryModal`: a pack import
        // that ended under one opens the preset manager when it has closed (sheets: `onDismiss`).
        .sheet(isPresented: $model.showsExportSheet, onDismiss: { model.modalDidClose() }) {
            ExportSheet(model: model)
        }
        .sheet(isPresented: $model.showsMergeSheet, onDismiss: { model.modalDidClose() }) {
            MergeSheet(model: model)
        }
        // Publishing (issue #28): the sheet, the Server sheet in its place, and the results.
        .sheet(isPresented: $model.showsPublishSheet, onDismiss: { model.modalDidClose() }) {
            PublishSheet(model: model)
        }
        .sheet(item: Bindable(model.publish).serverSheet, onDismiss: { model.modalDidClose() }) { sheet in
            ServerSheet(sheet: sheet)
        }
        .sheet(isPresented: $model.showsPublishResults, onDismiss: { model.modalDidClose() }) {
            PublishResultsSheet(model: model)
        }
        .sheet(isPresented: $model.showsCopySheet, onDismiss: { model.modalDidClose() }) {
            CopyAdjustmentsSheet(model: model)
        }
        .sheet(isPresented: $model.showsLookTableSheet, onDismiss: { model.modalDidClose() }) {
            LookTableBrowserSheet(model: model)
        }
        .sheet(isPresented: $model.showsPresetSheet, onDismiss: { model.modalDidClose() }) {
            PresetManagerSheet(model: model)
        }
        // Remove from Library… and Remove Project from Library… (library-ops
        // design §6.2): the form of the app's other deletions. Remove is
        // destructive and no button is the default, so Return does nothing.
        .confirmationDialog(model.pendingRemoval?.text.title ?? "",
                            isPresented: Binding(get: { model.pendingRemoval != nil },
                                                 set: { if !$0 { model.cancelRemoval() } }),
                            presenting: model.pendingRemoval) { pending in
            Button("Remove", role: .destructive) { model.confirmRemoval(pending) }
        } message: { pending in
            Text(pending.text.message)
        }
        // Dialogs and alerts have no `onDismiss`: their closing is seen here.
        .onChange(of: model.dialogIsUp) { _, isUp in
            if !isUp { model.modalDidClose() }
        }
        .alert(model.presetImportSummary?.title ?? "", isPresented: Binding(
            get: { model.presetImportSummary != nil }, set: { if !$0 { model.presetImportSummary = nil } }
        )) {
            Button("OK") { model.presetImportSummary = nil }
        } message: {
            Text(model.presetImportSummary?.message ?? "")
        }
        // The weekly check found the catalog damaged (issue #395).
        .alert(CatalogBackupText.damagedTitle, isPresented: Binding(
            get: { model.catalogDamage != nil }, set: { if !$0 { model.catalogDamage = nil } }
        ), presenting: model.catalogDamage) { _ in
            Button("OK") { model.catalogDamage = nil }
            if HelpBookDeclaration.isDeclared() {
                HelpLink { LibraryHelp.showDataLocations() }
            }
        } message: { damage in
            Text(CatalogBackupText.damagedWhileOpen(damage, libraryFolder: model.locations.catalogDirectory))
        }
    }

}

extension View {
    /// On macOS 26 the grid scrolls under the toolbar for the system
    /// scroll-edge effect; its scroll view insets its content by itself
    /// (`automaticallyAdjustsContentInsets`). Earlier, a plain toolbar.
    @ViewBuilder
    func underToolbar() -> some View {
        if #available(macOS 26, *) {
            ignoresSafeArea(.container, edges: .top)
        } else {
            self
        }
    }
}

/// Grid, with the loupe laid over it while open. The grid stays alive underneath
/// so its scroll position survives a trip to the loupe.
struct BrowserView: View {
    @Bindable var model: LibraryModel

    var body: some View {
        @Bindable var folderImport = model.folderImport
        ZStack {
            Color(nsColor: Palette.gridBackground)
            GridView(model: model)
                .underToolbar()
            if model.mode == .loupe {
                LoupeView(model: model)
            }
            // ⌘K: a popover on the content's top edge (section 8).
            VStack {
                Color.clear
                    .frame(width: 1, height: 1)
                    .popover(item: Binding(get: { model.keywordEntry },
                                           set: { if $0 == nil, model.keywordEntry != nil { model.endKeywordEntry(adding: []) } }),
                             arrowEdge: .top) { request in
                        KeywordEntryPanel(model: model, request: request)
                    }
                // Window ▸ Activity with the item out of reach (overflow, hidden
                // toolbar): the same spot, opening downward (activity-item-persistent design §8).
                Color.clear
                    .frame(width: 1, height: 1)
                    .activityPopover(model: model, anchor: .window)
                Spacer()
            }
            .allowsHitTesting(false)
            if model.mode == .grid, !model.folderImport.isDropTargeted, let state = model.emptyState {
                EmptyBrowserView(model: model, state: state)
            }
        }
        .onDrop(of: FolderDrop.types, isTargeted: $folderImport.isDropTargeted) { providers in
            FolderDrop.accept(providers, model: model)
        }
        .overlay {
            if model.folderImport.isDropTargeted { FolderDropHighlight() }
        }
    }
}

/// "No Photos Yet" with Import and Add Folder Without Copying, "No Photos
/// Match" with Clear Filter (section 9 of docs/UI_REDESIGN.md), or "No Photos
/// in “‹source›”" (design.md N3).
private struct EmptyBrowserView: View {
    let model: LibraryModel
    let state: EmptySourceState

    var body: some View {
        switch state {
        case .noMatches:
            ContentUnavailableView {
                Label("No Photos Match", systemImage: "line.3.horizontal.decrease.circle")
            } actions: {
                Button("Clear Filter") { model.clearFilter() }
            }
        case .emptySource(let kind):
            emptySource(kind)
        case .emptyLibrary:
            ContentUnavailableView {
                Label("No Photos Yet", systemImage: "photo.stack")
            } description: {
                Text("Import copies photos from a card or folder into the folder you choose. Add Folder Without Copying uses photos where they are; \(AppBranding.displayName) only references them.",
                     comment: "Empty library: copying versus using photos in place")
                Text("Drag folders here to add them without copying.", comment: "Empty library hint")
            } actions: {
                Button(model.mountedCardName.map { String(localized: "Import from \($0)…", comment: "Empty library: a card is mounted") }
                       ?? String(localized: "Import from Card or Folder…")) {
                    model.cardImport.refreshSources()
                    model.requestsImportWindow = true
                }
                .buttonStyle(.borderedProminent)
                Button("Add Folder Without Copying…") { ImportPanel.run(model: model) }
            }
        }
    }

    /// The source's own state: an album says how photos get in, a smart album
    /// points at its rules; other sources have the title only.
    @ViewBuilder
    private func emptySource(_ kind: EmptySourceState.SourceKind) -> some View {
        let title = String(localized: "No Photos in “\(model.title(for: model.sidebarSelection))”",
                           comment: "Empty album, smart album, keyword, date, project or built-in source; its name")
        ContentUnavailableView {
            // The source's sidebar symbol, untinted (design.md D-Q1).
            Label(title, systemImage: SidebarSymbols.symbol(for: model.sidebarSelection))
        } description: {
            switch kind {
            case .album:
                Text("Drag photos onto the album in the sidebar, or choose Photo ▸ Add to Album.",
                     comment: "Empty album")
            case .smartAlbum:
                Text("No photo meets this smart album's rules.", comment: "Empty smart album")
            case .other:
                EmptyView()
            }
        } actions: {
            if kind == .smartAlbum, let album = selectedSmartAlbum {
                Button("Edit Smart Album…") { model.sidebarSheet = .smartAlbum(album, projectID: album.projectID) }
            }
        }
    }

    private var selectedSmartAlbum: SmartAlbum? {
        guard case .smartAlbum(let id) = model.sidebarSelection else { return nil }
        return model.smartAlbums.first { $0.id == id }
    }
}

@MainActor
enum ImportPanel {
    static func run(model: LibraryModel) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        // The command's own words, not a third meaning of "Import" (design.md I17).
        panel.prompt = String(localized: "Add Folder", comment: "Open panel button: Add Folder Without Copying")
        panel.message = String(localized: "Choose a folder. Photos inside it, including subfolders, are added to a new project.")
        Task {
            guard await WindowModal.run(panel), let url = panel.url else { return }
            model.folderImport.importFolder(url)
        }
    }
}
