import Foundation

/// What the sheet at the end of an import with a backup folder says (issue
/// #97, R7): facts in, statements out, in the order they are shown. The words
/// are the UI's. Whether a card is erased rests on it, so every statement is
/// decided here, where it is tested, and only `everythingBackedUp` says that
/// all of the source is covered: all the import can read there. Of the rest it
/// says only that there is something (`unlisted`), never that there is nothing.
public struct BackupSummary: Hashable, Sendable {
    /// How the import ended before its last file.
    public enum Ending: Hashable, Sendable {
        case stopped
        /// The system's text.
        case failed(String)
    }

    /// What became of the originals, when they were to be deleted.
    public struct Deletion: Hashable, Sendable {
        public var deleted = 0
        public var couldNotDelete = 0
        public var changed = 0
        /// Already lying where the import would put them.
        public var inPlace = 0
        /// The card or folder was gone, or another in its place.
        public var sourceWasGone = false

        public init(deleted: Int = 0, couldNotDelete: Int = 0, changed: Int = 0, inPlace: Int = 0, sourceWasGone: Bool = false) {
            self.deleted = deleted
            self.couldNotDelete = couldNotDelete
            self.changed = changed
            self.inPlace = inPlace
            self.sourceWasGone = sourceWasGone
        }
    }

    public enum Symbol: Hashable, Sendable { case warning, information, complete }

    public enum Headline: Hashable, Sendable {
        case notBackedUp(Int)
        case notCopied(Int)
        case allBackedUp(Int)
        /// The import had no file to back up.
        case nothingBackedUp
    }

    public enum Cause: Hashable, Sendable {
        case stopped
        case folderUnavailable
        case diskFull
        case endedEarly(String)
    }

    /// About the card, in this order.
    public enum Verdict: Hashable, Sendable {
        case dontErase
        /// The standalone importer, with names that can come out otherwise.
        case namesMayChange
        /// The library app, the same (R17): a photo whose backup copy arrived
        /// without its library copy is new again, and can get another name.
        case secondCopies
        case sharesSourceDisk
        case elsewhere(Int)
        case leftOut(Int, hiddenVideos: Int)
        case unreadable
        /// Photos or videos the import doesn't list (R18).
        case unlisted
        case everythingBackedUp
        case sharesDestinationDisk
    }

    public enum Detail: Hashable, Sendable {
        case copied(Int)
        case alreadyThere(Int)
        case sourceWasGone
        case deleted(Int)
        case noneDeleted
        case kept(Int)
        case couldNotDelete(Int)
        case changed(Int)
        case inPlace(Int)
        case ejected
        /// Ejected with files still to back up.
        case ejectedUnfinished
        case couldNotEject

        /// About the originals (Activity gives only these).
        public var isAboutOriginals: Bool {
            switch self {
            case .copied, .alreadyThere, .ejected, .ejectedUnfinished, .couldNotEject: false
            default: true
            }
        }
    }

    /// What the window's subtitle adds.
    public enum Suffix: Hashable, Sendable {
        case complete
        case notBackedUp(Int)
        case othersNotBackedUp(Int)
    }

    public var sourceName: String
    /// The source's folder, as chosen and without symbolic links: row paths
    /// are shown from here.
    private var roots: [String]
    public var isCard: Bool
    public var report: BackupReport
    /// Files imported, cataloged when there is a catalog.
    public var imported: Int
    public var ending: Ending?
    public var sharing: BackupDiskSharing
    /// Photo and video files new to the library and not chosen, hidden videos included.
    public var leftOut: Int
    public var hiddenVideos: Int
    /// Parts of the source couldn't be read.
    public var hasUnreadableParts: Bool
    /// The source holds photos or videos that the import doesn't list.
    public var holdsUnlisted: Bool
    /// The templates use something that differs between imports.
    public var namesMayChange: Bool
    /// Imported into a library, which knows its photos again whatever their names.
    public var hasLibrary: Bool
    /// Nil when the originals weren't to be deleted.
    public var deletion: Deletion?
    /// Nil when nothing was to be ejected.
    public var ejected: Bool?

    public init(sourceName: String, sourceRoot: URL, isCard: Bool, report: BackupReport, imported: Int, ending: Ending? = nil,
                sharing: BackupDiskSharing = BackupDiskSharing(), leftOut: Int = 0, hiddenVideos: Int = 0,
                hasUnreadableParts: Bool = false, holdsUnlisted: Bool = false, namesMayChange: Bool = false, hasLibrary: Bool = false,
                deletion: Deletion? = nil, ejected: Bool? = nil) {
        self.sourceName = sourceName
        roots = [sourceRoot, sourceRoot.resolvingSymlinksInPath()].map { Self.plain($0.path) }
        self.isCard = isCard
        self.report = report
        self.imported = imported
        self.ending = ending
        self.sharing = sharing
        self.leftOut = leftOut
        self.hiddenVideos = hiddenVideos
        self.hasUnreadableParts = hasUnreadableParts
        self.holdsUnlisted = holdsUnlisted
        self.namesMayChange = namesMayChange
        self.hasLibrary = hasLibrary
        self.deletion = deletion
        self.ejected = ejected
    }

    public var headline: Headline {
        if !report.notBackedUp.isEmpty { return .notBackedUp(report.notBackedUp.count) }
        if !report.notCopied.isEmpty { return .notCopied(report.notCopied.count) }
        return report.covered > 0 ? .allBackedUp(report.covered) : .nothingBackedUp
    }

    public var symbol: Symbol {
        if isWarning || sharing.source { return .warning }
        return leftOut > 0 ? .information : .complete
    }

    public var cause: Cause? {
        switch ending {
        case .stopped: return .stopped
        case .failed(let text): return .endedEarly(text)
        case nil: break
        }
        let reasons = Set(report.notBackedUp.map(\.reason))
        if reasons.contains(.folderUnavailable) { return .folderUnavailable }
        if reasons.contains(.noSpace) { return .diskFull }
        return report.isComplete ? nil : report.cutOff.map(Cause.endedEarly)
    }

    public var verdicts: [Verdict] {
        var verdicts: [Verdict] = []
        if !report.isComplete {
            verdicts.append(.dontErase)
            if namesMayChange, !hasLibrary { verdicts.append(.namesMayChange) }
            if namesMayChange, hasLibrary, hasBackupWithoutCopy { verdicts.append(.secondCopies) }
        }
        if sharing.source { verdicts.append(.sharesSourceDisk) }
        if report.elsewhere > 0 { verdicts.append(.elsewhere(report.elsewhere)) }
        if leftOut > 0 { verdicts.append(.leftOut(leftOut, hiddenVideos: hiddenVideos)) }
        if hasUnreadableParts { verdicts.append(.unreadable) }
        if holdsUnlisted { verdicts.append(.unlisted) }
        if verdicts.isEmpty, report.covered > 0 { verdicts.append(.everythingBackedUp) }
        if sharing.destination { verdicts.append(.sharesDestinationDisk) }
        return verdicts
    }

    /// A file reached the backup folder but not the destination.
    private var hasBackupWithoutCopy: Bool {
        let notBackedUp = Set(report.notBackedUp.map(\.url))
        return report.notCopied.contains { !notBackedUp.contains($0.url) }
    }

    public var details: [Detail] {
        var details: [Detail] = []
        if report.copied > 0 { details.append(.copied(report.copied)) }
        if report.alreadyThere > 0 { details.append(.alreadyThere(report.alreadyThere)) }
        if let deletion {
            if deletion.sourceWasGone {
                details.append(.sourceWasGone)
            } else if deletion.deleted == 0 {
                details.append(.noneDeleted)
            } else {
                details.append(.deleted(deletion.deleted))
                if report.covered > deletion.deleted { details.append(.kept(report.covered - deletion.deleted)) }
            }
            if deletion.couldNotDelete > 0 { details.append(.couldNotDelete(deletion.couldNotDelete)) }
            if deletion.changed > 0 { details.append(.changed(deletion.changed)) }
            if deletion.inPlace > 0 { details.append(.inPlace(deletion.inPlace)) }
        }
        if let ejected { details.append(!ejected ? .couldNotEject : report.isComplete ? .ejected : .ejectedUnfinished) }
        return details
    }

    /// It copied nothing to the destination because there was nothing new.
    public var onlyBackedUp: Bool { report.coveredNew == 0 }

    public var suffix: Suffix? {
        if verdicts.contains(.everythingBackedUp) { return .complete }
        if !report.notBackedUp.isEmpty { return .notBackedUp(report.notBackedUp.count) }
        let others = leftOut + report.elsewhere
        return others > 0 ? .othersNotBackedUp(others) : nil
    }

    /// The Activity row is a warning.
    public var isWarning: Bool {
        !report.isComplete || report.elsewhere > 0 || report.covered == 0 || hasUnreadableParts || holdsUnlisted
    }

    /// A file's path as seen from the source.
    public func path(of url: URL) -> String {
        let path = Self.plain(url.path)
        for root in roots where path.hasPrefix(root + "/") { return String(path.dropFirst(root.count + 1)) }
        return url.path
    }

    /// `/private/var` and `/var` are one folder, and Foundation gives either.
    private static func plain(_ path: String) -> String {
        path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
    }
}

/// What the import window's main button does.
public enum ImportAction: Hashable, Sendable {
    case importPhotos(Int)
    /// Nothing new is chosen, but photos already in the library can be backed up.
    case backUp(Int)

    /// `libraryShots`: shots with a file in the library under the destination.
    public static func of(chosen: Int, libraryShots: Int, hasBackup: Bool) -> ImportAction {
        chosen == 0 && hasBackup && libraryShots > 0 ? .backUp(libraryShots) : .importPhotos(chosen)
    }

    public var isEnabled: Bool { self != .importPhotos(0) }
}

extension ImportTemplate {
    /// Uses a number, the import's date or the job code, so a second import of
    /// the same photos can name them differently.
    public var namesMayChange: Bool {
        (TemplateParts.parse(folder) + TemplateParts.parse(fileName)).contains { part in
            guard case .token(let token) = part else { return false }
            let name = token.dropFirst().dropLast().split(separator: ":", maxSplits: 1).first.map(String.init)
            return ["seq", "counter", "import", "job"].contains(name)
        }
    }
}
