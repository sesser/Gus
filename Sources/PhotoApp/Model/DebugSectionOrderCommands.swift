#if DEBUG_SCRIPT
import AppKit
import PhotoCore
import PhotoUI

/// The Adjust tab's section order, its headings' menus and the Settings
/// window, for scripted checks (issue #436). A `<heading>` is a section's
/// saved name (presets, crop, spots, develop, tone, colorMixer,
/// blackAndWhite, colorGrading, details, lens, masks, effects) or, for any
/// other inspector heading, its title as one word (Look, Keywords).
///
///     sectionorder set <name>,<name>,…   (as Settings would save it; a list short of sections is completed by R7)
///     sectionorder restore               (Restore Defaults)
///     heading press <heading>            (a click on the heading's title: folds or unfolds it)
///     contextmenu heading <heading> [<item>]   (prints the heading's context menu, or runs that item of it)
///     settings open|close                (the app menu's Settings…, and the window's close button)
///     settings pane general|adjust       (the Settings toolbar's item)
///     settings select <name>             (gives the list the keyboard and selects that section's row, as a click does)
///     settings click <button title>      (a mouse click on Move Up, Move Down or Restore Defaults)
///     settings buttons | print | snapshot <file.png>
///
///     await settings closed|general|adjust
///     await sections <name>,…            (the tab has drawn these headings, as `expect sections` reads them)
///     expect sections <name>,…           the headings on screen in the inspector, top to bottom
///     expect sectionorder <name>,…       the order as the model holds it, which the Settings list draws
///     expect headingstate <heading> open|folded
///     expect headingmenu <heading> <item>,…   its context menu's items in order, `-` for a separator
///     expect settings closed|general|adjust   read from the window on screen: its title is the pane's
///     expect settingsrow <name>|-        the row selected in the Settings list
///     expect settingsfocus list|-        whether the Settings list has the keyboard
///     expect settingsenabled <title>,…|-  the Settings pane's enabled buttons
///     expect cropping yes|no             a crop is in use
@MainActor
enum DebugSectionOrderCommands {
    // MARK: Commands

    static func sectionOrder(_ words: [String], model: LibraryModel) async {
        switch words.first {
        case "set" where words.count == 2:
            let names = words[1].split(separator: ",").map(String.init)
            if let unknown = names.first(where: { AdjustTabSection(rawValue: $0) == nil }) {
                DebugScriptChecks.fail(.usage("sectionorder: no section '\(unknown)'"))
            }
            model.adjustSections.set(AdjustSectionOrder(saved: names))
        case "restore" where words.count == 1:
            model.adjustSections.restoreDefaults()
        default:
            DebugScriptChecks.fail(.usage("sectionorder takes set <names> or restore"))
        }
        // Until the tab has drawn the order, two seconds at most; `expect sections` then checks it.
        let order = model.adjustSections.sections.map(\.rawValue)
        _ = await DebugScriptCheck.wait(timeout: .seconds(2)) {
            let shown = shownHeadings()
            return shown.count != order.count || shown == order
        }
    }

    static func heading(_ words: [String]) async {
        guard words.count == 2, words[0] == "press" else {
            DebugScriptChecks.fail(.usage("heading takes press <heading>"))
        }
        guard let button = headingButton(words[1]) else {
            DebugScriptChecks.fail(.usage("no heading '\(words[1])' on screen"))
        }
        let before = button.toolTip
        button.performClick(nil)
        _ = await DebugScriptCheck.wait(timeout: .seconds(2)) { button.toolTip != before }
    }

    static func settings(_ words: [String], model: LibraryModel) async {
        let rest = Array(words.dropFirst())
        switch words.first {
        case "open":
            openSettings()
            _ = await DebugScriptCheck.wait(timeout: .seconds(10)) { !settingsWindows.isEmpty }
        case "close":
            settingsWindows.forEach { $0.performClose(nil) }
            _ = await DebugScriptCheck.wait(timeout: .seconds(10)) { settingsWindows.isEmpty }
        case "pane" where rest.count == 1:
            let title = rest[0].capitalized
            guard let item = settingsWindow?.toolbar?.items.first(where: { $0.label == title }), let action = item.action else {
                DebugScriptChecks.fail(.usage("settings: no pane '\(rest[0])' to show"))
            }
            NSApp.sendAction(action, to: item.target, from: item)
            _ = await DebugScriptCheck.wait(timeout: .seconds(10)) { pane == rest[0] }
        case "select" where rest.count == 1:
            guard let table = settingsTable,
                  let row = model.adjustSections.sections.firstIndex(where: { $0.rawValue == rest[0] }) else {
                DebugScriptChecks.fail(.usage("settings: no row '\(rest[0])' on screen"))
            }
            settingsWindow?.makeFirstResponder(table)
            table.selectRowIndexes([row], byExtendingSelection: false)
            try? await Task.sleep(for: .milliseconds(300))
        case "click" where !rest.isEmpty:
            let title = rest.joined(separator: " ")
            guard let window = settingsWindow, let button = settingsButtons.first(where: { $0.title == title }) else {
                DebugScriptChecks.fail(.usage("settings: no button '\(title)'"))
            }
            let frame = button.convert(button.bounds, to: nil)
            DebugScript.postClick(at: NSPoint(x: frame.midX, y: frame.midY), in: window)
            try? await Task.sleep(for: .milliseconds(500))
        case "buttons":
            if let window = settingsWindow, let root = window.contentView?.superview {
                DebugScript.printButtons(in: root, window: window)
            }
        case "print":
            printSettings(model: model)
        case "snapshot" where rest.count == 1:
            guard let window = settingsWindow else {
                print("debug-script: no Settings window to snapshot")
                return
            }
            WindowSnapshot.write(window, to: URL(fileURLWithPath: (rest[0] as NSString).expandingTildeInPath))
        default:
            DebugScriptChecks.fail(.usage("settings takes open, close, pane <name>, select <name>, click <title>, "
                                          + "buttons, print or snapshot <file>"))
        }
    }

    /// `contextmenu heading <heading> …`: the heading's context menu, from the
    /// view that gives a right-click on its title one.
    static func contextMenu(of name: String) -> NSMenu? {
        guard let button = headingButton(name), let window = button.window else { return nil }
        // A heading scrolled out of the window gets no menu.
        button.scrollToVisible(button.bounds)
        let frame = button.convert(button.bounds, to: nil)
        guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: frame.midX, y: frame.midY),
                                             modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                             clickCount: 1, pressure: 1) else { return nil }
        var view: NSView? = button
        while let candidate = view {
            if let menu = candidate.menu(for: event) { return menu }
            view = candidate.superview
        }
        return nil
    }

    // MARK: Checks

    static func conditions() -> [String: DebugScriptChecks.Condition] {
        [
            "settings": .init(arguments: 1) { arguments in
                let wanted = arguments[0]
                return { pane == wanted }
            },
            "sections": .init(arguments: 1) { arguments in
                let wanted = arguments[0]
                return { list(shownHeadings()) == wanted }
            },
        ]
    }

    static func queries(model: LibraryModel) -> [String: DebugScriptChecks.Query] {
        [
            "sections": .init { _ in list(shownHeadings()) },
            "sectionorder": .init { _ in list(model.adjustSections.sections.map(\.rawValue)) },
            "headingstate": .init(arguments: 1) { arguments throws(DebugScriptCheck.Failure) in
                guard let button = headingButton(arguments[0]) else {
                    throw .usage("no heading '\(arguments[0])' on screen")
                }
                return button.toolTip == String(localized: "Collapse") ? "open" : "folded"
            },
            "headingmenu": .init(arguments: 1) { arguments throws(DebugScriptCheck.Failure) in
                guard let menu = contextMenu(of: arguments[0]) else {
                    throw .usage("no context menu for heading '\(arguments[0])'")
                }
                return list(menu.items.map { $0.isSeparatorItem ? "-" : $0.title })
            },
            "settings": .init { _ in pane },
            "settingsrow": .init { _ in
                guard let row = settingsTable?.selectedRow, model.adjustSections.sections.indices.contains(row) else {
                    return "-"
                }
                return model.adjustSections.sections[row].rawValue
            },
            "settingsfocus": .init { _ in
                settingsTable.map { $0 === settingsWindow?.firstResponder } == true ? "list" : "-"
            },
            "settingsenabled": .init { _ in list(settingsButtons.filter(\.isEnabled).map(\.title)) },
            "cropping": .init { _ in model.editor.cropSession == nil ? "no" : "yes" },
        ]
    }

    private static func list(_ names: [String]) -> String {
        names.isEmpty ? "-" : names.joined(separator: ",")
    }

    // MARK: Headings

    /// The inspector's heading buttons on screen, top to bottom.
    private static var headingButtons: [NSButton] {
        guard let root = DebugScript.window?.contentView else { return [] }
        return views(NSButton.self, in: root)
            .filter { $0.identifier == AppKitButton.headingIdentifier && !$0.isHiddenOrHasHiddenAncestor }
            .sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }
    }

    private static func headingButton(_ name: String) -> NSButton? {
        let title = AdjustTabSection(rawValue: name).map(AdjustText.heading) ?? name
        return headingButtons.first { $0.title == title }
    }

    private static func shownHeadings() -> [String] {
        headingButtons.map { button in
            AdjustTabSection.allCases.first { AdjustText.heading($0) == button.title }?.rawValue ?? button.title
        }
    }

    // MARK: Settings

    /// SwiftUI's Settings window, which the script's other commands leave alone.
    static func isSettings(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.contains("Settings") == true
    }

    private static var settingsWindows: [NSWindow] {
        NSApp.windows.filter { isSettings($0) && $0.isVisible }
    }

    private static var settingsWindow: NSWindow? { settingsWindows.first }

    /// The pane the window on screen is named for, `closed` with none.
    private static var pane: String {
        let windows = settingsWindows
        guard windows.count < 2 else { return "\(windows.count)-windows" }
        return windows.first.map { $0.title.lowercased() } ?? "closed"
    }

    private static var settingsTable: NSTableView? {
        settingsWindow?.contentView.flatMap { views(NSTableView.self, in: $0).first }
    }

    /// The Adjust pane's buttons, left to right.
    private static var settingsButtons: [NSButton] {
        guard let root = settingsWindow?.contentView else { return [] }
        return views(AppKitButton.Button.self, in: root)
            .filter { !$0.isHiddenOrHasHiddenAncestor }
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
    }

    /// The app menu's Settings… item, by its ⌘, shortcut.
    private static func openSettings() {
        guard let menu = NSApp.mainMenu?.items.first?.submenu else { return }
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        guard let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) else {
            print("debug-script: no Settings item in the app menu")
            return
        }
        menu.performActionForItem(at: index)
    }

    private static func printSettings(model: LibraryModel) {
        let windows = settingsWindows
        guard let window = windows.first else {
            print("debug-script: settings closed")
            return
        }
        var list = ""
        if let table = settingsTable, let clip = table.enclosingScrollView?.contentView {
            let selected = model.adjustSections.sections.indices.contains(table.selectedRow)
                ? model.adjustSections.sections[table.selectedRow].rawValue : "-"
            list = " rows \(table.numberOfRows) selected \(selected)"
                + " content \(Int(table.frame.height)) visible \(Int(clip.bounds.height))"
        }
        let size = window.contentView?.frame.size ?? .zero
        print("debug-script: settings '\(window.title)' windows \(windows.count) size \(Int(size.width))x\(Int(size.height))" + list)
    }

    private static func views<V: NSView>(_ type: V.Type, in view: NSView) -> [V] {
        ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }
}
#endif
