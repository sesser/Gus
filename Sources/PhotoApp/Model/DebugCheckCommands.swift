#if DEBUG_SCRIPT
import AppKit
import PhotoCore
import PhotoUI

/// The library app's `await` conditions and `expect` queries (issue #403;
/// the rules are `DebugScriptCheck`'s, the shared `file` and `files` are
/// `DebugScriptChecks`'). `print <query> [<argument>]` shows a query's value
/// as `expect` reads it, except `print items`, `print selection`, `print
/// projects` and `print undo`, whose older lines `DebugScript` keeps for the
/// scripts that read them. `print` never ends the run: a query it can't read
/// prints why (`DebugScriptCheck.printLine`).
///
///     await grid       the library is loaded and the grid shows every item of the list
///     await keyboard   the grid, the loupe or the video loupe has the keyboard, so `key` reaches it
///     await writes     the window's write chain has nothing queued or running (culling, edits, undo: what the
///                      window saves) and no reload of the list is under way, the one after a failed save included;
///                      not sidecar sync, imports or exports
///     await loupe      the loupe shows a picture of the focused photo (a rendition of its edit, or live frames)
///     await render     the editor has loaded and asked for its first frame, nothing is rendering, measuring or
///                      waiting to, and a live frame is of the values on screen
///     await import     no folder import or import window copy is running
///     await export     no export is being asked for or running
///     await publish    no publish is running
///
///     expect items <n>             the photos the grid lists
///     expect library <n>           the photos in the library (the catalog's count the sidebar shows)
///     expect projects <n>          the projects in the sidebar
///     expect selection <n>         the photos selected
///     expect focus <name>|-        the focused photo's name as the grid shows it
///     expect mode grid|loupe
///     expect undo <name>|-         Edit ▸ Undo's action name; - when there is nothing to undo
///     expect redo <name>|-
///     expect rating <photo> <0-5>  a photo by its index or name (one word), as `focus` takes it
///     expect flag <photo> picked|rejected|none
///     expect label <photo> <0-7>   (0 none, 1 red … 7 gray)
///     expect adjust <name> <value> the open photo's value on screen, by the names `adjust` takes
///     expect preview yes|no        the focused photo has a preview of its current edit, in memory or on disk
@MainActor
enum DebugCheckCommands {
    static func checks(model: LibraryModel, window: @escaping @MainActor () -> NSWindow?) -> DebugScriptChecks {
        // The section order's and Settings window's own are in `DebugSectionOrderCommands`.
        DebugScriptChecks(conditions: conditions(model: model, window: window)
                            .merging(DebugSectionOrderCommands.conditions()) { own, _ in own },
                          queries: queries(model: model)
                            .merging(DebugSectionOrderCommands.queries(model: model)) { own, _ in own })
    }

    // MARK: Conditions

    private static func conditions(model: LibraryModel, window: @escaping @MainActor () -> NSWindow?)
        -> [String: DebugScriptChecks.Condition] {
        [
            "grid": .when {
                guard model.started, model.itemsAreLoaded,
                      let grid = window().flatMap({ descendant(of: PhotoCollectionView.self, in: $0.contentView) }),
                      grid.numberOfSections > 0 else { return false }
                return grid.numberOfItems(inSection: 0) == model.items.count
            },
            "keyboard": .when { model.browserHasKeyboard },
            "writes": .when { model.writes.isIdle && model.itemsAreLoaded && !model.isRestoringAfterFailedSave },
            "loupe": .when {
                guard model.mode == .loupe, let item = model.focusedItem,
                      let loupe = window().flatMap({ descendant(of: LoupeHostView.self, in: $0.contentView) })?.controller
                else { return false }
                return loupe.showsPicture(of: item)
            },
            "render": .when { model.editor.isRenderSettled },
            "import": .when { !model.folderImport.isRunning && !model.cardImport.isImporting && !model.cardImport.isCheckingBackup },
            "export": .when { !model.export.isExporting && !model.export.isRequesting },
            "publish": .when { !model.publish.isPublishing },
        ]
    }

    // MARK: Queries

    private static func queries(model: LibraryModel) -> [String: DebugScriptChecks.Query] {
        [
            "items": .init { _ in String(model.items.count) },
            "library": .init { _ in String(model.libraryCount) },
            "projects": .init { _ in String(model.projects.count) },
            "selection": .init { _ in String(model.selection.count) },
            "focus": .init { _ in model.focusedItem.map(PhotoName.display) ?? "-" },
            "mode": .init { _ in "\(model.mode)" },
            "undo": .init { _ in undoName(model.undoManager) },
            "redo": .init { _ in redoName(model.undoManager) },
            "rating": .init(arguments: 1) { arguments throws(DebugScriptCheck.Failure) in
                String(try item(arguments[0], in: model).rating.rawValue)
            },
            "flag": .init(arguments: 1) { arguments throws(DebugScriptCheck.Failure) in
                switch try item(arguments[0], in: model).flag {
                case .picked: "picked"
                case .rejected: "rejected"
                case .none: "none"
                }
            },
            "label": .init(arguments: 1) { arguments throws(DebugScriptCheck.Failure) in
                String(try item(arguments[0], in: model).colorLabel.rawValue)
            },
            "adjust": .init(arguments: 1) { arguments throws(DebugScriptCheck.Failure) in
                guard let keyPath = DebugAdjustCommands.numbers[arguments[0]] else {
                    throw .usage("unknown adjustment '\(arguments[0])'")
                }
                let editor = model.editor
                guard editor.state == .ready else { return "no photo open (editor \(editor.state))" }
                return number(editor.adjustments[keyPath: keyPath])
            },
            // The open photo's look-up table the library has no copy of (issue #397): its name, `-` for none.
            "missingtable": .init { _ in
                guard let name = model.editor.missingLookTableName else { return "-" }
                return name.isEmpty ? "(unnamed)" : name
            },
            "preview": .init { _ in
                guard let item = model.focusedItem, let request = model.previewRequest(for: item, tier: .preview) else {
                    return "no"
                }
                return model.previews.memoryCachedImage(for: request) != nil || model.previews.cache.contains(request.key)
                    ? "yes" : "no"
            },
        ]
    }

    /// Edit ▸ Undo's action name, `-` when there is nothing to undo.
    static func undoName(_ manager: UndoManager) -> String {
        manager.canUndo ? manager.undoActionName : "-"
    }

    static func redoName(_ manager: UndoManager) -> String {
        manager.canRedo ? manager.redoActionName : "-"
    }

    /// The index of a photo named by its index in the list or by its name as
    /// the grid shows it (`focus`'s argument).
    static func index(of word: String, in model: LibraryModel) -> Int? {
        if let index = Int(word) { return model.items.indices.contains(index) ? index : nil }
        return model.items.firstIndex { PhotoName.display($0) == word }
    }

    private static func item(_ word: String, in model: LibraryModel) throws(DebugScriptCheck.Failure) -> CatalogItem {
        guard let index = index(of: word, in: model) else {
            throw .usage("no photo '\(word)' in the list of \(model.items.count)")
        }
        return model.items[index]
    }

    /// A value as the script writes one: no trailing zeros, no exponent for ordinary values.
    private static func number(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
    }

    private static func descendant<V: NSView>(of type: V.Type, in view: NSView?) -> V? {
        guard let view else { return nil }
        if let match = view as? V { return match }
        for subview in view.subviews {
            if let match = descendant(of: type, in: subview) { return match }
        }
        return nil
    }
}
#endif
