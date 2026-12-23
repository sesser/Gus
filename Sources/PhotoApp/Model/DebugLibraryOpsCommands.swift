#if DEBUG_SCRIPT
import AppKit
import PhotoCore
import PhotoUI

/// Debug-script commands for Rename, Show in Finder and the removals
/// (docs/features/library-ops); `DebugScript` lists them.
@MainActor
enum DebugLibraryOpsCommands {
    /// `alert`: the texts and buttons of the alert or sheet on the library
    /// window, each button with its key equivalent (`return` is the default
    /// button). `alert press <title>` clicks one and waits for a removal it
    /// starts to end; `alert key <key>` sends a key to it (return, escape,
    /// space, cmd+.) the way the key window would get it.
    ///
    /// The command works on whatever sheet is up, so `press` and `key` open
    /// an undo group around the answer, as `DebugScript` does for commands
    /// that change the library (Delete on an album's confirmation registers
    /// an undo step). Not for a removal's confirmation: a removal registers
    /// nothing and clears the stack, which must not happen inside a group.
    static func alert(_ words: [String], window: NSWindow?, model: LibraryModel) async {
        guard let sheet = window?.attachedSheet, let content = sheet.contentView else {
            print("debug-script: alert none")
            return
        }
        var texts: [String] = []
        var buttons: [NSButton] = []
        func visit(_ view: NSView) {
            if let button = view as? NSButton, !button.isHidden, !button.title.isEmpty {
                buttons.append(button)
            } else if let field = view as? NSTextField, !field.isEditable, !field.stringValue.isEmpty {
                texts.append(field.stringValue)
            }
            view.subviews.forEach(visit)
        }
        visit(content)
        switch words.first {
        case "press":
            let title = words.dropFirst().joined(separator: " ")
            guard let button = buttons.first(where: { $0.title == title }) else {
                print("debug-script: alert has no button \(title)")
                return
            }
            // Cancel on the lens frame question records nothing: no group, or it would be an empty undo step.
            let recordsNothing = model.editor.isAskingLensFrame && title == LensCorrectionText.cancel
            await answering(model, grouped: !recordsNothing) {
                button.performClick(nil)
                await settle(model, window: window)
            }
        case "key":
            guard let event = keyEvent(words.dropFirst().first ?? "", in: sheet) else { return }
            // On the lens frame question only Return (Change) records a step.
            let recordsNothing = model.editor.isAskingLensFrame && words.dropFirst().first != "return"
            await answering(model, grouped: !recordsNothing) {
                // Return presses the sheet's default button, as AppKit does for a key
                // window (a scripted process has none, issue #87's status.md).
                if words.dropFirst().first == "return", let cell = sheet.defaultButtonCell, cell.isEnabled {
                    cell.performClick(nil)
                // A key equivalent first, as the application offers it to the key window; then the key itself.
                } else if !sheet.performKeyEquivalent(with: event) { sheet.sendEvent(event) }
                await settle(model, window: window)
            }
            print("debug-script: alert after key \(words.dropFirst().first ?? "") \(window?.attachedSheet == nil ? "closed" : "open")")
        default:
            for text in texts { print("debug-script: alert text \(text)") }
            for button in buttons {
                let key = switch button.keyEquivalent {
                case "\r": "return"
                case "\u{1B}": "escape"
                case "": "none"
                default: button.keyEquivalent
                }
                // An alert's sheet holds its default button as the window's default button cell.
                let isDefault = sheet.defaultButtonCell != nil && sheet.defaultButtonCell === button.cell
                print("debug-script: alert button '\(button.title)' key \(key)\(isDefault ? " default" : "")"
                      + (button.hasDestructiveAction ? " destructive" : ""))
            }
        }
    }

    /// Waits for the alert's answer to be handled and, once the alert has
    /// closed, for a removal it started to end.
    /// Runs `answer` (a click or a key in the sheet, and the wait for what it
    /// starts) inside an undo group, unless the sheet is a removal's
    /// confirmation. The script runs with `groupsByEvent` off, so an undo
    /// step registered outside a group raises.
    private static func answering(_ model: LibraryModel, grouped asked: Bool = true, _ answer: () async -> Void) async {
        let grouped = asked && model.pendingRemoval == nil
        if grouped { model.undoManager.beginUndoGrouping() }
        await answer()
        // A paste or preset confirmed here may go on to measure before it saves.
        if grouped { await DebugScript.waitForBatchWork(model) }
        if grouped { model.undoManager.endUndoGrouping() }
    }

    /// Prints how long a removal ran when Activity showed its job.
    private static func settle(_ model: LibraryModel, window: NSWindow?) async {
        let start = ContinuousClock.now
        var job: RemovalJob?
        try? await Task.sleep(for: .milliseconds(400))
        while model.isRemoving, window?.attachedSheet == nil {
            job = model.removalJob ?? job
            try? await Task.sleep(for: .milliseconds(50))
        }
        if let job {
            let seconds = Double((ContinuousClock.now - start).components.attoseconds) / 1e18
                + Double((ContinuousClock.now - start).components.seconds)
            print(String(format: "debug-script: removal ran %.1f s, Activity job '%@'%@", seconds, job.title,
                         job.detail.map { " detail '\($0)'" } ?? ""))
        }
        try? await Task.sleep(for: .milliseconds(600))
    }

    private static func keyEvent(_ spec: String, in window: NSWindow) -> NSEvent? {
        let keys: [String: (UInt16, String, NSEvent.ModifierFlags)] = [
            "return": (36, "\r", []), "escape": (53, "\u{1B}", []), "cmd+.": (47, ".", .command), "space": (49, " ", []),
        ]
        guard let (code, characters, flags) = keys[spec] else {
            print("debug-script: alert key takes return, escape, space or cmd+.")
            return nil
        }
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                isARepeat: false, keyCode: code)
    }

    /// `removal fail on|off`: makes removals fail, as a damaged catalog
    /// would, to show that the catalog is left unchanged and Activity says
    /// so. Temporary triggers on this process's writer connection: nothing is
    /// stored in the catalog file.
    static func removal(_ words: [String], model: LibraryModel) async {
        guard words.first == "fail" else {
            print("debug-script: removal takes fail on|off")
            return
        }
        let on = words.dropFirst().first != "off"
        do {
            try await model.catalog.database.write { db in
                for table in ["image", "project"] {
                    try db.execute(sql: "DROP TRIGGER IF EXISTS temp.debug_removal_failure_\(table)")
                    guard on else { continue }
                    try db.execute(sql: """
                        CREATE TEMP TRIGGER debug_removal_failure_\(table) BEFORE DELETE ON main.\(table)
                        BEGIN SELECT RAISE(ABORT, 'forced removal failure'); END
                        """)
                }
            }
            print("debug-script: removal fail \(on ? "on" : "off")")
        } catch {
            print("debug-script: removal fail could not be set: \(error)")
        }
    }

    /// `sidebarfocus`: hands the keyboard to the sidebar's list, as a click on a row does.
    static func focusSidebar(_ model: LibraryModel) {
        guard let list = model.windowObserver.sidebarList(), let window = list.window else {
            print("debug-script: no sidebar list")
            return
        }
        window.makeFirstResponder(list)
    }

    /// `print projects`: each project's name, count and whether Show in
    /// Finder has a folder for it; the row being renamed and its field.
    static func printProjects(_ model: LibraryModel, window: NSWindow?) {
        let projects = model.projects.map { summary in
            "\(summary.project.name)=\(summary.versionCount)" + (model.canShowProjectInFinder(summary.id) ? " folder" : " nofolder")
        }
        var line = "debug-script: projects [" + projects.joined(separator: ", ") + "]"
        if case .project(let id) = model.sidebarSelection, let index = model.projects.firstIndex(where: { $0.id == id }) {
            line += " selected \(index)"
        }
        if case .project(let id) = model.sidebarRename?.item, let index = model.projects.firstIndex(where: { $0.id == id }) {
            line += " renaming \(index)" + renameField(window)
        }
        print(line + sidebarScroll(model))
    }

    /// `renamealbum [<n>]`: File ▸ Rename's action for the album selected in
    /// the sidebar, or the row menu's Rename on album n (in `print albums`'
    /// order), which need not be the selected one.
    static func renameAlbum(_ words: [String], model: LibraryModel) {
        if let index = words.first.flatMap(Int.init) {
            guard model.albums.indices.contains(index) else {
                print("debug-script: no album \(index)")
                return
            }
            model.beginSidebarRename(.album(model.albums[index].id))
        } else if case .album = model.sidebarSelection {
            model.beginSidebarRename(model.sidebarSelection)
        } else {
            print("debug-script: no album is selected")
        }
    }

    /// `print albums`: every album in the sidebar's order (the library's and
    /// the projects' together, by name), a project's with its project; the
    /// selected one and whether its row is in view; the row being renamed and
    /// its field; the title File ▸ Rename has for the sidebar's selection.
    static func printAlbums(_ model: LibraryModel, window: NSWindow?) {
        let albums = model.albums.map { summary in
            let project = summary.album.projectId.flatMap { id in model.projects.first { $0.id == id }?.project.name }
            return "\(summary.album.name)=\(summary.count)" + (project.map { " in \($0)" } ?? "")
        }
        var line = "debug-script: albums [" + albums.joined(separator: ", ") + "]"
        if case .album(let id) = model.sidebarSelection, let index = model.albums.firstIndex(where: { $0.id == id }) {
            line += " selected \(index)"
            // The table's selected row: where the sidebar draws the selection.
            if let table = model.windowObserver.sidebarList() as? NSTableView, table.selectedRow >= 0 {
                line += " row in view \(table.visibleRect.intersects(table.rect(ofRow: table.selectedRow)))"
            } else {
                line += " row not in the list"
            }
        }
        if case .album(let id) = model.sidebarRename?.item, let index = model.albums.firstIndex(where: { $0.id == id }) {
            line += " renaming \(index)" + renameField(window)
        }
        line += " | sidebar \(model.showsSidebar ? "shown" : "hidden")"
        line += " | File '\(LibraryCommands.renameTitle(for: LibraryMenuState(model).sidebarItem))'"
        print(line + sidebarScroll(model))
    }

    /// The field of the row being renamed: its text, what is selected in it,
    /// and whether it is in the visible part of the sidebar. The window's
    /// first responder is its field editor. (Its accessibility label is
    /// SwiftUI's and is not on the AppKit field, so it cannot be read here.)
    private static func renameField(_ window: NSWindow?) -> String {
        guard let editor = window?.firstResponder as? NSTextView else { return " field without the keyboard" }
        let range = editor.selectedRange()
        var line = " field '\(editor.string)' selected \(range.location)..<\(range.location + range.length)"
        if let field = editor.delegate as? NSTextField {
            if let scroll = field.enclosingScrollView {
                line += " in view \(scroll.documentVisibleRect.intersects(field.convert(field.bounds, to: scroll.documentView)))"
            }
        }
        return line
    }

    /// How far the sidebar is scrolled (a row out of view is scrolled to before it is renamed).
    private static func sidebarScroll(_ model: LibraryModel) -> String {
        guard let scroll = model.windowObserver.sidebarList()?.enclosingScrollView else { return "" }
        let visible = scroll.documentVisibleRect
        return " | sidebar shows \(Int(visible.minY))..<\(Int(visible.maxY)) of \(Int(scroll.documentView?.frame.height ?? 0))"
    }

    /// `print reveal`: what Show in Finder would hand to the Finder for the
    /// targets, without opening it.
    static func printReveal(_ model: LibraryModel) async {
        let outcome = await model.finderRevealOutcome()
        let names: String = outcome.urls.map(\.lastPathComponent).joined(separator: ", ")
        let parents: Set<URL> = Set(outcome.urls.map { $0.deletingLastPathComponent() })
        var line: String = "debug-script: reveal [\(names)]"
        line += " folders \(parents.count)"
        line += " offline \(outcome.offline) missing \(outcome.missing)"
        if outcome.skipped > 0 {
            line += " | \(LibraryOpsText.notShown(outcome))"
        }
        print(line)
    }

    /// `print removal`: whether a removal may start, whether one is asked
    /// for or running, and its Activity job.
    static func printRemoval(_ model: LibraryModel) {
        var job: String = "none"
        if let removalJob = model.removalJob {
            job = "'\(removalJob.title)'"
            if let detail = removalJob.detail {
                job += " '\(detail)'"
            }
        }
        var line: String = "debug-script: removal can start \(model.canRemoveFromLibrary)"
        line += " removing \(model.isRemoving)"
        line += " asking \(model.pendingRemoval != nil)"
        line += " job \(job)"
        print(line)
    }
}
#endif
