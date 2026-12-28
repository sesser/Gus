#if DEBUG_SCRIPT
import AppKit
import PhotoCore
import PhotoUI

/// `--debug-script "<commands>"`: drives the UI for development checks without
/// screen recording permission. Commands are separated by ";":
///
///     await <condition> [<argument>] [<seconds>]   (waits until it holds, 30 s at most: grid, keyboard, writes,
///                           loupe, render, import, export, publish, file <path>)
///     expect <query> [<argument>] <value>   (items, library, projects, selection, focus, mode, undo, redo,
///                           rating|flag|label <photo>, adjust <name>, preview, missingtable, file <path>, files <folder>,
///                           and those in DebugSectionOrderCommands;
///                           see DebugCheckCommands; `print <query> [<argument>]` shows the value it reads,
///                           but items, selection, projects and undo print their older lines)
///     wait <seconds>        snapshot <file.png>     key <key> [<key>…]
///     loupe | grid          size <points>           focus <index>|<file name without extension>
///     zoom                  project <n>|all         rating any|unrated|<1-5>
///     flag any|picked|rejected|unflagged|notrejected                 quit
///     search [<text>]       (the toolbar's search; empty clears)
///     sort captureDate|rating|fileName [asc|desc]
///     pairs grouped|separate  pairfile raw|jpeg     advance on|off
///     selectall             addkeywords <a, b>      keyentry      text <typed text>
///     history [wait|open|close|revert <n>]   (the loupe's History panel: prints its state and rows, newest first;
///                           open and close are View ▸ Show / Hide History's action; revert <n> clicks row n, 0-based)
///     undo | redo           inspector on|off        keyword <n>   (sidebar keyword n, 0-based)
///     merge sheet|format tiff|dng|start [nowait]|wait|stop|cancelsheet   (File ▸ Merge to HDR…; see
///                           DebugMergeCommands; `print merge` prints its state)
///     print <what>          (state for checks: selection, keywords, undo, suggestions, items, hdr, announcement,
///                           title (title, subtitle, filter and sort), activity, messages (every
///                           Activity row), empty (the browser's empty state), menustate (what the menus read),
///                           inspector (shown, tab, Keywords expanded), inspectorwidth [<folder>] (each
///                           inspector tab's visible width and how far its controls reach: `overflow` when
///                           wider; then each segmented control's width, need and verdict at the narrowest
///                           pane, and with a folder a drawing of each there, segmented-<n>.png),
///                           loupe [<x> <y>]: mode, magnification, visible rect, image point under x y)
///     suggest               (analyzes the selection and waits)      accept <keyword>
///     album <name>          (from the selection)    smartalbum <name>  (rating ≥ 3)     remove
///     projectalbum <name>   (an empty album in the project the sidebar points at)
///     sidebar album|smart|month <n> | builtin <name> | changed | all  sheet smart|album|none
///     checkdisk             (looks for outside changes and waits)   resolvedisk library|file
///     click <x> <y>         (mouse down and up through the event queue, in window points
///                           from the top left; launch with `open` so the window is key)
///     drag <x> <y> <x2> <y2> (mouse down, eight drags and up through the event queue, like click)
///     doubleclick <x> <y>   (two clicks, the second with a click count of 2; same coordinates as click)
///     optionscroll <x> <y> <lines>   (Option-scroll of a mouse wheel over a point in the loupe; positive zooms in)
///     hit <x> <y>           (prints the view under a point)
///     menuhover <x> <y> <item>[/<sub>] | end   (highlights a menu item; end closes the menu)
///     menukey <key> […]     (posts keys to the event queue, where an open menu reads them)
///     menupick <x> <y> <item>[/<submenu item>]   (picks from the menu of the menu button at a point)
///     buttons               (prints the window's AppKit buttons and where they are)
///     menuitems [<text>]    (main menu items whose title contains text: key equivalent, enabled, checked)
///     menupress <title>     (runs the main menu item with that title, if enabled)
///     helpmenu              (the Help menu: whether AppKit treats it as the help menu, and its items)
///     about open [app|help] | close | escape | menus | print | windows | link <project>
///            | license <project>|app [print|close|find|snapshot <file.png>] | snapshot <file.png>
///            (the About window and its license windows, in both apps; see AboutDebugCommands)
///     playpause             (View ▸ Play / Pause's action on the video loupe)
///     video print|seek|play|in|out|reset|trim|handles|press|replace   (trimming; see DebugVideoCommands)
///     deselectall           (Edit ▸ Deselect All's action in the grid)
///     toolbar [add <text>|visible on|off]  (lists the toolbar's items; add inserts an allowed item whose identifier
///                           contains text; visible is View ▸ Hide Toolbar's effect, which puts Activity out of reach)
///     stop                  (File ▸ Stop's action in the library window: the newest running job)
///     activity open|close|toggle|window|clear|post [warning] <text>|snapshot <file.png>|click <x> <y>|badge <file.png>
///                           (the toolbar Activity item's click, and its popover closing, as a click outside it does;
///                           toggle is Window ▸ Activity's action, choosing the anchor as the command does; window
///                           opens on the fallback anchor in the content even with the item on screen; clear is the
///                           popover's Clear; post adds a message titled Debug; a picture of the open popover; a
///                           click in it, in its window's points from the top left; badge draws the item's resting
///                           label in each state, light and dark, to <file>-light.png and -dark.png.
///                           print activity shows the item's state (rest, job, unread N, warning N), `popover`
///                           and its `anchor` (item, window), what the model holds, whether a popover is `on
///                           screen` and where, whether the item is on screen, the message count and the newest
///                           message; print menustate shows showActivity, Window ▸ Activity's enabled state)
///     windowshot <title text> <file.png>   (snapshots another visible window, e.g. Settings)
///     sidebarsection [albums|dates|keywords|projects show|hide|expand|collapse]   (prints the hidden sidebar
///                           sections; expand and collapse fold a section as its header does)
///     sidebarpane on|off    (shows or hides the sidebar, as View ▸ Show / Hide Sidebar does)
///     contextmenu cell <n>|loupe|at <x> <y>|video [controls]|slider <title>|heading <heading> [<item>[/<sub>]]
///                           (prints a right-click's menu there, or runs an item; video controls aims at AVKit's
///                           control bar; heading is an inspector heading by name, see DebugSectionOrderCommands)
///     sectionorder set <name>,…|restore   heading press <heading>   settings open|close|pane <name>|select <name>|
///            click <title>|buttons|print|snapshot <file>   (the Adjust tab's section order, its headings and the
///            Settings window; see DebugSectionOrderCommands)
///     editvalue <title>     (puts the keyboard in the value field of the inspector slider with that title)
///     accessibility <role>|any [<n> press|<action name>] | focused   (lists the window's accessibility
///                           elements with that role, e.g. AXImage, or runs an action on the nth; see AccessibilityProbe)
///     scroll <y>|bottom     (scrolls the inspector's Adjust tab to a point from its top)
///     sharpenmap on|off|toggle   (Adjust ▸ Show / Hide Sharpening Map's action: reveals Masking, announces)
///     fringemap on|off|toggle    (Adjust ▸ Show / Hide Fringe Map's action: reveals Color Fringes, announces)
///     fringearm 1|2|off     (arms or disarms a fringe slot's eyedropper, as its button does)
///     contextmenu fringe 1|2 [<item>]   (lists a fringe slot's context menu, or runs the item so titled)
///     magnifier failsample on|off   (sampled renders for picking fail as an unreadable original would; touches no file)
///     magnifier resignkeyboard   (takes the keyboard off the loupe)
///     magnifier level <percent>|up|down   magnifier move <x> <y>   (the pixel magnifier: the level, and
///                           the pointer at unit coordinates of the photo on screen, as a real move would)
///     print magnifier [pixels]   (visible, level, placement, outlined pixel, values, verdict, cells;
///                           `pixels` also lists every cell drawn)
///     print fringe          (slots, their menu, picking, the last sample, the cursor, captions, the fringe
///                           map, color alignment)
///     print sharpenmap      (asked for, on screen with its badge and legend, refining, can show, frames
///                           drawn from the kept full-resolution input and whether they went over budget,
///                           the frame's values and source (full resolution or estimate), the overlay and
///                           Show Original, the inspector, the scroll position of the Adjust tab)
///     hdr on|off            (the View menu's Show HDR; snapshots show HDR clipped at white)
///     hdr display <h>|sdr|system (#282: what the loupe takes the screen to allow now, as a settled
///                           reading; `sdr` a screen without extended range; `flat` the screen's
///                           potential reading 1 in place, with no reload; `system` the screen's own)
///     hdr fail on|off       (#282: the next gain-map HDR versions fail, as if the render had)
///     adjust hdr on|off     (#282: the open photo's HDR choice, as the Adjust tab's HDR check box)
///     filmstrip on|off|toggle   (the loupe's film strip, as its toggle: slides)
///     filmstripsize <points>    (stores the nearest step, as a release does)
///     windowsize <width> <height>   (the library window's content size, e.g. a short window for the strip's cap)
///     filmstripclick <n>    (a click on the strip's cell n, through the event queue like click; it must be on screen)
///     filmstripdrag <dy> [hold] | release | reset   (a drag on the resize handle by dy points, up positive,
///                           through the handle's own mouse methods, then release; hold leaves it mid-drag for a
///                           snapshot; reset is a double-click on the handle)
///     print filmstrip       (setting, stored and shown step, cell, height, offset, the centered index, the
///                           visible range, and the canvas fits since the last print)
///     review [on|off|grid|leavefullscreen]   (View ▸ Enter / Exit Review, as F; the Grid segment;
///                           the window leaving full screen; print review shows the layout)
///     import open | source <path> | dest <path> | job <text> | delete on|off | eject on|off
///            | videos on|off | rescan | toggle <n> | accessibility … | run (waits) | confirm yes|no | snapshot <file> | print
///            (see ImportDebugCommands)
///     adjust …  original on|off  tab info|adjust   (see DebugAdjustCommands)
///     spots on|off|overlay on|off|print   spot add|select|delete|clear|mode|set|drag|source|nudge|enable …
///            (heal and clone spots; see DebugSpotCommands)
///     lens print | lens pastethenfocus <file name>   (Paste, then another photo selected at once)
///          | lens pastethenpreset <preset> <file name>   (Paste, then another photo and a preset at once)
///          | lens distortion on|off|auto|manual|amount <n>|constrain on|off
///          | lens vignetting on|off|auto|manual|amount <n> | lens force kernelfail|tablecorrupt|off
///            (Distortion and Lens Vignetting through their controls' paths: a change that moves the frame of a
///            photo with masks or spots asks first, answered with `alert press Change` or `alert press Cancel`;
///            see DebugLensCorrectionCommands)
///     metadata <field> [<text>]   print metadata   sidecars on|off   (see DebugMetadataCommands)
///     dropfolders <path>[, <path>…]   (imports dropped items the way a drop from Finder does)
///     addfolder <path>      (adds a folder the way Add Folder Without Copying… does once its panel returns)
///     waitimport            (waits for folder imports to finish, then prints the projects and status)
///     drophighlight on|off  (shows the browser's folder drop highlight)
///     lut <name>|none       (the first table of that name in any collection)
///     lutimport <folder> [<collection>]   (into a new collection, or an existing one of that name)
///     luts                  (prints the collections)
///     lutwindow open|close|all|collection <name>|expand <name>|select <name>|apply|manage|back|snapshot <file>|print
///                           | click|doubleclick <x> <y> (posted to the sheet, its points from the top left; a tile's
///                           single tap is resolved late and was seen to be lost while the person used the Mac,
///                           so `select` is the reliable click) | colorspace <space> (Manage's pop-up on the chosen table) (the sheet)
///            | importmenu <folder> (Adjust ▸ Import Look-Up Tables… once its panel returns the folder) | importrun
///            (the import page's Import) | page (prints it)
///     copyadjust [all|<item>…]   (copies without the sheet: its defaults, everything, or those items: crop, light,
///            colorGrade, spots, …)   copyadjust sheet [check|uncheck <item>…|all | click <row> | confirm | cancel]
///            print copysheet | print clipboard   (the Copy Adjustments sheet; see DebugCopyAdjustmentsCommands)
///     pasteadjust [uncheck|loupeuncheck]            preset save|apply|delete|preview <name> | preset (prints them)
///     preset import <path>…  (prints the summary)   preset summary <path>… (imports, shows the alert)
///     preset export <file> [<name>]                 preset window | windowshot <png> (the sheet)
///     preset previewend     (ends a preset preview, as the pointer leaving it does)
///     preset view list|thumbnails|print   preset row <name> press|focus   preset heading <collection>
///     hover <x> <y>|name <preset>|end
///     print presetsbar
///            (the Presets heading's view switch, the pointer on a preset row or thumbnail, and the button row;
///            see DebugPresetViewCommands)
///     export window | windowshot <png> | set <key>=<value>… | template <text> | run [keepboth|overwrite|skip]
///            | preset save|apply|delete <name> | print   (see DebugExportCommands)
///     alert [press <title> | key return|escape|space|cmd+.]   (the alert or sheet on the library window: its texts
///                           and buttons with their key equivalents; press clicks a button, key sends it a key;
///                           both wait for a removal they start to end, and run in an undo group of their own
///                           unless the sheet is a removal's confirmation. See DebugLibraryOpsCommands)
///     sidebarfocus          (hands the keyboard to the sidebar's list, as a click on a row does)
///     renameproject         (File ▸ Rename's action for the selected project: its row becomes a text field;
///                           then `text <name>` and `key return`, or `key escape`)
///     renamealbum [<n>]     (the same for the selected album; with a number, the row menu's Rename on album n
///                           of `print albums`, which need not be selected)
///     removephotos | removeproject   (File ▸ Remove from Library… and Remove Project from Library…'s actions:
///                           each asks first; answer with `alert press Remove` or `alert press Cancel`)
///     removal fail on|off   (removals fail in the catalog until turned off; touches no file)
///     print projects        (each project's name, count and whether Show in Finder has its folder; the row being
///                           renamed, its field's text and selection)
///     print albums          (each album's name and count in sidebar order, a project's album with its project;
///                           the selected one and whether its row is in view; the row being renamed, its field's
///                           text and selection and whether it is in view; File ▸ Rename's title)
///     print reveal          (the files Show in Finder would select for the targets, the folders, what it leaves out;
///                           the Finder is not opened)
///     print removal         (whether a removal may start, is asked for or runs, and its Activity job)
///     compare on|off|toggle (View ▸ Compare Side by Side / Stop Comparing's action; a refusal's alert shows
///                           with `alert`, and `alert press OK` closes it)
///     compare active left|right|switch   compare link on|off   (the active pane; Link Zoom and Position)
///     compare animate on|off   (off: zoom, refits, entering and leaving happen at once, so a check reads the settled
///                           state; needed while the display sleeps, when animations and display links do not run)
///     compareclick left|right [<x> <y>]  (a click on a pane through its own mouse methods, at unit coordinates
///                           of its photo from the top left; waits out the double-click interval)
///     compare panbench [<seconds>] [walking]   (both panes to 100%, then a pan on the display link: time until
///                           both are sharp, frame intervals, hitches, main-thread time per step, memory; walking
///                           also moves the active side to the next photo once a second)
///     print compare         (the two versions, active side, link, each pane's magnification and visible unit
///                           rect, the ring and its color, the selection, title and each caption's content)
///     duplicate             (File ▸ Duplicate's action on the targets; waits until the copies are written and shown)
///     duplicate fail on|off (Duplicate fails in the catalog until turned off; touches no file)
///     print copies          (the list by the names the grid shows, copies marked *; focus, targets and whether
///                           Duplicate can run; the copy marks drawn by the grid's and the film strip's cells on
///                           screen; in the loupe the window title and the caption's Copy badge. See DebugCopyCommands)
///
/// End a scripted rename with a key, `sidebarfocus`, another `renamealbum` or `renameproject`, or by taking its row
/// out of the list (`sidebarpane off`, `sidebarsection … hide|collapse`, `review on`): taking the keyboard away
/// another way (`click`, `loupe`) saves outside any undo group.
///
/// A failed `expect`, an `await` that times out and an unknown command end the run at once with a line on
/// standard error and exit status 1, 2 or 64 (`DebugScriptCheck.Failure`); otherwise `quit` exits 0 as always.
///
/// Keys are characters ("3", "p") or names (left, right, up, down, home, end,
/// pageup, pagedown, return, escape, space, delete, tab); prefix "opt+", "shift+" or "cmd+" for modifiers. Key events go through
/// the window, so they take the same path as real typing.
@MainActor
enum DebugScript {
    private static var started = false
    /// `await` and `expect` (`DebugCheckCommands`).
    private static var checks: DebugScriptChecks?

    static func startIfRequested(model: LibraryModel) {
        guard let script = LaunchOptions.current.debugScript, !started else { return }
        started = true
        // Line by line, so output reaches a log file even when the app quits.
        setvbuf(stdout, nil, _IOLBF, 0)
        let commands = DebugScriptCheck.commands(in: script)
        checks = DebugCheckCommands.checks(model: model, window: { window })
        Task {
            // Give the window and the first items time to appear.
            try? await Task.sleep(for: .seconds(1))
            // Scripted commands arrive without events, so nothing would separate
            // their undo steps; each command gets its own group, as a key press would.
            let undoManager = model.undoManager
            undoManager.groupsByEvent = false
            // Only commands that can change photos get a group; empty groups
            // would otherwise become undo steps that do nothing. A film strip
            // click moves focus, which saves a crop being edited; taking the
            // keyboard from a project's or an album's name field saves the rename.
            let changing: Set<String> = ["key", "addkeywords", "text", "pairfile", "accept", "album", "projectalbum", "smartalbum", "remove",
                                         "adjust", "lut", "pasteadjust", "preset", "menupick", "lutwindow", "metadata",
                                         "menupress", "contextmenu", "filmstripclick", "ml", "sidebarfocus", "duplicate", "spot",
                                         "merge"]
            for command in commands {
                let words = command.split(separator: " ")
                // "accessibility <role> <n> <action>" runs an action; listing changes nothing.
                // "contextmenu fringe <n>" lists, and its Pick from Photo only arms.
                // While a sidebar row is being renamed, starting a rename on
                // another row saves it, and so does taking its row out of the
                // list (the sidebar hidden, review, its section hidden or folded).
                let endsRename: Set<String> = ["renameproject", "renamealbum", "sidebarpane", "sidebarsection", "review"]
                let grouped = (changing.contains(String(words.first ?? ""))
                    && !DebugLensCommands.contextMenuChangesNothing(words.map(String.init))
                    // The Presets heading's view choice, its collections' headings and focusing a row change no photo.
                    && !(words.first == "preset" && ["view", "heading"].contains(words.dropFirst().first ?? ""))
                    && !(words.first == "preset" && words.dropFirst().first == "row" && words.last == "focus"))
                    || (endsRename.contains(String(words.first ?? "")) && model.sidebarRename != nil)
                    || (words.first == "accessibility" && words.count >= 4)
                    || (words.first == "history" && words.dropFirst().first == "revert")
                    || DebugVideoCommands.changesVideo(words.map(String.init))
                    || DebugLensCorrectionCommands.changesPhoto(words.map(String.init), editor: model.editor)
                if grouped { undoManager.beginUndoGrouping() }
                await run(command, model: model)
                if grouped { await waitForBatchWork(model) }
                // A Duplicate started by a key or a menu item registers its
                // undo step when its copies are written.
                await DebugCopyCommands.waitForDuplicate(model)
                // A nudge saves on key up or after a pause: inside this command's group (code review C3).
                // `spot nudge … hold` leaves it waiting for the next command, which saves it first (C1);
                // that command must come within 1.5 s.
                if grouped, !(words.first == "spot" && words.last == "hold") { model.editor.commitSpotNudge() }
                if grouped { undoManager.endUndoGrouping() }
            }
        }
    }

    /// Waits while a paste or a preset measures color alignment, so its save
    /// lands in the command's undo group.
    private static func waitForBatchMeasuring(_ model: LibraryModel) async {
        try? await Task.sleep(for: .milliseconds(100))
        await waitForBatchWork(model)
        try? await Task.sleep(for: .milliseconds(200))
    }

    /// Waits while a batch command reads or measures before it saves (a
    /// paste or preset reading its targets for the lens frame question, or
    /// measuring color alignment), so its save lands in the command's undo
    /// group, whichever command started it (a key, a menu item; code review
    /// C3). Not while the frame question is up: `alert press` answers it, and
    /// waits in its own group.
    static func waitForBatchWork(_ model: LibraryModel) async {
        // A detection started by a menu item lands in the command's group too (ai-masks design §15).
        while model.batchAutoTask != nil || model.lensQuestionTask != nil
                || DebugMaskDetectionCommands.isWaiting(model.editor), !model.editor.isAskingLensFrame {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    static var window: NSWindow? {
        // The library window, not the import or look-up table window, nor
        // the Settings window, the About window or a license window.
        NSApp.windows.first { $0.isVisible && $0.contentView != nil && $0.className.contains("Window")
            && $0.title != String(localized: "Import") && $0.title != String(localized: "LUTs")
            && !DebugSectionOrderCommands.isSettings($0) && !AboutWindowRegistry.owns($0) }
    }

    /// The window of a popover that is on screen (the Activity item's).
    private static var popoverWindow: NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") }
    }

    private static func run(_ command: String, model: LibraryModel) async {
        let parts = command.split(separator: " ").map(String.init)
        guard let verb = parts.first else { return }
        let rest = Array(parts.dropFirst())
        switch verb {
        case "wait":
            try? await Task.sleep(for: .seconds(Double(rest.first ?? "1") ?? 1))
        case "await", "expect":
            await DebugScriptChecks.run(checks, verb, rest)
        case "snapshot":
            if let path = rest.first { snapshot(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath)) }
        case "key":
            for key in rest {
                send(key)
                try? await Task.sleep(for: .milliseconds(80))
            }
        case "failwrites":
            // failwrites all|<n>|off: every write of the catalog from now on, or
            // the next n, fails as on a full disk (issue #399); off lets them through.
            let failures = model.debugWriteFailures ?? SimulatedWriteFailures(model.catalog, count: 0)
            model.debugWriteFailures = failures
            switch rest.first {
            case "all": failures.failAll()
            case "off": failures.stop()
            case let word?: if let count = Int(word), count > 0 { failures.failNext(count) } else {
                DebugScriptChecks.fail(.usage("failwrites takes all, off or a count, not '\(word)'"))
            }
            case nil: DebugScriptChecks.fail(.usage("failwrites takes all, off or a count"))
            }
        case "loupe":
            model.openLoupe()
        case "grid":
            model.closeLoupe()
        case "size":
            model.thumbnailSize = Double(rest.first ?? "") ?? model.thumbnailSize
        case "focus":
            if let index = Int(rest.first ?? "") {
                model.setFocus(index)
            } else if let index = model.items.firstIndex(where: { PhotoName.display($0) == rest.joined(separator: " ") }) {
                model.setFocus(index)
            }
        case "zoom":
            send("z")
        case "pan":
            // pan <dx> <dy>: moves the loupe's view by document points, as a drag does.
            if let window, let scroll = descendant(of: LoupeScrollView.self, in: window.contentView), rest.count == 2,
               let dx = Double(rest[0]), let dy = Double(rest[1]) {
                let clip = scroll.contentView
                let origin = NSPoint(x: clip.bounds.origin.x + dx, y: clip.bounds.origin.y + dy)
                clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
                scroll.reflectScrolledClipView(clip)
            }
        case "zoomstep":
            // ⌘= / ⌘−: the next zoom step (`LoupeZoomSteps`).
            NotificationCenter.default.post(name: .loupeShouldStepZoom, object: model,
                                            userInfo: [LoupeZoomStep.zoomInKey: rest.first != "out"])
        case "project":
            if let index = Int(rest.first ?? ""), model.projects.indices.contains(index) {
                model.sidebarSelection = .project(model.projects[index].id)
            } else {
                model.sidebarSelection = .allPhotos
            }
        case "rating":
            switch rest.first {
            case "unrated": model.ratingRule = .unrated
            case let value?: model.ratingRule = Int(value).map { .atLeast(Rating(clamping: $0)) } ?? .any
            case nil: model.ratingRule = .any
            }
        case "flag":
            let rules: [String: LibraryFilter.FlagRule] = [
                "picked": .picked, "rejected": .rejected, "unflagged": .unflagged, "notrejected": .notRejected,
            ]
            model.flagRule = rules[rest.first ?? ""] ?? .any
        case "search":
            model.searchText = rest.joined(separator: " ")
        case "sort":
            if let key = rest.first.flatMap(LibrarySort.Key.init(rawValue:)) {
                model.sort = LibrarySort(key: key, ascending: rest.dropFirst().first != "desc")
            }
        case "pairs":
            model.groupPairs = rest.first != "separate"
        case "pairfile":
            model.showPairFile(raw: rest.first != "jpeg")
        case "advance":
            model.autoAdvance = rest.first == "on"
        case "selectall":
            perform(#selector(NSResponder.selectAll(_:)), verb)
        case "addkeywords":
            model.addKeywords(KeywordCompletion.keywords(in: rest.joined(separator: " ")))
        case "keyentry":
            model.beginKeywordEntry()
        case "text":
            let text = command.dropFirst(verb.count + 1)
            (window?.firstResponder as? NSTextView)?.insertText(String(text), replacementRange: NSRange(location: NSNotFound, length: 0))
        case "undo", "redo":
            perform(Selector((verb + ":")), verb)
        case "inspector":
            model.showsInspector = rest.first != "off"
        case "magnifier":
            DebugLensCommands.magnifier(rest, model: model)
            try? await Task.sleep(for: .milliseconds(200))
        case "fringemap", "fringearm":
            DebugLensCommands.run(verb, rest, model: model)
            try? await Task.sleep(for: .milliseconds(300))
        case "sharpenmap":
            // The menu's path; it changes no photo, so it gets no undo group.
            switch rest.first {
            case "on": model.setSharpeningMap(true, from: .menu)
            case "off": model.setSharpeningMap(false, from: .menu)
            default: model.toggleSharpeningMap(from: .menu)
            }
        case "keyword":
            if let index = Int(rest.first ?? ""), model.keywords.indices.contains(index) {
                model.sidebarSelection = .keyword(model.keywords[index].id)
            }
        case "suggest":
            model.keywordSuggestions.suggest(for: model.actionTargetVersionIDs)
            while model.keywordSuggestions.analysisTask != nil { try? await Task.sleep(for: .milliseconds(100)) }
        case "accept":
            model.keywordSuggestions.accept(rest.joined(separator: " "))
        case "album":
            model.createAlbum(named: rest.joined(separator: " "), projectID: nil, adding: model.actionTargetVersionIDs)
        case "projectalbum":
            if let project = model.selectedProjectID {
                model.createAlbum(named: rest.joined(separator: " "), projectID: project, adding: [])
            } else {
                print("debug-script: the sidebar points at no project")
            }
        case "smartalbum":
            // A test album: rating at least 3, picks, or the given name's rule set.
            let rules = SmartAlbumRules(match: .all, rules: [SmartRule(field: .rating, comparison: .atLeast,
                                                                       value: RuleValue(number: 3))])
            model.createSmartAlbum(named: rest.joined(separator: " "), projectID: nil, rules: rules)
        case "remove":
            model.removeFromCurrentAlbum()
        case "sidebar":
            selectSidebar(rest, model: model)
        case "sheet":
            switch rest.first {
            case "smart": model.sidebarSheet = .smartAlbum(model.smartAlbums.first, projectID: nil)
            case "album": model.sidebarSheet = .newAlbum(projectID: nil)
            // The delete confirmation for the first smart album, and closing it.
            case "deletesmart": model.sidebarDeletion = model.smartAlbums.first.map { .smartAlbum($0) }
            case "deleteclose": model.sidebarDeletion = nil
            default: model.sidebarSheet = nil
            }
        case "checkdisk":
            model.sidecarSync.checkForDiskChanges()
            try? await Task.sleep(for: .milliseconds(200))
            while model.sidecarSync.diskCheckTask != nil { try? await Task.sleep(for: .milliseconds(100)) }
        case "resolvedisk":
            let changes = (try? await model.catalog.diskChanges(forVersions: model.actionTargetVersionIDs)) ?? []
            model.sidecarSync.resolveDiskChanges(changes, with: rest.first == "file" ? .useFile : .keepLibrary)
        case "import":
            await runImportCommand(rest, model: model.cardImport, library: model)
        case "dropfolders":
            let paths = rest.joined(separator: " ").split(separator: ",")
                .map { ($0.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath }
            // Item providers like Finder's, read by the drop's own code.
            let providers = paths.map { NSItemProvider(object: URL(fileURLWithPath: $0) as NSURL) }
            model.folderImport.importFolders(await FolderDrop.urls(from: providers))
        case "addfolder":
            // What Add Folder Without Copying… does with the folder its panel returns.
            model.folderImport.importFolder(URL(fileURLWithPath: (rest.joined(separator: " ") as NSString).expandingTildeInPath))
        case "waitimport":
            while model.folderImport.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
            print("debug-script: projects " + model.projects.map { "\($0.project.name)=\($0.versionCount)" }
                .joined(separator: " ") + " | \(model.statusMessage ?? "")")
        case "drophighlight":
            model.folderImport.isDropTargeted = rest.first == "on"
        case "click":
            if let window, let point = windowPoint(rest, in: window) {
                printHit(window, at: point)
                postClick(at: point, in: window)
                try? await Task.sleep(for: .milliseconds(300))
            }
        case "filmstrip":
            switch rest.first {
            case "off": model.showsFilmStrip = false
            case "toggle": model.showsFilmStrip.toggle()
            default: model.showsFilmStrip = true
            }
            try? await Task.sleep(for: .milliseconds(200))
        case "filmstripsize":
            if let size = Double(rest.first ?? "") {
                model.filmStripSize = FilmStripGeometry.nearestStep(size)
            }
            try? await Task.sleep(for: .milliseconds(200))
        case "windowsize":
            if let window, rest.count == 2, let width = Double(rest[0]), let height = Double(rest[1]) {
                window.setContentSize(NSSize(width: width, height: height))
            }
            try? await Task.sleep(for: .milliseconds(500))
        case "filmstripdrag":
            guard let window, let strip = filmStrip(in: window) else {
                print("debug-script: no film strip")
                break
            }
            dragFilmStripHandle(strip.handle, rest, in: window)
            try? await Task.sleep(for: .milliseconds(500))
        case "filmstripclick":
            guard let window, let index = Int(rest.first ?? "") else { break }
            guard let strip = filmStrip(in: window), let point = strip.windowPoint(ofCell: index) else {
                print("debug-script: film strip cell \(index) is not on screen")
                break
            }
            printHit(window, at: point)
            postClick(at: point, in: window)
            try? await Task.sleep(for: .milliseconds(400))
        case "doubleclick":
            if let window, let point = windowPoint(rest, in: window) {
                printHit(window, at: point)
                let types: [(NSEvent.EventType, Int)] = [(.leftMouseDown, 1), (.leftMouseUp, 1), (.leftMouseDown, 2), (.leftMouseUp, 2)]
                for (index, (type, count)) in types.enumerated() {
                    guard let event = NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: index + 1, clickCount: count,
                        pressure: type == .leftMouseDown ? 1 : 0) else { continue }
                    NSApp.postEvent(event, atStart: false)
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        case "optionscroll":
            // Synthetic scroll events have no window, so their location is wrong;
            // the factor and point go to the loupe's handler instead.
            if let window, rest.count == 3, let point = windowPoint(rest, in: window), let lines = Double(rest[2]),
               let scrollView = descendant(of: LoupeScrollView.self, in: window.contentView) {
                scrollView.onZoomScroll?(ScrollZoom.factor(deltaY: lines, precise: false, inverted: false), point)
                try? await Task.sleep(for: .milliseconds(200))
            }
        case "drag":
            if let window, rest.count == 4, let start = windowPoint(Array(rest.prefix(2)), in: window),
               let end = windowPoint(Array(rest.suffix(2)), in: window) {
                let steps = 8
                for step in 0...(steps + 1) {
                    let t = CGFloat(min(step, steps)) / CGFloat(steps)
                    let type: NSEvent.EventType = step == 0 ? .leftMouseDown : step > steps ? .leftMouseUp : .leftMouseDragged
                    let point = NSPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
                    guard let event = NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: step + 1, clickCount: 1,
                        pressure: type == .leftMouseUp ? 0 : 1) else { continue }
                    NSApp.postEvent(event, atStart: false)
                    try? await Task.sleep(for: .milliseconds(30))
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        case "menupick":
            guard let (menu, index) = menuItem(rest) else { break }
            menu.performActionForItem(at: index)
            try? await Task.sleep(for: .milliseconds(300))
        case "menuhover":
            // Highlights an item as the pointer would, so its preview shows;
            // "end" closes the menu without a pick.
            if rest.first == "end" {
                if let menu = hoveredMenu { menu.delegate?.menuDidClose?(menu) }
                hoveredMenu = nil
            } else if let (menu, index) = menuItem(rest) {
                menu.delegate?.menu?(menu, willHighlight: menu.items[index])
                hoveredMenu = menuRoot
            }
            try? await Task.sleep(for: .milliseconds(600))
        case "menukey":
            // Posted keys are handled after this command returns, outside its
            // undo group; grouping by event, as for real keys, gives them one.
            model.undoManager.groupsByEvent = true
            for key in rest {
                send(key, posted: true)
                try? await Task.sleep(for: .milliseconds(150))
            }
            // A posted ⌘D registers its undo step once its copies are written.
            await DebugCopyCommands.waitForDuplicate(model)
            model.undoManager.groupsByEvent = false
        case "review":
            // As F; "print review" shows the layout.
            switch rest.first {
            case "off": model.exitReview()
            case "on": model.enterReview()
            // The toolbar's Grid segment, and ⌃⌘F (the window leaves full screen).
            case "grid": model.closeLoupe()
            case "leavefullscreen": model.windowObserver.window?.toggleFullScreen(nil)
            default: model.toggleReview()
            }
            try? await Task.sleep(for: .milliseconds(1500))
        case "hdr":
            if rest.first == "display" {
                // Issue #282: what the loupe takes the screen to allow now (a settled reading), `sdr`:
                // a screen without extended range, `system`: the screen's own.
                let value = rest.dropFirst().first
                model.loupeDisplay.debugNoExtendedRange = value == "sdr"
                // `flat`: the screen's potential reads 1 in place (review F6); anything else ends it.
                model.loupeDisplay.debugFlatScreen = value == "flat"
                model.loupeDisplay.debugDisplayHeadroom = value.flatMap(Float.init)
            } else if rest.first == "fail" {
                // Issue #282: gain-map photos' HDR versions fail from the next opening (design §5, reason 4).
                model.loupeDisplay.debugFailsGainMapHDR = rest.dropFirst().first != "off"
            } else {
                model.showsHDR = rest.first != "off"
            }
        case "metadata", "sidecars":
            await DebugMetadataCommands.run(verb, rest, model: model)
        case "adjust" where rest.first == "hdr":
            // Issue #282: the photo's HDR choice, as its check box (the View setting is `hdr on|off`).
            model.editor.setHDR(rest.dropFirst().first != "off")
            try? await Task.sleep(for: .milliseconds(300))
        case "adjust":
            await DebugAdjustCommands.run(rest, editor: model.editor)
        case "lens":
            await DebugLensCorrectionCommands.run(rest, model: model)
        case "spot":
            await DebugSpotCommands.run(rest, model: model)
        case "spots":
            DebugSpotCommands.runTool(rest, model: model)
        case "ml":
            await DebugMachineLearningCommands.run(rest, model: model)
        case "history":
            await DebugHistoryCommands.run(rest, model: model, window: window)
        case "export":
            await DebugExportCommands.run(rest, model: model)
        case "video":
            await DebugVideoCommands.run(rest, model: model)
        case "lut", "lutimport", "luts", "lutwindow":
            await DebugLookTableCommands.run(verb, rest, model: model)
        case "copyadjust":
            await DebugCopyAdjustmentsCommands.run(rest, model: model)
        case "pasteadjust":
            model.pasteAdjustments()
            if let mode = rest.first { await DebugLensCommands.uncheckDuringPaste(mode, model: model) }
            // A paste that measures color alignment saves when the measuring is
            // done: inside this command's undo group (`changing`).
            await waitForBatchMeasuring(model)
        case "preset":
            let name = rest.dropFirst().joined(separator: " ")
            switch rest.first {
            case "view":
                await DebugPresetViewCommands.runView(Array(rest.dropFirst()), model: model, window: window)
            case "row":
                await DebugPresetViewCommands.runRow(Array(rest.dropFirst()), model: model, window: window)
            case "heading":
                await DebugPresetViewCommands.runHeading(Array(rest.dropFirst()), model: model, window: window)
            case "save":
                model.presetLibrary.save(named: name)
                try? await Task.sleep(for: .milliseconds(300))
            case "import":
                let urls = rest.dropFirst().map { URL(fileURLWithPath: $0) }
                if let result = await model.presetLibrary.importPresets(urls, showsSummary: false) {
                    if result.includesPacks {
                        print("debug-script: " + PresetReportText.lines(of: result).joined(separator: "\n"))
                    } else {
                        let summary = PresetLibraryModel.summary(of: result)
                        print("debug-script: \(summary.title)\n\(summary.message)")
                    }
                }
            case "report":
                // preset report: the Import Report page's text, as it reads it (labels and values).
                if let result = model.presetLibrary.importReport {
                    print("debug-script: page \(model.presetLibrary.managerPage == .report ? "report" : "list")\n"
                          + PresetReportText.lines(of: result).joined(separator: "\n"))
                } else {
                    print("debug-script: no import report")
                }
            case "sheets":
                // preset sheets: each of the window's other sheets, dialogs and alerts (`LibraryModal`),
                // the preset manager, its page, a waiting report, and how many sheets are attached.
                let attached = NSApp.windows.filter { $0.attachedSheet != nil }.count
                let modals = LibraryModal.allCases.map { "\($0) \(model.isUp($0))" }.joined(separator: " ")
                print("debug-script: sheets \(modals) presets \(model.showsPresetSheet) "
                      + "page \(model.presetLibrary.managerPage == .report ? "report" : "list") "
                      + "waits \(model.presetSheetWaits) attached \(attached)")
            case "close":
                // preset close removal|summary|manager: answers the removal question (Cancel) or the summary alert (OK), or closes the preset manager.
                switch rest.dropFirst().first {
                case "removal": model.cancelRemoval()
                case "summary": model.presetImportSummary = nil
                case "manager": model.showsPresetSheet = false
                default: print("debug-script: preset close takes removal, summary or manager")
                }
                try? await Task.sleep(for: .milliseconds(500))
            case "reportpage":
                // preset reportpage: the preset manager on its Import Report page (dimmed button: no report yet).
                model.presetLibrary.managerPage = .report
                model.showsPresetSheet = true
                try? await Task.sleep(for: .milliseconds(500))
            case "export":
                // preset export <file> [name]: every preset, or the one named.
                let url = URL(fileURLWithPath: rest.dropFirst().first ?? "")
                let named = rest.dropFirst(2).joined(separator: " ")
                let presets = model.presetLibrary.presets.filter { named.isEmpty || $0.name == named }
                do {
                    try model.presetLibrary.write(presets, to: url)
                } catch {
                    print("debug-script: export failed: \(error)")
                }
            case "preview":
                if let preset = model.presetLibrary.presets.first(where: { $0.name == name }) {
                    model.previewAdjustmentPreset(preset)
                    try? await Task.sleep(for: .milliseconds(600))
                }
            case "previewend":
                // The pointer leaves the preset: the applied values again.
                model.editor.endPreview()
                try? await Task.sleep(for: .milliseconds(600))
            case "window":
                model.showsPresetSheet = true
                try? await Task.sleep(for: .milliseconds(500))
            case "windowshot":
                // A sheet on the library window; the snapshot shows the sheet.
                guard let window = NSApp.windows.first(where: { $0.attachedSheet != nil }) else {
                    print("debug-script: the presets sheet is not open")
                    break
                }
                WindowSnapshot.write(window, to: URL(fileURLWithPath: (name as NSString).expandingTildeInPath))
            case "summary":
                if let result = await model.presetLibrary.importPresets(rest.dropFirst().map { URL(fileURLWithPath: $0) }) {
                    print("debug-script: imported \(result.imported.count)")
                }
                try? await Task.sleep(for: .milliseconds(500))
            case "apply":
                if let preset = model.presetLibrary.presets.first(where: { $0.name == name }) { model.applyAdjustmentPreset(preset) }
                await waitForBatchMeasuring(model)
            case "delete":
                if let preset = model.presetLibrary.presets.first(where: { $0.name == name }) {
                    model.presetLibrary.delete(preset)
                    try? await Task.sleep(for: .milliseconds(300))
                }
            default:
                print("debug-script: presets " + model.presetLibrary.presets.map {
                    ($0.collection.isEmpty ? "" : "\($0.collection)/") + $0.name + " [\(PresetText.groups($0))]"
                }.joined(separator: ", "))
            }
        case "original":
            model.editor.showsOriginal = rest.first != "off"
        case "tab":
            model.inspectorTab = rest.first == "info" ? .info : .adjust
        case "scroll":
            if let root = window?.contentView?.superview { scrollInspector(rest.first ?? "0", in: root) }
            try? await Task.sleep(for: .milliseconds(200))
        case "hover":
            await DebugPresetViewCommands.runHover(rest, model: model, window: window)
        case "hit":
            if let window, let point = windowPoint(rest, in: window) { printHit(window, at: point) }
        case "buttons":
            if let window, let root = window.contentView?.superview { printButtons(in: root, window: window) }
        case "editvalue":
            // Puts the keyboard in the value field of the inspector slider with this title.
            let title = rest.joined(separator: " ")
            if let row = window?.contentView.flatMap({ findSliderRow(titled: title, in: $0) }) {
                row.beginEditingValue()
            } else {
                print("debug-script: no slider titled \(title)")
            }
        case "sidebarsection":
            if let section = rest.first.flatMap(SidebarSection.init(rawValue:)) {
                switch rest.dropFirst().first {
                // The key the sidebar's section stores its disclosure under (`SidebarView`).
                case "expand": UserDefaults.standard.set(true, forKey: "sidebar.section.\(section.rawValue).expanded")
                case "collapse": UserDefaults.standard.set(false, forKey: "sidebar.section.\(section.rawValue).expanded")
                case let word: model.setSidebarSection(section, shown: word != "hide")
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            print("debug-script: hidden sections \(model.hiddenSidebarSections.map(\.rawValue).sorted())")
        case "sidebarpane":
            model.showsSidebar = rest.first != "off"
            try? await Task.sleep(for: .milliseconds(500))
        case "panes":
            // `panes`: the window's split views and their panes' widths; `panes <split> <divider> <x>`
            // moves a divider as a drag would, within the panes' limits (issue #282, design §20.1:
            // the side panes dragged wider than their defaults).
            splitViews(rest)
            try? await Task.sleep(for: .milliseconds(500))
        case "menuitems":
            printMenuItems(containing: rest.joined(separator: " "))
        case "helpmenu":
            HelpMenuProbe.print()
        case "about":
            await AboutDebugCommands.run(rest, appName: AppBranding.displayName)
        case "activity":
            switch rest.first {
            case "open", "close":
                // The Activity item's click, and its popover closing. The item is always in the toolbar.
                model.setActivityPopoverShown(rest.first == "open", anchor: .item)
                try? await Task.sleep(for: .milliseconds(500))
            case "window":
                // Opens on the fallback spot in the content even with the item on screen
                // (activity-item-persistent design §8, case 3). One popover at a time: an
                // open one closes first.
                model.setActivityPopoverShown(false)
                try? await Task.sleep(for: .milliseconds(300))
                model.setActivityPopoverShown(true, anchor: .window)
                try? await Task.sleep(for: .milliseconds(500))
            case "toggle":
                // Window ▸ Activity's action (⌘0): the anchor is chosen as the menu command does.
                model.toggleActivityPopover()
                try? await Task.sleep(for: .milliseconds(500))
            case "clear":
                // The popover's Clear.
                model.clearActivity()
                try? await Task.sleep(for: .milliseconds(300))
            case "post" where rest.count >= 2:
                // `activity post [warning] <text>`: a message as an action's report posts it.
                // Not a change to photos, so no undo group (`changing`).
                let warning = rest[1] == "warning"
                let text = rest.dropFirst(warning ? 2 : 1).joined(separator: " ")
                if text.isEmpty {
                    print("debug-script: activity post needs a text after warning")
                } else {
                    model.postActivity(text, action: "Debug", warning: warning)
                    try? await Task.sleep(for: .milliseconds(300))
                }
            case "badge" where rest.count == 2:
                // The item's resting label in each state, drawn on its own (the toolbar's
                // glass is blank in a snapshot): `activity badge <path>`, one PNG per appearance.
                ActivityBadgeSheet.write(to: URL(fileURLWithPath: (rest[1] as NSString).expandingTildeInPath))
            case "snapshot" where rest.count == 2:
                if let popover = popoverWindow {
                    WindowSnapshot.write(popover, to: URL(fileURLWithPath: (rest[1] as NSString).expandingTildeInPath))
                } else {
                    print("debug-script: no popover on screen")
                }
            case "click" where rest.count == 3:
                // A click in the open popover (its Stop buttons), in its window's points from the top left.
                if let popover = popoverWindow, let point = windowPoint(Array(rest.dropFirst()), in: popover) {
                    postClick(at: point, in: popover)
                    try? await Task.sleep(for: .milliseconds(500))
                } else {
                    print("debug-script: no popover on screen")
                }
            default:
                print("debug-script: unknown activity command")
            }
        case "stop":
            // File ▸ Stop's action in the library window: the newest job.
            if let job = model.newestStoppableJob { model.stop(job) }
            try? await Task.sleep(for: .milliseconds(500))
        case "toolbar":
            // `toolbar` lists the items; `toolbar add <text>` inserts the first
            // allowed item whose identifier contains text (palette items).
            guard let toolbar = window?.toolbar else { return }
            if rest.first == "visible" {
                // `toolbar visible on|off`: View ▸ Hide Toolbar's effect (a scripted launch
                // has no key window for the menu), to put Activity out of reach.
                toolbar.isVisible = rest.dropFirst().first != "off"
                try? await Task.sleep(for: .milliseconds(500))
                print("debug-script: toolbar visible \(toolbar.isVisible)")
                return
            }
            if rest.first == "add", let text = rest.dropFirst().first,
               let allowed = toolbar.delegate?.toolbarAllowedItemIdentifiers?(toolbar),
               let identifier = allowed.first(where: { $0.rawValue.contains(text) }) {
                toolbar.insertItem(withItemIdentifier: identifier, at: toolbar.items.count)
                try? await Task.sleep(for: .milliseconds(300))
            }
            print("debug-script: toolbar " + toolbar.items.map(\.itemIdentifier.rawValue).joined(separator: " "))
            // Buttons inside the palette's items, with their state (a toggle's bezel).
            for item in toolbar.items {
                func visit(_ view: NSView) {
                    if let button = view as? NSButton {
                        print("debug-script: toolbar item \(item.itemIdentifier.rawValue) button '\(button.title)'"
                              + " state \(button.state == .on ? "on" : "off") \(button.isEnabled ? "enabled" : "disabled")")
                    }
                    view.subviews.forEach(visit)
                }
                if let view = item.view { visit(view) }
            }
        case "deselectall":
            // Edit ▸ Deselect All's action in the library window.
            model.collapseSelection()
        case "playpause":
            // View ▸ Play / Pause's action (a scripted launch may have no key window for the menu).
            model.playback.toggle()
            try? await Task.sleep(for: .milliseconds(500))
        case "windowshot":
            // Another window by part of its title (Settings), as `snapshot` does the library's.
            if let path = rest.last, rest.count >= 2,
               let other = NSApp.windows.first(where: { $0.isVisible && $0.title.contains(rest.dropLast().joined(separator: " ")) }) {
                WindowSnapshot.write(other, to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
            } else {
                print("debug-script: no window for windowshot \(rest.joined(separator: " "))")
            }
        case "contextmenu" where rest.first == "fringe":
            DebugLensCommands.contextMenu(Array(rest.dropFirst()), model: model)
            try? await Task.sleep(for: .milliseconds(300))
        case "contextmenu":
            runContextMenu(rest)
            try? await Task.sleep(for: .milliseconds(300))
        case "menupress":
            pressMenuItem(titled: rest.joined(separator: " "))
            try? await Task.sleep(for: .milliseconds(300))
        case "accessibility":
            AccessibilityProbe.run(rest, in: window)
            try? await Task.sleep(for: .milliseconds(200))
        case "alert":
            await DebugLibraryOpsCommands.alert(rest, window: window, model: model)
        case "renameproject":
            // File ▸ Rename's action for the project selected in the sidebar: its row becomes a field.
            if let project = model.selectedProject { model.beginSidebarRename(.project(project.id)) }
            try? await Task.sleep(for: .milliseconds(500))
        case "renamealbum":
            DebugLibraryOpsCommands.renameAlbum(rest, model: model)
            try? await Task.sleep(for: .milliseconds(500))
        case "removephotos":
            // File ▸ Remove from Library…'s action: asks first (see `alert`).
            model.removeTargetsFromLibrary()
            try? await Task.sleep(for: .milliseconds(700))
        case "removeproject":
            // File ▸ Remove Project from Library…'s action for the selected project: asks first.
            if let project = model.selectedProject { model.removeProjectFromLibrary(project.id) }
            try? await Task.sleep(for: .milliseconds(700))
        case "sectionorder":
            await DebugSectionOrderCommands.sectionOrder(rest, model: model)
        case "heading":
            await DebugSectionOrderCommands.heading(rest)
        case "settings":
            await DebugSectionOrderCommands.settings(rest, model: model)
        case "compare":
            // The menu's path; it changes no photo, so it gets no undo group.
            await DebugComparisonCommands.run(rest, model: model, window: window)
        case "compareclick":
            await DebugComparisonCommands.click(rest, model: model, window: window)
        case "print" where rest.first == "masks":
            DebugMaskDetectionCommands.printMasks(model.editor)
        case "print" where rest.first == "compare":
            DebugComparisonCommands.printState(model: model, window: window)
        case "sidebarfocus":
            DebugLibraryOpsCommands.focusSidebar(model)
            try? await Task.sleep(for: .milliseconds(200))
        case "removal":
            await DebugLibraryOpsCommands.removal(rest, model: model)
        case "print" where rest.first == "projects":
            DebugLibraryOpsCommands.printProjects(model, window: window)
        case "print" where rest.first == "albums":
            DebugLibraryOpsCommands.printAlbums(model, window: window)
        case "print" where rest.first == "reveal":
            await DebugLibraryOpsCommands.printReveal(model)
        case "print" where rest.first == "removal":
            DebugLibraryOpsCommands.printRemoval(model)
        case "duplicate":
            await DebugCopyCommands.duplicate(rest, model: model)
        case "merge":
            await DebugMergeCommands.run(rest, model: model)
        case "publish":
            await DebugPublishCommands.run(rest, model: model)
        case "print" where rest.first == "merge":
            DebugMergeCommands.printState(model)
        case "print" where rest.first == "copysheet":
            DebugCopyAdjustmentsCommands.printSheet(model)
        case "print" where rest.first == "clipboard":
            DebugCopyAdjustmentsCommands.printClipboard(model)
        case "print" where rest.first == "messages":
            DebugCopyAdjustmentsCommands.printMessages(model)
        case "print" where rest.first == "stacks":
            await DebugCopyAdjustmentsCommands.printStacks(model)
        case "print" where rest.first == "copies":
            DebugCopyCommands.printCopies(model, window: window)
        case "print":
            if rest.first == "review" {
                let window = model.windowObserver.window
                print("debug-script: review \(model.isReviewing) mode \(model.mode) sidebar \(model.showsSidebar) "
                      + "inspector \(model.showsInspector) fullscreen \(window?.styleMask.contains(.fullScreen) == true)")
            } else if rest.first == "loupe" {
                printLoupe(at: Array(rest.dropFirst()), model: model)
            } else if rest.first == "filmstrip" {
                let strip = window.flatMap(filmStrip(in:))
                print("debug-script: filmstrip setting \(model.showsFilmStrip) stored \(model.filmStripSize) shown \(strip != nil)"
                      + (strip.map { " " + $0.debugState } ?? "") + " fits \(model.loupeDisplay.fitCount)")
                model.loupeDisplay.fitCount = 0
            } else if rest.first == "presetsbar" {
                DebugPresetViewCommands.printBar(in: window)
            } else if rest.first == "inspectorwidth" {
                let folder = rest.dropFirst().first.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
                if let root = window?.contentView?.superview { printScrollWidths(in: root, drawingTo: folder) }
            } else if rest.first == "metadata" {
                await DebugMetadataCommands.printSummary(model: model)
            } else if rest.first == "ml" {
                DebugMachineLearningCommands.printState(model: model, window: window)
            } else {
                if rest.first == "magnifier", rest.dropFirst().first == "pixels" {
                    DebugLensCommands.printMagnifier(all: true, model: model)
                } else {
                    printState(rest, model: model)
                }
            }
        case "quit":
            // An open sheet would keep the app from quitting; SwiftUI's close
            // through their bindings.
            model.showsExportSheet = false
            model.showsMergeSheet = false
            model.showsCopySheet = false
            model.showsLookTableSheet = false
            model.showsPresetSheet = false
            model.cardImport.showsImportSummary = false
            // Publishing's sheets, its Server sheet and the results (QA Q3).
            model.publish.closeSheetsForQuit()
            // The import window's own sheet, dialog and alert (QA Q1).
            model.cardImport.serverSheet = nil
            model.cardImport.removingServer = nil
            model.cardImport.serverAlert = nil
            model.cardImport.browse?.showsDateRange = false
            try? await Task.sleep(for: .milliseconds(500))
            for window in NSApp.windows {
                if let sheet = window.attachedSheet { window.endSheet(sheet) }
            }
            QuitGuard.allowsQuit = true
            NSApp.terminate(nil)
        default:
            // Ends the run (issue #403): a mistyped command would otherwise pass unnoticed.
            DebugScriptChecks.fail(.unknownCommand(verb))
        }
    }

    /// import open, or one of the shared import commands.
    private static func runImportCommand(_ words: [String], model: CardImportModel, library: LibraryModel) async {
        if words.first == "open" {
            model.refreshSources()
            library.requestsImportWindow = true
            return
        }
        let importWindow = NSApp.windows.first { $0.isVisible && $0.title == String(localized: "Import") }
        if await DebugServerCommands.run(words, model: model, window: importWindow) { return }
        if !(await ImportDebugCommands.run(words, model: model, window: importWindow)) {
            print("debug-script: unknown import command")
        }
    }

    private static func selectSidebar(_ words: [String], model: LibraryModel) {
        let index = Int(words.dropFirst().first ?? "") ?? 0
        switch words.first {
        case "album" where model.albums.indices.contains(index): model.sidebarSelection = .album(model.albums[index].id)
        case "smart" where model.smartAlbums.indices.contains(index):
            model.sidebarSelection = .smartAlbum(model.smartAlbums[index].id)
        case "changed": model.sidebarSelection = .changedOnDisk
        case "builtin":
            model.sidebarSelection = BuiltInAlbum(rawValue: words.dropFirst().first ?? "").map { .builtIn($0) } ?? .allPhotos
        case "month" where model.captureMonths.indices.contains(index):
            let month = model.captureMonths[index]
            model.sidebarSelection = .month(year: month.year, month: month.month)
        default: model.sidebarSelection = .allPhotos
        }
    }

    /// `x y` in points from the window's top-left corner, as in a 1x snapshot.
    /// The inspector's scroll view is the one whose document is a flipped clip's host.
    /// Where the inspector is scrolled to, and whether the button titled
    /// `title` in it lies inside the visible part (Masking revealed, design §3).
    private static func printToggleVisibility(_ title: String, in view: NSView) {
        if let scrollView = view as? NSScrollView, scrollView.contentView is FlippedClipView,
           let document = scrollView.documentView {
            let clip = scrollView.contentView
            guard let button = descendant(of: NSButton.self, in: document, where: { $0.title == title }) else {
                print("debug-script: sharpenmap toggle not in the inspector (offset \(Int(clip.bounds.minY)))")
                return
            }
            let frame = button.convert(button.bounds, to: clip)
            print("debug-script: sharpenmap toggle visible \(clip.bounds.contains(frame)) state \(button.state == .on ? "on" : "off")"
                  + " enabled \(button.isEnabled) height \(Int(button.frame.height)) offset \(Int(clip.bounds.minY))"
                  + " tip '\(button.toolTip ?? "-")'")
            return
        }
        for subview in view.subviews { printToggleVisibility(title, in: subview) }
    }

    private static func descendant<V: NSView>(of type: V.Type, in view: NSView, where test: (V) -> Bool) -> V? {
        if let match = view as? V, test(match) { return match }
        for subview in view.subviews {
            if let match = descendant(of: type, in: subview, where: test) { return match }
        }
        return nil
    }

    private static func scrollInspector(_ target: String, in view: NSView) {
        if let scrollView = view as? NSScrollView, scrollView.contentView is FlippedClipView,
           let document = scrollView.documentView {
            let maximum = max(0, document.frame.height - scrollView.contentView.bounds.height)
            let y = target == "bottom" ? maximum : min(maximum, Double(target) ?? 0)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            return
        }
        for subview in view.subviews { scrollInspector(target, in: subview) }
    }

    /// The menu of the menu button at `<x> <y>`, kept for `menuhover end`.
    private static var menuRoot: NSMenu?
    private static var hoveredMenu: NSMenu?

    /// The item at `<x> <y> <item>[/<sub>]`: the menu button there, then the
    /// item's path in its menu.
    private static func menuItem(_ words: [String]) -> (NSMenu, Int)? {
        guard let window, let point = windowPoint(words, in: window),
              let hit = window.contentView?.superview?.hitTest(point) else { return nil }
        var view: NSView? = hit
        while let current = view, !(current is AppKitMenuButton.MenuPopUpButton) { view = current.superview }
        guard let button = view as? AppKitMenuButton.MenuPopUpButton, let menu = button.makeMenu?() else {
            print("debug-script: no menu button at that point")
            return nil
        }
        menuRoot = menu
        var target = menu
        let path = words.dropFirst(2).joined(separator: " ").split(separator: "/").map(String.init)
        for (depth, title) in path.enumerated() {
            guard let index = target.items.firstIndex(where: { $0.title == title }) else {
                print("debug-script: no menu item \(title)")
                return nil
            }
            if depth == path.count - 1 { return (target, index) }
            guard let submenu = target.items[index].submenu else { return nil }
            target = submenu
        }
        return nil
    }

    private static func windowPoint(_ words: [String], in window: NSWindow) -> NSPoint? {
        guard words.count >= 2, let x = Double(words[0]), let y = Double(words[1]) else { return nil }
        return NSPoint(x: x, y: window.frame.height - y)
    }

    /// A mouse down and up at a window point, through the event queue. Both
    /// at once: a control's tracking loop waits for the mouse up. SwiftUI
    /// buttons inside a scroll view ignore these synthetic clicks.
    static func postClick(at point: NSPoint, in window: NSWindow) {
        for (index, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: index + 1, clickCount: 1,
                pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// The handle's mouse methods with events at its zone, so a drag takes
    /// the path a real one does (without needing the app to be active).
    private static var heldDrag: NSPoint?

    private static func dragFilmStripHandle(_ handle: FilmStripHandleView, _ words: [String], in window: NSWindow) {
        func event(_ type: NSEvent.EventType, at point: NSPoint, clicks: Int = 1) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)
        }
        let start = handle.zoneCenterInWindow
        switch words.first {
        case "release":
            if let point = heldDrag, let up = event(.leftMouseUp, at: point) { handle.mouseUp(with: up) }
            heldDrag = nil
        case "reset":
            if let down = event(.leftMouseDown, at: start, clicks: 2) { handle.mouseDown(with: down) }
            if let up = event(.leftMouseUp, at: start, clicks: 2) { handle.mouseUp(with: up) }
        case let value?:
            guard let dy = Double(value) else { return }
            if let down = event(.leftMouseDown, at: start) { handle.mouseDown(with: down) }
            var point = start
            for step in 1...8 {
                point = NSPoint(x: start.x, y: start.y + CGFloat(dy) * CGFloat(step) / 8)
                if let drag = event(.leftMouseDragged, at: point) { handle.mouseDragged(with: drag) }
            }
            if words.dropFirst().first == "hold" {
                heldDrag = point
            } else if let up = event(.leftMouseUp, at: point) {
                handle.mouseUp(with: up)
            }
        case nil:
            break
        }
    }

    private static func filmStrip(in window: NSWindow) -> FilmStripController? {
        descendant(of: FilmStripCollectionView.self, in: window.contentView)?.controller
    }

    private static func printLoupe(at words: [String], model: LibraryModel) {
        guard let window, let scrollView = descendant(of: LoupeScrollView.self, in: window.contentView) else {
            print("debug-script: loupe mode \(model.mode) no canvas")
            return
        }
        let visible = scrollView.documentVisibleRect
        // Issue #282, design §20.1: the loupe column's width (the scroll view's frame) and the
        // caption's level and width, so a check can see that the caption never widens the column.
        var line = String(format: "debug-script: loupe mode %@ magnification %.3f visible %.0f,%.0f %.0fx%.0f column %.2f caption level %d width %.2f",
                          "\(model.mode)", scrollView.magnification, visible.minX, visible.minY, visible.width, visible.height,
                          scrollView.frame.width, LoupeCaptionReport.level, LoupeCaptionReport.width)
        if let point = windowPoint(words, in: window), let document = scrollView.documentView {
            let imagePoint = document.convert(point, from: nil)
            line += String(format: " point %.1f,%.1f", imagePoint.x, imagePoint.y)
        }
        print(line)
    }

    /// `print viewport`: the loupe's zoom and what is on screen, for the
    /// region and sharpness checks (viewport-render-1to1, design §5).
    private static func printViewport(model: LibraryModel) {
        let editor = model.editor
        guard let window, let scroll = descendant(of: LoupeScrollView.self, in: window.contentView) else {
            print("debug-script: viewport no canvas")
            return
        }
        let frame = editor.regionFrame.map { region in
            let size = region.outputSize
            return "\(Int(region.region.width))x\(Int(region.region.height)) at \(Int(region.region.minX)),\(Int(region.region.minY))"
                + " of \(Int(size.width))x\(Int(size.height))"
                + (region.adjustments == editor.adjustments ? " applied" : " other values")
                + (region.overlayMask.map { id in " overlay \(editor.adjustments.local.masks.firstIndex { $0.id == id } ?? -1)" } ?? "")
        } ?? "none"
        let tile = descendant(of: LoupeImageView.self, in: window.contentView)?.hasTile == true
        let image = descendant(of: LoupeImageView.self, in: window.contentView)
        print("debug-script: viewport layers \(image?.debugLayerOrder ?? "-") nearest \(image?.usesNearestFiltering == true)"
              + " awaitsFull \(editor.loupeAwaitsFullRendition) renders \(editor.debugRenderRequests) refinements \(editor.debugRefinementStarts)"
              + " fullWaits \(editor.debugFullRenditionWaits)")
        print(String(format: "debug-script: viewport covered %@ magnification %.3f bounds %.0fx%.0f live %@ tile %@ region frame %@ spinner %@ hist %@ visible %@",
                     editor.loupeViewport == nil ? "no" : "yes", scroll.magnification, image?.bounds.width ?? 0, image?.bounds.height ?? 0, editor.showsLive ? "yes" : "no", tile ? "shown" : "none", frame,
                     editor.isAwaitingSharpFrame ? "yes" : "no", editor.histogram.map { String(format: "%x", abs($0.hashValue) % 0xffffff) } ?? "none",
                     editor.loupeViewport.map { String(format: "%.4f,%.4f %.4fx%.4f", $0.minX, $0.minY, $0.width, $0.height) } ?? "-"))
    }

    /// `panes [<split> <divider> <x>]`: lists every split view in the window
    /// (index, orientation, each pane's width), after moving the given
    /// divider to `x` in its split view's coordinates if one is given.
    private static func splitViews(_ words: [String]) {
        guard let window else { return }
        var splits: [NSSplitView] = []
        func collect(_ view: NSView) {
            if let split = view as? NSSplitView { splits.append(split) }
            view.subviews.forEach(collect)
        }
        if let root = window.contentView?.superview { collect(root) }
        if words.count == 3, let index = Int(words[0]), let divider = Int(words[1]), let x = Double(words[2]),
           splits.indices.contains(index) {
            splits[index].setPosition(x, ofDividerAt: divider)
            splits[index].layoutSubtreeIfNeeded()
        }
        for (index, split) in splits.enumerated() {
            let widths = split.arrangedSubviews.map { String(format: "%.1f%@", $0.frame.width, $0.isHidden ? " hidden" : "") }
            print("debug-script: panes split \(index) \(split.isVertical ? "vertical" : "horizontal") widths [\(widths.joined(separator: ", "))]")
        }
    }

    private static func descendant<V: NSView>(of type: V.Type, in view: NSView?) -> V? {
        guard let view else { return nil }
        if let match = view as? V { return match }
        for subview in view.subviews {
            if let match = descendant(of: type, in: subview) { return match }
        }
        return nil
    }

    private static func printHit(_ window: NSWindow, at point: NSPoint) {
        guard let frameView = window.contentView?.superview else { return }
        var hit = frameView.hitTest(frameView.convert(point, from: nil))
        var chain: [String] = []
        while let view = hit, chain.count < 4 {
            chain.append(String(describing: type(of: view)))
            hit = view.superview
        }
        print("debug-script: \(Int(point.x)),\(Int(window.frame.height - point.y)) hits " + chain.joined(separator: " < "))
    }

    /// `contextmenu cell <n> | loupe | slider <title> [<item>[/<sub>]]`: prints the
    /// context menu a right-click there gets, or runs one of its items.
    private static func runContextMenu(_ words: [String]) {
        guard let window, let root = window.contentView else { return }
        var view: NSView?
        var point = NSPoint.zero
        var path = Array(words.dropFirst())
        switch words.first {
        case "cell":
            guard let index = path.first.flatMap(Int.init), let grid = descendant(of: PhotoCollectionView.self, in: root),
                  let frame = grid.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame else { break }
            path.removeFirst()
            view = grid
            point = grid.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        case "at":
            // At a point as `buttons` prints it (y from the top of the window).
            guard path.count >= 2, let x = Double(path[0]), let y = Double(path[1]) else { break }
            path.removeFirst(2)
            point = NSPoint(x: x, y: window.frame.height - y)
            var hit = window.contentView?.superview?.hitTest(point) ?? root.hitTest(point)
            var probe = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                           clickCount: 1, pressure: 1)
            while let candidate = hit, let event = probe, candidate.menu(for: event) == nil { hit = candidate.superview; probe = event }
            view = hit
        case "loupe":
            view = descendant(of: LoupeHostView.self, in: root)
            point = view.map { $0.convert(NSPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: nil) } ?? .zero
        case "video":
            // The middle of the picture, or `controls`: 30 pt above the bottom, where AVKit's bar is.
            view = descendant(of: VideoLoupeHostView.self, in: root)
            let onControls = path.first == "controls"
            if onControls { path.removeFirst() }
            point = view.map { $0.convert(NSPoint(x: $0.bounds.midX, y: onControls ? ($0.isFlipped ? $0.bounds.maxY - 30 : 30)
                                                      : $0.bounds.midY), to: nil) } ?? .zero
        case "heading":
            // Its own menu: an inspector heading by name (`DebugSectionOrderCommands`).
            let name = path.first ?? ""
            path = Array(path.dropFirst())
            guard let menu = DebugSectionOrderCommands.contextMenu(of: name) else {
                print("debug-script: no context menu")
                return
            }
            show(menu, running: path)
            return
        case "slider":
            let title = path.first ?? ""
            path.removeFirst()
            view = findSliderRow(titled: title, in: root)
            point = view.map { $0.convert(NSPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: nil) } ?? .zero
        default:
            break
        }
        guard let view, let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                         clickCount: 1, pressure: 1),
              let menu = view.menu(for: event) else {
            print("debug-script: no context menu")
            return
        }
        show(menu, running: path)
    }

    /// Prints a context menu, or runs the item at `path` in it.
    private static func show(_ menu: NSMenu, running path: [String]) {
        let target = path.joined(separator: " ").split(separator: "/").map(String.init)
        if target.isEmpty {
            func show(_ menu: NSMenu, _ prefix: String) {
                for item in menu.items {
                    let mark = item.state == .on ? " checked" : item.state == .mixed ? " mixed" : ""
                    let kind = item.isSectionHeader ? " [section]" : ""
                    let image = item.image == nil ? "" : " [image]"
                    print("debug-script: context \(item.isSeparatorItem ? "—" : prefix + item.title)\(mark)\(kind)\(image)")
                    if let sub = item.submenu { show(sub, prefix + item.title + "/") }
                }
            }
            show(menu, "")
            return
        }
        var current = menu
        for (depth, title) in target.enumerated() {
            guard let index = current.items.firstIndex(where: { $0.title == title }) else {
                print("debug-script: no context item \(title)")
                return
            }
            if depth == target.count - 1 {
                current.performActionForItem(at: index)
            } else if let sub = current.items[index].submenu {
                current = sub
            }
        }
    }

    /// Runs the enabled main menu item with this title, as a click would.
    private static func pressMenuItem(titled title: String) {
        func find(_ menu: NSMenu?) -> (NSMenu, Int)? {
            guard let menu else { return nil }
            // As if opened, like `menuitems`: SwiftUI may refresh its items only then.
            menu.delegate?.menuNeedsUpdate?(menu)
            menu.delegate?.menuWillOpen?(menu)
            menu.update()
            defer { menu.delegate?.menuDidClose?(menu) }
            for (index, item) in menu.items.enumerated() {
                if item.title == title { return (menu, index) }
                if let found = find(item.submenu) { return found }
            }
            return nil
        }
        guard let (menu, index) = find(NSApp.mainMenu) else {
            print("debug-script: no menu item \(title)")
            return
        }
        guard menu.items[index].isEnabled else {
            print("debug-script: menu item \(title) is disabled")
            return
        }
        menu.performActionForItem(at: index)
    }

    private static func findSliderRow(titled title: String, in view: NSView) -> SliderRow? {
        if let row = view as? SliderRow, row.title == title { return row }
        for subview in view.subviews {
            if let row = findSliderRow(titled: title, in: subview) { return row }
        }
        return nil
    }

    /// Main menu items whose title contains `text`: title, key equivalent and
    /// whether they are enabled, as AppKit sees them.
    private static func printMenuItems(containing text: String) {
        func visit(_ menu: NSMenu?, path: String) {
            // As if opened: SwiftUI may refresh its items only then.
            if let menu {
                menu.delegate?.menuNeedsUpdate?(menu)
                menu.delegate?.menuWillOpen?(menu)
                menu.update()
            }
            defer { if let menu { menu.delegate?.menuDidClose?(menu) } }
            let items = menu?.items ?? []
            for (index, item) in items.enumerated() where !item.isSeparatorItem {
                let itemPath = path.isEmpty ? item.title : path + "/" + item.title
                let afterSeparator = index > 0 && items[index - 1].isSeparatorItem
                if text.isEmpty || item.title.localizedCaseInsensitiveContains(text) {
                    var modifiers = ""
                    let mask = item.keyEquivalentModifierMask
                    if mask.contains(.control) { modifiers += "ctrl+" }
                    if mask.contains(.option) { modifiers += "opt+" }
                    if mask.contains(.shift) { modifiers += "shift+" }
                    if mask.contains(.command) { modifiers += "cmd+" }
                    let key = item.keyEquivalent.isEmpty ? "" : " key \(modifiers)\(item.keyEquivalent.debugDescription)"
                    print("debug-script: menu \(itemPath)\(key) \(item.isEnabled ? "enabled" : "disabled")"
                          + (item.state == .on ? " checked" : item.state == .mixed ? " mixed" : "")
                          + (afterSeparator ? " (after a separator)" : ""))
                }
                if let submenu = item.submenu { visit(submenu, path: itemPath) }
            }
        }
        visit(NSApp.mainMenu, path: "")
    }

    /// For each visible scroll view around SwiftUI content (the inspector's
    /// tabs): its visible width and how far the AppKit controls inside reach,
    /// so content wider than the pane shows as `overflow` (#218 sign-off).
    /// Then one line per segmented control inside (#223), since a script
    /// can't set the pane's width (see `printSegmentedWidth`); with a folder,
    /// also a drawing of each at the narrowest width.
    private static func printScrollWidths(in view: NSView, drawingTo folder: URL?) {
        if let scroll = view as? NSScrollView, !scroll.isHiddenOrHasHiddenAncestor,
           let document = scroll.documentView, String(describing: type(of: document)).contains("NSHostingView") {
            let clip = scroll.contentView
            var minX = CGFloat.infinity, maxX = -CGFloat.infinity, widest: (String, CGFloat) = ("-", 0)
            var segmented: [NSSegmentedControl] = []
            func visit(_ child: NSView) {
                if child is NSControl, !child.isHiddenOrHasHiddenAncestor {
                    let frame = child.convert(child.bounds, to: clip)
                    minX = min(minX, frame.minX)
                    maxX = max(maxX, frame.maxX)
                    if frame.width > widest.1 { widest = (String(describing: type(of: child)), frame.width) }
                    if let control = child as? NSSegmentedControl { segmented.append(control) }
                }
                child.subviews.forEach(visit)
            }
            visit(document)
            let width = clip.bounds.width
            // A legacy scroller (a mouse attached, or Show scroll bars:
            // Always) takes its width from the pane, so the visible width is
            // the pane's less the scroller's.
            let pane = scroll.frame.width
            let scroller = scroll.scrollerStyle == .legacy && scroll.hasVerticalScroller ? "legacy" : "overlay"
            guard minX.isFinite else {
                print("debug-script: inspectorwidth pane \(Int(pane)) scroller \(scroller) visible \(Int(width)) no controls")
                return
            }
            print("debug-script: inspectorwidth pane \(Int(pane)) scroller \(scroller) visible \(Int(width))"
                  + " controls \(Int(minX))...\(Int(maxX)) widest \(widest.0) \(Int(widest.1))"
                  + (minX < -0.5 || maxX > width + 0.5 ? " overflow" : " fits"))
            // The visible width when the pane is at its narrowest: the
            // scroller, if it takes room, takes the same then.
            let narrowestVisible = width - (pane - InspectorMetrics.minimumColumnWidth)
            for (index, control) in segmented.enumerated() {
                printSegmentedWidth(control, in: clip, narrowestVisible: narrowestVisible,
                                    drawingTo: folder?.appendingPathComponent("segmented-\(index).png"))
            }
            return
        }
        view.subviews.forEach { printScrollWidths(in: $0, drawingTo: folder) }
    }

    /// One segmented control at the inspector's narrowest width. `width` is
    /// its width now; `needs` its intrinsic width, which with `.fillEqually`
    /// is the segment count times (the widest label plus the control's
    /// padding), so a control that keeps its width can't be narrower;
    /// `x` where it starts in the visible area. The column's leading edge
    /// stays put as the pane narrows, so `room` is the column's trailing edge
    /// in the narrowest visible width less `x`; read it only when the line
    /// above says `fits`. `segment` is the room divided among the segments
    /// and `label` the widest label's text width in the control's font: a
    /// `fillsWidth` control shrinks below `needs` into its padding before a
    /// label is cut, so look at the drawing for that. Verdict: `fits`;
    /// `overflow` (a control that keeps its width would widen the column,
    /// #223); `compressed` (a `fillsWidth` control narrower than its
    /// intrinsic width: check the drawing).
    private static func printSegmentedWidth(_ control: NSSegmentedControl, in clip: NSClipView,
                                            narrowestVisible: CGFloat, drawingTo url: URL?) {
        let frame = control.convert(control.bounds, to: clip)
        let needs = control.intrinsicContentSize.width
        let fills = control.contentCompressionResistancePriority(for: .horizontal) < .defaultHigh
        let room = narrowestVisible - InspectorMetrics.padding - frame.minX
        let labels = segmentNames(control)
        let font = control.font ?? .systemFont(ofSize: NSFont.systemFontSize(for: control.controlSize))
        let label = labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let segment = room / CGFloat(max(control.segmentCount, 1))
        // `trailing`: the Presets view switch, which moves with the column's
        // trailing edge; `print presetsbar` checks its line.
        let verdict = switch InspectorSegmentedWidth.verdict(frame: frame, needs: needs, fillsWidth: fills,
                                                             visibleWidth: clip.bounds.width, room: room,
                                                             padding: InspectorMetrics.padding) {
        case .trailing: "trailing (see print presetsbar)"
        case let other: other.rawValue
        }
        let points = { (value: CGFloat) in String(format: "%.1f", value) }
        print("debug-script: inspectorwidth segmented \(labels.joined(separator: "/")) width \(points(frame.width))"
              + " needs \(points(needs)) x \(points(frame.minX)) \(fills ? "fillsWidth" : "keepsWidth")"
              + " narrowest room \(points(room)) segment \(points(segment)) label \(points(label)) \(verdict)")
        if let url { drawSegmented(like: control, width: room, to: url) }
    }

    /// Draws a copy of a segmented control (labels, size, font, selection,
    /// appearance) at a width, to see whether its labels are cut there: at
    /// the narrowest room, the width a control that fills the column gets.
    private static func drawSegmented(like control: NSSegmentedControl, width: CGFloat, to url: URL) {
        let labels = (0..<control.segmentCount).map { control.label(forSegment: $0) ?? "" }
        let images = (0..<control.segmentCount).compactMap { control.image(forSegment: $0) }
        // Icon-only segments (the Presets view switch) are copied with their images and widths.
        let copy = labels.allSatisfy(\.isEmpty) && images.count == control.segmentCount
            ? NSSegmentedControl(images: images, trackingMode: control.trackingMode, target: nil, action: nil)
            : NSSegmentedControl(labels: labels, trackingMode: control.trackingMode, target: nil, action: nil)
        copy.controlSize = control.controlSize
        copy.font = control.font
        copy.segmentDistribution = control.segmentDistribution
        for index in 0..<control.segmentCount where control.width(forSegment: index) > 0 {
            copy.setWidth(control.width(forSegment: index), forSegment: index)
        }
        copy.selectedSegment = control.selectedSegment
        copy.appearance = control.effectiveAppearance
        for index in 0..<control.segmentCount { copy.setEnabled(control.isEnabled(forSegment: index), forSegment: index) }
        let margin: CGFloat = 4
        copy.frame = NSRect(x: margin, y: margin, width: width.rounded(.down), height: control.bounds.height)
        // On the window's background: the labels are drawn for it.
        let backdrop = Backdrop(frame: NSRect(x: 0, y: 0, width: copy.frame.maxX + margin, height: copy.frame.maxY + margin))
        backdrop.appearance = control.effectiveAppearance
        backdrop.addSubview(copy)
        guard let rep = backdrop.bitmapImageRepForCachingDisplay(in: backdrop.bounds) else { return }
        backdrop.cacheDisplay(in: backdrop.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]), (try? data.write(to: url)) != nil else {
            print("debug-script: could not write \(url.path)")
            return
        }
        print("debug-script: wrote \(url.path) at width \(Int(width.rounded(.down))) (copy needs \(Int(copy.intrinsicContentSize.width.rounded(.up))))")
    }

    /// A segmented control's segment names: the label, or for an icon-only
    /// segment its image's accessibility description.
    private static func segmentNames(_ control: NSSegmentedControl) -> [String] {
        (0..<control.segmentCount).map { index in
            control.label(forSegment: index).flatMap { $0.isEmpty ? nil : $0 }
                ?? control.image(forSegment: index)?.accessibilityDescription ?? ""
        }
    }

    static func printButtons(in view: NSView, window: NSWindow) {
        if let button = view as? NSControl, button is NSButton || button is NSSegmentedControl,
           !view.isHiddenOrHasHiddenAncestor {
            let frame = button.convert(button.bounds, to: nil)
            let title = (button as? NSButton)?.title ?? ""
            let name = title.isEmpty ? (button.accessibilityLabel() ?? button.toolTip ?? "") : title
            // Dimmed buttons and tooltips that say something other than the name.
            let tip = button.toolTip.flatMap { $0 == name ? nil : " tip '\($0)'" } ?? ""
            // A segmented control's selection and a check box's state, for headings that show them.
            let selection = (button as? NSSegmentedControl).map { control in
                // Each segment's name (an icon segment's is its image's description) and tooltip.
                let tips = (0..<control.segmentCount).map { control.toolTip(forSegment: $0) ?? "" }
                return " selected \(control.selectedSegment) segments '\(segmentNames(control).joined(separator: "'/'"))'"
                    + (tips.allSatisfy(\.isEmpty) ? "" : " segmentTips '\(tips.joined(separator: "'/'"))'")
            } ?? ""
            // VoiceOver's value, where a button has one (a Presets list row's applied mark).
            let value = (button.accessibilityValue() as? String).flatMap { $0.isEmpty ? nil : " value '\($0)'" } ?? ""
            let checkState = (button as? NSButton).flatMap { box in
                box.allowsMixedState ? " state \(box.state == .on ? "on" : box.state == .mixed ? "mixed" : "off")" : nil
            } ?? ""
            print("debug-script: button '\(name)' at \(Int(frame.midX)),\(Int(window.frame.height - frame.midY))"
                  + " width \(Int(frame.width)) \(type(of: button))" + (button.isEnabled ? "" : " disabled") + tip
                  + selection + checkState + value)
        }
        for subview in view.subviews { printButtons(in: subview, window: window) }
    }

    /// Sends an action up the responder chain from the window's first responder,
    /// the way a menu item does in the key window. (A scripted launch is often
    /// not the active app, so there may be no key window to send it to.)
    private static func perform(_ action: Selector, _ name: String) {
        guard let responder = window?.firstResponder, responder.tryToPerform(action, with: nil) else {
            print("debug-script: nothing handled \(name)")
            return
        }
    }

    private static func printState(_ words: [String], model: LibraryModel) {
        let what = words.first ?? ""
        switch what {
        case "title":
            print("debug-script: title \(model.windowTitle) | \(model.windowSubtitle) | rating \(model.ratingRule) flag \(model.flagRule)"
                  + " search '\(model.searchText)' sort \(model.sort.key.rawValue) \(model.sort.ascending ? "asc" : "desc")")
        case "activity":
            let jobs = ActivityToolbarItem.jobs(model).map {
                $0.title + ($0.toolbarTitle.map { " (toolbar: \($0))" } ?? "") + ($0.detail.map { " | " + $0 } ?? "")
            }
                .joined(separator: "; ")
            // `popover`: what the model holds; `on screen`: AppKit has a popover's window up.
            let onScreen = popoverWindow != nil
            // The popover's top left in the library window's points from its top left, and its size.
            var placed = ""
            if let popover = popoverWindow, let library = window {
                placed = " at \(Int(popover.frame.minX - library.frame.minX)),\(Int(library.frame.maxY - popover.frame.maxY))"
                    + " size \(Int(popover.frame.width))x\(Int(popover.frame.height))"
                    + " window \(Int(library.frame.width))x\(Int(library.frame.height))"
            }
            let running = !ActivityToolbarItem.jobs(model).isEmpty
            let badge = model.activity.badge(jobsRunning: running)
            let itemState = switch badge {
            case .count(let count): "unread \(count)"
            case .warning(let count): "warning \(count)"
            case .none: running ? "job" : "rest"
            }
            print("debug-script: activity item \(itemState) jobs [\(jobs)] unseen \(model.activity.unseenCount)"
                  + " warning \(model.activity.unseenHasWarning) popover \(model.activity.isPopoverShown)"
                  + " anchor \(model.activity.anchor == .item ? "item" : "window") on screen \(onScreen)\(placed)"
                  + " itemOnScreen \(ActivityAnchorProbe.itemIsOnScreen(in: window)) messages \(model.activity.messages.count)"
                  + " help '\(ActivityText.unread(badge) ?? "-")'"
                  + " last \(model.activity.messages.last.map { "[\($0.title ?? "-")] \($0.text)" } ?? "-")")
        case "grid":
            if let scroll = window.flatMap({ descendant(of: PhotoCollectionView.self, in: $0.contentView) })?.enclosingScrollView {
                print("debug-script: grid inset top \(scroll.contentInsets.top) visible \(scroll.documentVisibleRect.integral)"
                      + " automatic \(scroll.automaticallyAdjustsContentInsets)")
            }
        case "appearance":
            for window in NSApp.windows where window.isVisible {
                print("debug-script: appearance '\(window.title)' set \(window.appearance?.name.rawValue ?? "nil")"
                      + " effective \(window.effectiveAppearance.name.rawValue)")
            }
        case "announcement":
            print("debug-script: announcement \(AccessibilityText.lastAnnouncement ?? "-")")
        case "viewport":
            printViewport(model: model)
        case "previews":
            // The renditions of the focused photo's saved edit: AC14's cached preview and thumbnail.
            guard let item = model.focusedItem, let request = model.previewRequest(for: item, tier: .preview) else {
                print("debug-script: previews none")
                return
            }
            let key = request.key
            let thumbnail = PreviewCacheKey(contentHash: key.contentHash, editStackHash: key.editStackHash, tier: .thumbnail)
            print("debug-script: previews hash \(key.editStackHash.prefix(12)) saved \(model.editor.savedAdjustments.editStack.renderHash.prefix(12))"
                  + " memory preview \(model.previews.memoryCachedImage(for: request) != nil) disk preview \(model.previews.cache.contains(key))"
                  + " disk thumbnail \(thumbnail.map(model.previews.cache.contains) ?? false)")
        case "frames":
            let editor = model.editor
            for (index, entry) in editor.frameTrace.enumerated() {
                print(String(format: "debug-script: frame %d %@ %@ %@ %.1f ms%@", index, entry.sharp ? "sharp" : "soft",
                             entry.valuesAreCurrent ? "current" : "behind", entry.interactive ? "interactive" : "still",
                             entry.seconds * 1000, (entry.region.map { " region \(Int($0.width))x\(Int($0.height))" } ?? "")
                                 + (entry.decode.map { " decode \($0)" } ?? "")))
            }
            print("debug-script: frames \(editor.frameTrace.count) sharp \(editor.frameTrace.filter(\.sharp).count)")
            editor.resetFrameTrace()
        case "hdr":
            let potential = window?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1
            let current = window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
            let headroom = model.loupeDisplay.hdrHeadroom.map { String(format: "%.2f", $0) } ?? "none"
            print("debug-script: hdr setting \(model.showsHDR) screen potential \(potential) current \(current)"
                  + " loupe headroom \(headroom)")
            // Issue #282: a gain-map photo in HDR (the temporary switch, then the visit).
            let report = model.loupeDisplay.gainMapReport
            func value(_ number: Float?) -> String { number.map { String(format: "%.2f", $0) } ?? "none" }
            let frame = model.editor.frame.map { $0.headroom.map { String(format: "hdr %.2f", $0) } ?? "sdr" } ?? "none"
            // The region frame at 100% and above (review F1, F11).
            let tile = model.editor.regionFrame.map { $0.headroom.map { String(format: "hdr %.2f", $0) } ?? "sdr" } ?? "none"
            let item = model.focusedItem
            print("debug-script: gainmap has choice \(model.editor.hasGainMap) choice \(model.editor.adjustments.hdrIsOn)"
                  + " can set \(model.editor.canSetHDR)"
                  + " item \(item?.hdr ?? false) wants \(report.wantsHDR)"
                  + " gain-map \(report.isGainMap) shown \(report.visit.shown?.rawValue ?? "none")"
                  + " changes \(report.visit.changes) versions \(report.shownVersions.map(\.rawValue).joined(separator: ","))"
                  + " badge '\(report.badge)' spinner \(model.loupeDisplay.hdrSpinner) failed \(report.failed)"
                  + " rendered \(value(report.visit.renderedHeadroom)) display \(value(report.displayHeadroom))"
                  + " allowed \(value(report.allowedHeadroom)) allowed now \(value(report.allowedNow))"
                  + " known limit \(value(report.settledReading)) request \(value(report.requestedHeadroom))"
                  + " file \(value(report.fileHeadroom)) ceiling \(value(report.ceiling)) refits \(report.refits)"
                  + " live frame \(frame) tile \(tile) showsLive \(model.editor.showsLive)"
                  + " crop image \(model.editor.cropImage.map { String(format: "%.2f", $0.contentHeadroom) } ?? "none")"
                  + " histogram \(model.editor.hdrHistogram.map { String(format: "hdr above white %.3f", $0.shareAboveWhite) } ?? "none")"
                  + " shows hdr histogram \(model.loupeDisplay.histogramIsHDR)"
                  + " inspector histogram \(model.showsHDRHistogram ? (model.hdrHistogramCounts == nil ? "hdr empty" : "hdr") : "sdr")")
            print("debug-script: hdr badge text '\(HDRText.badge(model.loupeDisplay.hdrStatus) ?? "")'"
                  + " help '\(HDRText.help(model.loupeDisplay.hdrStatus) ?? "")'")
        case "messages":
            // Every Activity row, oldest first, and whether an alert or sheet is up.
            for message in model.activity.messages {
                print("debug-script: message [\(message.title ?? "-")] \(message.isWarning ? "warning" : "information"): "
                      + message.text.replacingOccurrences(of: "\n", with: " / "))
            }
            let sheet = window?.attachedSheet.map { "\(type(of: $0)) '\($0.title)'" } ?? "none"
            print("debug-script: messages \(model.activity.messages.count), sheet or alert \(sheet)")
        case "inspector":
            print("debug-script: inspector shown \(model.showsInspector) tab \(model.inspectorTab) keywords expanded "
                  + "\(InspectorExpansion.shared.isExpanded(InspectorView.keywordsKey, family: .info, default: true))")
        case "fringe":
            DebugLensCommands.printState(model: model)
        case "magnifier":
            DebugLensCommands.printMagnifier(all: false, model: model)
        case "sharpenmap":
            let editor = model.editor
            let shown = editor.shownSharpeningMap
            let badge = shown.map(SharpeningMapText.badge) ?? "-"
            let details = InspectorExpansion.shared.isExpanded(LibraryModel.detailsExpansionKey, family: .adjust, default: true)
            print("debug-script: sharpenmap asked \(editor.showsSharpeningMap) onScreen \(shown != nil)"
                  + " badge '\(badge)' refining \(editor.isRefiningSharpeningMap) canShow \(model.canShowSharpeningMap)"
                  + " fullResolution \(editor.holdsFullResolutionMap)"
                  + " keptFrames \(editor.debugKeptMapFrames) overBudget \(editor.keptMapFramesOverBudget)")
            let frame = editor.frame.map { frame in
                "\(frame.content == .sharpeningMap ? "map" : "photo") of "
                    + (frame.adjustments == editor.adjustments ? "applied values" : "other values")
                    + " masking \(Int(frame.adjustments.sharpen.masking))"
                    + (frame.content == .sharpeningMap ? (frame.isFullResolutionMap ? " full resolution" : " estimate") : "")
            } ?? "none"
            print("debug-script: sharpenmap frame \(frame)")
            print("debug-script: sharpenmap overlay \(editor.showsMaskOverlay) original \(editor.showsOriginal)"
                  + " live \(editor.showsLive) histogram \(editor.histogram != nil) inspector \(model.showsInspector)"
                  + " tab \(model.inspectorTab) details expanded \(details)")
            print("debug-script: sharpenmap legend '\(shown.map(SharpeningMapText.legend) ?? SharpeningMapText.hint)'")
            if let root = window?.contentView?.superview { printToggleVisibility(SharpeningMapText.name, in: root) }
        case "menustate":
            // What the menus read, apart from whether the window is key (a
            // scripted launch often is not the active app).
            let state = LibraryMenuState(model)
            print("debug-script: menustate key \(state.isWindowKey) mode \(state.mode) selected \(state.selectedCount)"
                  + " stop \(state.stoppableJob.map(\.rawValue) ?? "none")"
                  + " export \(state.canExport)"
                  + " resetCrop \(state.canResetCrop) addMask \(state.canAddMask) video \(state.showsLoupeVideo)"
                  + " playing \(state.isVideoPlaying) pair \(state.pairDisplay.map { "\($0.raw)/\($0.companion)" } ?? "none") savePreset \(state.canSaveAsPreset) resetAll \(state.canResetAll) maskSelected \(state.hasSelectedMask) overlay \(state.showsMaskOverlay)"
                  + " bareKeys \(state.bareKeysActive) editLoupePhoto \(state.canEditLoupePhoto) cropping \(state.isCropping)"
                  + " sharpenMap \(state.showsSharpeningMap) canShowSharpenMap \(state.canShowSharpeningMap)"
                  + " sharpenMapNotApplied \(state.sharpeningMapNotApplied)"
                  + " comparing \(state.isComparing) canCompare \(state.canCompare) linked \(state.linksComparison)"
                  + " history \(state.canShowHistory)"
                  + " sidebarKeys \(state.sidebarHasKeyboard) showInFinder \(state.canShowInFinder)"
                  + " showTargetsInFinder \(state.canShowTargetsInFinder) canRemove \(state.canRemoveFromLibrary)"
                  + " canDuplicate \(state.canDuplicate) showActivity \(state.canShowActivity)"
                  + " sidebarItem \(state.sidebarItem.map { ($0.isProject ? "project " : "") + $0.name } ?? "none")"
                  + " rename \(state.sidebarItem?.renameRoute.map { "\($0)" } ?? "none")")
        case "empty":
            // The browser's empty state (design.md N3), as the view chooses it.
            print("debug-script: empty \(model.emptyState.map { "\($0)" } ?? "none") source '\(model.title(for: model.sidebarSelection))'"
                  + " symbol \(SidebarSymbols.symbol(for: model.sidebarSelection))"
                  + " showing \(model.itemCount) library \(model.libraryCount) filtered \(model.isFiltered)")
        case "selection":
            print("debug-script: selection \(model.selection.count), focus \(model.focusIndex.map(String.init) ?? "-")")
        case "keywords":
            print("debug-script: keywords " + model.keywords.map { "\($0.name)=\($0.count)" }.joined(separator: " "))
        case "responder":
            print("debug-script: key \(NSApp.keyWindow.map { "\(type(of: $0))" } ?? "nil") first \(window?.firstResponder.map { "\(type(of: $0))" } ?? "nil") shared undo \(window?.undoManager === model.undoManager)")
        case "undo":
            // The names `expect undo` and `expect redo` compare.
            print("debug-script: undo '\(DebugCheckCommands.undoName(model.undoManager))'"
                  + " redo '\(DebugCheckCommands.redoName(model.undoManager))'")
        case "suggestions":
            let ids = model.actionTargetVersionIDs
            Task {
                let summary = try? await model.catalog.suggestionSummary(forVersions: ids)
                print("debug-script: suggestions " + (summary?.suggestions ?? []).map {
                    "\($0.name)=\($0.count)@\(String(format: "%.2f", $0.confidence))"
                }.joined(separator: " ") + " unanalyzed \(summary?.unanalyzedCount ?? -1)")
            }
        case "sidebar":
            // Separate pieces: as one expression, Swift 6.2 gives up type-checking it.
            let counts: [String] = model.sidebarCounts.map { "\(model.title(for: $0.key))=\($0.value)" }.sorted()
            let albums: String = model.albums.map { "\($0.album.name)=\($0.count)" }.joined(separator: " ")
            let months: String = model.captureMonths.map { "\($0.id)=\($0.count)" }.joined(separator: " ")
            print("debug-script: albums \(albums) | months \(months) | \(counts.joined(separator: " ")) | showing \(model.items.count)")
        case "disk":
            print("debug-script: changed on disk \(model.sidecarSync.diskChangeCount), writes \(model.sidecarSync.writesSidecars)")
        case "import":
            ImportDebugCommands.printState(model.cardImport)
        case "adjustments":
            DebugAdjustCommands.printState(model.editor)
            print("debug-script: adjust tab \(model.mode == .loupe ? "\(model.loupeAdjustState)" : "grid")")
        case "items":
            // By file name; `print copies` lists the names the grid shows.
            print("debug-script: items " + model.items.prefix(12).map { "\($0.baseName):\($0.rating.rawValue)" }.joined(separator: " "))
        default:
            // A query `expect` reads (`DebugCheckCommands`), as it reads it.
            print(checks?.printLine(words) ?? "debug-script: nothing to print for \(what)")
        }
    }

    private static func send(_ spec: String, posted: Bool = false) {
        guard let window else { return }
        var flags: NSEvent.ModifierFlags = []
        var key = spec
        while let range = key.range(of: "+"), key.count > 1 {
            switch key[..<range.lowerBound] {
            case "opt": flags.insert(.option)
            case "shift": flags.insert(.shift)
            case "cmd": flags.insert(.command)
            default: break
            }
            key = String(key[range.upperBound...])
        }
        let named: [String: (UInt16, String)] = [
            "left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"),
            "return": (36, "\r"), "escape": (53, "\u{1B}"), "space": (49, " "), "delete": (51, "\u{7F}"), "tab": (48, "\t"),
            "home": (115, "\u{F729}"), "end": (119, "\u{F72B}"), "pageup": (116, "\u{F72C}"), "pagedown": (121, "\u{F72D}"),
        ]
        let digits: [String: UInt16] = ["0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26]
        let letters: [String: UInt16] = ["p": 35, "x": 7, "u": 32, "z": 6, "[": 33, "]": 30, "r": 15, ".": 47, "s": 1,
                                         "a": 0, "f": 3, "c": 8, "h": 4, "v": 9]
        let (code, characters) = named[key] ?? (digits[key] ?? letters[key] ?? 0, key)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil,
                                               characters: characters, charactersIgnoringModifiers: characters,
                                               isARepeat: false, keyCode: code)
            else { continue }
            // Through the application when it is active, so local event monitors see
            // the key as they would a real one; a scripted launch often is not.
            if posted {
                NSApp.postEvent(event, atStart: false)
            } else if NSApp.isActive, NSApp.keyWindow === window {
                NSApp.sendEvent(event)
            } else {
                window.sendEvent(event)
            }
        }
    }

    /// Renders the window's layer tree, which includes layer contents that
    /// `cacheDisplay` would miss.
    private static func snapshot(to url: URL) {
        guard let window else {
            print("debug-script: no window to snapshot")
            return
        }
        WindowSnapshot.write(window, to: url)
    }
}

/// The window's background behind a drawing of a control (`drawSegmented`).
private final class Backdrop: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}
#endif
