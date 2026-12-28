Issue: #97 · Complexity: Hard

# Checked backup copy on card import: status

Status: Done (2026-12-28), on `feature/second-backup-destination`. R10 is met
for everything except one case, which is a Requirements issue (**Open
questions**, RQ1); no workaround was built for it.

## What was built

- **The import** (`Sources/PhotoCore/CardImport/`): `CopyImporter` makes the
  second copy after the first is checked (and, in the library app, cataloged).
  It reads each backup copy back around the file cache and compares its hash.
  `verifiedSources`, the only files that may be deleted, need both copies when
  a backup folder is set. `BackupFolder` finds or makes one backup copy,
  `BackupReport` is what the run did, `BackupFolderCheck` holds the refusals
  and the same-disk test (`RealFolder`, `PhysicalDisk`).
- **What is said** (`BackupSummary`, PhotoCore): every statement of the summary
  is decided there, without UI, and tested. `BackupText` (PhotoUI) has the
  words.
- **The window** (`Sources/PhotoUI/Import/`): the Backup section, the alerts,
  the summary sheet, the Back Up N Photos button, File ▸ Show Import Summary,
  the stopping state. Shared by both apps.
- **Quit** waits for both copies of the photo in progress while bytes are
  still written, and gives up after 10 s without progress
  (`MainActorWait.whileTrue(_:idleLimit:work:)`).
- **Settings** are the preferences `import.backupEnabled` and
  `import.backupFolder`. No catalog migration.

Without a backup folder an import runs as before. A run with nothing new to
import makes no project; "new" is what the scan found, so if every chosen
photo enters the library between the scan and the import, the project is still
made, empty, as it is today.

## Build and tests

| Check | Result |
|---|---|
| Baseline `swift build` on the branch before the work | Clean, 14 s. The test suite was not run before the work |
| `swift test` (Xcode default toolchain) | 2406 tests in 289 suites and 186 tests in 25 suites pass, with 1 known issue (#346, not from this work) |
| CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (78 s). Two warnings, in `SmartAlbumTests.swift` and `VirtualCopiesTests.swift`, which this branch does not touch |
| `Scripts/build-app.sh all` | Both bundles build |
| `Scripts/test-app.sh --bundle build/Gus.app` | All 10 scenarios pass |

One full run before the last failed: `aStoppedImportIsCompletedByTheNext`
timed out. `CardImportModelTests` sets the process-wide
`QuitGuard.allowsQuit` in one test, and an import that ends meanwhile shows no
summary. The log shows the two tests overlapping. `BackupImportModelTests` is
now nested in that serialized suite, so no test of either runs while another
sets the flag, and nothing else in the target sets it. That is a structural
argument, not a run count.

## Acceptance criteria

Core tests are in `BackupImportTests` and `BackupFolderCheckTests`, statements
in `BackupSummaryTests`, the window's model in `BackupImportModelTests`. "Both"
means that the test runs with a catalog and without one.

| AC | State | Tests |
|---|---|---|
| AC1 | Done | `everyFileIsInBothFoldersUnderOnePath` (both), `anotherFileInTheBackupFolderIsNeverReplaced` (both) |
| AC2 | Done | `eachUnusableFolderIsRefusedWithItsReason`, `foldersAreComparedByWhereTheyAre`, `aFolderThroughTwoMountsIsFoundByTheProbe`, `aFolderHoldingLibraryPhotosIsRefused`, `aCopyOfALibraryPhotoIsNoReasonToRefuse`; model: `anUnusableFolderStopsTheImportWithItsReason` (both) |
| AC3 | Done | `aBackupOnADiskOfItsOwnHasNoWarning`, `theStartupDisksDriveIsKnown`; model: `aSharedDiskIsAskedAboutEachTimeAndCanGoAhead` |
| AC4 | Done | `aBackupThatDiffersIsReportedAndItsOriginalKept` (both); model: `onlyOriginalsWithBothCopiesAreDeleted` (both) |
| AC5 | Done | `aFailureAndPhotosLeftOut`; model: `theSummaryCountsAndNames` (both) |
| AC6 | Done | `aStopInAPairFinishesBothCopiesOfBoth` (both, stopped during either file); model: `aPressedStopIsShown` |
| AC7 | Done for the default templates | `aBackupFolderThatGoesAwayIsCompletedNextTime` (both), `aBackupDiskForcedOff` (a real disk image); model: `aStoppedImportIsCompletedByTheNext` (both), `aRunThatLeavesFilesNotBackedUpKeepsTheImportersCounter` (R16) |
| AC8 | Done | `everyFileIsInBothFoldersUnderOnePath`, `libraryPhotosAreBackedUpWhereTheLibraryKeepsThem` |
| AC9 | Done | model: `theChoiceAndTheFolderAreRememberedAndOffAtFirst` |
| AC10 | Done | `noSidecarsGoToTheBackupFolder` (both) |
| AC11 | Done | `libraryPhotosAreBackedUpWhereTheLibraryKeepsThem`; model: `aCardThatIsAllInTheLibraryCanBeBackedUp` |
| AC12 | Done | `aLibraryPhotoStoredElsewhereIsCountedAndNotCopied`, `aLibraryPhotoElsewhere`; model: `photosStoredElsewhereAreSaidNotToBeCovered` |

## Scripted checks

Run on copies of both bundles with identifiers of their own, a scratch library
and two FAT32 disk images (a card and a backup disk):

- A first import and a second one, where everything is in the library: button
  Back Up 4 Photos, captions, summary, subtitle.
- Refusals for a missing folder, the destination and a folder inside the card.
- The same-disk alert has no default button. SwiftUI's alert gave Choose
  Folder… the Return key whatever its shortcut, so this one is an `NSAlert`.
- A different file under a backup path was reported and left unchanged.
- The backup disk ran out of room during an import, and a second run found the
  first run's copies (importer).
- The import window closed during an import: the summary was there when it
  opened again.

New debug commands: `import backup <path>|on|off` and `import summary
[close|show]`; `import print` also gives the backup, button and captions. No
scenario was added to `Scripts/test-app.sh`.

## To check by eye

1. The Backup section in the options, with and without a warning line.
2. The summary sheet after a complete import, one with failures, and one with
   photos left out: symbols, wrapping, the list's height with many rows.
3. The toolbar during an import: the triangle with "not backed up", and Stop
   dimmed with "Stopping after this photo…" (needs a large video).
4. "All N Photos Are Already in the Library" with its new description.
5. File ▸ Show Import Summary and Back Up Photos in the menu, with the window
   in front.
6. With real hardware: a camera card and an external disk, the disk unplugged
   during an import; two volumes of one drive give the warning.
7. A network folder as the backup folder. Nothing here was tested on one.

## Open questions

**Requirements**

- **RQ1 (R10, PRD open question 1).** In the library app, a new photo whose
  destination copy failed but whose backup copy arrived is still new the next
  time, so it gets its name from the templates again. With `{counter}`,
  `{seq}`, `{import:…}` or another `{job}` the name can differ, and the backup
  folder then holds a second copy. This comes from reading `CopyImporter` and
  the templates; no test shows it. Everything already cataloged repeats
  exactly, and so do the default templates. R16 holds as written. Proposed:
  limit R10 to "when the file names come out the same", as R16 is.

**Design**

- **DQ1 (§9.3, line 2).** If RQ1 is accepted, should the line about templates
  also show in the library app? Today it is importer only.
- **DQ2 (§5).** When the destination already holds an identical file and the
  backup folder holds a different file of that name, the photo keeps its name
  and is reported as not backed up. The other choice, a `-1` name, would make a
  second copy at the destination.
- **DQ3 (§9.1).** A file that reached neither folder is listed in both
  sections. Activity names it once.
- **DQ4 (§9.5).** When the backup path is a link to the original or to its
  copy, the reason shown is the system's text. There is no string for it.
- **DQ5 (§10).** ⌘Q does nothing while the summary is open, as with the app's
  other sheets. Should a quit close it?
- **DQ6 (§14).** "%lld others not backed up" has its own singular, "%lld other
  not backed up", as a second key, not a plural variation.

## Known limits

- One physical file reached as a hard link across two network mounts, or
  through a link made on the server, is not recognized as one.
- On a disk without extended attributes (FAT, exFAT) macOS writes `._` files
  beside the copies, as it does for any copy there.

## README

The feature list can mention the checked backup copy on card import. No change
to requirements, build commands or the repository layout.

## Not filed

- A backup folder on a network share that stops answering keeps the check
  before an import waiting until the system gives up.
