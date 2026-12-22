import Foundation
import PhotoCore

/// The words of the server source (issue #271, design §3.4, §4, §6, §10). No
/// sentence names a key, a URL or the server's own text; a server is named by
/// its connection's name, and a host only where the person typed it.
public enum ServerText {
    // MARK: Check results (design §3.4)

    public struct Result: Equatable {
        public var title: String
        public var detail: String
        /// Under the address (true) or under the key (false).
        public var concernsAddress: Bool
    }

    /// `purpose`: where the sheet (or window) checks from (publishing R1,
    /// design §4.1); `keyCanPublish`: a key refused for importing holds
    /// `asset.upload` and `asset.read`.
    public static func result(_ check: ConnectionCheckResult, host: String, name: String,
                              purpose: ServerSheetPurpose = .importing, keyCanPublish: Bool = false) -> Result? {
        switch check {
        case .passed, .untrustedCertificate:
            return nil
        case .unreachable(let reason, let isLocal):
            var detail = String(localized: "Check the address, that the server is running, and that this Mac can reach it.",
                                comment: "Server check: unreachable, detail")
            if !reason.isEmpty { detail += " " + reason }
            if isLocal {
                detail += " " + String(localized: "If macOS asked to allow access to your local network, check System Settings ▸ Privacy & Security ▸ Local Network.",
                                       comment: "Server check: unreachable, a local host")
            }
            return Result(title: String(localized: "Can't reach “\(host)”", comment: "Server check: unreachable, title"),
                          detail: detail, concernsAddress: true)
        case .notImmich:
            return Result(title: String(localized: "This doesn't look like an Immich server", comment: "Server check: not Immich"),
                          detail: String(localized: "“\(host)” answered, but not as Immich does. Check the address, including any path or port.",
                                         comment: "Server check: not Immich, detail"),
                          concernsAddress: true)
        case .keyRejected:
            return Result(title: String(localized: "The server rejected this API key", comment: "Server check: key rejected"),
                          detail: String(localized: "The key may be mistyped, expired or deleted. Create a new key in Immich and paste it here.",
                                         comment: "Server check: key rejected, detail"),
                          concernsAddress: false)
        case .missingPermissions(let missing):
            let list = ListFormatter.localizedString(byJoining: missing)
            var detail: String
            switch purpose {
            case .importing:
                detail = String(localized: "Add \(list) to the key in Immich, or create a new key with the importing permissions listed above.",
                                comment: "Server check from Import: missing permissions, detail; the argument lists them")
                if keyCanPublish {
                    detail += " " + String(localized: "To save a key made only for publishing, choose Publish… in the File menu.",
                                           comment: "Server check from Import: the key holds publishing's two permissions")
                }
            case .publishing:
                detail = String(localized: "Add \(list) to the key in Immich, or create a new key that has asset.upload and asset.read.",
                                comment: "Server check from Publish: missing permissions, detail; the argument lists them")
            }
            return Result(title: String(localized: "This API key is missing permissions", comment: "Server check: missing permissions"),
                          detail: detail, concernsAddress: false)
        case .tooOld(let found, let needed):
            let detail = switch purpose {
            case .importing:
                String(localized: "It runs version \(found.description). Importing needs version \(needed.description) or newer.",
                       comment: "Server check: too old, detail; both versions")
            case .publishing:
                String(localized: "It runs version \(found.description). Publishing needs version \(needed.description) or newer.",
                       comment: "Server check from Publish: too old, detail; both versions")
            }
            return Result(title: String(localized: "This Immich server is too old", comment: "Server check: too old"),
                          detail: detail, concernsAddress: true)
        case .certificateChanged:
            return Result(title: String(localized: "The server's certificate has changed", comment: "Server check: certificate changed"),
                          detail: String(localized: "It is no longer the certificate you trusted for “\(name)”. That is expected if the certificate was renewed, but it can also mean that someone is intercepting the connection. Nothing was sent to the server.",
                                         comment: "Server check: certificate changed, detail"),
                          concernsAddress: true)
        case .keychain(let message):
            return Result(title: String(localized: "The key couldn't be saved", comment: "Server check: Keychain failure"),
                          detail: keychainDetail(message), concernsAddress: false)
        }
    }

    /// The key caption's lines, by where the sheet was opened (publishing
    /// design §4.1).
    public static func keyCaptions(_ purpose: ServerSheetPurpose) -> [String] {
        let importing = String(localized: "Importing needs asset.read, asset.view, asset.download, album.read and user.read.",
                               comment: "Server sheet key caption: import's permissions")
        let publishing = String(localized: "Publishing needs asset.upload and asset.read. Albums also need album.read and albumAsset.create, and a new album needs album.create. Stacking needs user.read and stack.create.",
                                comment: "Server sheet key caption: publishing's permissions")
        let create = String(localized: "Create the key in Immich, in your account settings.",
                            comment: "Server sheet key caption: first sentence")
        // Share links (issue #297, design §3): the permission is an argument.
        let shareLink = String(localized: "A share link also needs \("sharedLink.create").",
                               comment: "Server sheet key caption: the share link's permission; the argument is its name")
        switch purpose {
        case .importing:
            return [create + " " + importing, publishing + " " + shareLink]
        case .publishing:
            return [create + " " + publishing + " " + shareLink,
                    String(localized: "Importing from this server needs asset.read, asset.view, asset.download, album.read and user.read.",
                           comment: "Server sheet from Publish: import's permissions, second line")]
        }
    }

    /// Edit Server's warning under a changed address (publishing R26, design §4.2).
    public static var addressChangeWarning: String {
        String(localized: "Photos imported from or published to the old address won't be recognized at the new one.",
               comment: "Edit Server: the address changed and the library has records or links for the old one")
    }

    /// The Import window when the server answered but the key lacks import's
    /// permissions (publishing design §4.1).
    public static func cantImport(_ name: String) -> String {
        String(localized: "Can't Import from \(name)", comment: "Import window: the key lacks importing permissions")
    }

    public static func cantImportDetail(_ missing: [String]) -> String {
        let list = ListFormatter.localizedString(byJoining: missing)
        return String(localized: "Add \(list) to the key in Immich to import from this server, or choose Edit Server… to enter a key that has them.",
                      comment: "Import window: the key lacks importing permissions; the argument lists them")
    }

    /// The system's text loses its own final period first (design §15, DQ-5).
    public static func keychainDetail(_ message: String) -> String {
        let text = RemoteKeyStoreError.inSentence(message)
        return String(localized: "The Keychain returned an error: \(text).", comment: "Keychain failure; the system's message")
    }

    /// The alert when the Keychain won't delete a server's key (design §15, DQ-5).
    public static func removalRefused(name: String, keychain message: String) -> ServerAlert {
        let text = RemoteKeyStoreError.inSentence(message)
        return ServerAlert(
            title: String(localized: "The server “\(name)” wasn't removed",
                          comment: "Alert title: the Keychain refused to delete a server's key"),
            message: String(localized: "The Keychain wouldn't delete the API key: \(text). Nothing was removed. Choose Remove Server… to try again. If it keeps failing, delete the key in Immich so it stops working.",
                            comment: "Alert message: the Keychain refused to delete a server's key; the system's text"))
    }

    // MARK: The window

    public static func connecting(_ name: String) -> String {
        String(localized: "Connecting to \(name)…", comment: "Import window: checking a server")
    }

    public static func cantConnect(_ name: String) -> String {
        String(localized: "Can't Connect to \(name)", comment: "Import window: a server's check failed")
    }

    public static func waiting(_ name: String) -> String {
        String(localized: "Waiting for “\(name)”…", comment: "Import window: a request is being tried again")
    }

    public static var allPhotos: String { String(localized: "All Photos") }

    /// The caption under the Project name field, also its VoiceOver hint
    /// (design §15 DQ-13).
    public static var addsToExistingProject: String {
        String(localized: "Adds to the existing project with this name.",
               comment: "Import options, server source: caption under Project name while an existing project already has that name; the import adds to it")
    }

    public static func album(_ album: RemoteAlbum) -> String {
        String(localized: "\(album.name) (\(album.assetCount))", comment: "Album pop-up item: the album and the server's count")
    }

    public static func subtitle(_ subtitle: ServerSubtitle) -> String {
        switch subtitle {
        case .selectedOf(let selected, let selectable):
            String(localized: "\(selected) of \(selectable) selected")
        case .loadedOfTotal(let selected, let loaded, let total):
            String(localized: "\(selected) selected · \(loaded) of \(total) loaded",
                   comment: "Import window subtitle: a server with pages left and a known total")
        case .loaded(let selected, let loaded):
            String(localized: "\(selected) selected · \(loaded) loaded",
                   comment: "Import window subtitle: a server with pages left")
        }
    }

    /// The subtitle with no photos yet (design review N3).
    public static var notEncrypted: String {
        String(localized: "Not encrypted", comment: "Import window subtitle: a plain http server, nothing listed yet")
    }

    public static var notEncryptedSuffix: String {
        String(localized: " · Not encrypted", comment: "Import window subtitle suffix: a plain http server")
    }

    public static func dateRangeText(_ range: CaptureDateRange?) -> String {
        guard let range, !range.isEmpty else { return String(localized: "Any date", comment: "Date Range: no range") }
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(secondsFromGMT: 0)!)
        let from = CaptureDateRange.utc(range.from).map { $0.formatted(style) }
        let through = CaptureDateRange.utc(range.through).map { $0.formatted(style) }
        switch (from, through) {
        case let (from?, through?):
            return String(localized: "\(from) to \(through)", comment: "A range of dates, or a certificate's validity")
        case let (from?, nil):
            return String(localized: "On or after \(from)", comment: "Date Range: only a start")
        case let (nil, through?):
            return String(localized: "On or before \(through)", comment: "Date Range: only an end")
        default:
            return String(localized: "Any date", comment: "Date Range: no range")
        }
    }

    // MARK: Activity and alerts (design §6.2, §6.3)

    public static func activityLines(_ report: RemoteImportReport, name: String) -> String {
        report.lines.map { line(for: $0, name: name) }.joined(separator: "\n")
    }

    static func line(for line: RemoteImportReport.Line, name: String) -> String {
        switch line {
        case .imported(let count):
            String(localized: "Imported \(count) photos.", comment: "Server import report: first line")
        case .nothingImported:
            String(localized: "No photos were imported.", comment: "Server import report: first line")
        case .stoppedAfter(let count):
            String(localized: "Import stopped after \(count) photos.", comment: "Server import report: stopped by the person")
        case .stopCause(let cause):
            stopTitle(cause, name: name)
        case .alreadyInLibrary(let count):
            String(localized: "\(count) were already in the library.", comment: "Server import report")
        case .liveVideosLeftOut(let count):
            String(localized: "\(count) Live Photo videos were not downloaded.", comment: "Server import report")
        case .verifiedBySizeOnly(let count):
            String(localized: "\(count) imported photos were checked by size only, not against the server's checksum, because they are in an Immich external library.",
                   comment: "Server import report: photos verified by byte count only (R13; design §15 DQ-8)")
        case .couldNotImport(let count):
            String(localized: "\(count) could not be imported.", comment: "Server import report")
        case .failure(let failure):
            failureLine(failure)
        case .more(let count):
            String(localized: "And \(count) more.")
        }
    }

    static func failureLine(_ failure: RemoteImportFailure) -> String {
        let name = failure.name
        switch failure.kind {
        case .checksumMismatch:
            return String(localized: "\(name): the download did not match the server's checksum and was discarded.",
                          comment: "Server import report: a failed photo")
        case .incomplete:
            return String(localized: "\(name): the download was incomplete and was discarded.",
                          comment: "Server import report: a failed photo")
        case .outsideDestination:
            return String(localized: "\(name): its name on the server would have placed it outside the destination folder, so it was not imported.",
                          comment: "Server import report: a photo whose server name was refused (security review F1)")
        case .unverifiable:
            return String(localized: "\(name): the server did not say how large the file is, so the download could not be checked and was discarded.",
                          comment: "Server import report: an external-library photo with no size to verify (design §15 DQ-9)")
        case .deletedOnServer:
            return String(localized: "\(name): it was deleted on the server during the import.",
                          comment: "Server import report: a failed photo")
        case .serverError(let status):
            return String(localized: "\(name): the server could not provide the original (\(String(status))).",
                          comment: "Server import report: a failed photo; the HTTP status")
        case .disk(let reason):
            return String(localized: "\(name): \(reason)", comment: "Server import report: a photo that could not be written; the system's reason")
        }
    }

    static func stopTitle(_ cause: RemoteImportStop, name: String) -> String {
        switch cause {
        case .stopped: ""
        case .unreachable: String(localized: "“\(name)” stopped responding", comment: "Server import alert title")
        case .keyRejected: String(localized: "“\(name)” rejected the API key", comment: "Server import alert title")
        case .missingPermission: String(localized: "The API key for “\(name)” is missing a permission",
                                        comment: "Server import alert title")
        case .certificateChanged: String(localized: "The certificate of “\(name)” has changed", comment: "Server import alert title")
        case .serverBusy(let status, _): String(localized: "“\(name)” kept answering with an error (\(String(status)))",
                                               comment: "Server import alert title: 408, 429 or 500 after every retry; the HTTP status")
        }
    }

    /// The one alert a server import may end with: title and message.
    public static func alert(_ result: RemoteImportResult, name: String) -> (title: String, message: String)? {
        guard RemoteImportReport(result).needsAlert else { return nil }
        let done = result.imported
        switch result.stop {
        case .unreachable?:
            return (stopTitle(.unreachable, name: name),
                    String(localized: "\(done) photos were imported before the import stopped. Photos already imported are marked, so importing again takes only the rest.",
                           comment: "Server import alert: unreachable"))
        case .keyRejected?:
            return (stopTitle(.keyRejected, name: name),
                    String(localized: "\(done) photos were imported before the import stopped. The key may have been deleted or expired. Choose Edit Server… to enter a new one.",
                           comment: "Server import alert: key rejected"))
        case .missingPermission(let permission)?:
            return (stopTitle(.missingPermission(permission), name: name),
                    String(localized: "\(done) photos were imported before the import stopped. Add \(permission) to the key in Immich, or choose Edit Server… to enter another key.",
                           comment: "Server import alert: missing permission"))
        case .certificateChanged?:
            return (stopTitle(.certificateChanged, name: name),
                    String(localized: "\(done) photos were imported before the import stopped. Nothing more was downloaded. Choose Review Certificate… in the window to see the new one.",
                           comment: "Server import alert: certificate changed"))
        case .serverBusy(500, let photo)?:
            // Two photos in a row, the last one named (design review D8).
            return (stopTitle(.serverBusy(status: 500, photo: photo), name: name),
                    String(localized: "\(done) photos were imported before the import stopped. The server could not send two photos in a row, even after several tries; the last was \(photo). Photos already imported are marked, so importing again later takes only the rest. If the same photo fails again, deselect it and import the others.",
                           comment: "Server import alert: two photos in a row ended in an internal error; the last one's file name"))
        case .serverBusy(let status, let photo)?:
            return (stopTitle(.serverBusy(status: status, photo: photo), name: name),
                    String(localized: "\(done) photos were imported before the import stopped. The server could not send \(photo) after several tries. Photos already imported are marked, so importing again later takes only the rest. If the same photo fails again, deselect it and import the others.",
                           comment: "Server import alert: the server is too busy or keeps failing; the photo's file name"))
        case .stopped?, nil:
            let title = done == 0
                ? String(localized: "No photos were imported. \(result.failures.count) could not be imported.",
                         comment: "Server import alert title: every photo tried failed (design review N4)")
                : String(localized: "Imported \(done) photos. \(result.failures.count) could not be imported.",
                         comment: "Server import alert title: some photos failed")
            return (title,
                    String(localized: "The reasons are listed in Activity in the library window.",
                           comment: "Server import alert message"))
        }
    }
}
