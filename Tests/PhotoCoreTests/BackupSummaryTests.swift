import Foundation
import Testing
@testable import PhotoCore

/// What the summary of an import with a backup folder states (issue #97, R7,
/// R15; design §9): "backed up" is never said of more than what is.
@Suite("Import summary")
struct BackupSummaryTests {
    private static let root = URL(fileURLWithPath: "/Volumes/CARD")

    private static func rows(_ count: Int, _ reason: BackupFailure) -> [BackupReport.Row] {
        (0..<count).map { .init(url: root.appending(path: "DCIM/\($0).JPG"), reason: reason) }
    }

    private func summary(covered: Int = 10, notBackedUp: [BackupReport.Row] = [], notCopied: [BackupReport.Row] = [],
                         elsewhere: Int = 0, _ change: (inout BackupSummary) -> Void = { _ in }) -> BackupSummary {
        var report = BackupReport()
        report.covered = covered
        report.coveredNew = covered
        report.copied = covered - notBackedUp.count
        report.notBackedUp = notBackedUp
        report.notCopied = notCopied
        report.elsewhere = elsewhere
        var summary = BackupSummary(sourceName: "CARD", sourceRoot: Self.root, isCard: true, report: report, imported: covered)
        change(&summary)
        return summary
    }

    @Test func everythingIsBackedUp() {
        let all = summary()
        #expect(all.headline == .allBackedUp(10) && all.symbol == .complete && all.cause == nil)
        #expect(all.verdicts == [.everythingBackedUp] && all.suffix == .complete && !all.isWarning)
        #expect(all.details == [.copied(10)])
        // The destination's disk is said besides: the card is covered.
        let shared = summary { $0.sharing.destination = true }
        #expect(shared.verdicts == [.everythingBackedUp, .sharesDestinationDisk] && shared.symbol == .complete)
    }

    /// Everything but a complete card takes that sentence, and the subtitle's
    /// "Backup complete", away.
    @Test func onlyACoveredCardIsSaidToBeBackedUp() {
        let others: [(BackupSummary, BackupSummary.Verdict, BackupSummary.Symbol)] = [
            (summary(notBackedUp: Self.rows(1, .mismatch)), .dontErase, .warning),
            (summary(notCopied: Self.rows(1, .noSpace)), .dontErase, .warning),
            (summary { $0.sharing.source = true }, .sharesSourceDisk, .warning),
            (summary(elsewhere: 3), .elsewhere(3), .warning),
            (summary { $0.leftOut = 4 }, .leftOut(4, hiddenVideos: 0), .information),
            (summary { $0.hasUnreadableParts = true }, .unreadable, .warning),
            (summary { $0.holdsUnlisted = true }, .unlisted, .warning),
        ]
        for (summary, verdict, symbol) in others {
            #expect(summary.verdicts == [verdict])
            #expect(summary.symbol == symbol && summary.suffix != .complete)
        }
    }

    /// A run without a file to back up says so, and nothing more (design
    /// §16.9, code review C2).
    @Test func aRunThatCoversNothingIsNoBackup() {
        let nothing = summary(covered: 0)
        #expect(nothing.headline == .nothingBackedUp && nothing.symbol == .warning && nothing.isWarning)
        #expect(nothing.verdicts.isEmpty && nothing.suffix == nil && nothing.details.isEmpty)
        let others = summary(covered: 0, elsewhere: 2) { $0.leftOut = 1 }
        #expect(others.verdicts == [.elsewhere(2), .leftOut(1, hiddenVideos: 0)] && others.suffix == .othersNotBackedUp(3))
    }

    /// AC5: some not chosen, one failure.
    @Test func aFailureAndPhotosLeftOut() {
        let failed = summary(notBackedUp: Self.rows(1, .nameTaken)) {
            $0.leftOut = 7
            $0.hiddenVideos = 2
        }
        #expect(failed.headline == .notBackedUp(1) && failed.symbol == .warning)
        #expect(failed.verdicts == [.dontErase, .leftOut(7, hiddenVideos: 2)])
        #expect(failed.details == [.copied(9)] && failed.suffix == .notBackedUp(1) && failed.isWarning)
        #expect(failed.path(of: failed.report.notBackedUp[0].url) == "DCIM/0.JPG")
    }

    /// AC12: one library photo elsewhere.
    @Test func aLibraryPhotoElsewhere() {
        let one = summary(covered: 1, elsewhere: 1) { $0.report.coveredNew = 0 }
        #expect(one.headline == .allBackedUp(1) && one.symbol == .warning && one.verdicts == [.elsewhere(1)])
        #expect(one.suffix == .othersNotBackedUp(1) && one.isWarning && one.onlyBackedUp)
    }

    @Test func aCopyMissingAtTheDestinationComesSecond() {
        let both = summary(notBackedUp: Self.rows(1, .sourceUnreadable), notCopied: Self.rows(2, .sourceUnreadable))
        #expect(both.headline == .notBackedUp(1))
        let copyOnly = summary(notCopied: Self.rows(2, .noSpace))
        #expect(copyOnly.headline == .notCopied(2) && copyOnly.cause == nil && copyOnly.suffix == nil && copyOnly.isWarning)
    }

    @Test func theCauseOfAnEarlyEnd() {
        let left = Self.rows(3, .notReached)
        #expect(summary(notBackedUp: left) { $0.ending = .stopped }.cause == .stopped)
        #expect(summary(notBackedUp: left) { $0.ending = .failed("x") }.cause == .endedEarly("x"))
        #expect(summary(notBackedUp: Self.rows(1, .folderUnavailable)).cause == .folderUnavailable)
        #expect(summary(notBackedUp: Self.rows(1, .noSpace)).cause == .diskFull)
        #expect(summary(notBackedUp: Self.rows(1, .sourceUnreadable)) { $0.report.cutOff = "gone" }.cause == .endedEarly("gone"))
        #expect(summary(notBackedUp: Self.rows(1, .mismatch)).cause == nil)
    }

    @Test func namesThatMayChangeAreSaidOnlyWithSomethingLeftToDo() {
        #expect(summary { $0.namesMayChange = true }.verdicts == [.everythingBackedUp])
        #expect(summary(notBackedUp: Self.rows(1, .noSpace)) { $0.namesMayChange = true }.verdicts == [.dontErase, .namesMayChange])
        #expect(!ImportTemplate().namesMayChange)
        for template in ["{seq:4}", "{counter}", "{import:yyyy}", "x {job}"] {
            #expect(ImportTemplate(folder: "a", fileName: template).namesMayChange)
            #expect(ImportTemplate(folder: template, fileName: "{name}").namesMayChange)
        }
        #expect(!ImportTemplate(folder: "{capture:yyyy}/{model}", fileName: "{number} job").namesMayChange)
    }

    /// R17: in the library app only for a file that reached the backup folder
    /// and not the library, right after the line on what is left to do.
    @Test func theLibraryAppWarnsOfASecondCopyOnlyWhenOneCanCome() {
        func verdicts(notBackedUp: Int = 0, notCopied: Int = 0, namesMayChange: Bool = true) -> [BackupSummary.Verdict] {
            summary(notBackedUp: Self.rows(notBackedUp, .notReached), notCopied: Self.rows(notCopied, .noSpace)) {
                $0.namesMayChange = namesMayChange
                $0.hasLibrary = true
            }.verdicts
        }
        #expect(verdicts(notCopied: 1) == [.dontErase, .secondCopies])
        #expect(verdicts(notCopied: 1, namesMayChange: false) == [.dontErase])
        // In the library and not backed up, or in neither folder.
        #expect(verdicts(notBackedUp: 1) == [.dontErase])
        #expect(verdicts(notBackedUp: 2, notCopied: 2) == [.dontErase])
        // One in neither folder, one only in the backup folder.
        #expect(verdicts(notBackedUp: 1, notCopied: 2) == [.dontErase, .secondCopies])
        #expect(verdicts() == [.everythingBackedUp])
    }

    /// R18: said after the other lines on the source, and it makes the
    /// Activity row a warning.
    @Test func photosTheImportDoesNotListAreAWarning() {
        let all = summary(elsewhere: 1) {
            $0.leftOut = 2
            $0.hasUnreadableParts = true
            $0.holdsUnlisted = true
            $0.sharing.destination = true
        }
        #expect(all.verdicts == [.elsewhere(1), .leftOut(2, hiddenVideos: 0), .unreadable, .unlisted, .sharesDestinationDisk])
        // So do parts that can't be read (design §16.16).
        #expect(summary { $0.hasUnreadableParts = true }.isWarning)
        let alone = summary { $0.holdsUnlisted = true }
        #expect(alone.isWarning && alone.suffix == nil && alone.headline == .allBackedUp(10))
        #expect(summary(covered: 0) { $0.holdsUnlisted = true }.verdicts == [.unlisted])
    }

    @Test func whatHappenedToTheOriginals() {
        func details(_ deletion: BackupSummary.Deletion?, ejected: Bool? = nil, failed: Int = 0) -> [BackupSummary.Detail] {
            Array(summary(notBackedUp: Self.rows(failed, .mismatch)) {
                $0.deletion = deletion
                $0.ejected = ejected
            }.details.dropFirst())
        }
        #expect(details(nil) == [])
        #expect(details(.init()) == [.noneDeleted])
        #expect(details(.init(deleted: 10)) == [.deleted(10)])
        #expect(details(.init(deleted: 7, couldNotDelete: 1, changed: 2)) == [.deleted(7), .kept(3), .couldNotDelete(1), .changed(2)])
        #expect(details(.init(inPlace: 2)) == [.noneDeleted, .inPlace(2)])
        #expect(details(.init(sourceWasGone: true)) == [.sourceWasGone])
        #expect(details(nil, ejected: true) == [.ejected])
        #expect(details(nil, ejected: true, failed: 1) == [.ejectedUnfinished])
        #expect(details(nil, ejected: false, failed: 1) == [.couldNotEject])
    }

    @Test func theMainButton() {
        #expect(ImportAction.of(chosen: 3, libraryShots: 5, hasBackup: true) == .importPhotos(3))
        #expect(ImportAction.of(chosen: 0, libraryShots: 5, hasBackup: true) == .backUp(5))
        #expect(ImportAction.of(chosen: 0, libraryShots: 5, hasBackup: false) == .importPhotos(0))
        #expect(!ImportAction.of(chosen: 0, libraryShots: 0, hasBackup: true).isEnabled)
        #expect(ImportAction.backUp(5).isEnabled && ImportAction.importPhotos(1).isEnabled)
    }
}
