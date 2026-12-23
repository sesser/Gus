import Foundation
import PhotoCore
import PhotoUI

/// The words of publishing (issue #28, design §2 to §10). No sentence names
/// the key or a URL; the server's own words are kept, cut at 200 characters.
enum PublishText {
    // MARK: Commands (design §2)

    static var menuTitle: String { String(localized: "Publish…", comment: "File menu and context menu: publish the selected photos") }
    static var resultsMenuTitle: String { String(localized: "Publish Results…", comment: "File menu: the last publish run's results") }
    static var stopMenu: String { String(localized: "Stop Publishing", comment: "File menu (⌘.): stops the running publish") }
    static var toolbarLabel: String { String(localized: "Publish", comment: "Toolbar item") }
    static var toolbarHelp: String {
        String(localized: "Publish the selected photos to Apple Photos or a server", comment: "Toolbar item tooltip")
    }
    static var showResults: String { String(localized: "Show Results…", comment: "Activity: opens a publish run's results") }

    static func jobTitle(_ name: String) -> String {
        String(localized: "Publish to “\(name)”", comment: "Activity title and results sheet title; the server's name")
    }

    /// Activity messages that open a run's results carry this.
    static func resultsActionID(_ id: UUID) -> String { "publishResults:\(id.uuidString)" }

    static func runID(fromAction action: String) -> UUID? {
        guard action.hasPrefix("publishResults:") else { return nil }
        return UUID(uuidString: String(action.dropFirst("publishResults:".count)))
    }

    // MARK: The sheet (design §3)

    static func title(_ count: Int) -> String {
        String(localized: "Publish \(count) Photos", comment: "Publish sheet: title and the default button")
    }

    /// The header's title with Apple Photos chosen (design review F1).
    static func titleToApplePhotos(_ count: Int) -> String {
        String(localized: "Publish \(count) Photos to Apple Photos", comment: "Publish sheet: header title with Apple Photos chosen")
    }

    /// The header's title with a server chosen (design review F1); the name
    /// may come shortened in the middle.
    static func titleToServer(_ count: Int, server: String) -> String {
        String(localized: "Publish \(count) Photos to “\(server)”", comment: "Publish sheet: header title; the server's name")
    }

    static func offlineLine(_ count: Int) -> String {
        String(localized: "\(count) originals are offline and won't be published.", comment: "Publish sheet header")
    }

    /// Under Files' Settings row while the settings have Include HDR on
    /// (issue #286, design §8); nil otherwise.
    static func hdrSettingLine(_ settings: ExportSettings) -> String? {
        guard settings.hdr else { return nil }
        return String(localized: "Include HDR is on in these settings. It applies to Export only; published files are SDR.",
                      comment: "Publish sheet, Files section: the chosen export settings have Include HDR on")
    }

    static func hdrLine(_ count: Int) -> String {
        String(localized: "\(count) photos have HDR on. Published photos are SDR.", comment: "Publish sheet header")
    }

    static var notEncrypted: String {
        String(localized: "Not encrypted (http). Your key and photos cross the network unprotected.",
               comment: "Publish sheet: a plain http server, always shown")
    }

    static func checking(_ name: String) -> String {
        String(localized: "Checking “\(name)”…", comment: "Publish sheet: the server is being checked")
    }

    static var keyUnreadable: String { String(localized: "The key couldn't be read", comment: "Publish sheet: Keychain failure") }

    /// A certificate the system doesn't trust, met by the publish sheet's
    /// check (review D-3).
    static var untrustedTitle: String {
        String(localized: "This server's certificate isn't trusted", comment: "Publish sheet: untrusted certificate, title")
    }

    static var untrustedDetail: String {
        String(localized: "macOS doesn't trust the certificate this server presented. Review it before publishing. Nothing was sent to the server.",
               comment: "Publish sheet: untrusted certificate, detail")
    }

    /// The title of a failed server check, as the sheet shows it.
    static func checkTitle(_ result: ConnectionCheckResult, service: RemoteServiceRecord?) -> String {
        switch result {
        case .keychain: return keyUnreadable
        case .untrustedCertificate: return untrustedTitle
        default:
            return ServerText.result(result, host: service?.serverAddress?.host ?? "", name: service?.name ?? "",
                                     purpose: .publishing)?.title ?? ""
        }
    }
    /// The detail under a failed server check's title, as the sheet shows it
    /// (the debug script prints the same, QA Q4).
    static func checkDetail(_ result: ConnectionCheckResult, service: RemoteServiceRecord?) -> String {
        switch result {
        case .keychain(let message): return ServerText.keychainDetail(message)
        case .untrustedCertificate: return untrustedDetail
        default:
            return ServerText.result(result, host: service?.serverAddress?.host ?? "", name: service?.name ?? "",
                                     purpose: .publishing)?.detail ?? ""
        }
    }
    static var loadingAlbums: String { String(localized: "Loading albums…", comment: "Publish sheet: the album pop-up while albums load") }
    static var newAlbumItem: String { String(localized: "New Album…", comment: "Publish sheet: album pop-up item") }
    static var chooseAlbum: String { String(localized: "Choose an Album", comment: "Publish sheet: album pop-up when the remembered album is gone") }
    static var albumsNeedRead: String { String(localized: "Albums need album.read on this key", comment: "Publish sheet: album pop-up, dimmed line") }
    static var useExistingAlbum: String { String(localized: "Use the Existing Album", comment: "Publish sheet: button beside the note") }

    static func albumsFailed(_ reason: String) -> String {
        String(localized: "The server's albums couldn't be listed: \(reason)", comment: "Publish sheet: album list failed")
    }

    static var albumNameTaken: String {
        String(localized: "An album with this name already exists. A second one will be made.",
               comment: "Publish sheet: the new album's name is an existing album's")
    }

    static func albumGone(_ name: String) -> String {
        String(localized: "“\(name)”, used last time, is no longer on this server. Choose another album or None.",
               comment: "Publish sheet: the remembered album is gone")
    }

    static var archivePlain: String {
        String(localized: "Published photos go to the archive, not the timeline.", comment: "Publish sheet: Archive caption")
    }

    static var archiveStacked: String {
        String(localized: "Published photos go to the archive, not the timeline. A stacked original leaves the timeline with its edit, and so does the rest of its stack. Their own visibility isn't changed.",
               comment: "Publish sheet: Archive caption with stacking on (R6)")
    }

    static var stackingCaption: String {
        String(localized: "Each photo goes on top of its original in Immich. A photo whose original isn't found is still published, unstacked. Check Originals shows which ones before anything is uploaded.",
               comment: "Publish sheet: Stack with original caption")
    }

    static var noOriginalYet: String {
        String(localized: "No original can be found yet: none of these photos was imported from this server, and no folder is mapped.",
               comment: "Publish sheet: no link and no folder map")
    }

    static func folderCount(_ count: Int) -> String {
        count == 0 ? String(localized: "No folders", comment: "Publish sheet: folder map row")
            : String(localized: "\(count) folders", comment: "Publish sheet: folder map row")
    }

    static var descriptionPrompt: String {
        String(localized: "Leave empty to keep each photo's own", comment: "Publish sheet: description field prompt")
    }

    static func descriptionNotSent(_ level: ExportSettings.Metadata) -> String {
        String(localized: "Not sent: Include is set to “\(levelName(level))”.", comment: "Publish sheet: description at a level without it")
    }

    static func filesCaption(_ level: ExportSettings.Metadata) -> String {
        let base = String(localized: "Immich is told each file's name and capture date. Ratings, flags and labels are never sent.",
                          comment: "Publish sheet: Files caption")
        guard level == .all else { return base }
        return base + " " + String(localized: "Location is included.", comment: "Publish sheet: Files caption at All metadata")
    }

    static func levelName(_ level: ExportSettings.Metadata) -> String {
        switch level {
        case .all: String(localized: "All metadata")
        case .noLocation: String(localized: "All except location")
        case .copyright: String(localized: "Copyright and contact only")
        case .none: String(localized: "None")
        }
    }

    /// "JPEG 90% · sRGB · Full Size · All metadata · Watermark" (design §3.6).
    static func settingsSummary(_ settings: ExportSettings) -> String {
        var parts: [String] = []
        switch settings.format {
        case .jpeg:
            parts.append(String(localized: "JPEG \(settings.jpegQuality.formatted(.percent.precision(.fractionLength(0))))",
                                comment: "Publish sheet settings summary: format and quality"))
        case .tiff:
            parts.append(String(localized: "TIFF \(settings.tiffBitDepth)-bit", comment: "Publish sheet settings summary: format and depth"))
        }
        let space = switch settings.colorSpace {
        case .sRGB: String(localized: "sRGB")
        case .displayP3: String(localized: "Display P3")
        case .adobeRGB: String(localized: "Adobe RGB (1998)")
        case .proPhoto: String(localized: "ProPhoto RGB")
        }
        parts.append(space)
        let size = switch settings.sizing {
        case .full: String(localized: "Full Size")
        case .fit: String(localized: "Fit \(settings.boxWidth) × \(settings.boxHeight)", comment: "Publish sheet settings summary")
        case .longEdge: String(localized: "Long Edge \(settings.edgeLength)", comment: "Publish sheet settings summary")
        case .shortEdge: String(localized: "Short Edge \(settings.edgeLength)", comment: "Publish sheet settings summary")
        case .percent: (settings.percent / 100).formatted(.percent.precision(.fractionLength(0)))
        }
        parts.append(size)
        parts.append(levelName(settings.metadata))
        if settings.activeWatermark != nil { parts.append(String(localized: "Watermark", comment: "Publish sheet settings summary")) }
        if settings.naming == .template { parts.append(String(localized: "Template names", comment: "Publish sheet settings summary")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Permissions (design §5)

    static func list(_ names: [String]) -> String { ListFormatter.localizedString(byJoining: names) }

    static func cantPublish(_ names: [String]) -> String {
        String(localized: "This key can't publish. It is missing \(list(names)).", comment: "Publish sheet: Server section issue")
    }

    static func albumNeeds(_ names: [String]) -> String {
        names.count == 1
            ? String(localized: "An album needs \(list(names)) on this key. Add it, or choose None.", comment: "Publish sheet: Album issue, one permission")
            : String(localized: "An album needs \(list(names)) on this key. Add them, or choose None.", comment: "Publish sheet: Album issue, several permissions")
    }

    static func stackingNeeds(_ names: [String]) -> String {
        names.count == 1
            ? String(localized: "Stacking needs \(list(names)) on this key. Add it, or turn off Stack with original.", comment: "Publish sheet: Stacking issue, one permission")
            : String(localized: "Stacking needs \(list(names)) on this key. Add them, or turn off Stack with original.", comment: "Publish sheet: Stacking issue, several permissions")
    }

    static var fixPermissions: String {
        String(localized: "Add the permissions in Immich, or choose Edit Server… to enter another key.", comment: "Publish sheet: under the Server section for any gap")
    }

    // MARK: Folder map (design §6)

    static func folderMapTitle(_ name: String) -> String {
        String(localized: "Folder Map for “\(name)”", comment: "Publish sheet: folder map page title")
    }

    static var folderMapExplanation: String {
        String(localized: "Tell the app where Immich sees your folders, so it can find originals Immich reads from an external library. Photos imported from this server don't need this. When folders overlap, the longest one wins.",
               comment: "Folder map page")
    }

    static var folderPanelMessage: String {
        String(localized: "Choose a folder Immich reads from an external library.", comment: "Folder map: open panel message")
    }

    static var notConnected: String { String(localized: "(not connected)", comment: "Folder map: the folder's volume is away") }

    static func lookedFor(_ name: String, at path: String) -> String {
        String(localized: "\(name) is looked for at \(path)", comment: "Folder map: the example")
    }

    static var noSelectedPhotoHere: String { String(localized: "No selected photo is in this folder.", comment: "Folder map: no example") }
    static var enterServerPath: String { String(localized: "Enter the path on the server, or remove this folder.", comment: "Folder map issue") }
    static var folderAlreadyMapped: String { String(localized: "This folder is already in the map.", comment: "Folder map issue") }
    static var pathsStartWithSlash: String { String(localized: "Server paths usually start with /.", comment: "Folder map note") }

    // MARK: Check Originals and reasons (design §7)

    static func originalsProgress(_ done: Int, _ total: Int) -> String {
        String(localized: "Checking originals… \(done) of \(total)", comment: "Check Originals progress")
    }

    static func originalsSummary(found: Int, of total: Int) -> String {
        // Two numbers and no noun after them, so one photo reads right (review D-6).
        String(localized: "Originals found: \(found) of \(total).", comment: "Check Originals result")
    }

    static func originalsOffline(_ count: Int) -> String {
        String(localized: "\(count) photos are offline and wouldn't be published.", comment: "Check Originals result")
    }

    static var unstackedNote: String {
        String(localized: "Photos without an original are published unstacked.", comment: "Check Originals result")
    }

    static func checkStopped(_ reason: String) -> String {
        String(localized: "The check stopped: \(reason)", comment: "Check Originals failed")
    }

    static func andMore(_ count: Int) -> String { String(localized: "And \(count) more.") }

    static func groupTitle(_ group: NoOriginalReason.Group) -> String {
        switch group {
        case .noMappedFolder: String(localized: "No mapped folder", comment: "No original: group")
        case .importedOriginalNotFound: String(localized: "Imported original not found", comment: "No original: group")
        case .nothingAtPath: String(localized: "Nothing at the mapped path", comment: "No original: group")
        case .moreThanOne: String(localized: "More than one match", comment: "No original: group")
        case .sizeDiffers: String(localized: "Size differs", comment: "No original: group")
        case .publishedHere: String(localized: "Published from here", comment: "No original: group")
        case .inTrash: String(localized: "In the trash", comment: "No original: group")
        case .hidden: String(localized: "Hidden", comment: "No original: group")
        case .anotherAccount: String(localized: "Another account's", comment: "No original: group")
        case .notPhoto: String(localized: "Not a photo", comment: "No original: group")
        }
    }

    /// The reason sentence (design §7.1). Never says deleted or locked.
    static func reason(_ reason: NoOriginalReason) -> String {
        let capitals = String(localized: "Capital letters count.", comment: "No original: after a path")
        switch reason {
        case .noMappedFolder:
            return String(localized: "not imported from this server, and no mapped folder holds it.", comment: "No original")
        case .linkedNotReturned(nil):
            return String(localized: "the server didn't return the photo it was imported from, and no mapped folder holds it.",
                          comment: "No original")
        case .linkedNotReturned(let path?):
            return String(localized: "the server didn't return the photo it was imported from, and nothing is at \(path).",
                          comment: "No original") + " " + capitals
        case .nothingAtPath(let path):
            return String(localized: "nothing at \(path).", comment: "No original") + " " + capitals
        case .moreThanOne(let path):
            return String(localized: "more than one photo at \(path).", comment: "No original")
        case .sizeDiffers(let path):
            return String(localized: "a photo at \(path) has a different size.", comment: "No original")
        case .publishedHere(let path):
            return String(localized: "a photo at \(path) was published from your library, and nothing there can be used.",
                          comment: "No original")
        case .linkedPublishedHere:
            return String(localized: "the photo it was imported from was published from your library.", comment: "No original")
        case .inTrash:
            return String(localized: "its original is in the server's trash.", comment: "No original")
        case .hidden:
            return String(localized: "its original is hidden on the server.", comment: "No original")
        case .anotherAccount(let path?):
            return String(localized: "a photo at \(path) belongs to another account.", comment: "No original")
        case .anotherAccount(nil):
            return String(localized: "its original belongs to another account.", comment: "No original")
        case .notPhoto(let path?):
            return String(localized: "an item at \(path) isn't a photo.", comment: "No original")
        case .notPhoto(nil):
            return String(localized: "its original isn't a photo.", comment: "No original")
        }
    }

    // MARK: Skip or New Copy (design §8)

    static func questionTitle(_ count: Int, server: String) -> String {
        String(localized: "\(count) photos were already published to “\(server)”", comment: "Skip or New Copy alert title")
    }

    static func questionMessage(published: Int, total: Int) -> String {
        // One published photo is "it" (review D-7).
        let base = published == 1
            ? String(localized: "Skip leaves it as it is on the server. New Copy publishes it again; no photo on the server is replaced, and a file that hasn't changed may be reported as already there.",
                     comment: "Skip or New Copy alert message: one photo was already published")
            : String(localized: "Skip leaves them as they are on the server. New Copy publishes them again; no photo on the server is replaced, and a file that hasn't changed may be reported as already there.",
                     comment: "Skip or New Copy alert message")
        let others = total - published
        guard others > 0 else { return base }
        return base + " " + String(localized: "The other \(others) photos are published either way.", comment: "Skip or New Copy alert message")
    }

    static var skip: String { String(localized: "Skip", comment: "Skip or New Copy alert button") }
    static var newCopy: String { String(localized: "New Copy", comment: "Skip or New Copy alert button") }

    // MARK: Running (design §9)

    static func detail(_ progress: PublishProgress, name: String) -> String {
        switch progress.phase {
        case .checking:
            checking(name)
        case .rendering:
            String(localized: "Rendering \(progress.current) of \(progress.total)", comment: "Activity: publishing")
        case .uploading:
            String(localized: "Uploading \(progress.current) of \(progress.total)", comment: "Activity: publishing")
        case .linking:
            makingLink
        case .waiting:
            ServerText.waiting(name)
        case .ending where progress.awaitsAnswer:
            String(localized: "Stopping. Waiting for “\(name)” to answer…", comment: "Activity: an ending publish waits for answers")
        case .ending:
            // Nothing fully sent is awaited (review D-1).
            String(localized: "Stopping…", comment: "Activity: a publish is ending, no answer awaited")
        }
    }

    static var quitTitle: String { String(localized: "Quit While Publishing?", comment: "Quit alert in the library app") }

    static var quitMessage: String {
        String(localized: "Photos already on the server stay there, but unfinished steps can't be retried after quitting. The rest are not published.",
               comment: "Quit alert in the library app: a publish runs")
    }

    static var keepPublishing: String { String(localized: "Keep Publishing", comment: "Quit alert button") }

    // MARK: Results (design §10)

    static func stopTitle(_ stop: PublishStop, service: RemoteServiceRecord) -> String {
        let name = service.name
        return switch stop {
        case .stopped: ""
        case .unreachable: String(localized: "“\(name)” stopped responding", comment: "Server import alert title")
        case .keyRejected: String(localized: "“\(name)” rejected the API key", comment: "Server import alert title")
        case .certificateChanged: String(localized: "The certificate of “\(name)” has changed", comment: "Server import alert title")
        case .missingPermission(let permission):
            String(localized: "The API key is missing \(permission)", comment: "Publish results: a permission stopped the run")
        // What a retry's check found, in its own title (review D-5).
        case .checkFailed(let result): checkTitle(result, service: service)
        case .photoLibrary(let stop): photoLibraryStopTitle(stop)
        }
    }

    /// The Activity row's lines, in design §10.1's order, only those not
    /// zero, then the share link's (issue #297, design §6.5).
    static func activityLines(_ run: PublishRun) -> [String] {
        countLines(run) + [activityLinkLine(run)].compactMap { $0 }
    }

    private static func countLines(_ run: PublishRun) -> [String] {
        let counts = run.counts
        var lines: [String] = []
        if let stop = run.ending?.stop {
            if stop == .stopped {
                let done = run.items.filter(\.isAccepted).count
                // Two numbers and no noun after them (review D-6).
                lines.append(run.isPhotoLibrary
                    ? String(localized: "Publishing stopped. Photos added to Apple Photos: \(done) of \(run.items.count).",
                             comment: "Publish results: the person stopped an Apple Photos run")
                    : String(localized: "Publishing stopped. Photos on the server: \(done) of \(run.items.count).",
                             comment: "Publish results: the person stopped"))
            } else {
                lines.append(String(localized: "Publishing stopped: \(stopTitle(stop, service: run.service)).",
                                    comment: "Publish results: a fault stopped the run"))
                // The way out, in the row and not only in the sheet (design §6.1).
                if case .photoLibrary(let photoStop) = stop, let line = photoLibraryStopLine(photoStop) {
                    lines.append(line)
                }
            }
        }
        if counts.published > 0 {
            lines.append(String(localized: "Published \(counts.published) photos.", comment: "Publish results"))
        } else if counts.alreadyOnServer == 0 {
            lines.append(String(localized: "No photos were published.", comment: "Publish results"))
        }
        if counts.alreadyOnServer > 0 {
            lines.append(String(localized: "\(counts.alreadyOnServer) were already on the server.", comment: "Publish results"))
        }
        for reason in AlreadyThereReason.allCases {
            if let count = counts.alreadyThere[reason], count > 0 { lines.append(alreadyThereLine(reason, count)) }
        }
        if counts.leftAsSent > 0 {
            lines.append(String(localized: "\(counts.leftAsSent) already there was left as it was sent; any change since then wasn't applied.",
                                comment: "Publish results (issue #400)"))
        }
        if counts.skipped > 0 { lines.append(String(localized: "\(counts.skipped) were skipped.", comment: "Publish results")) }
        if counts.stacked > 0 {
            lines.append(String(localized: "\(counts.stacked) were stacked on their originals.", comment: "Publish results"))
        }
        if counts.notStacked > 0 {
            lines.append(String(localized: "\(counts.notStacked) are not stacked: no original was found.", comment: "Publish results"))
        }
        if counts.videos > 0 { lines.append(String(localized: "\(counts.videos) videos were left out.", comment: "Publish results")) }
        if counts.failed > 0 { lines.append(String(localized: "\(counts.failed) failed.", comment: "Publish results")) }
        if counts.notFinished > 0 {
            lines.append(String(localized: "\(counts.notFinished) are on the server but not finished.", comment: "Publish results"))
        }
        if counts.notPublished > 0 {
            lines.append(String(localized: "\(counts.notPublished) were not published because publishing stopped.",
                                comment: "Publish results"))
        }
        return lines
    }

    static func alreadyThereLine(_ reason: AlreadyThereReason, _ count: Int) -> String {
        switch reason {
        case .inTrash:
            String(localized: "\(count) already there is in the server's trash; nothing else was done with it.", comment: "Publish results")
        case .hidden:
            String(localized: "\(count) already there is hidden on the server; nothing else was done with it.", comment: "Publish results")
        case .unreadable:
            String(localized: "\(count) already there couldn't be read on the server; nothing else was done with it.",
                   comment: "Publish results")
        }
    }

    static func alreadyThereReason(_ reason: AlreadyThereReason) -> String {
        switch reason {
        case .inTrash: String(localized: "in the server's trash.", comment: "Publish results: already there")
        case .hidden: String(localized: "hidden on the server.", comment: "Publish results: already there")
        case .unreadable: String(localized: "couldn't be read on the server.", comment: "Publish results: already there")
        }
    }

    /// An earlier upload found and left as it was, though this run would have
    /// sent other metadata with it (issue #400, design review D6). `now`: this
    /// run's Metadata setting. A location is named only where it may be on the
    /// server against that setting.
    static func kept(_ kept: KeptUpload, now: ExportSettings.Metadata) -> String {
        switch kept {
        case .metadataSetting(let sent, let now) where sent == .all:
            return String(localized: "sent earlier with Metadata set to “\(levelName(sent))”, so any location it had is still on the server. This publish's “\(levelName(now))” wasn't applied.",
                          comment: "Publish results: All metadata, then another choice of the Metadata pop-up (issue #400)")
        case .metadataSetting(let sent, let now):
            return String(localized: "sent earlier with Metadata set to “\(levelName(sent))”, and left that way. This publish's “\(levelName(now))” wasn't applied.",
                          comment: "Publish results: two choices of the Metadata pop-up (issue #400)")
        case .details:
            let line = String(localized: "sent earlier and left that way. Any change since to its title, caption, keywords or other metadata, or to Timeline or Archive, wasn't applied.",
                              comment: "Publish results (issue #400)")
            guard now != .all else { return line }
            return line + " " + String(localized: "If it was sent with “\(levelName(.all))”, any location it had is still on the server.",
                                       comment: "Publish results: follows the line on a photo left as it was sent; All metadata (issue #400)")
        }
    }

    /// Under the list of those photos (design review D7).
    static var keptFooter: String {
        String(localized: "This app never changes or deletes a photo on the server. To replace one of these, delete it in Immich, then publish it again and choose New Copy.",
               comment: "Publish results: under Already There, Left as Sent (issue #400)")
    }

    static func alreadyThereCount(_ reason: AlreadyThereReason) -> String {
        switch reason {
        case .inTrash: String(localized: "In the server's trash", comment: "Publish results: count row")
        case .hidden: String(localized: "Hidden on the server", comment: "Publish results: count row")
        case .unreadable: String(localized: "Couldn't be read on the server", comment: "Publish results: count row")
        }
    }

    /// A cause in words: the server's status and its own message in quotes
    /// (review D-4), or the system's sentence.
    static func cause(_ cause: PublishCause) -> String {
        switch cause {
        case .server(let status, let message):
            String(localized: "The server answered \(status).", comment: "Publish results: a server's status; its message follows")
                + (message.map { " “\($0)”" } ?? "")
        case .itemRefused(let message):
            message.map { "“\($0)”" } ?? ""
        case .unreachable(let reason): reason
        case .certificate: String(localized: "The server's certificate has changed", comment: "Server check: certificate changed")
        case .answerUnreadable:
            String(localized: "The server's answer could not be read", comment: "Activity: a server's answer was not what the app reads; ends a sentence")
        case .system(let reason): reason
        }
    }

    /// The failure sentence (design §10.2). `already`: an already-there photo.
    static func failure(_ failure: PublishItemFailure, already: Bool) -> String {
        let published = already ? String(localized: "already on the server, but", comment: "Publish results: starts a failure")
            : String(localized: "published, but", comment: "Publish results: starts a failure")
        switch failure {
        case .offline: return String(localized: "not published: its original is offline.", comment: "Publish results")
        case .unreadable: return String(localized: "not published: its original couldn't be read.", comment: "Publish results")
        case .missingWatermark:
            return String(localized: "not published: it couldn't be rendered.", comment: "Publish results") + " "
                + String(localized: "The watermark image is missing. Choose it again.")
        case .render(let reason):
            return String(localized: "not published: it couldn't be rendered.", comment: "Publish results") + " " + reason
        case .missingLookTable(let table) where table.isEmpty:
            return String(localized: "not published: its look-up table is missing from the library. Import it again, or choose another table.",
                          comment: "Publish results: a photo whose look-up table's library copy is gone (issue #397)")
        case .missingLookTable(let table):
            return String(localized: "not published: its look-up table “\(table)” is missing from the library. Import it again, or choose another table.",
                          comment: "Publish results: a photo whose look-up table's library copy is gone; the table's name (issue #397)")
        case .kernelUnavailable(let step):
            return String(localized: "not published: \(AdjustText.stepName(step)) could not be set up on this Mac. Turn it off to publish the photo without it.",
                          comment: "Publish results: a step this Mac could not set up; the step (lens correction or a group title) (issue #397)")
        case .uploadRefused(.server(let status, let message)):
            // Design §10.2 as ruled (review D-4).
            return String(localized: "not published: the server didn't accept the upload (\(status)).", comment: "Publish results")
                + (message.map { " “\($0)”" } ?? "")
        case .uploadRefused(let cause):
            return String(localized: "not published: the server didn't accept the upload.", comment: "Publish results") + " " + Self.cause(cause)
        case .uploadInterrupted:
            return String(localized: "not published: the upload didn't finish.", comment: "Publish results")
        case .catalogUnreadable(let reason):
            return String(localized: "not published: the library's catalog couldn't be read.",
                          comment: "Publish results: a sentence with the reason follows (issue #400)") + " " + reason
        case .catalogUnwritable(let reason):
            return String(localized: "not published: the library's catalog couldn't be written to, so nothing was sent.",
                          comment: "Publish results: a sentence with the reason follows (issue #400)") + " " + reason
        case .lookupFailed(let cause):
            return String(localized: "not published: the app couldn't tell whether the server already has it, so nothing was sent.",
                          comment: "Publish results: the cause follows (issue #400)") + " " + Self.cause(cause)
        case .lookupTooMany:
            return String(localized: "not published: the server has too many photos from around this one's date to tell whether it already has it. Retry Failed can't get past this. Look for the photo in Immich, and if it isn't there, export it and upload it there.",
                          comment: "Publish results (issue #400)")
        case .removedFromLibrary:
            return String(localized: "it was removed from the library before it was published.", comment: "Publish results")
        case .checkFailed(let cause):
            return String(localized: "already on the server, but the app couldn't check it.", comment: "Publish results") + " " + Self.cause(cause)
        case .makeAlbum(let album, let cause):
            return "\(published) " + String(localized: "the album “\(album)” couldn't be made.", comment: "Publish results") + " " + Self.cause(cause)
        case .albumUnknown(let album, let cause):
            return "\(published) " + String(localized: "the app couldn't tell whether the album “\(album)” was made.", comment: "Publish results")
                + " " + Self.cause(cause)
        case .addToAlbum(let album, let cause):
            return ["\(published) " + String(localized: "not added to “\(album)”.", comment: "Publish results"), Self.cause(cause)]
                .filter { !$0.isEmpty }.joined(separator: " ")
        case .findOriginal(let cause):
            return "\(published) " + String(localized: "not stacked: the original couldn't be checked.", comment: "Publish results")
                + " " + Self.cause(cause)
        case .stackRefused(let message):
            let base = "\(published) " + String(localized: "not stacked: the server refused the stack.", comment: "Publish results")
            return message.map { base + " “\($0)”" } ?? base
        case .stack(let cause):
            return "\(published) " + String(localized: "not stacked.", comment: "Publish results") + " " + Self.cause(cause)
        case .record(let reason):
            return "\(published) " + String(localized: "the app couldn't record it.", comment: "Publish results") + " " + reason
        case .photoLibrary(let failure):
            return photoLibraryFailure(failure)
        }
    }

    /// What is left of an unfinished photo (design §10.2). `already`: an
    /// already-there photo, which reads "already on the server, but" (review F16).
    static func notFinished(_ left: PublishItem.Left, album: String, already: Bool) -> String {
        if already {
            return switch left {
            case .check: String(localized: "already on the server, but not checked before publishing stopped.", comment: "Publish results")
            case .album:
                String(localized: "already on the server, but not added to “\(album)” before publishing stopped.", comment: "Publish results")
            case .stack: String(localized: "already on the server, but not stacked before publishing stopped.", comment: "Publish results")
            case .albumAndStack:
                String(localized: "already on the server, but not added to “\(album)” or stacked before publishing stopped.",
                       comment: "Publish results")
            }
        }
        return switch left {
        case .check: String(localized: "already on the server, but not checked before publishing stopped.", comment: "Publish results")
        case .album: String(localized: "published, but not added to “\(album)” before publishing stopped.", comment: "Publish results")
        case .stack: String(localized: "published, but not stacked before publishing stopped.", comment: "Publish results")
        case .albumAndStack:
            String(localized: "published, but not added to “\(album)” or stacked before publishing stopped.", comment: "Publish results")
        }
    }

    static func retryRefusal(_ refusal: PublishModel.RetryRefusal) -> String {
        switch refusal {
        case .running: String(localized: "A publish is already running.", comment: "Publish results: Retry Failed is off")
        case .serverRemoved: String(localized: "This server was removed.", comment: "Publish results: Retry Failed is off")
        case .addressChanged: String(localized: "This server's address has changed since this run.", comment: "Publish results: Retry Failed is off")
        case .makingLink: String(localized: "A share link is being made.", comment: "Publish results: Retry Failed is off (issue #297, R16-6)")
        }
    }

    static var retryLeavesOut: String {
        String(localized: "Photos not yet uploaded when you stopped aren't included.", comment: "Publish results: beside Retry Failed")
    }

    /// Beside Retry Failed for a stopped Apple Photos run: photos are added
    /// there, not uploaded (design review F2).
    static var retryLeavesOutPhotoLibrary: String {
        String(localized: "Photos not yet added when you stopped aren't included.",
               comment: "Publish results: beside Retry Failed for an Apple Photos run")
    }

    /// Beside Retry Failed for `run`.
    static func retryLeavesOut(_ run: PublishRun) -> String {
        run.isPhotoLibrary ? retryLeavesOutPhotoLibrary : retryLeavesOut
    }

    /// In Retry Failed's place when a later publish sent every photo it
    /// would cover (review D-12).
    static var retryAlreadySent: String {
        String(localized: "A later publish already sent the photos left to retry.",
               comment: "Publish results: in place of Retry Failed")
    }

    static var retryFailed: String { String(localized: "Retry Failed", comment: "Publish results button") }

    // MARK: Share links (issue #297, design §2 to §9)

    static var shareLinkSection: String { String(localized: "Share Link", comment: "Publish sheet and results: section title") }
    static var createShareLink: String { String(localized: "Create share link", comment: "Publish sheet: checkbox") }

    static var shareLinkOffCaption: String {
        String(localized: "Makes a link to what this run publishes. Anyone who has it can open it.",
               comment: "Publish sheet: caption under Create share link while it is off")
    }

    /// What the link opens (R7, design §2.2), by the album chosen.
    static func exposure(_ exposure: ShareLinkExposure) -> String {
        switch exposure {
        case .existingAlbum(let name):
            String(localized: "The link opens the album “\(name)”: every photo in it, including photos from earlier runs and photos added some other way.",
                   comment: "Publish sheet: share link exposure, an existing album")
        case .newAlbum(let name) where !name.isEmpty:
            String(localized: "The link opens the new album “\(name)”: every photo in it.",
                   comment: "Publish sheet: share link exposure, a new album")
        case .newAlbum:
            String(localized: "The link opens the new album: every photo in it.",
                   comment: "Publish sheet: share link exposure, a new album not yet named")
        case .runPhotos:
            String(localized: "The link opens only this run's photos: the ones it uploads and any the server already had. Photos skipped as already published aren't in it.",
                   comment: "Publish sheet: share link exposure, no album")
        }
    }

    static var earlierLinksNote: String {
        String(localized: "Links made earlier for this album stay as they are. This makes a new one.",
               comment: "Publish sheet: share link, an existing album (R10)")
    }

    static var linkWarning: String {
        String(localized: "Anyone who has the link can open it. This app can't turn a link off or delete it; do that in Immich.",
               comment: "Publish sheet: share link warning")
    }

    static func shareLinkNeeds(_ names: [String]) -> String {
        String(localized: "A share link needs \(list(names)) on this key. Add it, or turn off Create share link.",
               comment: "Publish sheet: Share Link issue; the argument is the permission")
    }

    static var showMetadata: String { String(localized: "Show metadata", comment: "Publish sheet: share link checkbox") }

    static var showMetadataCaption: String {
        String(localized: "Visitors see each photo's details, including its location when it has one.",
               comment: "Publish sheet: caption under Show metadata")
    }

    static var allowDownload: String { String(localized: "Allow download", comment: "Publish sheet: share link checkbox") }

    static var downloadNeedsMetadata: String {
        String(localized: "Immich allows downloading only when metadata is shown.",
               comment: "Publish sheet: caption under the dimmed Allow download")
    }

    static var expires: String { String(localized: "Expires", comment: "Publish sheet: share link expiry pop-up") }

    static func expiry(_ expiry: ShareLinkExpiry) -> String {
        switch expiry {
        case .never: String(localized: "Never", comment: "Publish sheet: share link expiry")
        case .oneHour: String(localized: "In 1 hour", comment: "Publish sheet: share link expiry")
        case .oneDay: String(localized: "In 1 day", comment: "Publish sheet: share link expiry")
        case .sevenDays: String(localized: "In 7 days", comment: "Publish sheet: share link expiry")
        case .thirtyDays: String(localized: "In 30 days", comment: "Publish sheet: share link expiry")
        }
    }

    static var expiryCaption: String {
        String(localized: "Counted from when the link is made.", comment: "Publish sheet: caption under Expires")
    }

    static var password: String { String(localized: "Password", comment: "Publish sheet: share link password field") }
    static var passwordPrompt: String { String(localized: "Optional", comment: "Publish sheet: share link password prompt") }

    static var passwordCaption: String {
        String(localized: "Visitors must enter it to open the link. It isn't saved, and the app can't show it again, so note it down.",
               comment: "Publish sheet: caption under the share link password")
    }

    static var confirmPassword: String { String(localized: "Confirm password", comment: "Publish sheet: share link password confirmation") }
    static var confirmPrompt: String { String(localized: "Type it again", comment: "Publish sheet: share link confirmation prompt") }
    static var passwordsDontMatch: String { String(localized: "The passwords don't match.", comment: "Publish sheet: share link password issue") }
    static var confirmHint: String { String(localized: "Confirm the share link password.", comment: "Publish sheet: Publish's hint") }

    /// Publish's hint for the password (design §4.2), if it blocks.
    static func passwordHint(_ issue: ShareLinkForm.PasswordIssue?) -> String? {
        switch issue {
        case .unconfirmed: confirmHint
        case .mismatch: passwordsDontMatch
        case nil: nil
        }
    }

    static var makingLink: String { String(localized: "Making the share link…", comment: "Activity and results: a share link is being made") }

    /// The Activity row's line for the run's link (design §6.5); nil without one.
    static func activityLinkLine(_ run: PublishRun) -> String? {
        guard let attempt = run.activityLinkAttempt else { return nil }
        switch attempt.outcome {
        case .made(let address):
            switch address.reach {
            case .anywhere, .unencrypted:
                return String(localized: "A share link was made. Copy it from the results.", comment: "Activity: publish results")
            case .localNetwork:
                return String(localized: "A share link was made. It works only on the network “\(address.host)” is on. Copy it from the results.",
                              comment: "Activity: publish results; the server's host")
            case .localNetworkUnencrypted:
                return String(localized: "A share link was made. It works only on the network “\(address.host)” is on, and it isn't encrypted. Copy it from the results.",
                              comment: "Activity: publish results; the server's host")
            }
        case .notMade: return linkNotMade
        case .mayExist:
            return String(localized: "A share link may have been made. Check your links in Immich.", comment: "Activity: publish results")
        case .stopped: return linkNotMadeStopped
        case .nothingFinished: return linkNotMadeNothing
        case .nothingFiled: return linkNotMadeNotFiled
        }
    }

    /// The words for an attempt that made no link, in the results and on the
    /// Create Share Link page (design §6.5); nil for a made link.
    static func linkNotMadeText(_ outcome: ShareLinkOutcome) -> String? {
        switch outcome {
        case .made: nil
        case .notMade(let cause, let permission): linkNotMade + " " + linkReason(cause, missingPermission: permission)
        case .mayExist: linkMayExist
        case .stopped: linkNotMadeStopped
        case .nothingFinished: linkNotMadeNothing
        case .nothingFiled: linkNotMadeNotFiled
        }
    }

    /// The Create Share Link page's failure, in place (design §7, R16-3).
    static func linkPageFailure(_ failure: ShareLinkCreations.Page.Failure) -> String {
        switch failure {
        case .notSent(let words): words
        case .attempt(let outcome): linkNotMadeText(outcome) ?? ""
        }
    }

    static var linkNotMade: String { String(localized: "No share link was made.", comment: "Activity and results: share link") }

    static var linkNotMadeStopped: String {
        String(localized: "No share link was made: publishing was stopped.", comment: "Activity and results: share link")
    }

    static var linkNotMadeNothing: String {
        String(localized: "No share link was made: no photo was published.", comment: "Activity and results: share link")
    }

    /// An album run whose photos are on the server, none in the album (R16-4).
    static var linkNotMadeNotFiled: String {
        String(localized: "No share link was made: no photo was added to the album.", comment: "Activity and results: share link")
    }

    static var linkMayExist: String {
        String(localized: "A share link may have been made, but the app didn't get the server's answer. Check your links in Immich before making another.",
               comment: "Publish results: share link answer lost")
    }

    /// Why the create got no link (design §6.5): the permission a 403 named,
    /// else the server's status and words, else the cause.
    static func linkReason(_ cause: PublishCause, missingPermission: String?) -> String {
        if let missingPermission {
            return String(localized: "The API key is missing \(missingPermission).", comment: "Publish results: share link refused for a permission")
        }
        return Self.cause(cause)
    }

    static func linkTo(_ host: String) -> String { String(localized: "Link to \(host)", comment: "Publish results: share link row; the host") }
    static var copyLink: String { String(localized: "Copy Link", comment: "Publish results button") }
    static var copied: String { String(localized: "Copied", comment: "Publish results: Copy Link after a copy") }
    static var copyLinkHint: String { String(localized: "Copies the share link to the pasteboard.", comment: "Publish results: Copy Link hint") }
    static var linkCopied: String { String(localized: "Link copied", comment: "Announcement after Copy Link") }

    static func linkOpens(_ kind: ShareLinkKind) -> String {
        switch kind {
        case .album(let name): String(localized: "Opens the album “\(name)”.", comment: "Publish results: what a share link opens")
        case .photos(let count): String(localized: "Opens \(count) photos.", comment: "Publish results: what a share link opens")
        }
    }

    static func linkGap(_ gap: ShareLinkGap) -> String {
        switch gap {
        case .notInAlbum(let count):
            String(localized: "\(count) photos that didn't finish aren't in the album, so they aren't in the link. Retry Failed adds them to it.",
                   comment: "Publish results: under an album share link")
        case .albumShowsRetried:
            String(localized: "The album link already shows the photos Retry Failed finished.",
                   comment: "Publish results: under an album share link after Retry Failed")
        case .notInThisLink(let count):
            String(localized: "\(count) photos that didn't finish aren't in this link. Retry Failed doesn't change it.",
                   comment: "Publish results: under a share link to photos")
        }
    }

    static var linkKeptUntilQuit: String {
        String(localized: "The app keeps this link until you quit. After that, find it in Immich.",
               comment: "Publish results: under a share link")
    }

    static func linkLocalOnly(_ address: ShareLinkAddress) -> String? {
        switch address.reach {
        case .anywhere: return nil
        case .localNetwork:
            return String(localized: "This link works only on the network “\(address.host)” is on.", comment: "Publish results: share link")
        case .localNetworkUnencrypted:
            return String(localized: "This link works only on the network “\(address.host)” is on.", comment: "Publish results: share link")
                + " " + unencryptedLink
        case .unencrypted:
            return unencryptedLink
        }
    }

    static var unencryptedLink: String {
        String(localized: "It isn't encrypted: its address starts with http://.", comment: "Publish results: share link over http")
    }

    static func createLinkTitle(_ offer: ShareLinkOffer) -> String {
        switch offer {
        case .first: String(localized: "Create Link…", comment: "Publish results button")
        case .another: String(localized: "Create Another Link…", comment: "Publish results button")
        case .more(let count): String(localized: "Create Link for \(count) More Photos…", comment: "Publish results button")
        }
    }

    static var createLinkPageTitle: String { String(localized: "Create Share Link", comment: "Publish results: page title") }
    static var createLinkButton: String { String(localized: "Create Link", comment: "Publish results: Create Share Link page button") }
    /// The page's dismissing button while a create is on its way (R16-6).
    static var closeButton: String { String(localized: "Close", comment: "Create Share Link page: dismisses the page while a link is made") }

    /// The Create Share Link page's first line (design §7).
    static func createLinkCovers(_ kind: ShareLinkKind) -> String {
        switch kind {
        case .album(let name): String(localized: "This link opens the album “\(name)”.", comment: "Create Share Link page")
        case .photos(let count):
            String(localized: "This link opens the \(count) photos of this run that are on the server.", comment: "Create Share Link page")
        }
    }

    static var copyShareLinkMenu: String { String(localized: "Copy Share Link", comment: "File menu: copies the last publish run's share link") }

    /// Under the publish sheet's Server pop-up when its server was removed
    /// in the import window (review D-13); the results sheet's words.
    static var chosenServerRemoved: String {
        String(localized: "This server was removed.", comment: "Publish sheet: under Server")
    }

    /// Under the publish sheet's Server pop-up when the chosen server's
    /// address or certificate changed while Publish was being confirmed or
    /// its Skip or New Copy question was up (review D-15).
    static var connectionChanged: String {
        String(localized: "This server's address or certificate changed. Nothing was published.",
               comment: "Publish sheet: under Server, after a Publish was given up")
    }

    /// Under the Destination pop-up, with Try Again, when what is remembered
    /// for the server can't be read or is damaged (issue #401, design review
    /// D12, D15).
    static func savedSettingsUnread(server: String) -> String {
        String(localized: "The saved choices and folder map for “\(server)” couldn't be read. Check the choices below before you publish.",
               comment: "Publish sheet: under Destination, the server's name")
    }

    /// Under the Folder map row while that line shows (design review D17).
    static var publishWithoutStacking: String {
        String(localized: "To publish without stacking, turn off Stack with original.",
               comment: "Publish sheet: under Folder map, when it couldn't be read")
    }

    /// Beside the buttons, after a Publish was given up (design review D16).
    static var folderMapNotSaved: String {
        String(localized: "The folder map couldn't be saved. Nothing was published.",
               comment: "Publish sheet: beside the buttons, after Publish was pressed")
    }
}

// MARK: - Apple Photos (issue #299, design §2 to §8)

extension PublishText {
    /// The destination's name in the pop-up, titles and the Run pop-up.
    static var applePhotos: String { String(localized: "Apple Photos", comment: "Publish sheet: the Apple Photos destination") }

    /// Activity title and results header for an Apple Photos run (design §5).
    static var photoLibraryJobTitle: String {
        String(localized: "Publish to Apple Photos", comment: "Activity title and results sheet title for an Apple Photos run")
    }

    /// Why an Apple Photos run stopped, after "Publishing stopped:" (design §6.1).
    static func photoLibraryStopTitle(_ stop: PhotoLibraryStop) -> String {
        switch stop {
        case .accessDenied:
            String(localized: "Access to Photos was turned off", comment: "Publish results: an Apple Photos run stopped")
        case .accessRestricted:
            String(localized: "Access to Photos is restricted on this Mac", comment: "Publish results: an Apple Photos run stopped")
        case .libraryOffline:
            String(localized: "The Photos library isn't available", comment: "Publish results: an Apple Photos run stopped")
        case .librarySwitched:
            String(localized: "The System Photo Library was switched", comment: "Publish results: an Apple Photos run stopped")
        }
    }

    /// The line that follows an access or library stop in the Activity row
    /// and the results header (design §6.1); nil for a switched library.
    static func photoLibraryStopLine(_ stop: PhotoLibraryStop) -> String? {
        switch stop {
        case .accessDenied:
            String(localized: "Turn it on in System Settings ▸ Privacy & Security ▸ Photos, then choose Retry Failed.",
                   comment: "Publish results: after an Apple Photos access stop")
        case .accessRestricted:
            String(localized: "System Settings ▸ Privacy & Security ▸ Photos shows the current setting.",
                   comment: "Publish results: after an Apple Photos restricted stop")
        case .libraryOffline:
            String(localized: "Its disk may not be connected. Connect it, then choose Retry Failed.",
                   comment: "Publish results: after the Photos library went offline")
        case .librarySwitched:
            nil
        }
    }

    /// One photo's Apple Photos failure (design §6.2); the system's words follow where it gave any.
    static func photoLibraryFailure(_ failure: PhotoLibraryFailure) -> String {
        func withReason(_ sentence: String, _ reason: String?) -> String {
            reason.map { sentence + " " + $0 } ?? sentence
        }
        return switch failure {
        case .notEnoughSpace:
            String(localized: "not published: there isn't enough free space to add it.", comment: "Publish results: Apple Photos")
        case .invalidFile(let reason):
            withReason(String(localized: "not published: Photos couldn't use the file.", comment: "Publish results: Apple Photos"),
                       reason)
        case .interrupted:
            String(localized: "not published: Photos was interrupted while adding it, even after trying again.",
                   comment: "Publish results: Apple Photos")
        case .other(let reason):
            withReason(String(localized: "not published: Photos couldn't add it.", comment: "Publish results: Apple Photos"), reason)
        case .accessDenied:
            String(localized: "not published: access to Photos was turned off.", comment: "Publish results: Apple Photos")
        case .accessRestricted:
            String(localized: "not published: access to Photos is restricted on this Mac.", comment: "Publish results: Apple Photos")
        case .libraryOffline:
            String(localized: "not published: the Photos library isn't available.", comment: "Publish results: Apple Photos")
        case .librarySwitched:
            String(localized: "not published: the System Photo Library was switched.", comment: "Publish results: Apple Photos")
        }
    }

    /// The run's Activity title and results header: a server's name, or Apple Photos'.
    static func jobTitle(for run: PublishRun) -> String {
        run.isPhotoLibrary ? photoLibraryJobTitle : jobTitle(run.service.name)
    }

    // MARK: The sheet (design §3)

    static var destination: String { String(localized: "Destination", comment: "Publish sheet: section and row") }

    static var photoLibraryCaption: String {
        String(localized: "Photos are added to your Photos library as new photos. This app can't see, change or delete anything already in it.",
               comment: "Publish sheet: under Destination with Apple Photos chosen")
    }

    static var iCloudNote: String {
        String(localized: "If iCloud Photos is on, published photos are uploaded to iCloud with everything in the file.",
               comment: "Publish sheet: under Destination with Apple Photos chosen")
    }

    static var permissionNotAsked: String {
        String(localized: "macOS asks for permission the first time you publish.",
               comment: "Publish sheet: Apple Photos access not asked yet")
    }

    static var waitingForPermission: String {
        String(localized: "Waiting for permission…", comment: "Publish sheet button bar: the Photos permission request is up")
    }

    static var accessDeniedTitle: String {
        String(localized: "Adding to Photos is turned off", comment: "Publish sheet: Apple Photos access denied")
    }

    static var accessDeniedDetail: String {
        String(localized: "Turn on Photos for this app in System Settings ▸ Privacy & Security ▸ Photos, then choose Check Again. Nothing was sent.",
               comment: "Publish sheet: Apple Photos access denied")
    }

    static var accessRestrictedTitle: String {
        String(localized: "Photos access is restricted on this Mac", comment: "Publish sheet: Apple Photos access restricted")
    }

    static var accessRestrictedDetail: String {
        String(localized: "Something on this Mac, such as Screen Time or a management profile, doesn't let this app add photos, and the app can't change that. System Settings ▸ Privacy & Security ▸ Photos shows the current setting. Nothing was sent.",
               comment: "Publish sheet: Apple Photos access restricted")
    }

    static var openSystemSettings: String {
        String(localized: "Open System Settings…", comment: "Publish sheet: opens Privacy & Security ▸ Photos")
    }

    static var staleGrantLabel: String {
        String(localized: "Still off after you turned it on?", comment: "Publish sheet: disclosure under Apple Photos access denied")
    }

    static var staleGrantText: String {
        String(localized: "After the app is rebuilt or replaced, macOS can keep an old answer that no longer matches it. To clear it, paste this line into Terminal, then choose Check Again.",
               comment: "Publish sheet: disclosure text; the Terminal command follows")
    }

    /// The Destination pop-up's hint while Apple Photos is blocked.
    static func photoLibraryAccessIssue(_ access: PhotoLibraryAccess?) -> String? {
        switch access {
        case .denied?: accessDeniedTitle
        case .restricted?: accessRestrictedTitle
        default: nil
        }
    }

    /// Beside Check Again when it found the same state (design review F3):
    /// denied (and an unknown state, read as denied) or restricted.
    static func photoAccessStill(_ access: PhotoLibraryAccess?) -> String? {
        switch access {
        case .denied?: String(localized: "Still turned off.", comment: "Publish sheet: Check Again found Apple Photos access still off")
        case .restricted?: String(localized: "Still restricted.", comment: "Publish sheet: Check Again found Apple Photos access still restricted")
        default: nil
        }
    }

    static var copyCommand: String { String(localized: "Copy Command", comment: "Publish sheet: copies the Terminal command") }
    static var commandCopied: String { String(localized: "Command copied", comment: "Announcement after Copy Command") }

    /// The Files caption with Apple Photos chosen (design §3.4).
    static func photoLibraryFilesCaption(_ level: ExportSettings.Metadata) -> String {
        let base = String(localized: "Each file is added with its name. Ratings, flags and labels are never sent.",
                          comment: "Publish sheet: Files caption with Apple Photos chosen; a sentence about the level follows")
        let detail = switch level {
        case .all:
            String(localized: "Location is included. Photos decides which of a file's tags it shows.",
                   comment: "Publish sheet: Files caption with Apple Photos chosen, All metadata")
        case .noLocation:
            String(localized: "Location is left out. Photos decides which of a file's tags it shows.",
                   comment: "Publish sheet: Files caption with Apple Photos chosen, All except location")
        case .copyright:
            String(localized: "The files carry only creator, copyright and contact details: no capture date, title, caption or keywords. The capture date is set on each photo as it is added.",
                   comment: "Publish sheet: Files caption with Apple Photos chosen, Copyright and contact only")
        case .none:
            String(localized: "The files carry no metadata, only the picture. The capture date is set on each photo as it is added.",
                   comment: "Publish sheet: Files caption with Apple Photos chosen, None")
        }
        return base + " " + detail
    }

    // MARK: Skip or New Copy (design §4)

    static func photoLibraryQuestionTitle(_ count: Int) -> String {
        String(localized: "\(count) photos were published before", comment: "Skip or New Copy alert title for Apple Photos")
    }

    static func photoLibraryQuestionMessage(published: Int, total: Int) -> String {
        let base = published == 1
            ? String(localized: "Skip leaves it out. New Copy adds it to Apple Photos again as a new photo, even if you have changed it since; nothing already in your library is replaced or deleted. The app knows only that it published it before, not whether you have deleted it since.",
                     comment: "Skip or New Copy alert message for Apple Photos: one photo was published before")
            : String(localized: "Skip leaves them out. New Copy adds them to Apple Photos again as new photos, including any you have changed since; nothing already in your library is replaced or deleted. The app knows only that it published them before, not whether you have deleted them since.",
                     comment: "Skip or New Copy alert message for Apple Photos")
        let others = total - published
        guard others > 0 else { return base }
        return base + " " + String(localized: "The other \(others) photos are published either way.", comment: "Skip or New Copy alert message")
    }

    // MARK: Running (design §5)

    static var checkingPhotoAccess: String {
        String(localized: "Checking access to Photos…", comment: "Activity: an Apple Photos retry checks access")
    }

    static func photoLibraryDetail(_ progress: PublishProgress) -> String {
        switch progress.phase {
        case .checking, .waiting:
            checkingPhotoAccess
        case .rendering:
            String(localized: "Rendering \(progress.current) of \(progress.total)", comment: "Activity: publishing")
        case .uploading, .linking:
            String(localized: "Adding \(progress.current) of \(progress.total)", comment: "Activity: publishing to Apple Photos")
        case .ending where progress.awaitsAnswer:
            String(localized: "Stopping. Waiting for Photos to finish adding…", comment: "Activity: an ending Apple Photos run waits for its add")
        case .ending:
            String(localized: "Stopping…", comment: "Activity: a publish is ending, no answer awaited")
        }
    }

    /// The running job's detail line, by destination.
    static func detail(_ progress: PublishProgress, name: String, photoLibrary: Bool) -> String {
        photoLibrary ? photoLibraryDetail(progress) : detail(progress, name: name)
    }

    static var photoLibraryQuitMessage: String {
        String(localized: "Photos already added to Apple Photos stay there. Photos that failed can't be retried after quitting, and the rest are not published.",
               comment: "Quit alert in the library app: an Apple Photos publish runs")
    }
}
