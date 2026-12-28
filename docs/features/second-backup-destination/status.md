Issue: #97 · Complexity: Hard

# Checked backup copy on card import: status

Status: Done (2026-12-28), on `feature/second-backup-destination`, with the
findings of the review passes and of QA fixed (**Review findings**). R10 is met for
everything except one case, which is a Requirements issue (**Open questions**,
RQ1); no workaround was built for it. Two things wait for the owner and are not
built: the library app's template line (design §16.1, on RQ1) and the look
through the rest of the card (design §16.8, proposed, on RQ2).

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
| `swift test` (Xcode default toolchain) | 2410 tests in 289 suites and 211 tests in 26 suites pass, with 1 known issue (#346, not from this work), after the QA fix |
| CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (exit 0), no warnings in what it compiled, after the QA fix. An earlier clean build gave two warnings, in `SmartAlbumTests.swift` and `VirtualCopiesTests.swift`, which this branch does not touch |
| `Scripts/build-app.sh all` | Both bundles build |
| `Scripts/test-app.sh --bundle build/Gus.app` | All 10 scenarios pass |

After the first-pass fixes one full run failed in `anHDRClipAfterAnEmptyEditExports`
(`HDRVideoTests`, a video export): "The file couldn’t be saved" after 62 s.
Nothing here touches that code. Its suite then passed 5 times alone and the
full run passed. The cause was not looked into. It passed in the full runs after the later
fixes.

Before the reviews, one full run failed: `aStoppedImportIsCompletedByTheNext`
timed out. `CardImportModelTests` sets the process-wide
`QuitGuard.allowsQuit` in one test, and an import that ends meanwhile shows no
summary. The log shows the two tests overlapping. `BackupImportModelTests` is
now nested in that serialized suite, so no test of either runs while another
sets the flag, and nothing else in the target sets it. That is a structural
argument, not a run count. The tests added for the second pass are in that suite
too and wait on state, on the import's own task or on gates the test opens; the
two of `SourceThumbnailTests` use a folder of their own, and the file dates are
given, not read.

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

## Review findings

Commits: cdd62065 (C4, C6) and 72170549 (the rest). Each test below was run on
the code without its fix first and failed there, except where noted. Core tests are in
`BackupImportTests` and `BackupSummaryTests`, the others in
`BackupImportModelTests`.

| Finding | Fix | Test |
|---|---|---|
| C1, F7 | The strings of design §16.8: the whole-card sentence is gone, and for a card what the import doesn't read is said under the verdict lines. Guide changed | `theSummarySpeaksOnlyOfWhatTheImportReads` (card and folder) |
| C2 | An Import is dropped when its source is scanned again before it copies. A run that covers no file says **No files were backed up** (design §16.9) | `aRescanDuringTheCheckDropsTheImport`; `aRunThatCoversNothingIsNoBackup` and `aRunThatCoversNothingSaysSo` (new cases, not run on the old code) |
| C3 | Design §16.10: from the press until it copies (`BackupStart`) the source, Rescan, Show Videos and the selection are held and a mounted card is only listed. An answer counts only for the press it was asked about, and not once the source, its files or the card in its place changed | `aCardMountedDuringTheQuestionDoesNotTakeOver`, `anAnswerForAnotherSourceDoesNothing`, `anAnswerAfterTheCardWasSwappedDoesNothing` |
| C4 | A file found in the backup folder is also compared with the one at its path in the destination | `aHardLinkToTheLibrarysCopyIsNotABackup` |
| C5 | The importer's counter stays when a file lacks either copy (design §16.11) | `aRunThatLeavesFilesNotCopiedKeepsTheImportersCounter` |
| C6 | Copies taken away because the catalog refused them are listed as not copied | `copiesTheLibraryRefusesAreNotCounted` |
| F1 | The subtitle goes when another card or folder becomes the source, and is set only over its own source or none. Imports without a backup too | `theSubtitleGoesWhenAnotherCardIsShown` (mounted, and after an eject); `theSubtitleStaysAfterAnEject` guards the other side and passed before |
| F2 | A server import discards the last summary | `aServerImportDiscardsTheSummary` (against the fake server) |
| F3 | The reason says what to do | `aTakenNameSaysWhatToDo` |
| F4 | A new press clears the last question. The window tells questions apart by their Import, and one that came while the window was closed is asked when it opens | `aQuestionLeftUnansweredIsAskedAgain`; scripted, below |
| F5 | The headline and cause wrap | No test: to check by eye |
| F6 | The guide's three passages. The guide also says what to do about a taken name | `InAppHelpTests` builds both books |

The tests stand in for the mounted cards, ejecting and the folder check through
`mountedCards`, `eject` and `checkBackupFolder` of `CardImportModel`.

### Second pass

Commits: 078e73e7 (thumbnails) and 2fd4abec (the rest). Each fix was taken out
alone and the model and thumbnail suites run: the tests named failed, and pass
with it. They are in `BackupImportModelTests` and `SourceThumbnailTests`.

| Finding | Fix | Fails without it |
|---|---|---|
| C7 | Design §16.14: turning the backup off, or another backup or destination folder, drops the Import and its hold at once; what the check still returns is ignored. The same folder again, however its path is written, drops nothing | `changingWhereTheCopiesGoDropsTheImport` (off, backup folder, destination) |
| C8 | Design §16.13: after the eject and the refresh of the sources, the line names the ejected card when another source came up. Existing strings only | `theLineNamesTheEjectedCard` (both apps, with and without duplicates). `theLineWithoutAnotherCardOrAfterAFailure` guards the other cases |
| F1 | A source whose volume is not the one scanned is a new source. `refreshSources` scans it, and `rescan` clears the line and doesn't carry over what was left out of the first card. `say` puts no line over it | `aCardWithTheSameNameIsANewSource` (mounted, window opened, ⌘R; with and without a backup), `aCardSwappedDuringTheDeletionQuestionGetsNoLine` |
| F1, thumbnails | The cache and the cell tell files apart by path, size and date, so a file replaced in a folder is covered too | `anotherFileInItsPlaceHasItsOwnThumbnail`, `aCellShowsTheFileThatIsThereNow` |
| F8 | The menu item is off for as long as the source is held (`ImportMenuState.canImport`) | `aCardMountedDuringTheQuestionDoesNotTakeOver` |
| F9 | Design §16.12 | `aRunThatCoversNothingSaysSo` |

Also fixed, both small and in the same code:

- After Cancel, a card swapped while the question or a refusal was up is shown
  (`cancelAfterTheCardWasSwappedShowsIt`). `review.md` describes it that way,
  but in the library app only an Import Anyway did it.
- A scan that another one replaced marked the new one as finished, so the grid
  could briefly say there were no photos (older than this branch; an eject that
  brings up another card can do it). `theLineNamesTheEjectedCard`
  fails without this too.

### Third pass

Commits: 7fd43d01 (C9, F10) and cbdeecbc (C10). Each fix was taken out alone and
the tests named failed, for the cases named.

| Finding | Fix | Fails without it |
|---|---|---|
| C9 | When an Import is dropped by a change of the backup choice, its folder or the destination, or its check ends without copying (an error included), the window looks for a card swapped meanwhile, as after Cancel | `theEndOfTheHoldShowsASwappedCard` (off, backup folder, destination, the check fails) |
| F10 | The open import window looks for a swapped card whenever a volume mounts, whatever the setting (`volumeDidMount`) | `aCardWithTheSameNameIsANewSource` (volume mounted, with and without a backup). That the window calls it is covered by the scripted check below only |
| C10 | A thumbnail is kept only if the file still has the size and date it was scanned with after the read. The picture read is still shown in the cell that asked for it | `aThumbnailReadFromAnotherCardIsNotKept`; `aThumbnailIsKept` guards the cache for an unchanged file |

While nothing is at the source's place, the source is not taken for another
card: the grid and the line stay until a card is there. A card whose volume has
no UUID counts as another one each time it is put back.

### QA and the security review

Commits: bb900ad3 (Q1) and 0fec940f (the link). Each fix was taken out alone and
the tests named failed.

| Finding | Fix | Fails without it |
|---|---|---|
| Q1 | The library app reads its projects and counts in a task of its own (`tellLibrary`): the import's is cancelled after Stop, and every catalog read in it failed. The same cause was in two more places, fixed too: a Stop during the last photo, where the import ends as completed, and a stopped import from a server | `aStoppedImportIsCompletedByTheNext` (library app), `aStopDuringTheLastPhotoShowsTheImport`, `aStoppedServerImportUpdatesTheLibrary` |
| Security review, optional | A file found in the backup folder counts only if it is a file there, not a symbolic link to the same content elsewhere. The reason shown is §16.4's | `aLinkToTheSameContentIsNotABackup` (with and without a catalog) |

QA's script s13 was not run again; the tests use the library app's own model.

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
- After the review fixes, library app: Import pressed with the import window
  closed. The same-disk question came when the window opened, once, and Import
  Anyway imported.
- After the review fixes, importer: a card with an unread format in `DCIM` and
  a video under `PRIVATE`, backup on a disk image of its own: checkmark, and the
  two sentences of design §16.8. Then a second card (a disk image) was attached
  while the same-disk question was up: the first stayed the source, and Import
  Anyway imported it.

- After the second-pass fixes, library app, two FAT32 images with the same volume
  name and file names, backup on a third: after importing the first ("Imported 3
  files · Backup complete") it was detached and the second attached. The window
  showed the second one's three photos, chosen, with its own pictures (grid
  image) and no line.
- After the second-pass fixes, importer, no backup folder, Eject on, another disk
  image attached: "Imported 3 files. “CARDX” was ejected." over that disk's
  photos.

- For F10, library app with "Open the import window when a card is inserted" off
  and the import window open, two FAT32 images of the same name (three photos,
  then two), backup on a third: before the fix the window kept the first one's
  three photos and "Imported 3 files · Backup complete" after the swap. After it,
  it lists the second one's two photos, chosen, without the line.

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
8. A long cause line in the summary wraps (F5), and `review.md`'s M3 (Return
   with the same-disk question up does nothing), M10, M13, M14 and M15 (the
   ejected card's line isn't cut off).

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

- **RQ2 (from the design review).** Should the import look through the rest of
  the card by file name and say when it holds photos or videos it doesn't list?
  Not built.

**Design**

DQ1 to DQ6 were answered in design §16.1 to §16.6, DQ7 in §16.12. None is open.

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
  before an import waiting until the system gives up, or the person changes
  where the copies go (§16.14).
- Clicking photos while an import copies still changes the selection, though
  the menus are dimmed. It changes nothing about the running import.
- In the library app, a card that mounts while an import copies becomes the
  source, as on `develop`. The summary and the subtitle are about the first.
- `anHDRClipAfterAnEmptyEditExports` failed in one full run (**Build and
  tests**). One failure does not meet the bar for a flaky test.
