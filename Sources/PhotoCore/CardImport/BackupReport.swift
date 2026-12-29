import Foundation

/// Why a file of an import has no checked copy in a folder (issue #97, R7).
public enum BackupFailure: Hashable, Sendable {
    /// The backup folder is gone, or another disk is in its place.
    case folderUnavailable
    case noSpace
    /// What was read back is not what was read.
    case mismatch
    /// A different file has its name in the backup folder; it is left alone.
    case nameTaken
    case sourceUnreadable
    /// The import ended before this file's turn.
    case notReached
    /// The system's text.
    case other(String)
}

/// What an import with a backup folder did, file by file: what the summary at
/// its end says rests on this alone.
public struct BackupReport: Hashable, Sendable {
    /// A covered file that lacks a copy.
    public struct Row: Hashable, Sendable, Identifiable {
        public var url: URL
        public var reason: BackupFailure
        public var id: URL { url }

        public init(url: URL, reason: BackupFailure) {
            self.url = url
            self.reason = reason
        }
    }

    /// Files this import set out to back up: chosen new ones, and those in the
    /// library under the destination folder.
    public var covered = 0
    /// Of those, the ones to copy to the destination too.
    public var coveredNew = 0
    /// Files written to the backup folder and checked.
    public var copied = 0
    /// Files found in the backup folder, read back and matched.
    public var alreadyThere = 0
    /// Every covered file without a checked copy in the backup folder.
    public var notBackedUp: [Row] = []
    /// Every new covered file without a checked copy at the destination.
    public var notCopied: [Row] = []
    /// Files in the library but stored outside the destination folder: not
    /// covered (R15).
    public var elsewhere = 0
    /// The source or the destination stopped answering: what the system said.
    public var cutOff: String?

    public var backedUp: Int { covered - notBackedUp.count }
    public var isComplete: Bool { notBackedUp.isEmpty && notCopied.isEmpty }

    public init() {}
}

/// An import's backup side as it goes: which files are covered and what became
/// of each.
struct BackupRun {
    let folder: BackupFolder
    let placement: LibraryPlacement
    /// Where library files under the destination lie below it.
    private(set) var paths: [URL: [String]] = [:]
    private var covered: [URL] = []
    private var new: Set<URL> = []
    private var backedUp: Set<URL> = []
    private var copied: Set<URL> = []
    private var backupFailures: [URL: BackupFailure] = [:]
    private var copyFailures: [URL: BackupFailure] = [:]
    /// Content this import has put at the destination, and where under it.
    var placed: [String: [String]] = [:]
    /// Content with a checked copy in the backup folder.
    var secured: Set<String> = []
    var totals = BackupReport()

    /// Files are told apart by where they lie on the source.
    init(folder: BackupFolder, placement: LibraryPlacement, shots: [SourceShot]) {
        self.folder = folder
        self.placement = placement
        for file in shots.flatMap(\.files) {
            if !file.isDuplicate {
                new.insert(file.url)
                covered.append(file.url)
            } else if let path = placement.path(of: file) {
                paths[file.url] = path
                covered.append(file.url)
            } else {
                totals.elsewhere += 1
            }
        }
    }

    var coveredCount: Int { covered.count }
    var failureCount: Int { backupFailures.count }

    func covers(_ file: SourceFile) -> Bool { !file.isDuplicate || paths[file.url] != nil }

    mutating func didCopy(_ file: SourceFile) { copied.insert(file.url) }

    mutating func failedToCopy(_ file: SourceFile, _ reason: BackupFailure) {
        copied.remove(file.url)
        copyFailures[file.url] = reason
    }

    mutating func settle(_ file: SourceFile, _ outcome: BackupFolder.Outcome) {
        switch outcome {
        case .copied: totals.copied += 1
        case .alreadyThere: totals.alreadyThere += 1
        case .twin: break
        case .failed(let reason):
            backupFailures[file.url] = reason
            return
        }
        backedUp.insert(file.url)
    }

    /// The file turned out to be in the library, outside the destination.
    mutating func isElsewhere(_ file: SourceFile) {
        covered.removeAll { $0 == file.url }
        totals.elsewhere += 1
    }

    func isBackedUp(_ file: SourceFile) -> Bool { backedUp.contains(file.url) }

    /// Verified in each folder it is copied to.
    func hasEveryCopy(_ file: SourceFile) -> Bool {
        backedUp.contains(file.url) && (copied.contains(file.url) || !new.contains(file.url))
    }

    /// Files whose turn never came are said not to have been reached.
    var report: BackupReport {
        var report = totals
        report.covered = covered.count
        report.coveredNew = covered.count { new.contains($0) }
        for url in covered {
            if !backedUp.contains(url) { report.notBackedUp.append(.init(url: url, reason: backupFailures[url] ?? .notReached)) }
            if new.contains(url), !copied.contains(url) {
                report.notCopied.append(.init(url: url, reason: copyFailures[url] ?? .notReached))
            }
        }
        return report
    }
}
