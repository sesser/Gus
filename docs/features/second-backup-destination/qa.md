# Checked backup copy on card import: QA

Owner: qa-tester. Date: 2026-12-28. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/second-backup-destination` at 39776905 (merge base with
`develop`: 30cdc9a0), on a MacBook Pro (Mac16,8, M4 Pro), macOS 27.3 (26C62),
SDK 27.3, Swift 6.4.4. This is the second run; the first, at 6d3c0157, is this
file at commit 1d658e0a.

## Verdict

**Passes.** AC1 to AC15 pass, each by a test, and in the app by script wherever
the script can reach it. Q1 is fixed and there is no new finding. Seven checks
are left for a person (P1 to P7): P5 and P6 need real hardware, and P6 is
optional.

No copy of either app is left running, every disk image the run attached is
detached, and the owner's library has no file newer than the start of the run.

## Builds and test runs

| Run | Result |
|---|---|
| `swift test` | Exit 0. 2421 tests in 290 suites pass with 1 known issue (#346), and 220 tests in 26 suites pass. `anHDRClipAfterAnEmptyEditExports` passed (85 s) |
| `swift test --filter 'BackupImportTests\|BackupFolderCheckTests\|BackupSummaryTests\|BackupImportModelTests\|UnlistedFilesTests\|SourceThumbnailTests\|InAppHelpTests\|LocalizationTests\|BrandingTests'` | Exit 0 (92 tests in 7 suites, 48 in 3) |
| `Scripts/build-app.sh all` | Exit 0, both bundles |
| `Scripts/test-app.sh --bundle build/Gus.app` | 10 passed, 0 failed |

## Acceptance criteria

Test names are in `BackupImportTests` (Import), `BackupFolderCheckTests`
(Folder), `BackupSummaryTests` (Summary), `BackupImportModelTests` (Model) and
`UnlistedFilesTests` (Unlisted). The tests cited were read: each asserts the
behavior. Code review's sixth and seventh passes show by mutation that the new
ones fail without their fixes; I did not mutate again. Script names are under
**Scripts**.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 same path, same bytes, a different file left alone | Test, Script | Import `everyFileIsInBothFoldersUnderOnePath`, `anotherFileInTheBackupFolderIsNeverReplaced`. s2 (library), i1 (importer): all 6 files equal in source, destination and backup. i3: a different `S1.JPG` already in the backup is unchanged (same hash) and both copies took `S1-1.JPG` | Pass |
| AC2 each unusable folder refused, nothing copied | Test, Script | Folder `eachUnusableFolderIsRefusedWithItsReason`, `aFolderHoldingLibraryPhotosIsRefused`, `foldersAreComparedByWhereTheyAre`, `aFolderThroughTwoMountsIsFoundByTheProbe`; Model `anUnusableFolderStopsTheImportWithItsReason`. s1b, s1c: all ten cases, each with its reason, 0 files written | Pass |
| AC3 same disk warns, import can run | Test, Script | Model `aSharedDiskIsAskedAboutEachTimeAndCanGoAhead`; Folder `aBackupOnADiskOfItsOwnHasNoWarning`, `theStartupDisksDriveIsKnown`. l-link, l-r17bk: the alert (disk of the source, disk of the destination) and Import Anyway | Pass |
| AC4 a differing copy is reported, original kept, primary copy in place | Test, Script | Import `aBackupThatDiffersIsReportedAndItsOriginalKept`, `aFileThatFailsAtTheDestinationIsStillBackedUp`, `aLinkToTheSameContentIsNotABackup`; Model `onlyOriginalsWithBothCopiesAreDeleted`. Differing bytes can't be made from outside the app, so that case is by test. l-link: a backup file that is a link is reported and its original kept. ac5: with one unreadable original, only the file with both copies is deleted | Pass |
| AC5 counts of backed up, failed and not picked | Test, Script | Summary `aFailureAndPhotosLeftOut`; Model `theSummaryCountsAndNames`, `aRunThatCoversNothingSaysSo`. ac5, i3, s5b | Pass |
| AC6 Stop during a pair | Test, Script | Import `aStopInAPairFinishesBothCopiesOfBoth`. s6b (library), i6 (importer), Stop during a 900 MB + 900 MB pair: both files in both folders, no partial file | Pass |
| AC7 run again after Stop or a lost disk | Test, Script | Import `aBackupFolderThatGoesAwayIsCompletedNextTime`, `aBackupDiskForcedOff`; Model `aStoppedImportIsCompletedByTheNext`. s6b, s8 (library), i6 (importer), backup image forced off mid-import: every file complete in both folders, one copy each | Pass |
| AC8 no library photo points into the backup | Test, Script | Import `everyFileIsInBothFoldersUnderOnePath`. s2, s6b, s8 catalogs queried: no path under a backup folder | Pass |
| AC9 choice and folder remembered | Test, Script | Model `theChoiceAndTheFolderAreRememberedAndOffAtFirst`. s3 after s2: relaunch shows the backup on with its folder | Pass |
| AC10 no app sidecar in the backup | Test | Import `noSidecarsGoToTheBackupFolder`. No `.xmp` in any backup folder of this run; the run with a metadata preset was the first run's i1, and no sidecar code has changed since | Pass |
| AC11 all in the library, empty backup | Test, Script | Import `libraryPhotosAreBackedUpWhereTheLibraryKeepsThem`; Model `aCardThatIsAllInTheLibraryCanBeBackedUp`. s3: 6 files copied and checked, same project and library count | Pass |
| AC12 one under the destination, one elsewhere | Test, Script | Import `aLibraryPhotoStoredElsewhereIsCountedAndNotCopied`; Model `photosStoredElsewhereAreSaidNotToBeCovered`. s5d | Pass |
| AC13 second-copy line, with `{seq}` and not with the default templates | Test, Script | Model `aSecondCopyInTheBackupFolderIsWarnedAbout` (with and without the sequence); Summary `theLibraryAppWarnsOfASecondCopyOnlyWhenOneCanCome`. l-r17 shows it; l-r17def (default templates) does not; l-r17bk (the backup copy fails, the destination copy arrives) does not; i-r17 has the importer's own line | Pass |
| AC14 `.mp4` or `.mts` outside `DCIM`: warning, never complete, not copied, still on the card | Test, Script | Model `photosTheImportDoesNotListAreWarnedAbout`; Summary `photosTheImportDoesNotListAreAWarning`; Unlisted `aCardsPhotosAndVideosOutsideDCIM`, `videosInAPackage`. l-mp4, l-mts, i-mp4, i-mts: warning line, triangle, no "Backup complete", no "Every photo and video…", Activity warning; the file is not in the backup; the card's paths, sizes, dates and hashes are unchanged (the importer runs delete the three listed originals and nothing else) | Pass |
| AC15 only settings, support and hidden files: no warning | Test, Script | Model `theSummarySpeaksOnlyOfWhatTheImportReads`; Unlisted `supportFilesAndHiddenFilesDoNotCount`. l-sup, i-sup: checkmark, the sentence about other folders and formats, nothing about erasing the card | Pass |

## What landed since the first run

| Item | How | Evidence | Result |
|---|---|---|---|
| Q1, C12: a stopped or failed import shows what was copied | Test, Script | Model `theLibraryShowsWhatAnUnfinishedImportCopied` (with and without a backup, Stop and failure), `aStopInTheFirstPhotoSelectsNoProject`, `aStopDuringTheLastPhotoShowsTheImport`, `aStoppedServerImportUpdatesTheLibrary`. s13 rerun and l-stop-nobk, l-stop-bk, l-fail-nobk, l-fail-bk: the project is selected, its photos listed and drawn as online. l-stop-first: with nothing copied, All Photos stays selected | Pass |
| A backup file counts only if it is a regular file | Test, Script | Import `aLinkToTheSameContentIsNotABackup` (library and copies only). l-link: "1 file is not backed up", its original kept, the link and its target untouched | Pass |
| R18: what else the look covers | Test, Script | Unlisted `otherFormatsCountAnywhere`, `aPhotosLibraryIsNotLookedInto`, `whatTheImportListsDoesNotCount`, `linksAndFoldersDoNotCount`, `foldersThatCannotBeOpened`; Model `theLookThroughTheCardDoesNotHoldUpTheCopy`, `theLookBelongsToTheScannedSource`. l-src-pef and l-src-hif warn; l-src-photoslib and l-src-clip do not, and say nothing of the Photos library; l-late (backup turned on after the scan) warns; i-swap: the warning follows the source from card to card and back | Pass |
| C11: Stop ends the wait; 60 s without one | Test, Script | Model `aStopEndsTheWaitForTheLook` (both apps), `theWaitForTheLookHasALimit`, `aLookThatFailedOrAStopIsSaid`. l-tree-stop: Stop ended the wait at once; no deletion question, no eject, nothing deleted, "can't be read" line. l-tree-wait: the wait ended 61 s after the last copy with that line, then asked about deletion. i-tree-quit: Stop and Quit during the wait quit at once. pull1, pull2: the card forced off during the wait gives the same line, never "Backup complete" | Pass |
| F11: the Activity row when part of the source can't be read | Test, Script | l-card-locked, l-tree-wait: warning row, no "Backup complete" | Pass |
| F12: the guide sentence in both books | Script | "The import never looks inside a Photos library" is in `backing-up-during-an-import.html` of both bundles; the sentence itself is tested by `InAppHelpTests` `photosLibraryIsPassedOver` | Pass |
| F13: the status line while waiting | Script | "Looking for other photos and videos…" in the toolbar of both apps at the default width, complete (`tree-status.png`, `itree-status.png`), and in the library app's Activity row (`tree-activity.png`). Narrowest width: see **Not filed** | Pass |

## Design manual checks

M1 to M12, M14 and M15 are the first run's (design §11); M13, M16 and M17 are
the later passes' (`review.md`).

| M | Scripted result | Left for a person |
|---|---|---|
| M1 Backup section | First run: at 320 pt nothing is cut off | P1 |
| M2 refusal alert keys | Choose Folder… has Return, Cancel has Esc (s1b, again) | P2 |
| M3 same-disk alert | Return is on no button, Cancel has Esc (l-link, again) | P2 |
| M4 deletion question | Keep Them has Esc, Delete has no key (i3). Pass | None |
| M5 summary | Symbols and wrapping correct in every snapshot of this run, with the two new lines too. The tallest sheet (l-tall) is 480 by 596 pt. Pass | None |
| M6 summary keys | Not scriptable | P3 |
| M7 during an import | First run, not rerun. Pass | None |
| M8 all already in the library | First run; s3 and s5d again. Pass | None |
| M9 File menu | Without a key window the items report disabled | P4 |
| M10 card swapped | First run; i-swap again for the look. Pass | None |
| M11 real card and disk | A disk image forced off (s8, i6). Pass as far as images go | P5 |
| M12 network folder | First run, over WebDAV; not rerun. Pass | P6 (optional) |
| M13 card with unread files | l-mp4 and l-sup cover both outcomes on card images | P5: a real card shows no false warning |
| M14 second card with the question up | First run, not rerun. Pass | None |
| M15 ejected line | First run at the default width | P7: narrowest width |
| M16 summary with the unlisted line | l-m16: triangle, left-out line, unlisted line, card sentence in that order; "Imported 2 files · 1 other not backed up" | P3: by eye |
| M17 second-copy line | l-r17, l-tall, p-check: directly under "Don't erase…", wrapped in full | P3: by eye |

## Findings

None new. Q1 from the first run is fixed (see **Follow-up**).

## Scripts

`@Q` is the QA scratch folder. Each run is a copy of the built bundle with its
own bundle identifier, started from a shell (never `open`), joined to one line:

```
<copy>/Contents/MacOS/<executable> -ApplePersistenceIgnoreState YES --library-root @Q/run/<library> --debug-script "<script>"
```

Cards are FAT32 disk images: `GQACARD` (6 files in 5 shots, plus an unread PEF
and an `.mp4` under `PRIVATE`), `GQAMP4`, `GQAMTS` (3 JPEGs under `DCIM` and one
video under `PRIVATE`), `GQASUP` (3 JPEGs; settings, index, `LRV`, `THM`, `WAV`
and `._` files; hidden files and a hidden folder holding videos and a JPEG) and
`GQATREE` (3 JPEGs under `DCIM` and 200,000 small files with 200,000 `._` files,
so that the look outlasts the copy). `@Q/run/big` holds two 900 MB files (a
pair), a tiny JPEG and a 1.5 GB video. `@Q/run/stale` holds a JPEG and a 1.5 GB
video.

The library-app runs that stop or fail an import copy to `/Volumes/GQADEST`, a
FAT32 image new to the library.

### Refusals, first and second runs (AC1, AC2, AC8 to AC12)

s1b, after removing the remembered backup folder (it starts with two photos
imported into `earlier`):

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import backup off; import dest @Q/run/A1b/earlier; import open; wait 3; import source @Q/run/A1b/seed; wait 2; import run; wait 2; print library; print projects;
import source @Q/mnt/card; wait 2; import dest @Q/run/A1b/photos; import backup off;
import backup on; wait 1; import print; import run; wait 1; import alert; import alert Cancel;
import backup @Q/run/A/nowhere; import run; wait 1; import alert; import alert Cancel;
import backup @Q/run/A/locked; import run; wait 1; import alert; import alert Cancel;
import backup @Q/mnt/card; import run; wait 1; import alert; import alert Cancel;
import backup @Q/mnt/card/DCIM; import run; wait 1; import alert; import alert Cancel;
import backup @Q/mnt; import run; wait 1; import alert; import alert Cancel;
import backup @Q/run/A1b/photos; import run; wait 1; import alert; import alert Cancel;
import backup @Q/run/A1b/photos/sub; import run; wait 1; import alert; import alert Cancel;
import dest @Q/run/A1b/photos/sub; import backup @Q/run/A1b/photos; import run; wait 1; import alert; import alert Cancel;
import dest @Q/run/A1b/photos; import backup @Q/run/A1b/earlier; import run; wait 1; import alert; import alert Cancel;
print library; print projects;
quit
```

Every refusal came up as an alert with its reason and the buttons Choose Folder…
(Return) and Cancel (Esc); 0 files in the destination and in `backup-internal`.
s1c adds the folder inside the destination:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import open; wait 2; import source @Q/mnt/card; wait 2; import dest @Q/run/A1c/photos;
import backup @Q/run/A1c/photos/sub; import run; wait 1; import alert; import alert Cancel;
quit
```

s2 (library app, backup on its own disk image), then s3 after a relaunch with
the backup folder moved aside and a new empty one in its place:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import open; wait 2; import source @Q/mnt/card; import dest @Q/run/A2/photos; import backup @Q/mnt/backup/s2; import print;
import run; import alert; import summary; import snapshot @Q/shots/sum-s2.png; import summary close; wait 3; import print; print library; print projects; print messages;
quit
```

```
await grid;
import open; wait 3; import source @Q/mnt/card; import print; print projects; print library;
import delete on; import run; import alert; import summary; import snapshot @Q/shots/sum-s3.png; import summary close; wait 3; import print; import delete off;
print projects; print library;
quit
```

s2: "All 6 files in this import are backed up", the unlisted warning (the PEF
and the `.mp4` are really there), all hashes equal, the card unchanged. s3:
"5 photos already in the library are backed up too", 6 files copied, "Backed up
6 files", the same project and 5 library photos, "No originals were deleted".

s5d (s5b is the same with `import toggle 1` and no second `toggle`, giving "1
file was left out"):

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import backup off; import dest @Q/run/A5d/photos; import open; wait 3; import source @Q/run/mixed; import toggle 0; import print; import run; wait 3;
import dest @Q/run/A5d/other; import print; import toggle 0; import print; import run; wait 3; print library;
import dest @Q/run/A5d/photos; import backup @Q/mnt/backup/s5d; wait 2; import print; print projects;
import run; import alert; import summary; import snapshot @Q/shots/sum-s5d.png; import summary close; wait 3; import print; print projects; print messages;
quit
```

"1 file on “mixed” is in the library outside the destination folder, so it is
not backed up", "Backed up 1 file · 1 other not backed up".

i1 and i3 (importer):

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/I1/photos; import source @Q/mnt/card; import backup @Q/mnt/backup/i1; import print;
import run; import alert; import summary; import snapshot @Q/shots/sum-i1.png; import summary close; wait 3; import print;
quit
```

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/I3/photos; import backup @Q/mnt/backup/i3; import source @Q/run/I/shoot; import videos off; import toggle 2; import print;
import delete on;
import run; import alert; import alert Keep Them; wait 2;
import summary; import snapshot @Q/shots/sum-i3.png; import summary close; wait 2; import print;
import summary show; import summary; import summary close; wait 1;
import videos on; wait 1; import print;
import run; import alert; import alert Delete; wait 3; import summary; import summary close; wait 2; import print;
import delete off;
quit
```

i3: "Delete 3 files from shoot?" with Keep Them (Esc) and Delete (no key); the
left-out line with the hidden video; Show Import Summary reopens it; after
Delete only the left-out original remains; the different `S1.JPG` in the backup
is unchanged.

ac5 (importer, `IMG_00002.JPG` with mode 000, one photo unchecked):

```
wait 2;
import videos on; import delete on; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/ac5-photos; import backup @Q/mnt/backup/ac5; import source @Q/run/ac5; wait 2; import alert OK; wait 1; import print; import toggle 0; import print;
import run; import alert; import alert Delete; wait 3; import summary; import snapshot @Q/shots/sum-ac5.png; import summary close; wait 2; import print;
import delete off;
quit
```

"1 file is not backed up", "1 file … was left out", "1 original was deleted", "1
original was kept", the file named in both sections.

### Stop, a lost disk, run again (AC6, AC7)

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/s6b-photos; import backup @Q/mnt/big/s6b; import open; wait 3; import source @Q/run/big; wait 2; import print;
import start; wait 0.5; print activity; stop; wait 0.3; print activity; await import 120; wait 3;
import summary; import snapshot @Q/shots/sum-s6b.png; import summary close; wait 3; import print; print projects; print library; print items;
import run; await import 180; wait 3; import summary; import summary close; wait 3; import print; print library; print items;
quit
```

"You stopped the import.", `ZVIDEO.MOV` not reached, the pair complete in both
folders; the second run: "All 4 files in this import are backed up", 1 copied, 3
already there, "Backup complete".

s8 and i6: a shell ran `hdiutil detach -force` on the backup image once the pair
was in it, attached it again, then made the `go` file.

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/s8-photos; import backup @Q/mnt/big/s8; import open; wait 3; import source @Q/run/big; wait 2; import print;
import start; await import 180; wait 3;
import summary; import snapshot @Q/shots/sum-s8.png; import summary close; wait 2; import print; print library;
await file @Q/run/go-s8 90;
import run; await import 180; wait 3; import summary; import summary close; wait 2; import print; print library;
quit
```

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/i6-photos; import backup @Q/mnt/big/i6; import source @Q/run/big; wait 2; import print;
import start; wait 0.5; import stop; await import 120; wait 2;
import summary; import snapshot @Q/shots/sum-i5.png; import summary close; wait 2;
await file @Q/run/go-i6a 90;
import start; await import 180; wait 3;
import summary; import snapshot @Q/shots/sum-i6.png; import summary close; wait 2; import print;
await file @Q/run/go-i6 90;
import run; await import 180; wait 3; import summary; import summary close; wait 2; import print;
quit
```

"The backup folder became unavailable.", 1 file not backed up; the second run
copied it. Every file equal in source, destination and backup; no `.partial`.

### The look through the source (AC14, AC15)

l-mp4; l-mts and l-sup are the same with their own card, folders and names:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/l-mp4-photos; import backup @Q/mnt/backup/l-mp4; import open; wait 3; import source @Q/mnt/mp4; wait 3; import print;
import run; import alert;
import summary; import snapshot @Q/shots/sum-l-mp4.png;
import summary close; wait 3; import print; print messages;
activity open; wait 1; activity snapshot @Q/shots/act-l-mp4.png; activity close;
quit
```

i-mp4; i-mts and i-sup likewise:

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import delete on;
import dest @Q/run/i-mp4-photos; import source @Q/mnt/mp4; import backup @Q/mnt/backup/i-mp4; wait 2; import print;
import run; import alert; import alert Delete; wait 3;
import summary; import snapshot @Q/shots/sum-i-mp4.png;
import summary close; wait 3; import print;
quit
```

l-src-pef; l-src-hif, l-src-photoslib, l-src-clip and l-card-locked are the same
with their own source folder. The folders hold two JPEGs and: `X.PEF`;
`more/Y.HIF`; an `.AVI` inside `Photos Library.photoslibrary`; `clip.mp4`,
`notes.txt` and `.hidden.pef`; and, for `card-locked`, `DCIM` with a
`PRIVATE/LOCKED` folder of mode 000.

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/p-l-src-pef; import backup @Q/mnt/backup/src-pef; import open; wait 3; import source @Q/run/src-pef; wait 3; import alert OK; wait 1; import print;
import run; import alert;
import summary; import snapshot @Q/shots/sum-src-pef.png; import summary close; wait 3; import alert OK; import print; print messages;
quit
```

l-late, the backup turned on after the source was scanned:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import backup off; import dest @Q/run/p-late; import open; wait 3; import source @Q/mnt/mp4; wait 3; import backup @Q/mnt/backup/late; wait 2; import print;
import run; import summary; import summary close; wait 3; import print;
import run; import summary; import snapshot @Q/shots/sum-late-second.png; import summary close; wait 2;
quit
```

i-swap, one window, three sources:

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/p-swap-a; import source @Q/mnt/mp4; import backup @Q/mnt/big/swap; wait 2;
import run; import alert; import summary; import summary close; wait 2;
import dest @Q/run/p-swap-b; import source @Q/mnt/sup; wait 3; import run; import alert; import summary; import summary close; wait 2;
import dest @Q/run/p-swap-c; import source @Q/mnt/mp4; wait 3; import run; import alert; import summary; import summary close; wait 2;
quit
```

Triangle and the unlisted line, then a checkmark without it, then the triangle
and line again.

l-m16:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/l-m16-photos; import backup @Q/mnt/backup/m16; import open; wait 3; import source @Q/mnt/mp4; wait 3; import toggle 1; import print;
import run; import alert; import summary; import snapshot @Q/shots/sum-m16.png; import summary close; wait 3; import print; print messages;
quit
```

### The second-copy line (AC13)

l-r17 with `p-r17/locked` at mode 555; a shell restored 755 after the first
summary and made the `go` file:

```
await grid;
import videos on; import delete off; import eject off; import template folder locked; import template file {seq:3};
import dest @Q/run/p-r17; import backup @Q/mnt/backup/r17; import open; wait 3; import source @Q/mnt/sup; wait 3; import print;
import run; import alert;
import summary; import snapshot @Q/shots/sum-r17.png;
import summary close; wait 3; import alert; import alert OK; import print; print messages;
await file @Q/run/go-r17 90;
import run; import alert; import summary; import snapshot @Q/shots/sum-r17-second.png; import summary close; wait 3; import print;
import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import template file {name}; quit
```

First run: "3 files were not copied to the destination", "Don't erase…", "Your
templates can name files differently next time, so the backup folder may get a
second copy of some files." Second run: "3 files were already in the backup
folder", checkmark, no such line.

l-r17def (default templates, the date folder read-only): no such line. l-r17bk
(the backup subfolder read-only): "3 files are not backed up", no such line.
i-r17: the importer's "…which makes second copies…" line.

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/p-r17def; import backup @Q/mnt/backup/r17def; import open; wait 3; import source @Q/mnt/sup; wait 3; import print;
import run; import alert;
import summary; import snapshot @Q/shots/sum-r17def.png;
import summary close; wait 3; import alert; import alert OK; import print; print messages;
await file @Q/run/go-r17def 90;
import run; import alert; import summary; import snapshot @Q/shots/sum-r17def-second.png; import summary close; wait 3; import print;
quit
```

```
await grid;
import videos on; import delete off; import eject off; import template folder locked; import template file {seq:3};
import dest @Q/run/p-r17bk; import backup @Q/run/bk-r17bk; import open; wait 3; import source @Q/mnt/sup; wait 3; import print;
import run; wait 1; import alert; import alert Import Anyway; wait 1; await import 60; wait 3;
import summary; import snapshot @Q/shots/sum-r17bk.png; import summary close; wait 2;
import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import template file {name}; quit
```

```
wait 2;
import videos on; import delete off; import eject off; import template folder locked; import template file {seq:3};
import dest @Q/run/p-ir17; import source @Q/mnt/sup; import backup @Q/mnt/backup/ir17; wait 2; import print;
import run; import alert;
import summary; import snapshot @Q/shots/sum-ir17.png; import summary close; wait 3; import alert; import alert OK;
import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import template file {name}; quit
```

l-tall, every line at once (p-check is the same shape on the files of P3, and
gave both new lines in one sheet):

```
await grid;
import videos on; import delete on; import eject on; import template folder locked; import template file {seq:3};
import dest @Q/run/p-tall; import backup @Q/run/bk-tall; import open; wait 3; import source @Q/mnt/mp4; wait 3; import toggle 1; import print;
import run; wait 1; import alert Import Anyway; wait 1; await import 60; wait 3; import alert;
import summary; import snapshot @Q/shots/sum-tall.png; import summary close; wait 3; import alert; import alert OK; import print;
import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
quit
```

A regular file only (AC4). `bk-link` holds a symbolic link to identical content
at the path `L1.JPG` would take:

```
await grid;
import videos on; import delete on; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd};
import dest @Q/run/p-link; import backup @Q/run/bk-link; import open; wait 3; import source @Q/run/src-link; wait 3; import print;
import run; wait 1; import alert; import alert Import Anyway; wait 1; await import 60; wait 3; import alert; import alert Delete; wait 3;
import summary; import snapshot @Q/shots/sum-link.png; import summary close; wait 3; import print;
quit
```

"1 file is not backed up", "The copy failed: The file couldn’t be saved because
a file with the same name already exists."; `L1` kept, `L2` deleted.

### After a Stop or a failure (Q1, C12)

s13, the first run's script, then a relaunch (`await grid; print projects;
print library; print items; quit`). A shell made `go-s13` once the video was
being written:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import backup off;
import dest @Q/run/s13-photos; import open; wait 3; import source @Q/run/stale; wait 3;
import start; await file @Q/run/go-s13 60; import stop; await import 120; wait 8; import alert; import alert OK; wait 2; print projects; print library; print items; snapshot @Q/shots/s13.png;
quit
```

Now `projects [2023-11-14=1]`, `library = 1`, `items B0001` right after the Stop,
with the photo drawn in the grid; the same after the relaunch.

l-stop-nobk; l-stop-bk adds `import backup @Q/mnt/backup/stop-bk2`;
l-fail-nobk and l-fail-bk use `failwrites all` instead of `import stop`:

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import backup off;
import dest /Volumes/GQADEST/stop-nobk; import open; wait 3; import source @Q/run/stale; wait 3; import backup off;
print projects; print library;
import start; await file @Q/run/go-stop-nobk 90; import stop; await import 120; wait 8;
import alert; import alert OK; wait 2; import summary; import summary close; wait 2;
print projects; print library; print title; print items; print messages; snapshot @Q/shots/stop-nobk.png;
quit
```

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import backup off;
import dest /Volumes/GQADEST/fail-bk; import open; wait 3; import source @Q/run/stale; wait 3; import backup @Q/mnt/backup/fail-bk2;
import start; await file @Q/run/go-fail-bk 90; failwrites all; await import 180; wait 8; failwrites off;
import alert; import alert OK; wait 2; import summary; import summary close; wait 2;
print projects; print library; print title; print items; print messages; snapshot @Q/shots/fail-bk.png;
quit
```

l-stop-first (only the video in the source):

```
await grid;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import backup off;
import dest /Volumes/GQADEST/first; import open; wait 3; import source @Q/run/bigonly; wait 3;
import start; await file @Q/run/go-stop-first 90; import stop; await import 120; wait 5;
import alert; import alert OK; wait 2; print projects; print library; print title;
quit
```

### The wait for the look (C11, F11, F13)

```
await grid;
import videos on; import delete on; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/p-tree-wait; import backup @Q/mnt/backup/tree-wait; import open; wait 1; import source @Q/mnt/tree; import print;
import start; await file @Q/run/go-tree-wait 60; print activity; import snapshot @Q/shots/tree-status.png; activity open; wait 1; print activity; activity snapshot @Q/shots/tree-activity.png; activity close;
await import 400; wait 1; import snapshot @Q/shots/tree-after.png; import alert; import alert Keep Them; wait 3;
import summary; import snapshot @Q/shots/sum-tree-wait.png; import summary close; wait 3; import print; print messages;
import delete off;
quit
```

Status line shown; 61 s from the last copy to the end of the wait; then the
deletion question (answered Keep Them); "Some of “GQATREE” can’t be read.
Nothing there is backed up.", triangle, warning row.

```
await grid;
import videos on; import delete on; import eject on; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/p-tree-stop; import backup @Q/mnt/backup/tree-stop; import open; wait 1; import source @Q/mnt/tree; import print;
import start; await file @Q/run/go-tree-stop 60; print activity; import snapshot @Q/shots/tree-narrow.png; import stop; import snapshot @Q/shots/tree-stopped.png; print activity; import alert; import summary; import snapshot @Q/shots/sum-tree-stop.png; import print; print projects; print library; print title; print messages;
import summary close; import delete off; import eject off;
quit
```

The Stop returned in about a second: no question, the card still mounted and
unchanged, "You stopped the import.", the "can't be read" line, "No originals
were deleted.", the project selected with 3 photos.

```
wait 2;
import videos on; import delete on; import eject on; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/p-tree-quit; import backup off; import source @Q/mnt/tree; import backup @Q/mnt/backup/tree-quit;
import start; await file @Q/run/go-tree-quit 60; import snapshot @Q/shots/itree-status.png; import terminate; import alert; import alert Stop and Quit; wait 20; import print;
quit
```

"Stop Importing from “GQATREE”?", "Files copied and checked so far: 3 of 3. The
rest stay on “GQATREE”.", [Keep Importing, Stop and Quit]; the app quit with the
look still running; nothing deleted.

l-tree-warm3, a look that finishes in time, with eject on:

```
await grid;
import videos on; import delete off; import eject on; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/p-tree-warm3; import backup @Q/mnt/backup/tree-warm3; import open; wait 1; import source @Q/mnt/tree; wait 100; import print;
import start; wait 1; snapshot @Q/shots/t0.png; await import 200; snapshot @Q/shots/t1.png; wait 90; snapshot @Q/shots/t2.png;
import open; wait 2; import summary; import snapshot @Q/shots/sum-tree-warm3.png; import print; print messages; import summary close;
import eject off;
quit
```

Checkmark, "Every photo and video…", "“GQATREE” was ejected.", "Backup complete".

pull1 (pull2 is the same): a shell forced `GQATREE` off 2 s (20 s) after the
three copies, during the wait:

```
wait 2;
import videos on; import delete off; import eject off; import template folder {capture:yyyy}/{capture:yyyy-MM-dd}; import template file {name};
import dest @Q/run/p-pull1; import source @Q/mnt/tree; import backup @Q/mnt/backup/pull1;
import start; await file @Q/run/go-pull1 90; import print; await import 120; wait 8;
import summary; import snapshot @Q/shots/sum-pull1.png; import print;
quit
```

"Some of “GQATREE” can’t be read", triangle, no "Backup complete".

## For a person

Setup, once. The app runs on a throwaway library; start it only with these
commands, never by double-clicking.

```zsh
cd /Users/randy/Projects/Gus
Scripts/build-app.sh all
chmod -R u+rwX ~/backup-qa 2>/dev/null
rm -rf ~/backup-qa
mkdir -p ~/backup-qa/dest/locked ~/backup-qa/backup
swift run -c release photobench generate --output ~/backup-qa/card/DCIM --jpeg 30 --dng 2 --heic 0
mkdir -p ~/backup-qa/card/PRIVATE/M4ROOT/CLIP
echo x > ~/backup-qa/card/PRIVATE/M4ROOT/CLIP/C0001.MP4
chmod 555 ~/backup-qa/dest/locked
cp -R build/Gus.app "build/Gus Importer.app" ~/backup-qa/
plutil -replace CFBundleIdentifier -string "$(plutil -extract CFBundleIdentifier raw build/Gus.app/Contents/Info.plist).backupqa97" ~/backup-qa/Gus.app/Contents/Info.plist
plutil -replace CFBundleIdentifier -string "$(plutil -extract CFBundleIdentifier raw "build/Gus Importer.app/Contents/Info.plist").backupqa97" "$HOME/backup-qa/Gus Importer.app/Contents/Info.plist"
codesign --force --deep --sign - ~/backup-qa/Gus.app
codesign --force --deep --sign - "$HOME/backup-qa/Gus Importer.app"
open -n ~/backup-qa/Gus.app --args --library-root ~/backup-qa/library
```

In the library app choose **File ▸ Import from Card or Folder…**, then **Choose
Folder…** and pick `~/backup-qa/card`. Set the destination to `~/backup-qa/dest`.
Under **Subfolders** replace the text with the word `locked`. Under **File
names** clear the field and choose **Insert ▸ Sequence Number**. Uncheck one
photo. Leave deleting originals and Eject off. Do P1 to P4 in this order: after
P2 the photos are in the library.

- **P1 (M1), Backup section.** Turn on **Also copy to a backup folder** with no
  folder chosen. Drag the options pane to its narrowest. Look for: the warning
  symbol and text, and the captions, wrap and are not cut off.
- **P2 (M2, M3), alert keys.** Press Import, then Return: the folder panel opens
  as a sheet after the alert is gone. Cancel it. Press Import again, then Esc:
  the alert closes and nothing is copied. Choose `~/backup-qa/backup` and press
  Import: the same-disk alert comes up. Look for: Cancel is at the bottom of a
  stack, or leading in a row, not between the other two. Press Return: nothing
  happens. Click **Import Anyway**: it imports, with no second question.
- **P3 (M16, M17, M6), the summary.** Every copy to the destination fails on
  purpose, so the sheet says "31 files were not copied to the destination".
  Look for, each a separate paragraph wrapped in full, in this order: "Don't
  erase…", "Your templates can name files differently next time, so the backup
  folder may get a second copy of some files.", the line about the same disk as
  "card", "1 file on “card” was left out…", "“card” also holds photos or videos
  that the import doesn't list. They are not backed up.", the other same-disk
  line, and the sentence about files outside `DCIM`. The sheet fits your screen.
  Then press the arrow keys (the file list takes them) and Return (the sheet
  closes and nothing starts). Open it with **File ▸ Show Import Summary** and
  press Esc: it closes.
- **P4 (M9), File menu.** With the import window in front, in each app (the
  importer's open command is in P7): **Show Import Summary** is enabled after a
  backup import; in the library app replace `locked` under Subfolders with `ok`
  and import once: the import item then reads **Back Up N Photos**; **Stop
  Import** is enabled only while an import runs. To have time to see that, first run `mkfile -n 2g
  ~/backup-qa/card/DCIM/Shoot-001/BIG.MOV` and press the Rescan button.
- **P5 (M13, M11), real card and disk.** A card straight from a camera holding
  only photos, and an external disk as the backup folder, deleting originals
  off, default names. Import. Look for: a checkmark, "Every photo and video the
  import can read in the DCIM folder of … is backed up", no line saying the card
  "also holds" anything and none saying part of it can't be read. A warning on
  such a card is a finding: note the card's folders and file types. Then import
  a second, fuller card (or the same one into empty folders) and unplug the disk
  midway: the summary names the files not backed up and says not to erase; plug
  it back in and import again: it completes with no second copies. If one drive
  has two volumes, put destination and backup on them: the same-disk warning
  appears.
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

- Narrowest import window: the snapshot shows neither the status item nor the Stop button while the import waits for the look (`tree-narrow.png`). It may be toolbar overflow or glass the snapshot can't draw. Where the items sit predates this branch; File ▸ Stop Import and, in the library app, Activity remain.
- Ejecting `GQATREE` after the look had read its 400,000 entries took about 26 s, and 0.7 s when unread; `diskutil eject` alone does the same. Until it ends the window looks idle and the summary waits, as ejecting after an import does on `develop`. No camera card is like it.
- Quit during the wait asks with "3 of 3 … The rest stay on “GQATREE”", when nothing is left to copy. Both choices do what they say.
- A library-app destination on a volume mounted under `/private/tmp` fails with "file name is invalid" (`VolumeResolver`, not changed by this branch). Only a scratch setup mounts there.
- Network folder: the "already in the backup folder" check and the read-back go through the Mac's network file system, which can answer from its own cache; over WebDAV, files removed on the server were still counted moments later and copied again after 150 s (first run, s11 and i10). It takes the server losing files just after the Mac has seen them, and SMB was not tried.
- Library app, card setting off, first card pulled and a card of another name inserted: the window stays on the first card with "… Backup complete". The line and the window both still name that card, as design §10 has it (first run).
- Importer, first card pulled while the same-disk question is up: the window moves to the new card behind the alert, and Import Anyway then does nothing without saying so. This is what M14 asks (first run).
- A Stop before the first file is finished leaves an empty project; `develop` does the same.
- RAW goldens were skipped on macOS 27.3 in the first run (made on 27.2.1), and `RAWEdgeSmearTests` needs real raws on a new macOS: not this branch.
- `review.md` proposes a Bug for `.HIF` stills not being listed; it is the designer's proposal, for the owner to pick. R18 does warn about them (l-src-hif).

## Follow-up

Rerun at 39776905, 2026-12-28.

- **Q1: Fixed.** s13, and the Stop and failure runs with and without a backup: the project is selected and its photos are listed and online.
- **P1 to P7:** not yet reported by the owner. P1, P2, P4, P6 and P7 are as before; P3 now also covers the two new summary lines; P5 now also covers a real card showing no false warning.
