import PhotoCore
import PhotoUI
import SwiftUI

/// The library window's menus (section 6 of docs/UI_REDESIGN.md).
///
/// Titles and enabled states come from `LibraryMenuContext`, which the window
/// publishes; it is nil while another window is key, so every item here is
/// off then. Bare-key items show the key, but the grid and loupe handle it
/// (AppKit offers an unmodified key to the first responder before the menu),
/// and they are on only while one of them has the keyboard. Command-key items
/// are on whenever the window is key and the command has something to act on.
struct LibraryCommands: Commands {
    @FocusedValue(\.libraryMenu) private var menu
    /// The import window, key: ⌥⌘I toggles its options (one item per key
    /// equivalent; AppKit stops at the first match, even a disabled one).
    @FocusedValue(\.importMenu) private var importMenu
    @Environment(\.openWindow) private var openWindow

    private var model: LibraryModel? { menu?.model }

    /// The window is key and `test` holds.
    private func can(_ test: (LibraryMenuState) -> Bool = { _ in true }) -> Bool {
        guard let state = menu?.state, state.isWindowKey else { return false }
        return test(state)
    }

    /// The grid, loupe or video loupe has the keyboard and `test` holds.
    private func canByKey(_ test: (LibraryMenuState) -> Bool = { _ in true }) -> Bool {
        guard let state = menu?.state, state.bareKeysActive else { return false }
        return test(state)
    }

    /// View ▸ Pixel Magnifier (design §20): dimmed unless a tool is picking.
    private var pixelMagnifierMenu: some View {
        Menu(PixelMagnifierText.menuTitle) {
            Button(String(localized: "Zoom In")) { model?.stepPixelMagnifierLevel(up: true) }
                .keyboardShortcut("=", modifiers: [])
                .disabled(!canByKey { $0.isPixelMagnifierActive && $0.pixelMagnifierLevel.stepped(up: true) != nil })
            Button(String(localized: "Zoom Out")) { model?.stepPixelMagnifierLevel(up: false) }
                .keyboardShortcut("-", modifiers: [])
                .disabled(!canByKey { $0.isPixelMagnifierActive && $0.pixelMagnifierLevel.stepped(up: false) != nil })
            Divider()
            ForEach(PixelMagnifierLevel.allCases, id: \.self) { level in
                Toggle(PixelMagnifierText.title(level), isOn: Binding(
                    get: { menu?.state.pixelMagnifierLevel == level },
                    set: { _ in model?.setPixelMagnifierLevel(level) }))
                    .disabled(!can { $0.isPixelMagnifierActive })
            }
        }
        .disabled(!can { $0.isPixelMagnifierActive })
    }

    var body: some Commands {
        fileCommands
        editCommands
        viewCommands
        photoCommands
        adjustCommands
        windowCommands
        SidebarCommands()
        ToolbarCommands()
    }

    // MARK: Window

    /// Window ▸ Activity (⌘0), after the system's Minimize and Zoom (the toolbar
    /// item's command, activity-item-persistent design §7). Its title never changes:
    /// it closes an open popover and opens a closed one.
    private var windowCommands: some Commands {
        CommandGroup(after: .windowSize) {
            Divider()
            Button("Activity") { model?.toggleActivityPopover() }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(!can { $0.canShowActivity })
        }
    }

    // MARK: File

    private var fileCommands: some Commands {
        CommandGroup(after: .newItem) {
            Button("Import from Card or Folder…") {
                model?.cardImport.refreshSources()
                openWindow(id: "import")
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(!can())
            Button("Add Folder Without Copying…") {
                if let model { ImportPanel.run(model: model) }
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            // A folder chosen while another is added joins its queue, as a drop does.
            .disabled(!can())
            Divider()
            Button("New Album…") { model?.sidebarSheet = .newAlbum(projectID: model?.selectedProjectID) }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!can())
            Button("New Smart Album…") { model?.sidebarSheet = .smartAlbum(nil, projectID: model?.selectedProjectID) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(!can())
            Button("Edit Smart Album…") {
                if case .smartAlbum(let album) = menu?.state.sidebarItem {
                    model?.sidebarSheet = .smartAlbum(album, projectID: album.projectID)
                }
            }
            .disabled(!can { if case .smartAlbum = $0.sidebarItem { true } else { false } })
            Button(renameTitle) {
                switch menu?.state.sidebarItem {
                // A project or an album is renamed in place in the sidebar
                // (library-ops design §4, rename-albums-in-place design §2.2).
                case .project(let project): model?.beginSidebarRename(.project(project.id))
                case .album(let album): model?.beginSidebarRename(.album(album.id))
                case .keyword(let keyword): model?.sidebarSheet = .renameKeyword(keyword)
                case .smartAlbum, nil: break
                }
            }
            .disabled(!can { $0.sidebarItem?.isRenamable == true })
            // Dimmed for a project, which is removed, not deleted: its files stay.
            Button(deleteTitle) {
                model?.sidebarDeletion = switch menu?.state.sidebarItem {
                case .album(let album): .album(album)
                case .smartAlbum(let album): .smartAlbum(album)
                case .keyword(let keyword): .keyword(keyword)
                case .project, nil: nil
                }
            }
            .disabled(!can { $0.sidebarItem?.isDeletable == true })
            Button(LibraryOpsText.removeProjectMenu) {
                if case .project(let project) = menu?.state.sidebarItem { model?.removeProjectFromLibrary(project.id) }
            }
            .disabled(!can { $0.sidebarItem?.isProject == true && $0.canRemoveFromLibrary })
            Divider()
            // On only while the grid or loupe has the keyboard, like Remove
            // from Library… below: ⌘D acts on the selection of the view
            // that has the focus (virtual-copies design §3).
            Button(DuplicateText.title) { model?.duplicateTargets() }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(!canByKey { $0.canDuplicate })
            // Whichever pane has the keyboard, as Export…: the sheet shows the
            // photos it acts on before anything happens (hdr-merge design §3).
            Button(MergeText.menuTitle) { model?.merge.begin() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!can { $0.canMerge })
            // The photo targets' files (library-ops design §2.1). Show in
            // Finder means the sidebar's project while the sidebar has the keyboard.
            Button(LibraryOpsText.showInFinder) {
                guard let model, let state = menu?.state else { return }
                if state.sidebarHasKeyboard {
                    if let project = model.selectedProject { model.showProjectInFinder(project.id) }
                } else {
                    model.showTargetsInFinder()
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!can { $0.canShowInFinder })
            Button("Export…") { model?.export.begin() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!can { $0.canExport })
            // Publishing (issue #28, design §2.1): beside Export, on the same targets.
            Button(PublishText.menuTitle) { model?.publish.begin() }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(!can { $0.canPublish })
            Button(PublishText.resultsMenuTitle) { model?.publish.showResults() }
                .disabled(!can { $0.hasPublishResults })
            // The run Publish Results… opens, its newest link (issue #297, design §6.1).
            Button(PublishText.copyShareLinkMenu) { model?.publish.copyNewestShareLink() }
                .disabled(!can { $0.hasShareLink })
            // On only while the grid or loupe has the keyboard, like a bare
            // key: enabled elsewhere it would take ⌘⌫ from a text field,
            // where it deletes to the start of the line.
            Button(LibraryOpsText.removeFromLibraryMenu) { model?.removeTargetsFromLibrary() }
                .keyboardShortcut(.delete, modifiers: .command)
                // Dimmed while comparing: it would take a photo out from under the comparison.
                .disabled(!canByKey { $0.hasTargets && $0.canRemoveFromLibrary && !$0.isComparing })
            Divider()
            Button("Check for Changes on Disk") { model?.sidecarSync.checkForDiskChanges() }
                .disabled(!can { !$0.isCheckingDisk })
            // One item for ⌘. (design.md P3, I4): the import window's Stop
            // Import while it is key, else the newest job Activity shows.
            if menu == nil, let importMenu {
                Button("Stop Import") { importMenu.stopImport() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!importMenu.canStopImport)
            } else {
                Button(stopTitle) {
                    if let job = menu?.state.stoppableJob { model?.stop(job) }
                }
                .keyboardShortcut(".", modifiers: .command)
                // An ending publish keeps the item, dimmed, so ⌘. never moves
                // on to another job (publishing design §9).
                .disabled(!can { $0.stoppableJob != nil && !($0.stoppableJob == .publish && $0.publishIsEnding) })
            }
            Divider()
        }
    }

    /// "Stop Export", "Stop Adding Folders", "Stop Import" or "Stop Merge"; "Stop" when
    /// nothing runs.
    private var stopTitle: String {
        switch can() ? menu?.state.stoppableJob : nil {
        case .export: String(localized: "Stop Export", comment: "File menu (⌘.): stops the running export")
        case .addFolders: String(localized: "Stop Adding Folders", comment: "File menu (⌘.): stops adding folders")
        case .cardImport: String(localized: "Stop Import")
        case .merge: MergeText.stopMenu
        case .publish: PublishText.stopMenu
        case nil: String(localized: "Stop")
        }
    }

    private var renameTitle: String {
        Self.renameTitle(for: can() ? menu?.state.sidebarItem : nil)
    }

    /// "Rename “Iceland”" for a project or an album selected in the sidebar,
    /// renamed in place; "Rename “dog”…" for a keyword, which opens a sheet;
    /// "Rename…", dimmed, for anything else (rename-albums-in-place design §3).
    static func renameTitle(for item: LibraryMenuState.SidebarItem?) -> String {
        guard let item, let route = item.renameRoute else { return String(localized: "Rename…") }
        if !route.titleHasEllipsis { return LibraryOpsText.rename(item.name) }
        return String(localized: "Rename “\(item.name)”…", comment: "File menu; the keyword selected in the sidebar")
    }

    private var deleteTitle: String {
        guard can(), let item = menu?.state.sidebarItem, item.isDeletable else { return String(localized: "Delete…") }
        return String(localized: "Delete “\(item.name)”…", comment: "File menu; the album, smart album or keyword selected in the sidebar")
    }

    // MARK: Edit

    private var editCommands: some Commands {
        CommandGroup(after: .pasteboard) {
            // One item for ⇧⌘A (design.md P3, I5): the import window's while it
            // is key, else the grid's, which keeps only the focused photo.
            if menu == nil, let importMenu {
                Button("Deselect All") { importMenu.deselectAll() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(!importMenu.canDeselectAll)
            } else {
                Button("Deselect All") { model?.collapseSelection() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(!canByKey { $0.mode == .grid && $0.selectedCount > 1 })
            }
            Divider()
            Menu("Find") {
                // Find holds find commands only; Clear Filter lives in View ▸
                // Filter (owner ruling D1).
                Button("Find…") { model?.beginSearch() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!can())
            }
        }
    }

    // MARK: View

    /// SwiftUI puts the system items (Show / Hide Toolbar, Customize
    /// Toolbar…, Show / Hide Sidebar) at the top of the View menu; these follow.
    private var viewCommands: some Commands {
        CommandGroup(after: .sidebar) {
            Button(menu?.state.mode == .loupe ? String(localized: "Show Grid") : String(localized: "Show Loupe")) {
                guard let model else { return }
                if model.mode == .loupe { model.closeLoupe() } else { model.openLoupe() }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!can { $0.itemCount > 0 })
            Button(menu?.state.isReviewing == true ? String(localized: "Exit Review") : String(localized: "Enter Review")) {
                model?.toggleReview()
            }
            .keyboardShortcut("f", modifiers: [])
            .disabled(!canByKey { $0.hasFocusedItem })
            comparisonItems
            Divider()
            Button(menu?.state.loupeZoom.isZoomed == true ? String(localized: "Zoom to Fit")
                                                           : String(localized: "Zoom to 100%")) {
                NotificationCenter.default.post(name: .loupeShouldToggleZoom, object: model)
            }
            .keyboardShortcut("z", modifiers: [])
            .disabled(!canByKey { $0.showsLoupePhoto })
            // The same items zoom the loupe and resize the grid's thumbnails.
            Button(isLoupe ? String(localized: "Zoom In") : String(localized: "Larger Thumbnails")) { resize(larger: true) }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(!can { $0.mode == .grid || ($0.showsLoupePhoto && $0.loupeZoom.canZoomIn) })
            Button(isLoupe ? String(localized: "Zoom Out") : String(localized: "Smaller Thumbnails")) { resize(larger: false) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!can { $0.mode == .grid || ($0.showsLoupePhoto && $0.loupeZoom.canZoomOut) })
            pixelMagnifierMenu
            Button(menu?.state.showsOriginal == true ? String(localized: "Show Adjustments")
                                                      : String(localized: "Show Original")) {
                // A video's original is its picture without the look (video-editing-export design §10.4).
                if menu?.state.showsLoupeVideo == true { model?.video.toggleOriginal() } else { model?.editor.toggleOriginal() }
            }
            .keyboardShortcut("\\", modifiers: [])
            .disabled(!canByKey { $0.canShowOriginal })
            // Mirrors the caption's toggle (section 11); review hides the strip.
            Button(menu?.state.showsFilmStrip == false ? String(localized: "Show Film Strip")
                                                       : String(localized: "Hide Film Strip")) {
                model?.showsFilmStrip.toggle()
            }
            .keyboardShortcut("b", modifiers: [.command, .option])
            .disabled(!can { $0.mode == .loupe && !$0.isReviewing })
            // A bare key: the video loupe's event monitor plays and pauses on
            // Space; the grid's Space opens the loupe (design.md N9, I6).
            Button(menu?.state.isVideoPlaying == true ? String(localized: "Pause") : String(localized: "Play")) {
                model?.playback.toggle()
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!canByKey { $0.showsLoupeVideo })
            Divider()
            Button(menu?.state.showFileInfo == false ? String(localized: "Show File Names")
                                                     : String(localized: "Hide File Names")) {
                model?.showFileInfo.toggle()
            }
            .disabled(!can())
            Toggle("Group RAW+JPEG Pairs", isOn: Binding(
                get: { menu?.state.groupPairs ?? true },
                set: { model?.groupPairs = $0 }
            ))
            .disabled(!can())
            // "Highlights" is gone: a gain map brightens mid-tones too (issue #282, design §3).
            Button(menu?.state.showsHDR == false ? String(localized: "Show HDR", comment: "View menu: the loupe may show HDR")
                                                 : String(localized: "Hide HDR", comment: "View menu: the loupe shows SDR only")) {
                model?.showsHDR.toggle()
            }
            .disabled(!can())
            // Rating, Flag and Sort By act on the grid; Clear Filter works in the loupe too.
            Menu("Filter") {
                RatingFilterPicker(rule: Binding(get: { menu?.state.ratingRule ?? .any },
                                                 set: { model?.ratingRule = $0 }))
                    .disabled(!can { $0.mode == .grid })
                FlagFilterPicker(rule: Binding(get: { menu?.state.flagRule ?? .any },
                                               set: { model?.flagRule = $0 }))
                    .disabled(!can { $0.mode == .grid })
                Divider()
                Button("Clear Filter") { model?.clearFilter() }
                    .disabled(!can { $0.isFiltered })
            }
            .disabled(!can())
            Menu("Sort By") {
                SortPickers(sort: Binding(get: { menu?.state.sort ?? LibrarySort() }, set: { model?.sort = $0 }))
            }
            .disabled(!can { $0.mode == .grid })
            Menu("Sidebar Sections") {
                ForEach(SidebarSection.allCases.filter(\.canHide), id: \.self) { section in
                    Toggle(section.title, isOn: Binding(
                        get: { menu?.state.hiddenSidebarSections.contains(section) != true },
                        set: { model?.setSidebarSection(section, shown: $0) }
                    ))
                }
            }
            .disabled(!can())
            Divider()
            if menu == nil, let importMenu {
                Button(importMenu.optionsTitle) { importMenu.toggleOptions() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
            } else {
                Button(menu?.state.showsInspector == true ? String(localized: "Hide Inspector")
                                                          : String(localized: "Show Inspector")) {
                    model?.showsInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!can())
            }
            // A checkmark on the tab shown while the inspector is (design.md I19).
            Toggle("Info", isOn: tabBinding(.info))
                .keyboardShortcut("1", modifiers: [.command, .option])
                .disabled(!can())
            Toggle("Adjust", isOn: tabBinding(.adjust))
                .keyboardShortcut("2", modifiers: [.command, .option])
                .disabled(!can())
            // The loupe's History panel (edit-history design §8): the title follows its state.
            Button(menu?.state.historyIsOpen == true ? String(localized: "Hide History")
                                                     : String(localized: "Show History")) {
                model?.history.toggle()
            }
            .keyboardShortcut("3", modifiers: [.command, .option])
            .disabled(!can { $0.canShowHistory })
            Divider()
        }
    }

    private var isLoupe: Bool { menu?.state.mode == .loupe }

    /// Side by side comparison (docs/features/side-by-side-comparison design
    /// §4), after Enter / Exit Review. `S` and `A` are bare keys: the grid,
    /// the loupe and the comparison handle them.
    @ViewBuilder
    private var comparisonItems: some View {
        Button(menu?.state.isComparing == true ? ComparisonText.stop : ComparisonText.compare) {
            model?.toggleComparison()
        }
        .keyboardShortcut(KeyEquivalent(Character(ComparisonKey.compare)), modifiers: [])
        .disabled(!canByKey { $0.canCompare })
        Button(ComparisonText.switchTitle(active: menu?.state.comparisonActive)) {
            model?.switchComparisonSide()
        }
        .keyboardShortcut(KeyEquivalent(Character(ComparisonKey.switchSide)), modifiers: [])
        .disabled(!canByKey { $0.isComparing })
        // No shortcut: rarely changed.
        Toggle(ComparisonText.link, isOn: Binding(
            get: { menu?.state.linksComparison ?? true },
            set: { model?.setComparisonLinked($0) }
        ))
        .disabled(!can { $0.isComparing })
    }

    /// ⌘= / ⌘−: thumbnails in the grid, zoom steps in the loupe.
    private func resize(larger: Bool) {
        guard let model else { return }
        if model.mode == .loupe {
            NotificationCenter.default.post(name: .loupeShouldStepZoom, object: model,
                                            userInfo: [LoupeZoomStep.zoomInKey: larger])
        } else {
            model.resizeThumbnails(by: larger ? 1.2 : 1 / 1.2)
        }
    }

    private func show(_ tab: InspectorTab) {
        guard let model else { return }
        model.showsInspector = true
        model.inspectorTab = tab
    }

    // MARK: Photo

    private var photoCommands: some Commands {
        CommandMenu("Photo") {
            Menu("Rating") {
                Button("No Rating") { cull(.setRating(.unrated)) }
                    .keyboardShortcut("0", modifiers: [])
                ForEach(1...5, id: \.self) { stars in
                    Button(RatingText.stars(stars)) { cull(.setRating(Rating(clamping: stars))) }
                        .keyboardShortcut(KeyEquivalent(Character(String(stars))), modifiers: [])
                }
                Divider()
                Button("Raise Rating") { cull(.adjustRating(1)) }
                    .keyboardShortcut("]", modifiers: [])
                Button("Lower Rating") { cull(.adjustRating(-1)) }
                    .keyboardShortcut("[", modifiers: [])
            }
            .disabled(!canByKey { $0.hasTargets })
            Menu("Flag") {
                Button("Pick") { cull(.setFlag(.picked)) }
                    .keyboardShortcut("p", modifiers: [])
                Button("Reject") { cull(.setFlag(.rejected)) }
                    .keyboardShortcut("x", modifiers: [])
                Button("Clear Flag") { cull(.setFlag(.none)) }
                    .keyboardShortcut("u", modifiers: [])
            }
            .disabled(!canByKey { $0.hasTargets })
            Menu("Color Label") {
                ForEach(ColorLabel.allCases, id: \.self) { label in
                    Button(ColorLabelText.name(label)) { cull(.setColorLabel(label)) }
                        .keyboardShortcut(KeyEquivalent(Character(String(label.rawValue))), modifiers: .option)
                }
            }
            .disabled(!canByKey { $0.hasTargets })
            Toggle("Advance After Rating", isOn: Binding(
                get: { menu?.state.autoAdvance ?? false },
                set: { model?.autoAdvance = $0 }
            ))
            .disabled(!can())
            Divider()
            Button("Add Keywords…") { model?.beginKeywordEntry() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!can { $0.hasTargets })
            Button("Suggest Keywords") { model?.suggestKeywordsForTargets() }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .disabled(!can { $0.hasTargets })
            Menu("Add to Album") {
                ForEach(menu?.state.albums ?? []) { album in
                    Button(album.album.name) { model?.addToAlbum(album.id) }
                }
            }
            .disabled(!can { $0.hasTargets && !$0.albums.isEmpty })
            Button("Remove from Album") { model?.removeFromCurrentAlbum() }
                .keyboardShortcut(.delete, modifiers: [])
                // While a spot is selected the loupe's ⌫ deletes it instead (healing design §6).
                .disabled(!canByKey { $0.hasTargets && $0.isInAlbum && !$0.isComparing && !$0.hasSelectedSpot })
            Divider()
            // Checkmarks for the file the pairs show, mixed when they differ (design.md I14).
            Menu("RAW+JPEG Pair") {
                pairToggle(String(localized: "Show the RAW File"), raw: true)
                pairToggle(String(localized: "Show the JPEG or HEIC File"), raw: false)
            }
            .disabled(!can { $0.pairDisplay != nil })
        }
    }

    /// On while the inspector shows `tab`; choosing it shows that tab.
    private func tabBinding(_ tab: InspectorTab) -> Binding<Bool> {
        Binding(get: { menu?.state.showsInspector == true && menu?.state.inspectorTab == tab },
                set: { _ in show(tab) })
    }

    /// A RAW+JPEG Pair item. `Toggle(sources:)` is SwiftUI's only way to a
    /// mixed state: one source per state shown (on and off for mixed), and
    /// only the first one's setter acts, so a choice runs once.
    private func pairToggle(_ title: String, raw: Bool) -> some View {
        let display = can() ? menu?.state.pairDisplay : nil
        let values: [Bool] = switch display.map({ raw ? $0.raw : $0.companion }) {
        case .on: [true]
        case .mixed: [true, false]
        case .off, nil: [false]
        }
        let sources = values.enumerated().map { index, value in
            Binding(get: { value }, set: { _ in if index == 0 { model?.showPairFile(raw: raw) } })
        }
        return Toggle(sources: sources, isOn: \.self) { Text(title) }
    }

    /// Batch adjust commands: the grid's selected photos, or the loupe's photo
    /// outside a crop session.
    private func adjustsTargets(_ state: LibraryMenuState) -> Bool {
        state.mode == .grid ? state.targetsIncludePhoto : state.canEditLoupePhoto && !state.isCropping
    }

    /// Adjust ▸ Spots ▸ (healing design §6). The submenu's title stays enabled
    /// (D-Q5); items that can't act are listed and dimmed.
    private var spotsMenu: some View {
        Menu(SpotText.title) {
            Button(menu?.state.isEditingSpots == true ? SpotText.finishEditing : SpotText.editSpots) {
                model?.toggleEditingSpots()
            }
            .keyboardShortcut("h", modifiers: [])
            .disabled(!canByKey { $0.canEditSpots || $0.isEditingSpots })
            Button(menu?.state.showsSpotOverlay == true ? SpotText.hideOverlay : SpotText.showOverlay) {
                model?.toggleSpotOverlay()
            }
            .keyboardShortcut("v", modifiers: [])
            .disabled(!canByKey { $0.isEditingSpots })
            Divider()
            Menu(String(localized: "Spot Mode", comment: "Adjust ▸ Spots ▸ submenu: Heal, Clone")) {
                ForEach(SpotMode.allCases, id: \.self) { mode in
                    Toggle(SpotText.mode(mode), isOn: Binding(get: { menu?.state.spotMode == mode },
                                                               set: { _ in model?.editor.setSpotMode(mode) }))
                }
            }
            .disabled(!can { $0.canEditSpots && ($0.isEditingSpots || $0.hasSelectedSpot) })
            Button(SpotText.chooseSource) { model?.editor.chooseSpotSourceAutomatically() }
                .disabled(!can { $0.hasSelectedSpot })
            Divider()
            Button(SpotText.selectNext) { model?.editor.selectSpot(next: true) }
                .disabled(!can { $0.isEditingSpots && $0.visibleSpotCount > 1 })
            Button(SpotText.selectPrevious) { model?.editor.selectSpot(next: false) }
                .disabled(!can { $0.isEditingSpots && $0.visibleSpotCount > 1 })
            Menu(SpotText.moveSpot) { nudgeItems(source: false) }
                .disabled(!canByKey { $0.hasSelectedSpot })
            Menu(String(localized: "Move Source", comment: "Adjust ▸ Spots ▸ submenu: moves the selected spot's source")) {
                nudgeItems(source: true)
            }
            .disabled(!canByKey { $0.hasSelectedSpot })
            Divider()
            // ⌫ is handled by the loupe while a spot is selected, and shown on no item (design §6).
            Button(SpotText.delete) { model?.editor.deleteSelectedSpot() }
                .disabled(!can { $0.hasSelectedSpot })
            Button(SpotText.deleteAll) { model?.editor.deleteAllSpots() }
                .disabled(!can { $0.canEditLoupePhoto && !$0.isCropping && !$0.isComparing && $0.spotCount > 0 })
        }
    }

    /// Adjust ▸ Black & White ▸ (bw-module design §8): the loupe photo only.
    /// The submenu's title stays enabled (D-Q5); its items are dimmed when
    /// they can't act. No keyboard shortcuts.
    private var blackAndWhiteMenu: some View {
        let canEdit: (LibraryMenuState) -> Bool = { $0.canEditLoupePhoto && !$0.isCropping && !$0.isComparing }
        let state = can(canEdit) ? menu?.state : nil
        return Menu(BlackAndWhiteText.title) {
            Button(BlackAndWhiteText.turn(on: state?.blackAndWhiteApplies != true)) {
                model?.editor.toggleBlackAndWhite()
            }
            .disabled(!can(canEdit))
            Divider()
            ForEach(BlackAndWhite.Filter.allCases, id: \.self) { filter in
                Toggle(BlackAndWhiteText.menuItem(filter),
                       isOn: Binding(get: { state?.blackAndWhiteQuickSet == filter },
                                     set: { _ in model?.editor.chooseBlackAndWhite(filter) }))
                    .disabled(!can(canEdit))
            }
            Divider()
            Toggle(BlackAndWhiteText.noFilter, isOn: Binding(get: { state?.blackAndWhiteHasNoFilter == true },
                                                             set: { _ in model?.editor.clearBlackAndWhiteFilters() }))
                .disabled(!can(canEdit))
        }
    }

    /// Adjust ▸ Video ▸ (video-editing-export design §2): after Reset Crop /
    /// Rotate, as trim is to time what Crop is to the frame. The title stays
    /// enabled; items that can't act are dimmed. I and O are bare keys the
    /// video loupe's event monitor handles.
    private var videoMenu: some View {
        Menu(VideoText.videoMenu) {
            Button(VideoText.trimMenu) { model?.trimVideo() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(!can { $0.canTrim && !$0.isTrimming })
            Button(VideoText.setInPoint) { model?.video.setInPoint() }
                .keyboardShortcut("i", modifiers: [])
                .disabled(!canByKey { $0.canSetTrimPoints })
            Button(VideoText.setOutPoint) { model?.video.setOutPoint() }
                .keyboardShortcut("o", modifiers: [])
                .disabled(!canByKey { $0.canSetTrimPoints })
            Button(VideoText.resetTrim) { model?.video.resetTrim() }
                .disabled(!can { $0.canResetTrim })
            Divider()
            // Looks (design §2, §10.2): every targeted video, one undo step.
            Button(VideoText.removeLook) { model?.removeLookFromTargets() }
                .disabled(!can { $0.canRemoveLook })
            Divider()
            // Audio (design §11): the loupe's video only.
            Toggle(VideoText.originalSound, isOn: Binding(get: { menu?.state.keepsOriginalSound == true },
                                                          set: { model?.video.setKeepsOriginal($0) }))
                .disabled(!can { $0.canChangeOriginalSound })
            Button(menu?.state.hasAddedAudio == true ? VideoText.replaceAudioFile : VideoText.addAudioFile) {
                model?.video.chooseAudioFile()
            }
            .disabled(!can { $0.canAddAudio })
            Button(VideoText.removeAudioFile) { model?.video.removeAudioFile() }
                .disabled(!can { $0.canRemoveAudioFile })
        }
    }

    /// Left, Right, Up, Down on ⌥ (the spot) or ⌥⌘ (its source) arrows.
    @ViewBuilder
    private func nudgeItems(source: Bool) -> some View {
        let modifiers: EventModifiers = source ? [.option, .command] : .option
        Button(String(localized: "Left", comment: "Adjust ▸ Spots ▸ Move Spot / Move Source item")) {
            nudge(.left, source: source)
        }
        .keyboardShortcut(.leftArrow, modifiers: modifiers)
        Button(String(localized: "Right", comment: "Adjust ▸ Spots ▸ Move Spot / Move Source item")) {
            nudge(.right, source: source)
        }
        .keyboardShortcut(.rightArrow, modifiers: modifiers)
        Button(String(localized: "Up", comment: "Adjust ▸ Spots ▸ Move Spot / Move Source item")) {
            nudge(.up, source: source)
        }
        .keyboardShortcut(.upArrow, modifiers: modifiers)
        Button(String(localized: "Down", comment: "Adjust ▸ Spots ▸ Move Spot / Move Source item")) {
            nudge(.down, source: source)
        }
        .keyboardShortcut(.downArrow, modifiers: modifiers)
    }

    /// A key held down repeats into one undo step, saved when the loupe sees
    /// the key go up; an item chosen with the mouse is one step at once
    /// (code review C1).
    private func nudge(_ direction: LibraryModel.SpotNudge, source: Bool) {
        guard let model else { return }
        let event = NSApp.currentEvent
        model.nudgeSpot(direction, source: source, large: event?.modifierFlags.contains(.shift) ?? false)
        if event?.type != .keyDown { model.editor.commitSpotNudge() }
    }

    private func cull(_ action: CullingAction) {
        model?.perform(action)
    }

    // MARK: Adjust

    private var adjustCommands: some Commands {
        CommandMenu("Adjust") {
            Button(CopyAdjustmentsText.menuItem) { model?.openCopySheet() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!can { $0.canCopyAdjustments })
            Button("Paste Adjustments") { model?.pasteAdjustments() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(!can { $0.hasCopiedAdjustments && $0.targetsIncludePhoto && !$0.isComparing })
            Menu("Apply Preset") {
                ForEach(menu?.state.presetCollections ?? []) { collection in
                    if collection.name.isEmpty {
                        ForEach(collection.presets) { preset in
                            Button(preset.name) { model?.applyAdjustmentPreset(preset) }
                        }
                    } else {
                        Menu(collection.name) {
                            ForEach(collection.presets) { preset in
                                Button(preset.name) { model?.applyAdjustmentPreset(preset) }
                            }
                        }
                    }
                }
            }
            // Photos and videos (design §10.2). No editing while comparing: the other adjust items are off with the editor.
            .disabled(!can { $0.canApplyPreset })
            Divider()
            // The photo's HDR choice (issue #282, design §2.2): dimmed, as Turn On HDR, where it can't change.
            Button(menu?.state.hdrIsOn == true ? HDRText.turnOff : HDRText.turnOn) {
                if let editor = model?.editor { editor.setHDR(!editor.adjustments.hdrIsOn) }
            }
            .disabled(!can { $0.canSetHDR })
            Button("Auto Tone") { model?.autoTone() }
                .disabled(!can(adjustsTargets))
            blackAndWhiteMenu
            Button("Reset All Adjustments") { model?.resetAllAdjustments() }
                .disabled(!can { $0.canResetAll })
            Divider()
            Button(menu?.state.isCropping == true ? String(localized: "Finish Cropping") : String(localized: "Crop")) {
                model?.crop()
            }
            .keyboardShortcut("c", modifiers: [])
            .disabled(!canByKey { $0.mode == .grid ? $0.focusedIsPhoto : $0.canEditLoupePhoto })
            Button("Reset Crop") { model?.editor.resetCrop() }
                .disabled(!can { $0.canResetCrop })
            Button("Rotate Left") { model?.rotate(clockwise: false) }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!can { $0.mode == .grid ? $0.targetsIncludePhoto : $0.canEditLoupePhoto })
            Button("Rotate Right") { model?.rotate(clockwise: true) }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!can { $0.mode == .grid ? $0.targetsIncludePhoto : $0.canEditLoupePhoto })
            videoMenu
            spotsMenu
            Menu("New Mask") {
                ForEach(MaskShapeKind.allCases, id: \.self) { kind in
                    Button(kind.title) { model?.editor.addMask(kind) }
                }
                // Found in the photo, under a divider (ai-masks design §11).
                Divider()
                ForEach(MaskDetectionKind.allCases, id: \.self) { kind in
                    Button(kind.title) { model?.editor.addDetectionMask(kind) }
                        .disabled(!can { $0.canDetectMask })
                }
                // Recorded by the camera, only for the kinds the photo has, under a
                // header (portrait-depth-mattes design §2, §8): absent otherwise.
                if let kinds = menu?.state.cameraMatteKinds, !kinds.isEmpty {
                    Divider()
                    Section(CameraMatteText.header) {
                        ForEach(kinds, id: \.self) { kind in
                            Button(kind.title) { model?.editor.addCameraMask(kind) }
                                .disabled(!can { $0.canDetectMask })
                        }
                    }
                }
            }
            .disabled(!can { $0.canAddMask })
            // Before the overlay: the three "look at" toggles stay together (review I2).
            Button(MaskDetectionText.updateDetection) {
                if let id = model?.editor.selectedMaskID { model?.editor.updateDetection(mask: id) }
            }
            .disabled(!can { $0.canUpdateDetection })
            // The Masks heading's eye button (design.md N7).
            Button(menu?.state.showsMaskOverlay == true ? String(localized: "Hide Mask Overlay")
                                                        : String(localized: "Show Mask Overlay")) {
                model?.editor.showsMaskOverlay.toggle()
            }
            .disabled(!can { $0.hasSelectedMask })
            // The two "see a mask in the loupe" items together (sharpen-mask-preview design §3).
            Button(menu?.state.showsSharpeningMap == true ? SharpeningMapText.menuTitle.hide
                                                          : SharpeningMapText.menuTitle.show) {
                model?.toggleSharpeningMap(from: .menu)
            }
            .disabled(!can { $0.canShowSharpeningMap })
            Button(menu?.state.showsFringeMap == true ? LensText.menuTitle.hide : LensText.menuTitle.show) {
                model?.toggleFringeMap(from: .menu)
            }
            .disabled(!can { $0.canShowFringeMap })
            Divider()
            Button("Save Adjustments as Preset…") { model?.presetLibrary.promptToSave() }
                .disabled(!can { $0.canSaveAsPreset })
            Button("Import Presets…") { model?.presetLibrary.chooseImport() }
                .disabled(!can())
            Button("Manage Presets…") { model?.showsPresetSheet = true }
                .disabled(!can())
            // Preset items, then the look-up table items (design.md N5, D-Q4).
            Divider()
            Button("Import Look-Up Tables…") { model?.lookTableLibrary.chooseImportFromMenu() }
                .disabled(!can())
            Button("Browse Look-Up Tables…") { model?.showsLookTableSheet = true }
                .disabled(!can())
        }
    }
}
