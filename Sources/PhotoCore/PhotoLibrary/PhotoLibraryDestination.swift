import Foundation

/// Where the app stands with the Photos library's add-only access (issue
/// #299, R4, R5). A limited grant counts as authorized and a status this
/// build does not know as denied (design §13.1); the adapter maps them.
public enum PhotoLibraryAccess: String, Hashable, Sendable, CaseIterable {
    /// Never asked: the request is made when Publish is pressed (design §3.5).
    case notDetermined
    case authorized
    case denied
    case restricted

    /// Denied and restricted dim Publish and stop a run before anything is
    /// rendered or sent (R5).
    public var stop: PhotoLibraryStop? {
        switch self {
        case .authorized: nil
        case .denied: .accessDenied
        case .restricted: .accessRestricted
        // Still not answered after a request: nothing may be added.
        case .notDetermined: .accessDenied
        }
    }
}

/// What stops a run to Apple Photos (R12, design §6.1): access, or the
/// library itself.
public enum PhotoLibraryStop: Hashable, Sendable, CaseIterable {
    case accessDenied
    case accessRestricted
    case libraryOffline
    case librarySwitched
}

/// A Photos error as publishing handles it (R12): the first four stop the
/// run, the rest fail that photo; `interrupted` is tried again a bounded
/// number of times first.
public enum PhotoLibraryFailure: Error, Hashable, Sendable {
    case accessDenied
    case accessRestricted
    case libraryOffline
    case librarySwitched
    case notEnoughSpace
    /// Photos couldn't use the file: its own words, if it gave any.
    case invalidFile(String?)
    case interrupted
    /// Any other error: its words, if any.
    case other(String?)

    /// `PHPhotosErrorDomain`'s codes (`PHError.h`, the macOS 26.2 and 27.2
    /// SDKs). Kept here so the mapping is tested without PhotoKit; the one
    /// file that imports Photos passes the domain and code on (R14).
    public enum Code {
        public static let domain = "PHPhotosErrorDomain"
        public static let libraryVolumeOffline = 3114
        public static let switchingSystemPhotoLibrary = 3143
        public static let operationInterrupted = 3301
        public static let invalidResource = 3302
        public static let notEnoughSpace = 3305
        public static let accessRestricted = 3310
        public static let accessUserDenied = 3311
    }

    /// The failure for an error from Photos: `domain` and `code` as the
    /// `NSError` gives them, `reason` its description (cut and kept only where
    /// the results show the system's words, design §6.2).
    public init(domain: String, code: Int, reason: String?) {
        let shown = Self.shown(reason)
        guard domain == Code.domain else {
            self = .other(shown)
            return
        }
        self = switch code {
        case Code.accessUserDenied: .accessDenied
        case Code.accessRestricted: .accessRestricted
        case Code.libraryVolumeOffline: .libraryOffline
        case Code.switchingSystemPhotoLibrary: .librarySwitched
        case Code.notEnoughSpace: .notEnoughSpace
        case Code.invalidResource: .invalidFile(shown)
        case Code.operationInterrupted: .interrupted
        default: .other(shown)
        }
    }

    /// The run stops on this (R12).
    public var stop: PhotoLibraryStop? {
        switch self {
        case .accessDenied: .accessDenied
        case .accessRestricted: .accessRestricted
        case .libraryOffline: .libraryOffline
        case .librarySwitched: .librarySwitched
        case .notEnoughSpace, .invalidFile, .interrupted, .other: nil
        }
    }

    /// The failure a stop gives the photo that met it (design §6.2).
    public init(_ stop: PhotoLibraryStop) {
        self = switch stop {
        case .accessDenied: .accessDenied
        case .accessRestricted: .accessRestricted
        case .libraryOffline: .libraryOffline
        case .librarySwitched: .librarySwitched
        }
    }

    /// The system's words as the results show them: trimmed and cut as any
    /// server text is (`RemoteAnswer.shownText`, 200 characters, design
    /// §6.2), nil when empty.
    static func shown(_ reason: String?) -> String? {
        RemoteAnswer.shownText(reason)
    }
}

/// Everything one add hands to Photos (R3, R8, R9): the rendered file, the
/// name it shows, and a creation date only at the levels whose file carries
/// none. Nothing else exists to send: no title, caption, keywords, rating,
/// flag, label, favorite, hidden state or location (AC7).
public struct PhotoLibraryAddRequest: Hashable, Sendable {
    /// The rendered temporary file (never an original or a sidecar, R13).
    public var file: URL
    /// The naming setting's name (R3).
    public var fileName: String
    /// Set only at Copyright and contact only and at None (R9).
    public var creationDate: Date?

    public init(file: URL, fileName: String, creationDate: Date?) {
        self.file = file
        self.fileName = fileName
        self.creationDate = creationDate
    }
}

/// The person's Photos library as publishing sees it (issue #299). The one
/// real implementation is the library app's adapter, the only file that
/// imports Photos; tests and every scripted launch use `FakePhotoLibrary`
/// (R14). There is deliberately no operation that fetches, lists, deletes,
/// edits or files into an album (R3, R4, AC3).
public protocol PhotoLibraryDestination: Sendable {
    /// The add-only access state, read without prompting (design §3.3).
    func accessStatus() -> PhotoLibraryAccess
    /// Asks for add-only access (the system prompt, once), and returns the
    /// answer. Made only when Publish is pressed or a retry checks (R4).
    func requestAccess() async -> PhotoLibraryAccess
    /// Adds the file as a new photo and returns the new asset's local
    /// identifier, or nil when Photos accepted the add but gave no identifier
    /// (code review C2: the photo is in Photos all the same). Photos can't
    /// cancel an add once it is handed over (RI-3): an implementation never
    /// stops early for the caller's cancellation.
    func add(_ request: PhotoLibraryAddRequest) async throws(PhotoLibraryFailure) -> String?
}

/// The fixed values and rules of the Apple Photos destination (issue #299).
public enum PhotoLibraryPublishing {
    /// The address its records carry (R6): no server's normalized address
    /// (always `http://` or `https://`) can be it, so the import window's
    /// reads and the address-change warning never meet these records.
    public static let address = "photos:system-library"

    /// The run's stand-in for a server's uuid: the last destination's
    /// remembered value (`PublishModel.lastServerKey`) and run identity.
    public static let destinationID = "photo-library"

    /// The destination as a run holds it (`PublishRun.service`): provider
    /// Apple Photos, the fixed address, never saved to the catalog. `name`
    /// is the localized "Apple Photos" the app shows in titles.
    public static func service(named name: String) -> RemoteServiceRecord {
        RemoteServiceRecord(id: nil, uuid: destinationID, provider: .applePhotos, name: name, address: address,
                            createdAt: Date(timeIntervalSinceReferenceDate: 0))
    }

    /// Whether this launch may use the real Photos library (R14): only a
    /// bundled app (it has the usage string) launched without
    /// `--debug-script` or `--benchmark-scroll`. The same rule as the
    /// Keychain's (`RemoteKeyStores.usesMemory`); the adapter checks it again
    /// before every call and fails closed.
    public static func usesSystemLibrary(bundleIdentifier: String?, options: LaunchOptions) -> Bool {
        bundleIdentifier != nil && options.debugScript == nil && !options.benchmarkScroll
    }

    /// The creation date set on the asset (R9, AC8): none at All and All
    /// except location (the file's EXIF date, with its time zone, is used).
    /// At Copyright and contact only and at None the file has no date, so the
    /// asset gets the capture's: with a recorded offset, the exact moment
    /// (`captureDate` is then the true instant; owner ruling RI-b,
    /// 2026-12-03); with none, #28's rule, the wall-clock time labelled UTC
    /// (`captureDate` as stored). A photo with no capture date gets none
    /// (design §3.4). Immich's date is unchanged (`PublishJob.uploadDate`).
    public static func creationDate(captureDate: Date?, offsetSeconds: Int?, level: ExportSettings.Metadata) -> Date? {
        guard level == .copyright || level == .none, let captureDate else { return nil }
        if offsetSeconds != nil { return captureDate }
        return PublishJob.uploadDate(captureDate: captureDate, offsetSeconds: nil, modifiedAt: captureDate,
                                     timeZone: .gmt)
    }

    /// The identifier recorded for an add Photos accepted without giving one
    /// (code review C2): unique, so the record is kept like any other, and
    /// never a Photos identifier, which the app never reads anyway.
    public static func unidentifiedRemoteID() -> String {
        "unidentified:" + UUID().uuidString
    }

    /// The photos a run asks Skip or New Copy about (R7, AC6, design §4):
    /// every photo with a record of an add to Apple Photos, edited since or
    /// not, as Immich asks about any photo with a record for its server (owner
    /// ruling RI-a, 2026-12-03). Only the app's own records are read:
    /// "published before", never "in Photos". Immich's records don't count.
    public static func publishedBefore(_ versionIDs: [Int64], catalog: Catalog) async throws -> Set<Int64> {
        Set(try await catalog.publications(provider: .applePhotos, address: address, versionIDs: versionIDs).keys)
    }

    /// Privacy & Security ▸ Photos in System Settings (design §3.3, AP6):
    /// the long-standing deep link; the app falls back to System Settings.
    public static let privacySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!

    /// The line that clears a stale grant (design §3.3, AP5), for the
    /// running bundle's own identifier: a QA copy is its own privacy client.
    public static func resetCommand(bundleIdentifier: String) -> String {
        "tccutil reset Photos \(bundleIdentifier)"
    }
}
