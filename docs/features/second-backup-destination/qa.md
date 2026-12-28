# Checked backup copy on card import: QA

Owner: qa-tester. Date: 2026-12-28. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/second-backup-destination` at 6d3c0157 (merge base with
`develop`: 30cdc9a0), on a MacBook Pro (Mac16,8, M4 Pro), macOS 27.3 (26C62),
SDK 27.3, Swift 6.4.4.

## Verdict

**Passes.** AC1 to AC12 pass, each by a test, and in the app by script in both
apps where the script can reach it. One small finding, Q1, fails no criterion
and happens on `develop` too; the Follow-ups rule puts its fix on this branch.
Seven checks are left for a person (P1 to P7); P5 and P6 need real hardware,
and P6 is optional.

The owner's library has no file newer than the start of this QA run, and no
copy of either app is left running.

Not built on purpose, pending the owner's rulings, so not counted as failures:

- **RQ1** (design §16.1) touches R10 and AC7, and R16 in the importer. AC7
  holds as written, with the default name templates. With a counter, sequence,
  import date or changed job code in a template, a retry can leave a second
  backup copy.
- **RQ2** (design §16.8) touches R7, AC5, AC12 and the PRD's goal sentence that
  the summary alone tells the person whether the card can be erased. The
  summary speaks of what the import can read in `DCIM`, and says that other
  folders and unread formats are not copied. It does not look for them.

## Builds and test runs

| Run | Result |
|---|---|
| `swift test` | Exit 0. 2409 tests in 289 suites pass with 1 known issue (#346), and 209 tests in 26 suites pass. `anHDRClipAfterAnEmptyEditExports` passed (59.9 s). RAW goldens skipped: made on macOS 27.2.1, this Mac runs 27.3 |
| `swift test --filter 'BackupImportTests\|BackupFolderCheckTests\|BackupSummaryTests\|BackupImportModelTests\|SourceThumbnailTests\|InAppHelpTests\|LocalizationTests\|BrandingTests'` | Exit 0 (80 tests in 6 suites, 37 in 3). The FAT32 image tests ran |
| `Scripts/build-app.sh all` | Exit 0, both bundles |
| `Scripts/test-app.sh --bundle build/Gus.app` | 10 passed, 0 failed |

## Acceptance criteria

Test names are in `BackupImportTests` (Import), `BackupFolderCheckTests`
(Folder), `BackupSummaryTests` (Summary) and `BackupImportModelTests` (Model).
Script names are under **Scripts**. The tests cited were read: each asserts the
behavior and would fail without it.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 same path, same bytes, a different file left alone | Test, Script | Import `everyFileIsInBothFoldersUnderOnePath`, `anotherFileInTheBackupFolderIsNeverReplaced`. s2 (library) and i1 (importer): SHA-256 equal in source, destination and backup for all 6 files; in s2 a different `DSC00003.JPG` already in the backup was unchanged and both copies took `DSC00003-1.JPG` | Pass |
| AC2 each unusable folder refused, nothing copied | Test, Script | Folder `eachUnusableFolderIsRefusedWithItsReason`, `aFolderHoldingLibraryPhotosIsRefused`, `foldersAreComparedByWhereTheyAre`, `aFolderThroughTwoMountsIsFoundByTheProbe`; Model `anUnusableFolderStopsTheImportWithItsReason`. s1, s1b: none chosen, missing, not writable, is the source, inside the source, contains the source, is the destination, inside it, contains it, holds library photos; each with its reason and 0 files written | Pass |
| AC3 same disk warns, import can run | Test, Script | Model `aSharedDiskIsAskedAboutEachTimeAndCanGoAhead`; Folder `aBackupOnADiskOfItsOwnHasNoWarning`, `theStartupDisksDriveIsKnown`. s1 (Cancel copies nothing), i4 (same disk as source and destination, Import Anyway), s12 (two volumes of one image drive) | Pass |
| AC4 a differing copy is reported, original kept, primary copy in place | Test, Script | Import `aBackupThatDiffersIsReportedAndItsOriginalKept` (library and copies only), `aFileThatFailsAtTheDestinationIsStillBackedUp`; Model `onlyOriginalsWithBothCopiesAreDeleted`. A copy that differs can't be made from outside the app, so that case is by test. i3 shows the rest in the app with other failures: after Delete, only the originals with both copies are gone | Pass |
| AC5 counts of backed up, failed and not picked | Test, Script | Summary `aFailureAndPhotosLeftOut`; Model `theSummaryCountsAndNames`, `aRunThatCoversNothingSaysSo`. i3, s5 | Pass |
| AC6 Stop during a pair | Test, Script | Import `aStopInAPairFinishesBothCopiesOfBoth`. s6b (library) and i5 (importer), Stop during a 900 MB + 900 MB pair: both files in both folders, byte for byte, no partial file | Pass |
| AC7 run again after Stop or a lost disk | Test, Script | Import `aBackupFolderThatGoesAwayIsCompletedNextTime`, `aBackupDiskForcedOff`; Model `aStoppedImportIsCompletedByTheNext`. s6b (Stop, then run), s8 (library) and i6 (importer), backup disk image forced off mid-import, then reconnected: every file complete in both folders, one copy each, 4 library photos | Pass, default templates (RQ1) |
| AC8 no library photo points into the backup | Test, Script | Import `everyFileIsInBothFoldersUnderOnePath` (catalog paths). s2: catalog queried | Pass |
| AC9 choice and folder remembered | Test, Script | Model `theChoiceAndTheFolderAreRememberedAndOffAtFirst`. s3 after s2, i2 after i1: relaunch shows the backup on with its folder | Pass |
| AC10 no app sidecar in the backup | Test, Script | Import `noSidecarsGoToTheBackupFolder`. i1 with a metadata preset: `.xmp` in the destination only | Pass |
| AC11 all in the library, empty backup | Test, Script | Import `libraryPhotosAreBackedUpWhereTheLibraryKeepsThem`; Model `aCardThatIsAllInTheLibraryCanBeBackedUp`. s3: Back Up 5 Photos, 6 files copied and checked, same projects and library count | Pass |
| AC12 one under the destination, one elsewhere | Test, Script | Import `aLibraryPhotoStoredElsewhereIsCountedAndNotCopied`; Model `photosStoredElsewhereAreSaidNotToBeCovered`. s5b | Pass |

## Design manual checks

| M | Scripted result | Left for a person |
|---|---|---|
| M1 Backup section | At 320 pt the warnings and captions wrap, nothing cut off | P1: 300 pt, warning symbol, check box |
| M2 refusal alert keys | Choose Folder… has Return, Cancel has Esc | P2: the folder panel |
| M3 same-disk alert | Return is on no button, Cancel has Esc. While it is up Import is held | P2: real key presses, button order |
| M4 deletion question | Keep Them has Esc, Delete has no key. Pass | None |
| M5 summary | Complete, failures, left out, long cause, 39 rows: symbols and wrapping correct; a file in neither folder is in both sections; tallest sheet 480 by 574 pt, fits a built-in display. Pass | None |
| M6 summary keys | Not scriptable | P3 |
| M7 during an import | Triangle with "3 not backed up" and "Stopping after this photo…" seen in the toolbar; Activity says the same; the menu item's dimmed state is tested (`aPressedStopIsShown`). Pass | None |
| M8 all already in the library | All under the destination, all elsewhere and mixed: text as designed. Pass | None |
| M9 File menu | Without a key window the items report disabled | P4 |
| M10 card swapped | Pass, with the card setting **off** (code review's request) and on, same name and another name, both apps. The grid and thumbnails are the second card's and the line is gone. With the setting off in the library app and a card of **another** name, the window stays on the first card, under its own name, line and all (see **Not filed**) | None |
| M11 real card and disk | A disk image forced off (s8, i6); two volumes of one image drive warn (s12). Pass as far as images go | P5 (owner) |
| M12 network folder | Tried for the first time, over WebDAV to a server on this Mac: import, second run, library app, a full server (reported, nothing claimed), and a server that stops answering during the check, where choosing another folder gives the Import button back at once and nothing is copied. Pass | P6 (optional, a real share) |
| M13 card with unread files | The sentence about other folders sits directly under the verdict lines; the PEF and the `PRIVATE` video are not copied. Pass | None |
| M14 second card with the question up | Pass in both apps: it does not take over and Import Anyway imports the first; with the first pulled, nothing is copied and no further alert | None |
| M15 ejected line | Plain, and with the duplicates sentence and a 28-character card name: correct and complete at the default width | P7: narrowest width |

## Findings

**Q1. After Stop, the library window doesn't show the photos already imported.**
Severity: low. Happens on `develop` (30cdc9a0) too.

- Steps: in the library app, import from a folder holding a small JPEG and a
  very large video; press Stop while the video is copying (s13).
- Expected: the alert says "Photos copied so far are in the library", and the
  sidebar shows the project with a count of 1.
- Actual: no project in the sidebar and a library count of 0, although the
  catalog holds the photo. After a relaunch, or the next import, it shows.
- Cause: the `catch` block of `CardImportModel`'s import calls
  `await library?.refreshProjects()` inside the cancelled task, so the catalog
  reads throw. The log says `Loading projects failed: … CancellationError` on
  both builds.
- Why it is a finding here: the block is one this branch edits, the fix is a few
  lines (run the refresh outside the cancelled task) plus an assertion in
  `aStoppedImportIsCompletedByTheNext`, and no file or catalog row is at risk.
  It matters more with a backup, since Stop then always finishes and catalogs
  the photo in progress.
- Missing test: nothing asserts what the library shows after a Stop.

## Scripts

`@Q` is the QA scratch folder. Each run is a copy of the built bundle with its
own bundle identifier, started from a shell (never `open`):

```
<copy>/Contents/MacOS/<executable> -ApplePersistenceIgnoreState YES --library-root @Q/run/<library> --debug-script "<script on one line>"
```

Cards are FAT32 disk images: `GQACARD` (6 files in 5 shots: JPEGs, a RAW+JPEG
pair, a video, plus an unread PEF and a video under `PRIVATE`), a second
`GQACARD` with 2 JPEGs, and `GQAOTHER`. `@Q/mnt/big` is a 12 GB FAT32 image,
`@Q/run/big` a folder holding two 900 MB files (a pair), a tiny JPEG and a
1.5 GB video.

### Library app

s1, refusals:

```
await grid;
import open; wait 2;
import source @Q/mnt/card;
import dest @Q/run/A/photos;
import print;
import backup on; import print; import run; import alert; import optionsshot @Q/shots/opt-none.png; import alert Cancel;
import backup @Q/run/A/nowhere; import print; import run; import alert; import alert Cancel;
import backup @Q/run/A/locked; import run; import alert; import alert Cancel;
import backup @Q/mnt/card; import run; import alert; import alert Cancel;
import backup @Q/mnt/card/DCIM; import run; import alert; import alert Cancel;
import backup @Q/mnt; import run; import alert; import alert Cancel;
import backup @Q/run/A/photos; import run; import alert; import alert Cancel;
import backup @Q/run/A/photos/sub; import run; import alert; import alert Cancel;
import dest @Q/run/A/photos/sub; import backup @Q/run/A/photos; import run; import alert; import alert Cancel;
import dest @Q/run/A/photos;
import backup @Q/run/A/earlier; import print; import run; import alert; import optionsshot @Q/shots/opt-refused.png; import alert Cancel;
expect files @Q/run/A/photos 0;
expect projects 1;
expect library 2;
import backup @Q/run/A/backup-internal; import print; import run; import alert; import alert Cancel; expect files @Q/run/A/photos 0; expect files @Q/run/A/backup-internal 0;
import source @Q/mnt/card/DCIM; import backup @Q/run/A/backup-internal; import print;
quit
```

Every refusal came up as an alert with its own reason and the buttons Choose
Folder… (Return) and Cancel (Esc), and the same reason stood under the folder.
A first `expect files` failed because of a subfolder I had made for the "inside
the destination" case; s1b reran the rest after removing it, all passing:

```
await grid;
import open; wait 2;
import source @Q/mnt/card;
import dest @Q/run/A/photos;
import backup @Q/run/A/earlier; import run; import alert; import alert Cancel;
expect files @Q/run/A/photos 0; expect projects 1; expect library 2;
import backup @Q/run/A/backup-internal; import print; import run; import alert; import snapshot @Q/shots/alert-dest.png; import alert Cancel; wait 1; import alert;
expect files @Q/run/A/photos 0; expect files @Q/run/A/backup-internal 0;
import source @Q/mnt/card/DCIM; import backup @Q/run/A/backup-internal; import print;
import source @Q/run/A/earlier; import backup @Q/run/A/backup-internal; import print; import run; import alert; import alert Cancel;
quit
```

s2, first import with a backup on its own disk image:

```
await grid;
import open; wait 2;
import source @Q/mnt/card;
import dest @Q/run/A/photos;
import backup @Q/mnt/backup/Backup;
import print;
import run; import alert;
import summary; import snapshot @Q/shots/sum-complete.png;
import summary close; wait 3;
import print;
print projects; expect library 7; menuitems Summary; menuitems Import; menuitems Back Up; print messages;
quit
```

No same-disk question. "All 6 files in this import are backed up", "Imported 6
files · Backup complete", then the button reads Back Up 5 Photos.

s3, after a relaunch, with the backup folder emptied:

```
await grid;
import open; wait 3;
import source @Q/mnt/card;
import print;
import snapshot @Q/shots/m8-all.png;
print projects;
import delete on;
import run; import alert;
import summary; import snapshot @Q/shots/sum-backup-only.png;
import summary close; wait 3; import print; import delete off;
print projects; expect library 7; print messages;
import dest @Q/run/A/elsewhere-dest;
import print; import snapshot @Q/shots/m8-elsewhere.png;
quit
```

Backup still on. 6 copied and checked, no project or photo added, "No originals
were deleted."

s4b, M8 snapshots:

```
await grid;
import dest @Q/run/A/photos;
import open; wait 3;
import source @Q/mnt/card; wait 3; import print; import snapshot @Q/shots/m8-all-wait.png;
import dest @Q/run/A/elsewhere-dest; wait 2; import snapshot @Q/shots/m8-else-wait.png;
import dest @Q/run/A/photos; wait 2; import snapshot @Q/shots/m8-all-back.png;
quit
```

"All 5 Photos Are Already in the Library" with "Back them up…"; elsewhere,
"They are stored outside…" and Import 0 Photos dimmed.

s5, then s5b (s5 left the second photo unchecked, so its second import did not
run):

```
await grid;
import dest @Q/run/A/photos; import backup off;
import open; wait 3;
import source @Q/run/A/mixed; import print;
import toggle 1; import run; wait 3; import print;
import dest @Q/run/A/other-dest; import run; wait 3; import print;
import dest @Q/run/A/photos; import backup @Q/mnt/backup/Backup; wait 2; import print;
import snapshot @Q/shots/m8-mixed.png;
print projects;
import run; import alert;
import summary; import snapshot @Q/shots/sum-elsewhere.png;
import summary close; wait 3; import print; print projects; print messages;
quit
```

```
await grid;
import dest @Q/run/A/other-dest; import backup off;
import open; wait 3;
import source @Q/run/A/mixed; import print;
import run; wait 3; import print;
import dest @Q/run/A/photos; import backup @Q/mnt/backup/Backup; wait 2; import print;
import snapshot @Q/shots/m8-mixed.png;
print projects;
import run; import alert;
import summary; import snapshot @Q/shots/sum-elsewhere.png;
import summary close; wait 3; import print; print projects; print messages;
quit
```

s5 gave "1 file … was left out"; s5b "1 file … is in the library outside the
destination folder, so it is not backed up", no project added, "Backed up 1
file · 1 other not backed up", and an Activity warning.

s6b, Stop during the pair, then run again:

```
await grid;
import videos on; import delete off; import eject off;
import dest @Q/run/big-photos; import backup @Q/mnt/big/Backup;
import open; wait 3;
import source @Q/run/big; wait 2; import print;
import start; wait 0.5; import snapshot @Q/shots/run-copying.png; print activity;
stop; wait 0.3; import snapshot @Q/shots/run-stopping.png; print activity;
await import 120; wait 3;
import summary; import snapshot @Q/shots/sum-stopped.png;
import summary close; wait 3; import print; print projects; print library; print messages;
await file @Q/run/go-s6 90;
import run; await import 180; wait 3; import alert; import summary; import summary close; wait 3; import print; print projects; print library; print items;
quit
```

"Stopping after this photo…", then "2 files are not backed up", "You stopped
the import.", both files of the pair in both folders. The second run: "All 4
files in this import are backed up", 2 copied, 2 already there. The empty
`projects` and `library = 0` after the Stop are Q1.

s8, the backup disk forced off (a shell ran `hdiutil detach -force` once the
pair was in the backup, then reattached it):

```
await grid; import open; wait 3;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/big-photos; import backup @Q/mnt/big/Backup;
import source @Q/run/big; wait 2; import print;
import start; await import 180; wait 3;
import summary; import snapshot @Q/shots/sum-disk-gone-s8.png; import summary close; wait 2; import print;
await file @Q/run/go-s8 90;
import run; await import 180; wait 3; import summary; import summary close; wait 2; import print;
quit
```

"1 file is not backed up", "The backup folder became unavailable.", and nothing
written under the empty mount folder. The second run completed it: 4 photos in
the catalog, all files equal.

s9, the triangle and a long cause line (a file stands where a date folder of
the backup should be; later `failwrites all`):

```
await grid;
import videos on; import delete off; import eject off;
import dest @Q/run/big-photos; import backup @Q/mnt/big/Backup;
import open; wait 3; import source @Q/run/big; wait 2;
import start; wait 1.5; print activity; wait 1.5; print activity; wait 1.5; import snapshot @Q/shots/run-triangle.png; print activity; wait 1.5; import snapshot @Q/shots/run-triangle2.png; print activity;
await import 120; wait 3; import summary; import summary close; wait 2;
import dest @Q/run/fail-photos; import source @Q/run/A/mixed; wait 1; import source @Q/run/I/many; import alert OK; wait 1; import print;
failwrites all;
import run; await import 60; wait 3; import alert Import Anyway; await import 60; wait 3; failwrites off;
import summary; import snapshot @Q/shots/sum-long-cause.png; import summary close; wait 2; import alert OK;
quit
```

"File 3 of 4 · 3 not backed up" with the triangle; "The import ended early:
SQLite error 13: database or disk is full" wraps under the headline.

s11, network folder (see i7 for the server):

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/p-netl; import backup @Q/mnt/net/Backup; import open; wait 3; import source @Q/mnt/card; wait 3; import print;
import run; await import 90; wait 3; import alert; import summary; import summary close; wait 3; import print;
quit
```

The import completes with a network backup folder. I had removed the server's
files under the mounted volume first, and it still said "6 files were already
in the backup folder" (see **Not filed**).

s12, two volumes of one image drive:

```
await grid;
import videos on; import delete off; import eject off;
import dest /Volumes/GQAV1/Photos; import backup /Volumes/GQAV2/Backup; import open; wait 3; import source @Q/mnt/card; wait 3; import print;
import run; wait 1; import alert; import alert Cancel; wait 1; import print;
quit
```

The same-disk warning and alert; Cancel wrote nothing.

s13, Q1. The `dev` run is the same script without `import backup off`, on a
build of `develop` made in a scratch copy:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import backup off;
import dest @Q/run/stale-photos; import open; wait 3; import source @Q/run/stale; wait 3;
import start; await file @Q/run/go-stale 60; import stop; await import 120; wait 8; import alert; import alert OK; wait 2; print projects; print library;
quit
```

and after a relaunch `await grid; print projects; print library; quit`. Both
builds: `projects []`, `library = 0` after the Stop; the catalog holds
`B0001.JPG`; after the relaunch 1 project and `library = 1`.

### Importer

i1, then i2 after a relaunch (`wait 3; import source @Q/mnt/card; import print; quit`):

```
wait 2;
import dest @Q/run/I/photos;
import source @Q/mnt/card;
import backup @Q/mnt/backup/Backup; import print; import optionsshot @Q/shots/opt-importer.png;
import run; import alert;
import summary; import snapshot @Q/shots/sum-importer.png;
import summary close; wait 3; import print;
quit
```

Six files equal in destination and backup, sidecars in the destination only,
the M13 lines, and the choice remembered.

i3, failures, a photo left out, a hidden video, then deletion:

```
wait 2;
import dest @Q/run/I/photos; import backup @Q/mnt/backup/Backup;
import source @Q/run/I/shoot; import videos off; import toggle 2; import print;
import delete on;
import run; import alert;
import alert Keep Them; wait 2;
import summary; import snapshot @Q/shots/sum-failures.png;
import summary close; wait 2; import print;
import summary show; import summary; import snapshot @Q/shots/sum-failures-again.png;
import summary close; wait 1;
import videos on; wait 1; import print;
import run; import alert; import alert Delete; wait 3; import summary; import snapshot @Q/shots/sum-deleted.png; import summary close; wait 2; import print;
quit
```

"Delete 2 files from shoot?" with Keep Them (Esc) and Delete (no key); "2 files
are not backed up"; the left-out lines; Show Import Summary reopens it; after
Delete only files with both copies are gone.

i4, a tall summary (39 rows, same disk, an unreadable folder and original; an
`Import Anyway`):

```
wait 2;
import videos on; import template folder {job}/{capture:yyyy}; import job QA;
import dest @Q/run/I/many-photos; import backup @Q/run/I/many-backup;
import source @Q/run/I/many; import alert OK; import toggle 39; import delete on; import eject on; import print;
await file @Q/run/go1 60;
import run; import alert; import alert Import Anyway; await import 60; wait 3;
import alert; import alert Keep Them; wait 3;
import summary; import snapshot @Q/shots/sum-many.png;
import summary close; wait 3; import alert; import alert OK; import print;
import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import backup off;
quit
```

"39 files are not backed up"; the sheet is 960 by 1148 px (480 by 574 pt).

i5, Stop during the pair (AC6 in the importer):

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/I/big-photos; import backup @Q/mnt/big/Backup;
import source @Q/run/big; wait 2; import print;
import start; wait 0.5; import stop; await import 120; wait 2;
import alert; import summary; import snapshot @Q/shots/sum-importer-stopped.png; import summary close; wait 2;
await file @Q/run/go1 90;
import start; await import 180; wait 3;
import summary; import snapshot @Q/shots/sum-disk-gone.png; import summary close; wait 2; import print;
await file @Q/run/go2 90;
import run; await import 180; wait 3; import summary; import summary close; wait 2; import print;
quit
```

Pair complete in both folders, the other two files not reached. The run ended at
`await file @Q/run/go1` (exit 2) because my shell helper had a bug; i6 covers
the disk case.

i6, the backup disk forced off, then the same card again:

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/I/big-photos; import backup @Q/mnt/big/Backup;
import source @Q/run/big; wait 2; import print;
import start; await import 180; wait 3;
import summary; import snapshot @Q/shots/sum-disk-gone-i6.png; import summary close; wait 2; import print;
await file @Q/run/go-i6 90;
import run; await import 180; wait 3; import summary; import summary close; wait 2; import print;
quit
```

As s8: "1 file is not backed up", then 1 copied and 3 already there.

i7, a network folder. A small WebDAV server in Python's standard library,
bound to 127.0.0.1 and serving a scratch folder, mounted with `mount_webdav -S`;
no administrator rights. The shell stalled the server for 9 s during the last
check:

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/p-net; import backup @Q/mnt/net/Backup; import source @Q/mnt/card; wait 3; import print;
import run; await import 90; wait 3; import alert; import summary; import snapshot @Q/shots/sum-net.png; import summary close; wait 2; import print;
import run; await import 90; wait 3; import summary; import summary close; wait 2;
import dest @Q/run/p-net2; import backup off; wait 1; import backup on; wait 2; import print;
await file @Q/run/go-net 60;
import start; wait 3; import print; import snapshot @Q/shots/net-checking.png; import backup @Q/run/other; wait 1; import print; import alert; await file @Q/run/go-net2 60; wait 6; import print; import alert; import summary;
quit
```

6 copied, the server's files equal the source, then "6 files were already in
the backup folder". During the stall Import was disabled; `import backup
@Q/run/other` enabled it at once; no alert followed and nothing was copied.

i8, the server refusing uploads ("507 Insufficient Storage"), then accepting:

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/p-netf; import backup @Q/mnt/net/Backup; import source @Q/mnt/card; wait 3;
import run; await import 120; wait 3; import alert; import summary; import snapshot @Q/shots/sum-net-full.png; import summary close; wait 2; import print;
await file @Q/run/go-netf 200;
import run; await import 90; wait 3; import summary; import summary close; wait 2;
quit
```

"6 files are not backed up", "The backup disk is full.", each file "There is no
room left on the disk.", nothing left on the server. The second run copied 6.

i10, how long removed server files still count (the shell removed them after
the first run and waited 150 s):

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/p-netd; import backup @Q/mnt/net/Backup; import source @Q/mnt/card; wait 3;
import run; await import 120; wait 3; import summary; import summary close; wait 2;
await file @Q/run/go-netd 400;
import print; import run; wait 3; import alert; await import 90; wait 5; import alert; import summary; import print;
quit
```

After 150 s the app asked the server, found the files gone and copied all 6
again. A second run waiting 240 s did the same. (A first try at 240 s did not
import at all: I had ejected another image during the wait, which made the
importer drop the hidden card image as its source.)

### Card swaps, a second card and the eject line (M10, M14, M15)

A shell helper attached and detached browsable images between `await file`
steps. M10, library app, run with `import.openOnCard` false and true, with the
second card of the same and of another name:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/photos-m10off; import backup @Q/mnt/backup/Backup;
import open; wait 3; import source /Volumes/GQACARD; wait 2; import print; import gridshot @Q/shots/m10off-a.png;
import run; await import 60; wait 3; import summary close; wait 4; import print; import snapshot @Q/shots/m10off-after.png;
await file @Q/run/go1-m10off 60; wait 3; import print;
await file @Q/run/go2-m10off 60; wait 6; import print; import grid; import gridshot @Q/shots/m10off-b.png; import snapshot @Q/shots/m10off-b-window.png;
quit
```

The importer's version is the same without `await grid;` and `import open;`,
starting with `wait 2;`. M14, both apps (the `keep` and `pull` runs differ only
in whether the shell pulled the first card before touching the file):

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/photos-m14-lib-pull; import backup @Q/run/backup-m14-lib-pull;
import open; wait 3; import source /Volumes/GQACARD; wait 2; import run; wait 1; import alert;
await file @Q/run/go-m14-lib-pull 60; wait 5; import print; import alert; import alert Import Anyway; wait 1; await import 60; wait 4; import alert; import summary; import summary close; wait 4; import print;
quit
```

M15, importer, with `GQAOTHER` also connected (the middle line, unchecking a
photo and importing first, only in the second run; the third used a card named
`Field Camera Card Number Two` holding one file twice):

```
wait 2;
import videos on; import delete off; import backup off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/photos-m15b; import source /Volumes/GQACARD; wait 2; import print;
import toggle 0; import run; await import 60; wait 2; import print; import toggle 0; wait 1;
import eject on; import run; await import 60; wait 4; import print; import snapshot @Q/shots/m15b.png; import eject off;
quit
```

## For a person

Setup, once. The app runs on a throwaway library; start it only with these
commands, never by double-clicking.

```zsh
cd /Users/randy/Projects/Gus
Scripts/build-app.sh all
rm -rf ~/backup-qa
mkdir -p ~/backup-qa/dest ~/backup-qa/backup
swift run -c release photobench generate --output ~/backup-qa/card/DCIM --jpeg 30 --dng 2 --heic 0
cp -R build/Gus.app "build/Gus Importer.app" ~/backup-qa/
plutil -replace CFBundleIdentifier -string "$(plutil -extract CFBundleIdentifier raw build/Gus.app/Contents/Info.plist).backupqa97" ~/backup-qa/Gus.app/Contents/Info.plist
plutil -replace CFBundleIdentifier -string "$(plutil -extract CFBundleIdentifier raw "build/Gus Importer.app/Contents/Info.plist").backupqa97" "$HOME/backup-qa/Gus Importer.app/Contents/Info.plist"
codesign --force --deep --sign - ~/backup-qa/Gus.app
codesign --force --deep --sign - "$HOME/backup-qa/Gus Importer.app"
chmod 000 ~/backup-qa/card/DCIM/Shoot-001/IMG_00002.JPG
open -n ~/backup-qa/Gus.app --args --library-root ~/backup-qa/library
```

In the library app choose **File ▸ Import from Card or Folder…**, then **Choose
Folder…** and pick `~/backup-qa/card`. Set the destination to `~/backup-qa/dest`.
One photo is unreadable on purpose, so the summary has a list; dismiss the
"can't be read" notice if one comes up.

- **P1 (M1), Backup section.** Turn on **Also copy to a backup folder** with no
  folder chosen. Drag the options pane to its narrowest. Look for: the warning
  symbol and text, and the captions, wrap and are not cut off.
- **P2 (M2, M3), alert keys.** With no folder chosen press Import, then Return:
  the folder panel opens as a sheet after the alert is gone. Cancel it. Press
  Import again and Esc: the alert closes, nothing is copied. Then choose
  `~/backup-qa/backup` and press Import: the same-disk alert comes up. Look
  for: Cancel is at the bottom of a stack, or leading in a row, not between the
  other two (in the middle is a finding). Press Return: nothing happens. Click
  **Import Anyway** once: it imports, with no second question.
- **P3 (M6), summary keys.** On the summary from P2, press the arrow keys: the
  list of files not backed up takes them (with a short list it may only move the
  selection). Press Return: the summary closes and nothing starts. Open it with
  **File ▸ Show Import Summary** and press Esc: it closes the same way.
- **P4 (M9), File menu.** With the import window in front, in each app (the
  importer's open command is in P7): **Show
  Import Summary** is enabled after a backup import; the import item reads
  **Back Up N Photos** when everything is already in the library; **Stop
  Import** is enabled only while an import runs. To have time to see that, first
  run `mkfile -n 2g ~/backup-qa/card/DCIM/Shoot-001/BIG.MOV` and press the
  Rescan button.
- **P5 (M11), real card and disk.** A camera card and an external disk as the
  backup folder; unplug the disk during the import. Look for: the summary names
  the files not backed up and says not to erase; plug the disk back in and
  import again: it completes with no second copies. If one drive has two
  volumes, put destination and backup on them: the same-disk warning appears.
- **P6 (M12, optional), a real network share.** Choose a folder on an SMB share
  as the backup folder and import. Look for: it completes, and the files open
  from the share. Only WebDAV on this Mac was tried.
- **P7 (M15), narrowest window.** Make two disk images to stand for two cards,
  then open the importer:

  ```zsh
  hdiutil create -size 200m -fs FAT32 -volname QACARD ~/backup-qa/card.dmg
  hdiutil attach ~/backup-qa/card.dmg
  mkdir /Volumes/QACARD/DCIM
  cp ~/backup-qa/card/DCIM/Shoot-001/IMG_0001*.JPG /Volumes/QACARD/DCIM/
  hdiutil create -size 50m -fs FAT32 -volname QAOTHER ~/backup-qa/other.dmg
  hdiutil attach ~/backup-qa/other.dmg
  mkdir /Volumes/QAOTHER/DCIM
  open -n "$HOME/backup-qa/Gus Importer.app" --args --library-root ~/backup-qa/importer-library
  ```

  Choose `QACARD` as the source and `~/backup-qa/dest` as the destination, turn
  the backup off and Eject on, make the window as narrow as it goes, and import.
  Look for: the subtitle "Imported N files. “QACARD” was ejected." is not cut
  off.

## Not filed

- Network folder: the "already in the backup folder" check and the read-back go through the Mac's network file system, which can answer from its own cache; over WebDAV, files removed on the server were still counted moments later (s11) and copied again after 150 s and 240 s (i10). It takes the server losing files just after the Mac has seen them, and SMB was not tried.
- Library app, card setting off, first card pulled and a card of another name inserted: the window stays on the first card with "… Backup complete". The line and the window both still name that card, as design §10 has it (until the selection or source changes).
- Importer, first card pulled while the same-disk question is up: the window moves to the new card behind the alert, and Import Anyway then does nothing without saying so. This is what M14 asks (nothing copied, no further alert).
- A Stop before the first file is finished leaves an empty project; `develop` does the same.
- RAW goldens are skipped on macOS 27.3 (made on 27.2.1), and `RAWEdgeSmearTests` needs real raws on a new macOS: not this branch.

## Follow-up
