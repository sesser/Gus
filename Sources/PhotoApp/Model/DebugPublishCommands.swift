#if DEBUG_SCRIPT
import AppKit
import Foundation
import PhotoCore
import PhotoFixtures
import PhotoUI

/// The debug script's publishing commands (issue #28, design §14), words
/// after `publish`. The server is the fake one (`import server fake start`,
/// then `import server add Home fake`); nothing here prints a key.
///
///     publish sheet                       File ▸ Publish… on the targets; waits for the check
///     publish print                       the sheet: server, check, issues, album, captions, buttons
///     publish server <name>               chooses a saved server; waits for the check
///     publish album none|new <name>|existing <name> | show timeline|archive | stacking on|off
///     publish description <text>          typed for this run
///     publish preset apply <name>         the Files section's Preset menu (issue #286)
///     publish settings open|cancel|done | settings metadata all|nolocation|copyright|none
///                                         (open prints Include HDR's control: absent, issue #286)
///                                         | settings watermark <file>   (as Choose Image… picking it)
///     publish map open|cancel|done|print | map add <folder> <server path>
///     publish originals                   Check Originals; waits and prints the result
///     publish start                       Publish N Photos; prints whether it asked or started
///     publish answer skip|newcopy|cancel  the Skip or New Copy alert; waits for the answer's read of the saved
///                                         server and prints whether a run started (review D-15)
///     publish stopatsent                  stops the run when the next upload is fully sent
///     publish wait                        until the run ends; prints the Activity row
///     publish stop                        File ▸ Stop Publishing
///     publish results [print|retry|close] | results run <n>   (the Run pop-up's item n, latest first)
///     publish serversheet add|edit|close|print|submit | field name|address|key <text> | confirm on|off
///                                         (address `fake`, or `fakehost`: the fake server named localhost)
///     publish menu                        what Publish, Publish Results and Stop allow
///     publish job                         the Activity job: title, detail, progress, Stop
///     publish activity                    the newest Activity message, its Show Results… and when it was posted
///     publish sheet nowait                File ▸ Publish… and print at once, before the check (review F9)
///     publish press | cancel              Publish N Photos without waiting | the sheet's Cancel (review F1)
///     publish map type <text>             types into the last pair's server field, a character at a
///                                         time through the field editor (review F6); map focus prints
///                                         which field has the keyboard (review F17)
///     publish originals nowait            starts Check Originals and returns (review F11)
///     publish servers                     the saved servers as the sheet and Retry Failed know them (review F4)
///     publish scroll top|bottom|<points>  scrolls the library window's sheet (this one, Export's, the results)
///                                         so a snapshot shows what is below its fold
///     publish link on|off | metadata on|off | download on|off | expiry never|hour|day|week|month
///                  | password <text>|clear | confirm <text>|clear | print
///                                         the Share Link section (issue #297); a password is printed only as
///                                         set or empty, never its text
///     publish results link                the results' Share Link section: rows, captions, Create Link…
///     publish results copy [<n>]          Copy Link on the n-th made link (1-based); prints the pasteboard's
///                                         host and whether it holds a link and the concealed marker, never the address
///     publish menucopy                    File ▸ Copy Share Link, then the pasteboard as above. WRITES THE REAL
///                                         GENERAL PASTEBOARD (a fake-server link, concealed), replacing what the
///                                         person had copied; so does `publish results copy`. Run neither in a
///                                         check that does not need the clipboard
///     publish pasteboard                  the pasteboard as above, with its change count (a run's end must not change it)
///     publish linkpage open|cancel|create [nowait]|wait|print | password <text> | confirm <text> | metadata on|off
///                                         Create Link…'s page (create waits for its end unless nowait; wait
///                                         waits for the results' run's create, the page open or not)
///     publish opening                     whether the results sheet is up, whether a run's results wait for the
///                                         window (issue #326), what keeps them waiting, and the app's and
///                                         window's state (active, key, minimized, attached sheet); never a link
///     publish window alert | endalert     an alert run through `WindowModal` on the library window, and its end
///                                         (the AppKit-attached sheets the results sheet waits for)
///     publish window miniaturize|deminiaturize|hide|show
///                                         the library window as the Dock or a close would leave it, without
///                                         activating the app (hide is orderOut: a closed window's state)
///     publish window hideapp | unhideapp  the app hidden as ⌘H does (`NSApp.hide`: every window ordered out,
///                                         so isVisible is false) and shown again without activating it
///                                         (`unhideWithoutActivation`; `unhide` would activate the app)
///
/// Apple Photos (issue #299, design §11). A scripted launch never has the real
/// Photos library (R14): `publish photos fake` gives it an in-memory one, and
/// Open System Settings… only records the address it would open.
///
///     publish photos fake [<state>]       the fake Photos library as a destination; state notasked (the
///                                         default), authorized, denied or restricted
///     publish photos access <state>       the fake's access state from now on, as System Settings changes it
///     publish photos request allow|deny|hold
///                                         how the fake answers the next permission request (hold: until answered)
///     publish photos answer allow|deny    answers a held request, as the person at the prompt
///     publish photos fail <cause> [<n>]   the next n adds (1) fail: denied, restricted, offline, switched,
///                                         space, invalid, interrupted, other
///     publish photos hold                 the next add is held, as Photos still working on it
///     publish photos release [<cause>]    ends the held add: accepted, or failing with the cause
///     publish photos noid                 the next add is accepted with no identifier (code review C2)
///     publish photos waithold             until an add is held
///     publish photos stopathandover       stops the run as the next add is handed to Photos
///     publish photos activate | checkagain
///                                         posts the app-became-active notification the sheet reads access
///                                         on, or the denied block's Check Again (then the state and the
///                                         "Still …" line it shows)
///     publish photos settings             Open System Settings… then the address asked for
///     publish photos copy                 Copy Command, then the pasteboard's text; what the general pasteboard
///                                         held before is written back after the read
///     publish photos print                the fake's calls: status reads, requests, each add with its name,
///                                         creation date, size and identifier
///     publish destination photos          chooses Apple Photos in the Destination pop-up
///     publish quit                        the quit alert's text, as ⌘Q would show it now (it asks nothing)
@MainActor
enum DebugPublishCommands {
    /// The fake Photos library a scripted launch publishes to.
    private static var fakePhotoLibrary: FakePhotoLibrary?
    /// What Open System Settings… asked for in this launch.
    private static var settingsOpened: [String] = []

    static func run(_ words: [String], model: LibraryModel) async {
        let publish = model.publish
        let rest = Array(words.dropFirst())
        switch words.first {
        case "sheet":
            publish.begin()
            if rest.first != "nowait" { await settle(publish) }
            printSheet(model)
        case "press":
            Task { await publish.confirm() }
            try? await Task.sleep(for: .milliseconds(100))
            printSheet(model)
        case "cancel":
            model.showsPublishSheet = false
            try? await Task.sleep(for: .milliseconds(300))
        case "scroll":
            scrollSheet(rest.first ?? "top", model: model)
            try? await Task.sleep(for: .milliseconds(300))
        case "preset":
            await publish.refreshPresets()
            if rest.first == "apply" {
                let name = rest.dropFirst().joined(separator: " ")
                guard let preset = publish.presets.first(where: { $0.name == name }) else {
                    return print("debug-script: publish preset: no '\(name)'")
                }
                publish.applyPreset(id: preset.id)
            }
            print("debug-script: publish preset '\(publish.presets.first { $0.id == publish.presetID }?.name ?? "-")'"
                  + " settings \((try? publish.editor.settings.jsonString()) ?? "")")
        case "servers":
            print("debug-script: publish servers \(publish.servers.map { "\($0.name) \($0.address)" })")
        case "print":
            printSheet(model)
        case "server":
            let name = rest.joined(separator: " ")
            guard let service = publish.servers.first(where: { $0.name == name }) else {
                return print("debug-script: publish server: no '\(name)'")
            }
            await publish.choose(service)
            await settle(publish)
        case "album":
            switch rest.first {
            case "new":
                publish.newAlbumName = rest.dropFirst().joined(separator: " ")
                publish.album = .new(name: publish.newAlbumName)
            case "existing":
                let name = rest.dropFirst().joined(separator: " ")
                if let album = publish.albums.first(where: { $0.name == name }) {
                    publish.album = .existing(id: album.id, name: album.name)
                } else {
                    print("debug-script: publish album: no '\(name)'")
                }
            default:
                publish.album = .none
            }
        case "show":
            publish.visibility = rest.first == "archive" ? .archive : .timeline
        case "stacking":
            publish.stacking = rest.first != "off"
            await settle(publish)
        case "description":
            publish.description = rest.joined(separator: " ")
        case "settings":
            switch rest.first {
            case "open":
                publish.showSettingsPage()
                print("debug-script: publish settings " + DebugExportCommands.hdrControlLine(publish.editor.settings,
                                                                                            offersHDR: false))
            case "cancel": publish.closeSettingsPage(keeping: false)
            case "done": publish.closeSettingsPage(keeping: true)
            case "metadata":
                let level: ExportSettings.Metadata = switch rest.dropFirst().first {
                case "nolocation": .noLocation
                case "copyright": .copyright
                case "none": .none
                default: .all
                }
                publish.editor.settings.metadata = level
            case "watermark":
                // As Choose Image… picking that file (review F27).
                let path = rest.dropFirst().joined(separator: " ")
                publish.editor.watermarkPicked(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                try? await Task.sleep(for: .milliseconds(200))
            default: break
            }
        case "map":
            switch rest.first {
            case "open": publish.showFolderMapPage()
            case "cancel": publish.closeFolderMapPage(saving: false)
            case "done":
                publish.closeFolderMapPage(saving: true)
                try? await Task.sleep(for: .milliseconds(200))
            case "type":
                await typeInLastServerField(rest.dropFirst().joined(separator: " "), model: model)
            case "focus":
                printFocus(model)
            case "add":
                guard rest.count >= 3 else { return }
                publish.addFolder(URL(fileURLWithPath: (rest[1] as NSString).expandingTildeInPath, isDirectory: true))
                if let last = publish.editingMap.indices.last {
                    publish.editingMap[last].serverPath = rest.dropFirst(2).joined(separator: " ")
                }
            default:
                for mapping in publish.editingMap {
                    let shown = publish.displayPath(mapping)
                    let example = publish.example(for: mapping).map { PublishText.lookedFor($0.name, at: $0.path) }
                        ?? PublishText.noSelectedPhotoHere
                    print("debug-script: publish map '\(shown.path)'\(shown.connected ? "" : " (not connected)") -> "
                          + "'\(mapping.serverPath)' issues \(PublishFolderMapping.issues(of: mapping, in: publish.editingMap)) "
                          + "example '\(example)'")
                }
                print("debug-script: publish map done \(publish.folderMapCanSave ? "enabled" : "dimmed")")
            }
        case "originals":
            publish.checkOriginals()
            if rest.first == "nowait" { return printOriginals(publish) }
            while case .running = publish.originals { try? await Task.sleep(for: .milliseconds(50)) }
            printOriginals(publish)
        case "start":
            let started = await publish.confirm()
            if let question = publish.question {
                printQuestion(question)
            } else {
                print("debug-script: publish start \(started ? "started" : "refused") issue '\(publish.startIssue ?? "-")'")
            }
        case "answer":
            switch rest.first {
            case "skip": publish.answer(skip: true)
            case "newcopy": publish.answer(skip: false)
            default: publish.question = nil
            }
            // The answer reads the saved server first (review D-15).
            for _ in 0..<200 where publish.isConfirming { try? await Task.sleep(for: .milliseconds(25)) }
            print("debug-script: publish answer \(publish.isPublishing ? "started" : "not started") "
                  + "issue '\(publish.startIssue ?? "-")'")
        case "stopatsent":
            publish.debugOnFullySent = { Task { @MainActor in model.publish.cancel() } }
        case "wait":
            while publish.isPublishing { try? await Task.sleep(for: .milliseconds(50)) }
            publish.debugOnFullySent = nil
            printActivity(model)
        case "activity":
            printActivity(model)
        case "stop":
            if let job = model.newestStoppableJob { model.stop(job) }
            try? await Task.sleep(for: .milliseconds(100))
            printMenu(model)
            let job = ActivityToolbarItem.jobs(model).first { $0.id == "publish" }
            print("debug-script: publish activity '\(job?.detail ?? "-")' stop \(job.map { $0.stopDisabled ? "dimmed" : "enabled" } ?? "-")")
        case "results":
            switch rest.first {
            case "retry":
                guard let run = publish.resultsRun else { return }
                let before = run.endedAt
                publish.retry(run.id)
                // Until the retry runs, or ends at once (a refused start).
                for _ in 0..<200 {
                    try? await Task.sleep(for: .milliseconds(25))
                    if publish.isPublishing || publish.runs.first(where: { $0.id == run.id })?.endedAt != before { break }
                    // Refused after reading the servers and later runs (review F4, D-12).
                    if !publish.isRetryPending {
                        print("debug-script: publish results retry refused")
                        break
                    }
                }
            case "close":
                model.showsPublishResults = false
            case "link":
                if !model.showsPublishResults { publish.showResults() }
                try? await Task.sleep(for: .milliseconds(200))
                printResultsLinks(publish)
            case "copy":
                guard let run = publish.resultsRun else { return print("debug-script: publish results none") }
                let made = run.shownLinkAttempts.compactMap(\.outcome.address)
                let index = (rest.dropFirst().first.flatMap(Int.init) ?? 1) - 1
                guard made.indices.contains(index) else { return print("debug-script: publish results copy: no link") }
                publish.copy(made[index])
                printPasteboard()
            case "run":
                // The Run pop-up's item <n>, 1-based, latest first (review D-9).
                let listed = Array(publish.endedRuns.reversed())
                if let n = Int(rest.dropFirst().first ?? ""), listed.indices.contains(n - 1) {
                    publish.resultsRunID = listed[n - 1].id
                }
                try? await Task.sleep(for: .milliseconds(200))
                printResults(publish)
            default:
                if !model.showsPublishResults { publish.showResults() }
                try? await Task.sleep(for: .milliseconds(200))
                printResults(publish)
            }
        case "serversheet":
            await serverSheet(rest, publish: publish)
        case "link":
            linkCommand(rest, publish: publish)
            printLinkSection(publish)
        case "menucopy":
            model.publish.copyNewestShareLink()
            printPasteboard()
        case "linkpage":
            await linkPage(rest, publish: publish)
        case "menu":
            printMenu(model)
        case "pasteboard":
            printPasteboard()
        case "opening":
            printOpening(model)
        case "window":
            await windowCommand(rest.first, model: model)
        case "photos":
            await photosCommand(rest, model: model)
        case "destination":
            if rest.first == "photos" {
                await publish.choosePhotoLibrary()
                await settle(publish)
            }
            printSheet(model)
        case "quit":
            let confirmation = QuitConfirmation.needed(app: .library, trigger: .quit,
                                                       isCopying: model.cardImport.isImporting,
                                                       isAddingFolders: model.folderImport.isImporting,
                                                       isExporting: model.export.isExporting,
                                                       isMerging: model.merge.isMerging,
                                                       isPublishing: publish.isPublishing && !publish.isEnding)
            if let confirmation {
                let text = AppDelegate.quitText(for: confirmation, library: model)
                print("debug-script: publish quit '\(text.title)' '\(text.message)' keep '\(text.keep)'")
            } else {
                print("debug-script: publish quit none")
            }
        case "job":
            let job = ActivityToolbarItem.jobs(model).first { $0.id == "publish" }
            print("debug-script: publish job '\(job?.title ?? "-")' '\(job?.detail ?? "-")' "
                  + "progress \(job?.progress.map { String(format: "%.2f", $0) } ?? "indeterminate") "
                  + "stop \(job.map { $0.stopDisabled ? "dimmed" : "enabled" } ?? "-") "
                  + "publishing \(publish.isPublishing) ending \(publish.isEnding)")
            printMenu(model)
        default:
            print("debug-script: unknown publish command")
        }
    }

    /// Waits while the server is checked and albums load.
    private static func settle(_ publish: PublishModel) async {
        for _ in 0..<200 {
            try? await Task.sleep(for: .milliseconds(50))
            if !publish.isLoading, publish.check != .checking, publish.albumsState != .loading { break }
        }
    }

    // MARK: Printing

    static func printSheet(_ model: LibraryModel) {
        let publish = model.publish
        var lines: [String] = []
        lines.append("sheet \(model.showsPublishSheet ? "open" : "closed") page \(publish.page) "
                     + "title '\(PublishHeaderTitle.text(for: publish))' button '\(PublishText.title(publish.versionIDs.count))' "
                     + "videos \(publish.skippedVideos) "
                     + "offline \(publish.offlinePhotos) hdr \(publish.hdrPhotos) "
                     + "hdrSettingLine '\(PublishText.hdrSettingLine(publish.editor.settings) ?? "-")'")
        let service = publish.service
        let serverNames: [String] = publish.servers.map(\.name)
        let removedLine: String = publish.chosenServerRemoved ? PublishText.chosenServerRemoved : "-"
        let changedLine: String = publish.connectionChangedLine ? PublishText.connectionChanged : "-"
        let unreadLine: String = publish.savedSettingsUnread ? PublishText.savedSettingsUnread(server: service?.name ?? "") : "-"
        let questionState: String = publish.question.map { "up \($0.service?.address ?? PhotoLibraryPublishing.address)" } ?? "-"
        let serverLine: String = "server '\(service?.name ?? "-")' address '\(service?.address ?? "-")' "
            + "notEncrypted \(service?.serverAddress?.scheme == .http) servers \(serverNames) "
            + "removedLine '\(removedLine)' changedLine '\(changedLine)' question \(questionState) "
            + "unreadLine '\(unreadLine)'"
        lines.append(serverLine)
        lines += destinationLines(publish)
        switch publish.check {
        case .idle: lines.append("check idle checks \(publish.debugChecksStarted)")
        case .checking: lines.append("check checking checks \(publish.debugChecksStarted)")
        case .passed(let info):
            lines.append("check passed version \(info.version) account \(info.ownerID == nil ? "-" : "read") "
                         + "checks \(publish.debugChecksStarted)")
        case .failed(let result):
            // The sheet's own title and detail (QA Q4).
            lines.append("check failed \(result.kind) '\(PublishText.checkTitle(result, service: service))' "
                         + "'\(PublishText.checkDetail(result, service: service))'")
        }
        let missing = publish.missing
        if !missing.server.isEmpty { lines.append("issue server '\(PublishText.cantPublish(missing.server))'") }
        if !missing.album.isEmpty { lines.append("issue album '\(PublishText.albumNeeds(missing.album))'") }
        if !missing.stacking.isEmpty { lines.append("issue stacking '\(PublishText.stackingNeeds(missing.stacking))'") }
        // The picker ticks the current choice (review F12); a gone album ticks nothing.
        func ticked(_ title: String, _ choice: PublishAlbumChoice) -> String {
            let current: PublishAlbumChoice = if case .new = publish.album { .new(name: "") } else { publish.album }
            return (current == choice ? "✓" : "") + title
        }
        let lacksRead = publish.serverInfo.map { !PublishPermissions.canListAlbums($0.permissions) } ?? false
        let albumItems = [ticked("None", .none),
                          ticked("New Album…", .new(name: "")) + (lacksRead ? " (dimmed: \(PublishText.albumsNeedRead))" : "")]
            + (lacksRead ? [] : publish.albums.map { ticked(ServerText.album($0), .existing(id: $0.id, name: $0.name)) })
        lines.append("album \(publish.album) popup \(publish.serverInfo == nil || publish.albumsState == .loading ? "dimmed" : "enabled") "
                     + "items [\(albumItems.joined(separator: ", "))] "
                     + "state \(publish.albumsState) gone \(publish.rememberedAlbumGone) "
                     + "nameTaken \(publish.newAlbumNameTaken != nil)")
        let archive = publish.visibility == .archive ? (publish.stacking ? PublishText.archiveStacked : PublishText.archivePlain) : "-"
        lines.append("show \(publish.visibility.rawValue) caption '\(archive)'")
        // As the Stacking section draws them: no folder map row without a server (review D-13).
        let mapRow = publish.stacking && service != nil
        lines.append("stacking \(publish.stacking) mapRow \(mapRow ? "shown" : "hidden") folders \(publish.folderMapIsLoaded ? "\(publish.folderMap.count)" : "-") "
                     + "noOriginalYet \(mapRow && publish.folderMapIsLoaded && publish.folderMap.isEmpty && publish.noneLinked) "
                     + "checkOriginals \(publish.canCheckOriginals ? "enabled" : "dimmed")")
        // As the sheet draws it: Album, Show in, Share Link and Stacking are
        // hidden with Apple Photos chosen (issue #299, design §3.2).
        if publish.photoLibraryChosen { lines.append("sections hidden album show sharelink stacking") }
        let level = publish.editor.settings.metadata
        let filesCaption = publish.photoLibraryChosen ? PublishText.photoLibraryFilesCaption(level) : PublishText.filesCaption(level)
        lines.append("settings '\(PublishText.settingsSummary(publish.editor.settings))' issue '\(publish.settingsIssue ?? "-")' "
                     + "page issue '\(publish.editor.watermarkIssue ?? publish.settingsIssue ?? "-")' "
                     + "description '\(publish.description)' sent \(publish.descriptionIsSent) "
                     + "caption '\(filesCaption)'")
        let bar = publish.isConfirming ? (publish.isWaitingForPermission ? PublishText.waitingForPermission : "Checking…") : "-"
        lines.append("publish \(publish.canPublish ? "enabled" : "dimmed") confirming \(publish.isConfirming) "
                     + "loading \(publish.isLoading) originals \(publish.originals) startIssue '\(publish.startIssue ?? "-")' "
                     + "bar '\(bar)'")
        for line in lines { print("debug-script: publish " + line) }
        if !publish.photoLibraryChosen { printLinkSection(publish) }
    }

    /// The Destination pop-up and, for Apple Photos, what is under it (design §3.1, §3.3).
    private static func destinationLines(_ publish: PublishModel) -> [String] {
        let choice = publish.destinationChoice
        var items: [String] = []
        if publish.photoLibrary != nil {
            items.append((choice == .photoLibrary ? "✓" : "") + PublishText.applePhotos)
            if !publish.servers.isEmpty { items.append("---") }
        }
        for service in publish.servers {
            items.append((service.id.map { choice == .server($0) } == true ? "✓" : "") + service.name)
        }
        items += ["---", "Add Server…"]
        if let service = publish.service { items.append("Edit “\(service.name)”…") }
        let title = publish.photoLibraryChosen ? PublishText.applePhotos : publish.service?.name ?? "None"
        var lines = ["destination '\(title)' items [\(items.joined(separator: ", "))]"]
        guard publish.photoLibraryChosen else { return lines }
        lines.append("photos caption '\(PublishText.photoLibraryCaption)'")
        lines.append("photos icloud '\(PublishText.iCloudNote)'")
        let access = publish.photoAccess.map { "\($0)" } ?? "-"
        switch publish.photoAccess {
        case .notDetermined?:
            lines.append("photos access \(access) line '\(PublishText.permissionNotAsked)'")
        case .denied?:
            lines.append("photos access \(access) block '\(PublishText.accessDeniedTitle)' '\(PublishText.accessDeniedDetail)' "
                         + "buttons [Check Again, \(PublishText.openSystemSettings)] disclosure '\(PublishText.staleGrantLabel)' "
                         + "still '\(publish.photoAccessStillLine ?? "-")'")
            lines.append("photos disclosure '\(PublishText.staleGrantText)' command '\(publish.resetCommand)' "
                         + "button '\(PublishText.copyCommand)'")
        case .restricted?:
            lines.append("photos access \(access) block '\(PublishText.accessRestrictedTitle)' '\(PublishText.accessRestrictedDetail)' "
                         + "buttons [Check Again, \(PublishText.openSystemSettings)] still '\(publish.photoAccessStillLine ?? "-")'")
        case .authorized?, nil:
            lines.append("photos access \(access)")
        }
        if let fake = fakePhotoLibrary {
            lines.append("photos fake statusReads \(fake.statusReads) requests \(fake.requests) adds \(fake.adds.count)")
        }
        return lines
    }

    private static func printQuestion(_ question: PublishModel.Question) {
        let title = question.service.map { PublishText.questionTitle(question.published, server: $0.name) }
            ?? PublishText.photoLibraryQuestionTitle(question.published)
        let message = question.isPhotoLibrary
            ? PublishText.photoLibraryQuestionMessage(published: question.published, total: question.total)
            : PublishText.questionMessage(published: question.published, total: question.total)
        print("debug-script: publish asks '\(title)' '\(message)'")
    }

    // MARK: Apple Photos (issue #299, design §11)

    private static func photosAccess(_ word: String?) -> PhotoLibraryAccess {
        switch word {
        case "authorized", "allow": .authorized
        case "denied", "deny": .denied
        case "restricted": .restricted
        default: .notDetermined
        }
    }

    private static func photosFailure(_ word: String?) -> PhotoLibraryFailure {
        switch word {
        case "denied": .accessDenied
        case "restricted": .accessRestricted
        case "offline": .libraryOffline
        case "switched": .librarySwitched
        case "space": .notEnoughSpace
        case "invalid": .invalidFile("The file couldn’t be opened.")
        case "interrupted": .interrupted
        default: .other("The operation couldn’t be completed.")
        }
    }

    private static func photosCommand(_ words: [String], model: LibraryModel) async {
        let publish = model.publish
        let argument = words.dropFirst().first
        if words.first == "fake" {
            let fake = FakePhotoLibrary(access: photosAccess(argument))
            fakePhotoLibrary = fake
            publish.photoLibrary = fake
            // Never System Settings from a script (R14, D7).
            publish.openSettings = { url in
                settingsOpened.append(url.absoluteString)
                return true
            }
            return print("debug-script: publish photos fake \(fake.access)")
        }
        guard let fake = fakePhotoLibrary else { return print("debug-script: publish photos: no fake (publish photos fake)") }
        switch words.first {
        case "access":
            fake.access = photosAccess(argument)
        case "request":
            fake.setRequestAnswer(argument == "hold" ? nil : photosAccess(argument))
        case "answer":
            fake.answerRequest(photosAccess(argument))
            // The request's answer reaches the sheet, then records are read.
            for _ in 0..<200 where publish.isConfirming { try? await Task.sleep(for: .milliseconds(25)) }
            if let question = publish.question { printQuestion(question) }
            print("debug-script: publish photos answered \(publish.isPublishing ? "started" : "not started") "
                  + "sheet \(model.showsPublishSheet ? "open" : "closed")")
        case "fail":
            let count = words.dropFirst(2).first.flatMap(Int.init) ?? 1
            fake.enqueue(Array(repeating: .fail(photosFailure(argument)), count: max(count, 1)))
        case "hold":
            fake.enqueue([.hold])
        case "noid":
            fake.enqueue([.acceptWithoutIdentifier])
        case "waithold":
            await fake.waitForHeldAdd()
        case "release":
            fake.releaseHeld(failing: argument.map(photosFailure))
            try? await Task.sleep(for: .milliseconds(100))
        case "stopathandover":
            publish.debugOnHandedOver = { Task { @MainActor in model.publish.cancel() } }
        case "activate":
            // The notification the sheet observes, as coming back from System Settings (M6).
            NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
            try? await Task.sleep(for: .milliseconds(100))
        case "checkagain":
            publish.checkPhotoAccessAgain()
            print("debug-script: publish photos checkagain access \(publish.photoAccess.map { "\($0)" } ?? "-") "
                  + "still '\(publish.photoAccessStillLine ?? "-")'")
        case "settings":
            publish.openPhotoSettings()
            print("debug-script: publish photos settings opened \(settingsOpened)")
            return
        case "copy":
            // What was on the pasteboard is put back after the read.
            let pasteboard = NSPasteboard.general
            let saved = (pasteboard.pasteboardItems ?? []).map { item in
                item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
            }
            publish.copyResetCommand()
            let copied = pasteboard.string(forType: .string)
            print("debug-script: publish photos pasteboard '\(copied ?? "-")' newline \(copied?.hasSuffix("\n") ?? false) "
                  + "types \(pasteboard.types?.map(\.rawValue) ?? []) announcement '\(PublishText.commandCopied)'")
            pasteboard.clearContents()
            pasteboard.writeObjects(saved.map { entries in
                let item = NSPasteboardItem()
                for (type, data) in entries { item.setData(data, forType: type) }
                return item
            })
            return
        case "print":
            break
        default:
            return print("debug-script: unknown publish photos command")
        }
        printPhotos(fake)
    }

    private static func printPhotos(_ fake: FakePhotoLibrary) {
        print("debug-script: publish photos access \(fake.access) statusReads \(fake.statusReads) requests \(fake.requests) "
              + "requestHeld \(fake.isRequestHeld) holding \(fake.isHolding) adds \(fake.adds.count)")
        for add in fake.adds {
            let date = add.request.creationDate.map { $0.formatted(.iso8601) } ?? "-"
            print("debug-script: publish photos add '\(add.request.fileName)' date \(date) bytes \(add.data.count) "
                  + "id \(add.identifier ?? "-")")
        }
    }

    private static func printOriginals(_ publish: PublishModel) {
        switch publish.originals {
        case .notRun: print("debug-script: publish originals not run")
        case .running(let done, let total): print("debug-script: publish originals running \(done) of \(total)")
        case .failed(let reason): print("debug-script: publish originals '\(PublishText.checkStopped(reason))'")
        case .result(let result):
            print("debug-script: publish originals '\(PublishText.originalsSummary(found: result.found, of: result.checked))' "
                  + "offline \(result.offline)")
            for group in result.groups {
                for photo in group.photos {
                    print("debug-script: publish originals \(PublishText.groupTitle(group.group)): \(photo.name): "
                          + PublishText.reason(photo.reason))
                }
            }
        }
    }

    private static func printActivity(_ model: LibraryModel) {
        guard let message = model.activity.messages.last else { return print("debug-script: publish activity none") }
        // Show Results… is dimmed as the popover dims it (review D-11).
        let action: String = if let id = message.actionID.flatMap(PublishText.runID(fromAction:)) {
            PublishText.showResults + (model.otherModalIsUp || model.publish.isBeingRetried(id) ? " dimmed" : " enabled")
        } else { "-" }
        print("debug-script: publish activity \(message.isWarning ? "warning" : "info") '\(message.title ?? "")' "
              + "action \(action) messages \(model.activity.messages.count) "
              + "posted \(message.date.formatted(.iso8601.time(includingFractionalSeconds: true)))")
        for line in message.text.components(separatedBy: "\n") { print("debug-script: publish activity line '\(line)'") }
    }

    private static func printResults(_ publish: PublishModel) {
        guard let run = publish.resultsRun else { return print("debug-script: publish results none") }
        // The Run pop-up, latest first, as the sheet lists it.
        let listed = publish.endedRuns.reversed().map { candidate in
            (candidate.id == run.id ? "✓" : "") + (candidate.endedAt ?? candidate.startedAt)
                .formatted(.iso8601.time(includingFractionalSeconds: true))
        }
        print("debug-script: publish results runs [\(listed.joined(separator: ", "))]")
        // The Run pop-up's labels: time, then the run's destination (issue #299, design §6.1).
        let labels = publish.endedRuns.reversed().map { candidate in
            "\((candidate.endedAt ?? candidate.startedAt).formatted(date: .omitted, time: .shortened)), \(candidate.service.name)"
        }
        print("debug-script: publish results title '\(PublishText.jobTitle(for: run))' labels [\(labels.joined(separator: " | "))]")
        if case .stopped(.photoLibrary(let stop))? = run.ending, let line = PublishText.photoLibraryStopLine(stop) {
            print("debug-script: publish results header line '\(line)'")
        }
        let album = run.album.name ?? ""
        for item in run.items {
            var notes: [String] = []
            notes += item.failures.map { PublishText.failure($0, already: item.isDuplicate) }
            if let left = item.left { notes.append(PublishText.notFinished(left, album: album, already: item.isDuplicate)) }
            if case .noOriginal(let reason)? = item.stacking { notes.append(PublishText.reason(reason)) }
            if let reason = item.alreadyThere { notes.append(PublishText.alreadyThereReason(reason)) }
            if let kept = item.kept { notes.append(PublishText.kept(kept, now: run.choices.settings.metadata)) }
            if item.stacking == .stacked { notes.append("stacked") }
            let upload = switch item.upload {
            case .pending: "not uploaded"
            case .accepted(.created): "published"
            case .accepted(.duplicate): "already on the server"
            case .failed: "failed"
            }
            print("debug-script: publish results \(item.name): \(upload); \(notes.joined(separator: " "))")
        }
        let refusal = publish.retryRefusal(run).map(PublishText.retryRefusal)
        let retry = if publish.retrySentByLaterRuns(run) { "absent caption '\(PublishText.retryAlreadySent)'" }
            else if publish.offersRetry(run) { refusal == nil ? "enabled" : "dimmed '\(refusal!)'" } else { "absent" }
        let leavesOut = run.retryLeavesOutUnreached ? "true caption '\(PublishText.retryLeavesOut(run))'" : "false"
        print("debug-script: publish results retry \(retry) "
              + "leavesOut \(leavesOut) album \(run.album)")
        printResultsLinks(publish)
    }

    /// The results sheet's by-itself opening (issue #326): its state and the window's.
    private static func printOpening(_ model: LibraryModel) {
        let window = model.windowObserver.window
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier
        let blockers: [String] = [
            model.otherModalIsUp ? "modal" : nil,
            model.showsPresetSheet ? "presetManager" : nil,
            model.keywordEntry != nil ? "keywordPanel" : nil,
            window?.attachedSheet != nil ? "attachedSheet" : nil,
        ].compactMap { $0 }
        let waiting = model.publishResultsRequest.waiting.map { id in
            model.publish.endedRuns.reversed().firstIndex { $0.id == id }.map { "run \($0 + 1)" } ?? "unknown run"
        }
        print("debug-script: publish opening up \(model.showsPublishResults) waiting \(waiting ?? "-") "
              + "blockedBy \(blockers.isEmpty ? "-" : blockers.joined(separator: ",")) "
              + "appActive \(NSApp.isActive) appHidden \(NSApp.isHidden) appFrontmost \(front) "
              + "windowOpen \(model.hasLibraryWindow) "
              + "visible \(window?.isVisible ?? false) key \(window?.isKeyWindow ?? false) "
              + "miniaturized \(window?.isMiniaturized ?? false) attachedSheet \(window?.attachedSheet != nil) "
              + "runs \(model.publish.endedRuns.count) activity \(model.activity.messages.count)")
    }

    /// Puts the library window where the Dock or a close leaves it, with no activation.
    private static func windowCommand(_ word: String?, model: LibraryModel) async {
        guard let window = model.windowObserver.window else { return print("debug-script: publish window none") }
        switch word {
        case "miniaturize": window.miniaturize(nil)
        case "deminiaturize": window.deminiaturize(nil)
        case "alert":
            let alert = NSAlert()
            alert.messageText = "Debug alert"
            Task { _ = await WindowModal.run(alert, in: window) }
        case "endalert":
            if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        case "hideapp": NSApp.hide(nil)
        case "unhideapp": NSApp.unhideWithoutActivation()
        case "hide": window.orderOut(nil)
        case "show": window.orderFront(nil)
        default: break
        }
        // Miniaturizing animates into the Dock; a sheet ending or coming up takes a moment.
        try? await Task.sleep(for: .milliseconds(word == nil ? 0 : 700))
        printOpening(model)
    }

    private static func printMenu(_ model: LibraryModel) {
        let state = LibraryMenuState(model)
        let stop = state.stoppableJob.map { "\($0)" } ?? "-"
        let stopOn = state.stoppableJob != nil && !(state.stoppableJob == .publish && state.publishIsEnding)
        print("debug-script: publish menu publish \(state.canPublish ? "enabled" : "dimmed") results "
              + "\(state.hasPublishResults ? "enabled" : "dimmed") stop \(stop) \(stopOn ? "enabled" : "dimmed") "
              + "ending \(state.publishIsEnding) copyShareLink \(state.hasShareLink ? "enabled" : "dimmed")")
    }

    // MARK: Share links (issue #297)

    private static func on(_ word: String?) -> Bool { word == "on" }

    private static func linkCommand(_ words: [String], publish: PublishModel) {
        let value = words.dropFirst().joined(separator: " ")
        switch words.first {
        case "on", "off": publish.shareLink.isOn = on(words.first)
        case "metadata": publish.shareLink.showMetadata = on(words.dropFirst().first)
        case "download": publish.shareLink.allowDownload = on(words.dropFirst().first)
        case "expiry":
            publish.shareLink.expiry = switch words.dropFirst().first {
            case "hour": .oneHour
            case "day": .oneDay
            case "week": .sevenDays
            case "month": .thirtyDays
            default: .never
            }
        case "password": publish.shareLink.password = ShareLinkPassword(value == "clear" ? "" : value)
        case "confirm": publish.shareLink.confirmation = ShareLinkPassword(value == "clear" ? "" : value)
        default: break
        }
    }

    /// The Share Link section as drawn (design §14): never the password's text.
    static func printLinkSection(_ publish: PublishModel) {
        let form = publish.shareLink
        let exposure = publish.shareLinkExposure
        var lines = ["option \(form.isOn ? "on" : "off") caption '\(form.isOn ? "-" : PublishText.shareLinkOffCaption)'"]
        if form.isOn {
            lines.append("issue '\(publish.missing.shareLink.isEmpty ? "-" : PublishText.shareLinkNeeds(publish.missing.shareLink))'")
            lines.append("exposure '\(PublishText.exposure(exposure))' note '\(exposure.showsEarlierLinksNote ? PublishText.earlierLinksNote : "-")' "
                         + "warning '\(PublishText.linkWarning)'")
            lines.append("metadata \(form.showMetadata) download \(form.allowDownload) \(form.showMetadata ? "enabled" : "dimmed") "
                         + "downloadCaption '\(form.showMetadata ? "-" : PublishText.downloadNeedsMetadata)'")
            lines.append("expiry '\(PublishText.expiry(form.expiry))' caption '\(form.expiry == .never ? "-" : PublishText.expiryCaption)'")
            let issue: String = switch form.passwordIssue {
            case .mismatch: PublishText.passwordsDontMatch
            case .unconfirmed: "unconfirmed"
            case nil: "-"
            }
            lines.append("password \(form.password.isEmpty ? "empty" : "set") confirm "
                         + "\(form.password.isEmpty ? "hidden" : form.confirmation.isEmpty ? "empty" : "set") issue '\(issue)'")
        }
        lines.append("publish \(publish.canPublish ? "enabled" : "dimmed") hint '\(PublishText.passwordHint(form.passwordIssue) ?? "-")'")
        for line in lines { print("debug-script: publish link " + line) }
    }

    /// The results' Share Link section (design §6.2, §6.5): the host only, never the address.
    private static func printResultsLinks(_ publish: PublishModel) {
        guard let run = publish.resultsRun else { return print("debug-script: publish results none") }
        guard run.shareLink != nil else { return print("debug-script: publish results link section absent") }
        for attempt in run.shownLinkAttempts {
            switch attempt.outcome {
            case .made(let address):
                print("debug-script: publish results link '\(PublishText.linkTo(address.host))' button '\(PublishText.copyLink)' "
                      + "opens '\(attempt.kind.map(PublishText.linkOpens) ?? "-")' gap '\(run.gap(of: attempt).map(PublishText.linkGap) ?? "-")' "
                      + "local '\(PublishText.linkLocalOnly(address) ?? "-")' kept '\(PublishText.linkKeptUntilQuit)'")
            case .notMade(let cause, let permission):
                print("debug-script: publish results link '\(PublishText.linkNotMade)' reason '\(PublishText.linkReason(cause, missingPermission: permission))'")
            case .mayExist: print("debug-script: publish results link '\(PublishText.linkMayExist)'")
            case .stopped: print("debug-script: publish results link '\(PublishText.linkNotMadeStopped)'")
            case .nothingFinished: print("debug-script: publish results link '\(PublishText.linkNotMadeNothing)'")
            case .nothingFiled: print("debug-script: publish results link '\(PublishText.linkNotMadeNotFiled)'")
            }
        }
        let offer = publish.isMakingLink(run.id) ? PublishText.makingLink : run.createLinkOffer.map(PublishText.createLinkTitle) ?? "-"
        let refusal = publish.retryRefusal(run).map(PublishText.retryRefusal) ?? "-"
        print("debug-script: publish results createLink '\(offer)' refusal '\(refusal)' attempts \(run.linkAttempts.count) "
              + "warning \(run.linkWarns)")
    }

    /// What the pasteboard holds (design §6.3): the link's host and whether
    /// its path has a key, never the address.
    private static func printPasteboard() {
        let pasteboard = NSPasteboard.general
        let text = pasteboard.string(forType: .string) ?? ""
        let url = URL(string: text)
        let isLink = url?.path.hasPrefix("/share/") == true
        let host = url.map { ($0.host ?? "-") + ($0.port.map { ":\($0)" } ?? "") } ?? "-"
        let key = url.map { ShareLinkAddress.isKey($0.lastPathComponent) } ?? false
        let concealed = pasteboard.types?.contains(PublishModel.concealedType) == true
        print("debug-script: publish pasteboard link \(isLink) host \(isLink ? host : "-") key \(key ? "present" : "-") "
              + "scheme \(isLink ? url?.scheme ?? "-" : "-") concealed \(concealed) changeCount \(pasteboard.changeCount)")
    }

    private static func linkPage(_ words: [String], publish: PublishModel) async {
        let value = words.dropFirst().joined(separator: " ")
        switch words.first {
        case "open":
            if let run = publish.resultsRun { publish.showLinkPage(for: run) }
        case "cancel": publish.closeLinkPage()
        case "password": publish.linkPageForm.password = ShareLinkPassword(value)
        case "confirm": publish.linkPageForm.confirmation = ShareLinkPassword(value)
        case "metadata": publish.linkPageForm.showMetadata = on(words.dropFirst().first)
        case "create":
            publish.createLink()
            // `create nowait` returns while the create is on its way (R16-6).
            guard words.dropFirst().first != "nowait" else { break }
            for _ in 0..<400 where publish.linkPage?.state == .making { try? await Task.sleep(for: .milliseconds(25)) }
        case "wait":
            // Until no create is on its way for the results' run.
            for _ in 0..<400 where publish.resultsRun.map({ publish.isMakingLink($0.id) }) == true {
                try? await Task.sleep(for: .milliseconds(25))
            }
        default: break
        }
        guard let page = publish.linkPage, let run = publish.runs.first(where: { $0.id == page.runID }) else {
            return print("debug-script: publish linkpage closed")
        }
        let form = publish.linkPageForm
        let state: String = switch page.state {
        case .editing: "editing"
        case .making: "making"
        case .failed(let failure): "failed '\(PublishText.linkPageFailure(failure))'"
        }
        print("debug-script: publish linkpage '\(PublishText.createLinkPageTitle)' covers "
              + "'\(run.newLinkRequest.map { PublishText.createLinkCovers($0.kind) } ?? "-")' metadata \(form.showMetadata) "
              + "download \(form.allowDownload) expiry '\(PublishText.expiry(form.expiry))' "
              + "password \(form.password.isEmpty ? "empty" : "set") state \(state) "
              + "create \(form.passwordIssue == nil && page.state != .making ? "enabled" : "dimmed") "
              + "dismiss '\(page.dismissCloses ? PublishText.closeButton : "Cancel")'")
    }

    /// Types `text` into the last folder map pair's server field, a
    /// character at a time through the sheet's field editor, as keys would
    /// (review F6), then prints the field and the model.
    private static func typeInLastServerField(_ text: String, model: LibraryModel) async {
        let publish = model.publish
        guard let id = publish.editingMap.last?.id,
              let sheet = model.window?.attachedSheet else { return print("debug-script: publish map type: no pair or sheet") }
        publish.focusedMapping = id
        try? await Task.sleep(for: .milliseconds(300))
        if !(sheet.firstResponder is NSTextView), let field = lastTextField(in: sheet.contentView) {
            sheet.makeFirstResponder(field)
        }
        for character in text {
            guard let editor = sheet.firstResponder as? NSTextView else { return print("debug-script: publish map type: no field editor") }
            editor.insertText(String(character), replacementRange: editor.selectedRange())
            try? await Task.sleep(for: .milliseconds(120))
        }
        let shown = (sheet.firstResponder as? NSTextView)?.string ?? "-"
        print("debug-script: publish map typed '\(text)' field '\(shown)' model '\(publish.editingMap.last?.serverPath ?? "-")'")
    }

    /// Scrolls the tallest scroll view of the library window's sheet.
    private static func scrollSheet(_ target: String, model: LibraryModel) {
        guard let sheet = model.window?.attachedSheet, let root = sheet.contentView else {
            return print("debug-script: publish scroll: no sheet")
        }
        func scrollViews(in view: NSView) -> [NSScrollView] {
            let own: [NSScrollView] = if let scrollView = view as? NSScrollView { [scrollView] } else { [] }
            return own + view.subviews.flatMap(scrollViews(in:))
        }
        guard let scrollView = scrollViews(in: root).filter({ $0.documentView != nil })
            .max(by: { $0.documentView!.frame.height < $1.documentView!.frame.height }),
            let document = scrollView.documentView else { return print("debug-script: publish scroll: no scroll view") }
        let clip = scrollView.contentView
        let maximum = max(0, document.frame.height - clip.bounds.height)
        let offset = switch target {
        case "top": 0.0
        case "bottom": maximum
        default: min(maximum, Double(target) ?? 0)
        }
        let y = document.isFlipped ? offset : maximum - offset
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        scrollView.reflectScrolledClipView(clip)
        print("debug-script: publish scroll \(Int(offset)) of \(Int(maximum))")
    }

    private static func lastTextField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        for subview in view.subviews.reversed() {
            if let found = lastTextField(in: subview) { return found }
        }
        if let field = view as? NSTextField, field.isEditable { return field }
        return nil
    }

    private static func printFocus(_ model: LibraryModel) {
        guard let sheet = model.window?.attachedSheet else { return print("debug-script: publish focus: no sheet") }
        let editor = sheet.firstResponder as? NSTextView
        let field = editor?.delegate as? NSTextField
        print("debug-script: publish focus \(editor == nil ? "none" : "a text field") "
              + "placeholder '\(field?.placeholderString ?? "-")' text '\(editor?.string ?? "")'")
    }

    // MARK: The Server sheet from Publish (design §4)

    private static func serverSheet(_ words: [String], publish: PublishModel) async {
        let rest = Array(words.dropFirst())
        switch words.first {
        case "add":
            publish.showServerSheet(editing: false)
            try? await Task.sleep(for: .milliseconds(600))
        case "edit":
            publish.showServerSheet(editing: true)
            try? await Task.sleep(for: .milliseconds(600))
        case "close":
            publish.serverSheet?.cancel()
            try? await Task.sleep(for: .milliseconds(600))
        case "field":
            guard let sheet = publish.serverSheet, let field = rest.first else { return }
            let text = rest.dropFirst().joined(separator: " ")
            switch field {
            case "name": sheet.name = text
            // `fakehost`: the fake server named localhost (D-18, D-19).
            case "address":
                let fake = DebugServerCommands.fakeServer?.address ?? ""
                sheet.address = switch text {
                case "fake": fake
                case "fakehost": fake.replacingOccurrences(of: "127.0.0.1", with: "localhost")
                default: text
                }
            case "key": sheet.setKey(text == "fake" ? FakeImmichServer.validKey : text)
            default: break
            }
        case "confirm":
            publish.serverSheet?.unencryptedConfirmed = rest.first == "on"
        case "submit":
            guard let sheet = publish.serverSheet else { return }
            sheet.submit()
            for _ in 0..<100 {
                try? await Task.sleep(for: .milliseconds(50))
                if !sheet.isChecking { break }
            }
            try? await Task.sleep(for: .milliseconds(600))
        default:
            guard let sheet = publish.serverSheet else { return print("debug-script: publish serversheet: none") }
            var parts = ["publish serversheet \(sheet.isEdit ? "edit" : "add") purpose \(sheet.purpose)"]
            parts.append("remove \(sheet.offersRemove ? "offered" : "absent")")
            parts.append("captions '\(ServerText.keyCaptions(sheet.purpose).joined(separator: "' '"))'")
            if sheet.showsAddressWarning { parts.append("warning '\(ServerText.addressChangeWarning)'") }
            if let result = sheet.result,
               let text = ServerText.result(result, host: sheet.parsedAddress?.host ?? "", name: sheet.effectiveName,
                                            purpose: sheet.purpose, keyCanPublish: sheet.keyCanPublish) {
                parts.append("result \(result.kind) '\(text.title)' '\(text.detail)'")
            }
            parts.append("default \(sheet.canSubmit ? "enabled" : "dimmed")")
            print("debug-script: " + parts.joined(separator: " "))
        }
    }
}
#endif
