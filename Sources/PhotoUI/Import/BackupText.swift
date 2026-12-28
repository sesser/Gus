import Foundation
import PhotoCore

/// The words of an import with a backup folder (issue #97, design §14).
enum BackupText {
    static var warning: String { String(localized: "Warning", comment: "VoiceOver: before a line about the backup folder") }

    // MARK: Before the import

    static func title(_ problem: BackupFolderProblem, folder: URL?) -> String {
        problem == .noneChosen ? String(localized: "Choose a Backup Folder")
            : String(localized: "Can’t Back Up to “\(folder?.lastPathComponent ?? "")”")
    }

    /// Also the options' line under the folder. `source`: the card or folder.
    static func message(_ problem: BackupFolderProblem, source: String) -> String {
        switch problem {
        case .noneChosen: String(localized: "No backup folder is chosen.")
        case .missing: String(localized: "The folder can’t be found. Connect its disk, or choose another folder.")
        case .notWritable: String(localized: "Files can’t be written to this folder. Check its permissions, or choose another folder.")
        case .isSource: String(localized: "This is the folder you are importing from.")
        case .insideSource: String(localized: "This folder is inside “\(source)”, which you are importing from.")
        case .containsSource: String(localized: "“\(source)”, which you are importing from, is inside this folder.")
        case .isDestination: String(localized: "This is the destination folder.")
        case .insideDestination: String(localized: "This folder is inside the destination folder.")
        case .containsDestination: String(localized: "The destination folder is inside this folder.")
        case .holdsLibraryPhotos: String(localized: "This folder holds photos that are in the library.")
        }
    }

    /// Erasing the source's disk is the worse of the two.
    static func title(_ sharing: BackupDiskSharing, source: String) -> String {
        sharing.source ? String(localized: "The backup folder is on the same disk as “\(source)”")
            : String(localized: "The backup folder is on the same disk as the destination folder")
    }

    static func message(_ sharing: BackupDiskSharing) -> String {
        sharing.source ? String(localized: "Erasing that disk erases the backup too.")
            : String(localized: "If that disk fails, both copies are lost.")
    }

    // MARK: While it runs

    static var stopping: String {
        String(localized: "Stopping after this photo…", comment: "Import window and Activity: Stop was pressed, both copies of a photo are finished")
    }

    static var looking: String {
        String(localized: "Looking for other photos and videos…", comment: "Import window and Activity: everything is copied, and the source is still being looked through for photos the import doesn't list")
    }

    static func progress(_ progress: CopyImportProgress) -> String {
        String(localized: "File \(progress.filesDone) of \(progress.filesTotal) · \(progress.notBackedUp) not backed up",
               comment: "Import window and Activity: files copied, then files that failed to reach the backup folder")
    }

    // MARK: The summary

    static func headline(_ summary: BackupSummary) -> String {
        switch summary.headline {
        case .notBackedUp(let count): String(localized: "\(count) files are not backed up")
        case .notCopied(let count): String(localized: "\(count) files were not copied to the destination")
        case .allBackedUp(1): String(localized: "The file in this import is backed up")
        case .allBackedUp(let count): String(localized: "All \(count) files in this import are backed up")
        case .nothingBackedUp: nothingBackedUp
        }
    }

    private static var nothingBackedUp: String { String(localized: "No files were backed up") }

    static func symbol(_ symbol: BackupSummary.Symbol) -> String {
        switch symbol {
        case .warning: "exclamationmark.triangle"
        case .information: "info.circle"
        case .complete: "checkmark.circle"
        }
    }

    static func cause(_ cause: BackupSummary.Cause) -> String {
        switch cause {
        case .stopped: String(localized: "You stopped the import.")
        case .folderUnavailable: String(localized: "The backup folder became unavailable.")
        case .diskFull: String(localized: "The backup disk is full.")
        case .endedEarly(let text): String(localized: "The import ended early: \(text)")
        }
    }

    /// The lines about the source. A card's say last what the import doesn't
    /// read on it (design §16.8).
    static func verdictLines(_ summary: BackupSummary) -> [String] {
        summary.verdicts.map { verdict($0, of: summary) }
            + (summary.isCard ? [String(localized: "Files outside the DCIM folder, where some cameras record video, and files in formats the import can’t read are not copied.")] : [])
    }

    private static func verdict(_ verdict: BackupSummary.Verdict, of summary: BackupSummary) -> String {
        let source = summary.sourceName
        return switch verdict {
        case .dontErase: String(localized: "Don’t erase the originals in “\(source)” yet. To finish, import from it again.")
        case .namesMayChange: String(localized: "Your templates can name files differently next time, which makes second copies. To avoid that, import the same photos with the same job code, on the same day.")
        case .secondCopies: String(localized: "Your templates can name files differently next time, so the backup folder may get a second copy of some files.")
        case .sharesSourceDisk: String(localized: "The backup folder is on the same disk as “\(source)”. Erasing that disk erases the backup too.")
        case .elsewhere(let count): String(localized: "\(count) files on “\(source)” are in the library outside the destination folder, so they are not backed up. To back them up, choose a destination folder that contains them and import again.")
        case .leftOut(let count, let hidden):
            [String(localized: "\(count) files on “\(source)” were left out of this import and are not backed up."),
             hidden > 0 ? String(localized: "\(hidden) of them are videos that Show Videos is hiding.") : nil]
                .compactMap { $0 }.joined(separator: " ")
        case .unreadable: String(localized: "Some of “\(source)” can’t be read. Nothing there is backed up.")
        case .unlisted: String(localized: "“\(source)” also holds photos or videos that the import doesn’t list. They are not backed up.")
        case .everythingBackedUp where summary.isCard: String(localized: "Every photo and video the import can read in the DCIM folder of “\(source)” is backed up.")
        case .everythingBackedUp: String(localized: "Every photo and video the import can read in “\(source)” is backed up.")
        case .sharesDestinationDisk: String(localized: "The backup folder is on the same disk as the destination folder. If that disk fails, both copies are lost.")
        }
    }

    @MainActor
    static func detail(_ detail: BackupSummary.Detail, source: String) -> String {
        switch detail {
        case .copied(let count): String(localized: "\(count) files were copied to the backup folder.")
        case .alreadyThere(let count): String(localized: "\(count) files were already in the backup folder.")
        case .sourceWasGone: CardImportModel.sourceWasGoneSentence(source)
        case .deleted(let count): String(localized: "\(count) originals were deleted from “\(source)”.")
        case .noneDeleted: String(localized: "No originals were deleted.")
        case .kept(let count): String(localized: "\(count) originals were kept.")
        case .couldNotDelete(let count): CardImportModel.couldNotDeleteSentence(count, source: source)
        case .changed(let count): CardImportModel.changedSentence(count)
        case .inPlace(let count): CardImportModel.keptInPlaceSentence(count)
        case .ejected: CardImportModel.ejectedSentence(source)
        case .ejectedUnfinished: String(localized: "“\(source)” was ejected. Connect it again to finish the backup.")
        case .couldNotEject: CardImportModel.couldNotEjectSentence(source)
        }
    }

    static func reason(_ reason: BackupFailure) -> String {
        switch reason {
        case .folderUnavailable: String(localized: "The backup folder is not available.")
        case .noSpace: String(localized: "There is no room left on the disk.")
        case .mismatch: String(localized: "The copy does not match the original.")
        case .nameTaken: String(localized: "A different file with this name is already in the backup folder. Move or rename it, or choose another backup folder.")
        case .sourceUnreadable: String(localized: "The original can’t be read.")
        case .notReached: String(localized: "The import ended before this file.")
        case .other(let text): String(localized: "The copy failed: \(text)")
        }
    }

    // MARK: After the sheet

    /// "Imported 412 files · Backup complete". A run that covered no file did
    /// nothing to count (design §16.12).
    static func subtitle(_ summary: BackupSummary) -> String {
        guard summary.report.covered > 0 else { return nothingBackedUp }
        let done = summary.onlyBackedUp ? String(localized: "Backed up \(summary.report.backedUp) files", comment: "Import window subtitle after a run that only backed up")
            : String(localized: "Imported \(summary.imported) files", comment: "Import window subtitle after an import")
        return switch summary.suffix {
        case .complete: String(localized: "\(done) · Backup complete", comment: "Import window subtitle: what the import did, then its backup")
        case .notBackedUp(let count): String(localized: "\(done) · \(count) not backed up", comment: "Import window subtitle: what the import did, then files that lack a backup")
        case .othersNotBackedUp(1): String(localized: "\(done) · \(1) other not backed up", comment: "Import window subtitle: what the import did, then the number of files it didn't cover")
        case .othersNotBackedUp(let count): String(localized: "\(done) · \(count) others not backed up", comment: "Import window subtitle: what the import did, then files it didn't cover")
        case nil: done
        }
    }

    /// The Activity row, one statement per line.
    @MainActor
    static func activity(_ summary: BackupSummary) -> String {
        var lines: [String] = []
        if !summary.onlyBackedUp { lines.append(String(localized: "Imported \(summary.imported) files.")) }
        let missing = summary.report.notBackedUp.count
        lines.append(missing > 0 ? String(localized: "\(missing) files are not backed up.")
                     : summary.report.covered == 0 ? String(localized: "No files were backed up.")
                                 : String(localized: "\(summary.report.backedUp) files are backed up."))
        for verdict in summary.verdicts {
            switch verdict {
            case .elsewhere, .leftOut, .unreadable, .unlisted: lines.append(self.verdict(verdict, of: summary))
            default: break
            }
        }
        lines += summary.details.filter(\.isAboutOriginals).map { detail($0, source: summary.sourceName) }
        // A file that reached neither folder is named once.
        var named: Set<URL> = []
        let failures = (summary.report.notBackedUp + summary.report.notCopied).filter { named.insert($0.url).inserted }
        let limit = ExportActivityReport.failureListLimit
        lines += failures.prefix(limit).map { "\($0.url.lastPathComponent): \(reason($0.reason))" }
        if failures.count > limit { lines.append(String(localized: "And \(failures.count - limit) more.")) }
        return lines.joined(separator: "\n")
    }

    /// What VoiceOver hears when the import ends.
    static func spoken(_ summary: BackupSummary) -> String {
        [headline(summary) + ".", summary.verdicts.first.map { verdict($0, of: summary) }].compactMap { $0 }.joined(separator: " ")
    }
}
