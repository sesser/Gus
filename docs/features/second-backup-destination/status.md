Issue: #97 · Complexity: Hard

# Checked backup copy on card import: status

Status: Done (2026-12-28), on `feature/second-backup-destination`, with the
owner's rulings on RQ1 and RQ2 (R17 and R18) built and the findings of every code
and design review pass fixed. The last one, F13, needs code review's second pass,
then QA. No question is open.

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

- **Photos the import doesn't list** (R18, design §16.8): `UnlistedFiles`
  (PhotoCore) looks through the source by file name, and
  `CardImportModel.startUnlistedLook` runs it. See **The look through the
  source**.
- **The library app's templates line** (R17): `BackupSummary.Verdict.secondCopies`.

Without a backup folder an import runs as before. A run with nothing new to
import makes no project; "new" is what the scan found, so if every chosen
photo enters the library between the scan and the import, the project is still
made, empty, as it is today.

## The look through the source

- **When.** Once per scan with the backup on: right after the scan, or when the
  box is checked later. A rescan, another source or turning the backup off
  cancels it. A running import keeps the look of its own source.
- **What waits for it.** Neither the grid, nor the Import button, nor the copy.
  Only the end of an import does (the deletion question, ejecting, the summary),
  and only if the look is still running then; the toolbar and Activity then read
  "Looking for other photos and videos…" over a full bar (§16.17). Stop, and so Stop and Quit, ends that wait at once, and
  without a Stop it ends after 60 s (`UnlistedLook.waitLimit`, DQ9). The wait
  ends by itself, because a look stuck in a system call doesn't heed being
  cancelled. A look without an answer counts as not finished: "Some of … can't be
  read", and nothing says the backup is complete. The deletion question comes up
  after the 60 s as usual: it is about files with both copies checked, and the
  look has no part in it (design §16.8).
- **What it touches.** It lists folders and reads whether an entry is a regular
  file. It opens, moves and changes no file and follows no symbolic link.
- **How long.** 100,000 files in 1,000 folders, nothing found (it always goes
  through everything, so this is the longest case): 0.22 s on the internal disk.
  On a FAT32 disk image, 30 s just after it was attached and 8 s the second
  time. Single runs in a debug build on this Mac, no real card or network folder.
- **`hif`** is in its list although design §16.8 doesn't name it: cameras write
  HEIF stills as `.HIF`, the app doesn't read them, and they would go unnoticed
  under a checkmark. The main session asked for it; the owner may overrule it.
  The import still doesn't read `.hif`.
- **Packages** are looked into, unlike in the scan: with its `INDEX.BDM`, a
  camera's `AVCHD` folder is a package to macOS. The one exception is a Photos
  library (DQ8).

## After a Stop or a failure

The library app takes in what was copied as after a finished import: it reads
its volumes, projects, counts and keywords again, selects the import's project
and lists its photos, online. When nothing was copied, the selection stays where
it is. This holds without a backup folder too, where `develop` has the same
fault (code review C12).

A Stop that arrives when every file is already copied, during the last photo or
the wait for the look, is a Stop too when there is a backup folder: nothing is
asked, deleted or ejected, and the summary says "You stopped the import." (design
§8.2). Before, a Stop during the last photo ended like a finished import, with
the question. Without a backup folder that is unchanged.

## Build and tests

| Check | Result |
|---|---|
| Baseline `swift build` on the branch before the work | Clean, 14 s. The test suite was not run before the work |
| `swift build` | Clean, after the fix for F13 (so are the rows below) |
| `swift test` (Xcode default toolchain) | 2421 tests in 290 suites and 220 tests in 26 suites pass, with 1 known issue (#346, not from this work) |
| CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (exit 0), no warnings in what it compiled. The build with R17 and R18 before it gave two, in `SmartAlbumTests.swift` and `VirtualCopiesTests.swift`, which this branch does not touch |
| `Scripts/build-app.sh all` | Both bundles build |
| `Scripts/test-app.sh --bundle build/Gus.app` | All 10 scenarios pass. None of them imports with a backup folder |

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
| AC13 | Done | `aSecondCopyInTheBackupFolderIsWarnedAbout` (`{seq}` and default templates; the next import really makes the second copy, or doesn't), `theLibraryAppWarnsOfASecondCopyOnlyWhenOneCanCome` |
| AC14 | Done | `photosTheImportDoesNotListAreWarnedAbout` (`.MP4` and `.MTS`, both apps, sheet, subtitle and Activity), `UnlistedFilesTests`, `photosTheImportDoesNotListAreAWarning`; scripted, below |
| AC15 | Done | `theSummarySpeaksOnlyOfWhatTheImportReads` (card and folder, both apps), `supportFilesAndHiddenFilesDoNotCount`; scripted, below |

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

### Owner's rulings: R17 and R18

Commit: cff8dde3. Each piece below was broken alone and the tests named failed.

| Piece taken out | Fails |
|---|---|
| Looking into packages | `videosInAPackage`, `photosTheImportDoesNotListAreWarnedAbout` (`.MTS`) |
| The line on unlisted photos | `onlyACoveredCardIsSaidToBeBackedUp`, `photosTheImportDoesNotListAreAWarning`, `photosTheImportDoesNotListAreWarnedAbout`, `theLookThroughTheCardDoesNotHoldUpTheCopy` and two more |
| The condition of the second-copy line | `theLibraryAppWarnsOfASecondCopyOnlyWhenOneCanCome` |
| A running import keeping the look of its own source | `theLookBelongsToTheScannedSource` |

### Code review's fifth pass, design review's fourth pass

Commit: 247b02e4. Each piece below was taken out alone; the tests named failed.

| Finding | Fix | Fails without it |
|---|---|---|
| C11 | Stop ends the wait for the look at once, and a Stop that arrives when the copying is over is a Stop too (**After a Stop or a failure**). Without a Stop the wait ends after 60 s (DQ9) | `aStopEndsTheWaitForTheLook` (both apps, a look that ignores being cancelled), `aStopDuringTheLastPhotoShowsTheImport`, `theWaitForTheLookHasALimit` |
| C12 | A stopped or failed import is taken in like a finished one, with or without a backup folder, except that the selection stays when nothing was copied | `theLibraryShowsWhatAnUnfinishedImportCopied` (stopped and failed, with and without a backup), `aStopInTheFirstPhotoSelectsNoProject` |
| F11 | `isWarning` includes parts that can't be read (design §16.16) | `photosTheImportDoesNotListAreAWarning`, `theWaitForTheLookHasALimit` |
| F12 | The sentence on Photos libraries, in both books | "Both books say that an import passes over a Photos library" |
| Hung run without a rescan dropping the look | `theLookBelongsToTheScannedSource` no longer awaits a look it holds back itself | It now fails in 15 s with that line taken out |

- `aStopDuringTheLastPhotoShowsTheImport` expected no cause line; it now expects
  "You stopped the import.", because that Stop also withholds the deletion question.
- The in-app help test that keeps the word "library" out of the importer's book
  now lets "a Photos library" through, for F12's sentence.
- With Stop's end of the wait taken out, its test runs into the suite's 2 minute
  limit and then fails; it doesn't hang.

### Design review's fifth pass

Commit: c790e85a.

| Finding | Fix | Fails without it |
|---|---|---|
| F13 | While the end of an import waits for the look, the status in the toolbar and Activity reads "Looking for other photos and videos…" (`CardImportModel.isWaitingForLook`, which the views observe). Stop's line comes first, and a look that has answered shows nothing | `theLookThroughTheCardDoesNotHoldUpTheCopy`; `aStopEndsTheWaitForTheLook` has Stop's line |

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

- For R18, both apps, two FAT32 images as cards and a third as the backup disk.
  Both cards hold three JPEGs in `DCIM`, camera files and a hidden `.MP4`, one
  also an `AVCHD` folder with an `.MTS`. That one ended with the triangle, the
  line on unlisted photos, "Imported 3 files" and a warning in Activity; its
  files were unchanged and the `.MTS` was not in the backup folder. The other
  ended with the checkmark and "Backup complete". R17 has no scripted check: it
  needs a copy that fails, which the tests make. Nothing was scripted for C11 and
  C12 either: they rest on the model tests, as does F13.

New debug commands: `import backup <path>|on|off` and `import summary
[close|show]`; `import print` also gives the backup, button and captions. No
scenario was added to `Scripts/test-app.sh`.

## To check by eye

1. The Backup section in the options, with and without a warning line.
2. The summary sheet after a complete import, one with failures, and one with
   photos left out: symbols, wrapping, the list's height with many rows.
   Also with the line on unlisted photos, and (library app) the second-copy line
   under "Don’t erase the originals…".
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

**Requirements**: none.

- RQ1 (R10): closed 2026-12-28. The owner accepted the second copy, with no
  workaround; the summary says so (R17).
- RQ2: closed 2026-12-28. The import looks through the rest of the source and
  warns (R18).

**Design**: none. DQ1 to DQ9 are answered in design §16. DQ9, how long the end of
an import waits for the look, was closed 2026-12-28 (§16.17): 60 s stands, and
the deletion question still comes up after it.

## Known limits

- One physical file reached as a hard link across two network mounts, or
  through a link made on the server, is not recognized as one.
- In a chosen folder without `DCIM`, photos in the app's own formats inside a
  package (a Final Cut library, say) are neither listed by the scan nor counted
  by the look: the design leaves a folder's own formats to the scan.
- When the destination folder is on the card, outside `DCIM`, photos imported
  there earlier are photos outside `DCIM`, so the summary warns of them.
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
