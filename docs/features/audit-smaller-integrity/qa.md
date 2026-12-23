Issue: #401

# Smaller integrity items: QA

Owner: qa-tester. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/audit-smaller-integrity` at `0cf781c0` (source and tests unchanged since `77b73067`), on a MacBook Pro M4 Pro (Mac16,8), macOS 27.3 (26C62), Swift 6.4.4, macOS SDK 27.3, ExifTool 13.68. Compared with `develop` at `06ace366`, built in a scratch copy.

## Verdict

**Pass with notes.** All seven parts and both rulings behave as described in the built app or in tests, and no failure was found on the branch. The notes: four short checks need a person (P1 to P4), and one older fault seen during testing is proposed as a follow-up (the sidebar after Stop).

## Acceptance criteria

The criteria are the **Bug** section of `status.md`, issue #401 and the owner's rulings. "develop: shown" means the old behavior was reproduced there with the same script.

| AC | How | Evidence | Result |
|---|---|---|---|
| 1.1 A sidecar that can't be read (mode 000, dangling link, malformed) is never replaced | Script, Test | S1; `SidecarSyncTests.aSidecarThatCannotBeReadIsNeverReplaced`, `writingNeverReplacesWhatItCannotRead`; develop: shown (all three replaced, nothing said) | Pass |
| 1.2 The failure is said once, the change stays queued and is written after repair | Script | S1: "Could not write 3 sidecar files."; all three written at the next launch, other apps' content kept | Pass |
| 1.3 No sidecar gets a new one; a readable one is edited in place | Script | S1 | Pass |
| 2.1 ExifTool dying on a file doesn't end the app; the others are read, that one stays due | Script, Test | S3; `StaleMetadataRefreshTests.exifToolDies`, `onlyTheFailingFileStaysDue`; develop: shown (app killed, exit 141) | Pass |
| 2.2 A file that can't be opened keeps its values and stays due | Script (ExifTool and ImageIO), Test | S2; `unopenedFileKeepsItsValues`, `lockedFolderStaysDue`, `accessLostDuringTheRead`, `unopenedVideoStaysDue`; develop: shown with ExifTool (values emptied) | Pass |
| 2.3 An empty, zero-filled or cut-short file keeps its values and stays due | Script (both readers), Test | S2; `damagedFilesKeepTheirValues`; develop: shown (ExifTool: all three emptied; ImageIO: the cut one) | Pass |
| 2.4 A file deleted from a mounted volume is not due, values kept | Script, Test | S2; `unreadableIsDoneWith`, `deletedKeepsItsValues` | Pass |
| 2.5 An unplugged volume leaves its photos due; they are read when it returns | Script, Test | S4 (disk image, mounted again while the app ran); `unpluggedStaysDue` | Pass |
| 2.6 A photo with no metadata is read once; a deliberate removal is still applied | Script, Test | S2 (IMG_00008, and GPS removed from IMG_00007); `noMetadataIsDone` | Pass |
| 2.7 A broken ExifTool ends the run early, nothing marked | Script, Test | S3 (2 starts for 3 photos); `aBrokenReaderEndsTheRun`, `failingFilesDoNotEndTheRun` | Pass |
| 3.1 The app's own day-old `.download-…` files are removed | Script, Test | S5 (FAT32 image); `RemotePartialFileTests.sweep`, `anImportSweepsItsDestination`; develop: shown (file stays) | Pass |
| 3.2 Other names, younger files, a folder of that name and files in subfolders are kept | Script, Test | S5; `names`, `oldModificationDate` | Pass |
| 3.3 Links and hard-linked files are kept | Test | `sweep` (FAT32 has neither; on APFS nothing a test creates is a day old by its change date) | Pass |
| 3.4 Another user's files are kept | Code read | `RemotePartialFiles.isStale` checks `st_uid == geteuid()`. No test or script: it needs a second user | Open (not checkable here) |
| 4.1 429 and 408: waits of 2, 10 and 30 s, then the run stops and the rest is never asked for | Script, Test | S6 (one, two and three requests seen at 1, 4 and 14 s; four in all); `RemoteBusyTests.backsOff`, `stops`; develop: shown (all six asked at once, six failures) | Pass |
| 4.2 `Retry-After` lengthens a wait, at most 60 s | Test | `retryAfter`, `parsing`. No script command sets the header | Pass |
| 4.3 A lone 500 is that photo's failure and the import goes on (ruling Q1) | Script, Test | S6 `b500lone`; `aLone500IsThatPhotosFailure`, `theLastAnswerDecides` | Pass |
| 4.4 Two in a row stop the run and the alert names the second | Script, Test | S6 `b500two`, `m500`; `two500sInARowStop`, `aSkippedPhotoDoesNotReset`, `twoPhotosInARowAreSaid` | Pass |
| 4.5 500, success, 500 does not stop | Script, Test | S6 `alt500`; `anotherAnswerResetsTheCount` | Pass |
| 4.6 The alert, the summary and Activity say what happened | Script, Test | S6, strings quoted there; `ServerImportTextTests`. How they wrap is P3 | Pass |
| 4.7 Stop during a wait leaves no partial files | Script, Test | S6 `bstop`; `stopWhileWaiting` | Pass (see **Proposed follow-ups** for the sidebar) |
| 4.8 The count imported equals the catalog's rows and the files on disk | Script | S6: `m429`, `m500` 2 = 2 = 2; `alt500` 4; `b500lone` 5; `bstop` 2; no `.download-` file left | Pass |
| 4.9 503 and publishing keep their old behavior | Script, Test | S6 `b503` ("stopped responding"); `publishingKeepsItsWaits`, the publishing suites in the full run | Pass |
| 5.1 Preset changes are saved in order; a rename then a move keeps both | Test | `PresetWriteTests.aChangeWaitsForTheWritesMadeBeforeIt`, `changesMadeWhileAWriteRunsAreAllSaved`. The manager's controls can't be scripted: P4 | Pass |
| 5.2 A failed change is said and the list shows what is saved | Script, Test | S7 (delete under `failwrites`); `aFailedChangeIsReportedAndTheListShowsWhatIsSaved`; develop: shown (nothing said) | Pass |
| 5.3 A preset saved or imported right after a deletion is kept | Test | `aSaveAfterADeletionIsKept`, `anImportAfterARemovalIsKept`. S7 runs the same steps, but not while the deletion still waits | Pass |
| 5.4 A group turned back on is never listed with default values | Test | `aGroupTurnedOnIsShownWithItsValues` | Pass |
| 5.5 After a failed rename the name field shows the saved name | Person | P4 | Open |
| 6.1 The import window's alert has a short title and the paths in the message | Script, Test | S8; `UnreadableSourceTests.theFolderIsNamedOnceBeforeTheImport`; develop: shown (no alert). Look and Esc are P1 | Pass |
| 6.2 More than 10 paths end "And N more." | Script | S8 (`many`). Fit on screen is P2 | Pass |
| 6.3 The folder import's Activity row names the paths (C2, design M5) | Script, Test | S8, with a picture of the popover: every line whole; `aFolderImportNamesItInActivity`; develop: shown ("Imported: 3." only) | Pass |
| 6.4 Readable folders still import; a source that can't be read is an error | Script, Test | S8; `UnreadableFolderTests` (4) | Pass |
| 6.5 The standalone importer says the same | Script, Test | S8 (importer bundle) | Pass |
| 7.1 A preset file over 1 GiB decompressed is refused | Script, Test | S9 (183 KB file holding 1.2 GB: "too large", peak 1.37 GB); `PresetFileLimitTests.decompressionIsBounded`, `truncated`, `contentsAreUnchanged` | Pass |
| 7.2 Values out of range are clamped | Script, Test | S9 (exposure 1e300 became 5); `valuesAreClamped`, `onlyOutOfRangeValuesChange`; develop: shown (stored 1e+300) | Pass |
| 7.3 Stored stacks are left alone (ruling Q2) | Test | `storedStacksAreUntouched` | Pass |
| 7.4 Export has the same limit and says so | Test | `exportHasTheSameLimit` covers the refusal. The Activity message has no test and no script reaches it | Pass for the refusal; message not seen |
| 8 An ordinary library behaves as on `develop` (folder import, rating, edit, preset, sidecars, relaunch, server import) | Script | S10: output and resulting state identical | Pass |

### Runs

| What | Result |
|---|---|
| Full `swift test`, once (`perl` alarm 1500 s) | 2271 tests in 282 suites (134.2 s) and 110 in 20 suites (10.7 s): 0 failed, 1 known issue (#346). No #376 hang; `temporaryFoldersPerLaunch` and `fallbackOnFailure` passed |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed (45 s) |
| `Scripts/build-app.sh`, and `importer` | Both built |
| New tests in a scratch copy of `develop` (`--filter "PresetWriteTests\|SidecarSyncTests"`; `SidecarSyncTests` as on the branch, `PresetWriteTests` as first committed, `ec500659`) | Fail, as they should: the 2 new sidecar tests (10 issues); `aChangeWaitsForTheWritesMadeBeforeIt` and `aFailedChangeIsReportedAndTheListShowsWhatIsSaved` (88 issues, the failure cases at the time limit) |

The other new tests use types that only exist on the branch, so they can't run on `develop`. That they fail without their fix rests on the engineer's and reviewer's runs with each fix undone.

## Findings

None for the engineer.

## Proposed follow-ups

For the owner to pick at sign-off.

**1. After Stop on a server import, the sidebar doesn't show what was imported until relaunch** (Type `Bug`).
Body: Start an import from an Immich server, press Stop after a photo or more has arrived. The import window says "Stopped after N photos" and the catalog and disk hold them, but the library window's library count stays as it was and the new project is not listed (seen: count 0 and no project with 1 photo cataloged; both right after a relaunch). The same on `develop`. Likely cause, by reading: `finishServerImport` runs inside the cancelled `importTask`, so the reads in `didFinishCopyImport` are refused. A card import's Stop has the same shape; check it once #398 is in.
*Reason:* a photographer who stops an import would think the photos were not imported. The new back-off waits make Stop more likely.

**2. The engineer's proposed issue** (`status.md`, **Proposed issue**: an ExifTool that dies on one file). Confirmed in the built app: a folder import fails with "PhotoCore.ExifToolMetadataReader.Failure error 0." and imports nothing; a server import stores the photos with no date or camera, marked as read, with "Imported 2 photos." Add the descriptor leak (code review C12) to its body, as the main session noted.

## Scripts

Scratch only. `$APP` is a copy of `build/Gus.app` with the identifier `me.sesser.gus.debugtest`; every launch was its executable with `-ApplePersistenceIgnoreState YES --library-root <scratch library> --debug-script "…"`. `open` was never used. `$S` is the scratch folder; the sample photos are from `photobench generate`.

### S1. Sidecars

Masters IMG_00001 to 00005; 1, 3 and 5 have a sidecar holding another app's property.

```
await grid; addfolder $M; waitimport; await writes; wait 5; quit
```

Then: `chmod 000` on 1.xmp; a dangling link as 2.xmp; 3.xmp overwritten with `<` characters, same size and date.

```
await grid; await keyboard; focus IMG_00001; key 3; focus IMG_00002; key 3; focus IMG_00003; key 3; focus IMG_00004; key 3; focus IMG_00005; key 3; await writes; wait 6; print messages; print activity; quit
```

Branch: "Could not write 3 sidecar files."; 1, 2 and 3 unchanged, 4 written, 5 edited with the other property kept. `develop`: no message; 1, 2 (link) and 3 replaced by a 507-byte packet. Repaired, then `await grid; wait 8; quit`: all rated 3, other properties kept.

### S2. Metadata refresh

Eight masters with GPS, serial `SN-QA401` and 35 mm focal length (00008 with all metadata removed), imported with `await grid; addfolder $M; waitimport; await writes; quit`. Then, with the app closed, `update image set metadataRevision = 1`, and: 1 emptied, 2 zero-filled, 3 cut to 60 bytes, 4 `chmod 000`, 5 deleted, 6 serial changed, 7 GPS removed. Launch `await grid; wait 20; quit`; restore 1 to 4; launch again.

| Photo | Branch (ExifTool and ImageIO) | `develop`, ExifTool | `develop`, ImageIO |
|---|---|---|---|
| 1 empty, 2 zeros | kept, still due, read after repair | emptied, marked read | kept |
| 3 cut short | kept, still due, read after repair | emptied for good | emptied for good |
| 4 mode 000 | kept, still due, read after repair | emptied for good | kept |
| 5 deleted | kept, not due | same | same |
| 6 serial changed | new serial | same | same |
| 7 GPS removed | GPS removed, rest kept | (not run: the first `develop` run had a duplicate as photo 7) | same |
| 8 no metadata | read once | same | same |

The ImageIO column is the app with a stand-in `exiftool`, first on the app process's `PATH` only, that answers nothing, so every file falls through to ImageIO. The installed ExifTool was not touched.

### S3. ExifTool dying, and broken

Masters `a.JPG`, `crash.JPG`, `z.JPG`; serial changed after import, revision set to 1. A stand-in `exiftool` (first on the app's `PATH`) passes each command to the real one and kills itself when asked for `crash.JPG` or a `.download-` file.

```
await grid; wait 20; print library; quit
```

Branch: exit 0; `a` and `z` read, `crash` still due (killed twice, once in the batch and once alone). `develop`: exit 141 (SIGPIPE), nothing read.

A stand-in that only exits 1: exit 0, 2 starts, all three still due.

With the dying stand-in, on the branch: `await grid; addfolder $M; waitimport; await writes; print messages; print library; quit` gave "Import failed: … (PhotoCore.ExifToolMetadataReader.Failure error 0.)" and 0 photos; a two-photo server import gave "Imported 2 photos." and two rows with no date or camera.

### S4. Unplugged volume

Two masters on an APFS disk image mounted inside `$S`. Imported, revision set to 1, serial changed, image detached; `await grid; wait 12; quit`: both still revision 1 with the old serial. Then `await grid; wait 30; quit` with the image attached 10 s into the run: both read, new serial.

### S5. Left-over downloads

A FAT32 disk image (it keeps old change dates, which APFS won't). Dated three days back: two `.download-<UUID>` files (`.JPG`, `.jpg`), a `.txt` one, a lower-case UUID, a non-UUID, one without the leading dot, `holiday.JPG`, a folder with a download's name, and a download in `sub/`. Plus one young download.

```
await grid; import open; wait 1; import server fake start 2; import server add Fake fake; import dest $D; import toggle 0; import toggle 1; import run; import alert; await writes; print library; print messages; quit
```

Branch: only the two old, rightly named files are gone. `develop` (same script, one photo): the old file stays.

### S6. Busy server

Each run starts with:

```
await grid; import open; wait 1; import server fake start 6; import server add Fake fake; import dest $D; import toggle 0; import toggle 1; import toggle 2; import toggle 3; import toggle 4; import toggle 5; import server fake mark
```

and ends with `import server print; import alert; import server fake requests since; await writes; print library; print projects; print messages; quit` (`print projects` in the last three only). Between them:

| Run | Commands |
|---|---|
| `b429` | `import server fake fault answer GET /assets/ 429 100; import start; wait 1; import server fake requests since; wait 3; import server fake requests since; wait 10; import server fake requests since; await import 90; wait 2` |
| `b408` | `import server fake fault answer GET /assets/ 408 100; import run; wait 1` |
| `b500lone` | `import server fake fault answer GET /assets/ 500 4; import run` |
| `b500two` | `import server fake fault answer GET /assets/ 500 100; import run` |
| `b503` | `import server fake fault answer GET /assets/ 503 4; import run` |
| `bstop` | `import server fake fault slow 1500; import start; await file $D/2026/2026-11-01/IMG_0001.JPG 60; import server fake fault answer GET /assets/ 429 100; wait 6; import server print; import stop` (with `import print` after it) |
| `m429`, `m500` | `import server fake fault slow 1500; import start; await file $D/2026/2026-11-01/IMG_0001.JPG 60; import server fake fault answer GET /assets/ 429 100` (or `500`)`; await import 150; wait 3` |
| `alt500` | `import server fake fault slow 1500; import server fake fault answer GET /assets/ 500 4; import start; await file $D/2026/2026-10-31/IMG_0002.JPG 90; import server fake fault clear; import server fake fault slow 1500; import server fake fault answer GET /assets/ 500 4; await import 150; wait 3` |

What was said (`Fake` is the server's name):

| Run | Alert title | Alert message | Activity row |
|---|---|---|---|
| `b429`, `b408` | “Fake” kept answering with an error (429) (or 408) | 0 photos were imported before the import stopped. The server could not send IMG_0001.JPG after several tries. Photos already imported are marked, so importing again later takes only the rest. If the same photo fails again, deselect it and import the others. | No photos were imported. / “Fake” kept answering with an error (429) / 1 could not be imported. / IMG_0001.JPG: the server could not provide the original (429). |
| `m429` | the same (429) | 2 photos were imported … could not send IMG_0003.JPG after several tries. … | Imported 2 photos. / “Fake” kept answering with an error (429) / 1 could not be imported. / IMG_0003.JPG: … (429). |
| `b500two`, `m500` | “Fake” kept answering with an error (500) | N photos were imported before the import stopped. The server could not send two photos in a row, even after several tries; the last was IMG_0002.JPG (`m500`: IMG_0004.JPG). Photos already imported are marked, … deselect it and import the others. | Imported 2 photos. (or No photos were imported.) / “Fake” kept answering with an error (500) / 2 could not be imported. / one line for each |
| `b500lone` | Imported 5 photos. 1 could not be imported. | The reasons are listed in Activity in the library window. | Imported 5 photos. / 1 Live Photo video was not downloaded. / 1 could not be imported. / IMG_0001.JPG: the server could not provide the original (500). |
| `alt500` | Imported 4 photos. 2 could not be imported. | as above | IMG_0001.JPG and IMG_0004.JPG listed with (500) |
| `bstop` | no alert; subtitle "Stopped after 2 photos" | | Import stopped after 2 photos. |
| `b503` | “Fake” stopped responding | 0 photos were imported before the import stopped. Photos already imported are marked, so importing again takes only the rest. | No photos were imported. / “Fake” stopped responding |

The single alert button is **OK** (Return). `develop` with 429 or 500: six requests at once and six failures.

### S7. Presets

```
await grid; addfolder $M; waitimport; await writes; await keyboard; focus IMG_00001; key return; await render; adjust exposure 1; await writes; preset save Bright; preset save Keep; await writes; preset print; preset export $S/bright.guspreset Bright; failwrites all; preset delete Bright; await writes; wait 1; preset print; print messages; failwrites off; quit
```

Branch: "The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared." and Bright still listed. `develop`: no message. Then, after a relaunch, `await grid; wait 1; preset print; preset delete Bright; preset save Bright; await writes; wait 1; preset print; quit`, and after another relaunch the presets listed are those saved. Importing the exported file back is the first step of S9.

### S8. Unreadable folders

`locked`: two photos, a readable subfolder, and `Locked/` (mode 000). `many`: `Locked 01` to `12`, a deep locked folder, a folder that can't be searched, and a photo file of mode 000.

```
await grid; addfolder $T; waitimport; await writes; print messages; print library; quit
await grid; import open; wait 1; import source $T; wait 1; import alert; import print; print messages; import alert OK; import alert; import rescan; import alert; print messages; import source $OTHER; import source $T; wait 1; import alert; quit
await grid; addfolder $T; waitimport; await writes; activity open; wait 1; print activity; activity snapshot $S/activity.png; quit
await grid; dropfolders $S/locked, $S/many; waitimport; await writes; print messages; print library; quit
```

- Alert: Some of “locked” can't be read / Anything listed below is left out of the import. Don't erase the originals until you have checked it. / (empty line) / Locked. Button **OK** (Return). Not repeated by a rescan; said again after another source.
- `many`: ten paths, then "And 4 more."
- Activity: "Imported: 3. Already in the library: 0. Could not import: 1." / "Some of “locked” can't be read. Left out of the import:" / "Locked", as a warning. Two folders at once: each named.
- An unreadable source: "The file “rootlocked” couldn’t be opened because you don’t have permission to view it." in both imports.
- A file of mode 000 is counted as failed, not named in the scan's list (as design D11 and the guide say).
- Importing from `locked` copied 3 files and cataloged 3.
- The standalone importer (a copy with identifier `me.sesser.gus.importer.debugtest`): the same alert; "Imported 1 file. 1 could not be copied."
- `develop`: no alert, and "Imported: 3. Already in the library: 0." with nothing else.

### S9. Preset files from outside

`pre.guspreset` (the file S7 exported), `huge.guspreset` (exposure 1e300) and `bomb.guspreset` (1.2 GB of spaces after a valid header, 183 KB packed), both written with Python's `lzma`.

```
await grid; wait 1; preset delete Bright; preset import $S/pre.guspreset; await writes; wait 1; preset print; preset import $S/huge.guspreset; await writes; wait 1; preset print; focus IMG_00002; await keyboard; key return; await render; preset apply Huge; await writes; await render; print adjust exposure; preset export $S/out.preset Huge; preset import $S/bomb.guspreset; await writes; wait 1; preset print; quit
```

Branch: `exposure = 5`, stored and exported as 5; "Files that could not be read: bomb.guspreset (too large)". `develop`: `exposure = 1e+300`, stored so; the large file was read whole.

### S10. Ordinary use, both builds

```
await grid; expect items 0; addfolder $M; waitimport; await writes; expect library 6; await keyboard; focus IMG_00001; key 4; await writes; key return; await render; adjust exposure 1; await writes; preset save Bright; await writes; focus IMG_00002; await render; preset apply Bright; await writes; await render; print adjust exposure; preset delete Bright; await writes; preset save Again; await writes; wait 4; preset print; quit
await grid; expect items 6; wait 5; preset print; print rating IMG_00001; print messages; import open; wait 1; import server fake start 5; import server add Fake fake; import dest $D; import toggle 0; import toggle 1; import toggle 2; import toggle 3; import toggle 4; import run; import server print; import alert; await writes; print library; print messages; wait 4; quit
```

Output (port aside) and state (image rows, presets, ratings, imported files' hashes, the masters folder and its sidecars) are identical on `develop` and the branch.

## For a person

Four checks. Paste into one zsh window, a line at a time. Every launch below uses a scratch library. Never double-click or `open` this copy of the app: that would open your real library. The windows that a script opened are for looking only: quit with ⌘Q, and don't cull or edit in them.

Set up once:

```
W=/Users/randy/Projects/Gus/.claude/worktrees/audit-smaller-integrity
Q=$HOME/gus-qa401
APP=$Q/Gus.app/Contents/MacOS/Gus
mkdir -p $Q && (cd $W && Scripts/build-app.sh && rm -rf $Q/Gus.app && ditto build/Gus.app $Q/Gus.app && swift run -c release photobench generate --output $Q/gen --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800)
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $Q/Gus.app/Contents/Info.plist && codesign --force --deep --sign - $Q/Gus.app
mkdir -p $Q/m1/Locked && cp $Q/gen/Shoot-001/IMG_0000{1,2,3}.JPG $Q/m1/ && cp $Q/gen/Shoot-001/IMG_00004.JPG $Q/m1/Locked/ && chmod 000 $Q/m1/Locked
mkdir -p "$Q/m2/A deep folder with a rather long name/Another folder below it with a long name too/And a third" $Q/m2/Locked{01..12} && cp $Q/gen/Shoot-001/IMG_00001.JPG $Q/m2/ && chmod 000 $Q/m2/Locked{01..12} "$Q/m2/A deep folder with a rather long name/Another folder below it with a long name too/And a third"
```

**P1 (M1).** The unreadable-folders alert.

```
$APP --library-root $Q/lib-m1 --debug-script "await grid; import open; wait 1; import source $Q/m1"
```

Look for: a title of one or two lines, "Some of “m1” can't be read"; the message and `Locked` below it. Click the alert's window, press Return: it closes and **Import 3 Photos** is enabled. Quit, run the line again, press Esc: it should close the same way.

**P2 (M2).** More than ten folders.

```
$APP --library-root $Q/lib-m2 --debug-script "await grid; import open; wait 1; import source $Q/m2"
```

Look for: the whole alert and **OK** on your laptop's screen; the long path wrapping cleanly; the last line "And 3 more.".

**P3 (M3).** The busy-server alerts, against the app's own fake server. The first takes about 45 s, the second about 90 s.

```
$APP --library-root $Q/lib-m3a --debug-script "await grid; import open; wait 1; import server fake start 6; import server add Living-room-photo-server-upstairs fake; import dest $Q/dest3a; import toggle 0; import toggle 1; import toggle 2; import toggle 3; import toggle 4; import toggle 5; import server fake fault answer GET /assets/ 429 100; import run"
$APP --library-root $Q/lib-m3b --debug-script "await grid; import open; wait 1; import server fake start 6; import server add Living-room-photo-server-upstairs fake; import dest $Q/dest3b; import toggle 0; import toggle 1; import toggle 2; import toggle 3; import toggle 4; import toggle 5; import server fake fault answer GET /assets/ 500 100; import run"
```

Look for: while it waits, the window says it is waiting for the server and **Stop** is there. Then title and message wrap well. The first names IMG_0001.JPG and (429); the second says two photos in a row, the last IMG_0002.JPG.

**P4 (M4, and criterion 5.5).** The preset manager.

```
$APP --library-root $Q/lib-m4 --debug-script "await grid; addfolder $Q/gen; waitimport; await writes; await keyboard; focus IMG_00001; key return; await render; adjust exposure 1; await writes; preset save Bright; preset save Second; await writes; quit"
$APP --library-root $Q/lib-m4
```

In **Adjust ▸ Manage Presets…**: rename Bright, move Second to a new collection, turn a group off and on, delete one. Each shows at once (a group turned on may take a moment). Quit, then:

```
$APP --library-root $Q/lib-m4 --debug-script "await grid; failwrites all; preset window"
```

Rename a preset and press Return (every save fails in this run). Look for: the name field goes back to the saved name; after closing the sheet, Activity shows "The change couldn't be saved.…".

Clean up:

```
chmod -R u+rwx $Q; rm -rf $Q; defaults delete me.sesser.gus.debugtest
```

**M5** needs no person: the popover was pictured with 1 and with 13 paths, every line on its own and none cut off.

## Not checked

- A real Immich server (not allowed), and `Retry-After` in the built app (no script command).
- A network volume, a cloud-only file, a camera card with a real card's layout, macOS privacy refusals.
- Another user's `.download-` file (3.4).
- The export "too large" message on screen (it takes about 100 large look-up tables).
- The CI toolchain build was not repeated; `status.md` records it.

## Not filed

- A stopped card import leaves copied files out of the catalog although the alert says they are in the library (seen: 7 copies, 0 rows). Already issue #398; this branch doesn't touch `CopyImporter`.
- The export "too large" message has no test: it sits behind a save panel, and testing it needs new infrastructure.
- No test covers `LibraryModel` calling `StaleMetadataRefresh`, or the preset manager's view calling `change`: S2 to S4 and P4 cover them.
- The sweep's owner check has no test: it needs a second user.

## Follow-up

(After any fixes and the owner's sign-off.)

## Second pass

Date: 2026-12-22. Recheck after `cf2ea0a1`: `develop` merged twice (#400, #396), the Publish sheet's five saves, and the fixes of C14 to C27 and D12 to D18.
Tested: `bug/audit-smaller-integrity` at `e93fc575` (source and tests as at `8c49f47e`), same Mac, macOS 27.3 (26C62), Swift 6.4.4, SDK 27.3 (`vtool`: minos 15.0, sdk 27.3), ExifTool 13.68. Compared with `origin/develop` at `a38a7071`, built in a scratch copy. Only `FakeImmichServer` and `FakePhotoLibrary` were used.

### Verdict

**Pass with notes.** No finding. All seven items behave as described in the built app. The notes: saving and deleting an export preset, the **Try Again** button and a pick followed by a press in the same instant can't be scripted and rest on tests; M6 to M8 need a person.

### Results

| # | Item | How | Result and numbers |
|---|---|---|---|
| 1 | Ordinary publishing unchanged | Script, both builds (T1) | Pass. 535 output lines on each, the same set: 36 upload lines, 75 requests, 27 Immich and 27 Apple Photos records, the same stored choices and folder map. 9 photos: stacked on 3 imported originals, 6 looked for at the mapped path and not found; Skip 9 skipped; New Copy 9 already there; two refused uploads (400) then Retry Failed sends those 2; Apple Photos 9 added, Skip, New Copy, one failed add then Retry Failed. Only differences: the debug print's new `unreadLine` field, and the hidden folder map row's count with Apple Photos chosen (`-` where `develop` prints `0`); upload order varies |
| 2 | #400: an interrupted upload is not sent twice | Script (T2) | Pass. App killed (`kill -9`) with the answer held: 1 attempt, 0 records, 1 asset. Caption changed, published again: 1 lookup, 0 uploads, "already on the server; sent earlier and left that way", 1 asset, attempt gone. Answers lost, then Retry Failed: 2 lookups, 0 uploads, output as `develop`'s |
| 3 | The five saves | Script (T3), Test | Pass. Table below |
| 4 | The press | Script (T4), Test | Pass. Another server, or Apple Photos, chosen while **Checking…**: no search, upload or add; the only requests were the given-up check's `GET /server/version` and the newly chosen server's own check. Another server chosen while a run to Home was held: every upload, search, `POST /albums` and Retry Failed went to Home, Timeline, all metadata, Home's map. Form changed while checking: the run had the press's album and visibility, and a file of the size that metadata and description give (`develop`: the later ones, published to the archive). A pick queued before the press: tests only (`aServerPickedAtThePressGetsNothing`, `applePhotosPickedAtThePressGetsNothing`); the script's `publish press` can't stage it |
| 5 | Settings that can't be read | Script (T5), pictures | Pass. Choices and, separately, folder map damaged with the app closed: the line and **Try Again**, no folder count, **Edit Folder Map…** and **Check Originals** dimmed, D17's line, Publish refused with stacking on. Stacking off: Publish on; with Archive and a new album set, 2 uploads went to the archive with all metadata into that album; the damaged row was byte-identical afterwards (the new album not remembered). Damaged while the sheet was open, repaired, server picked again: Archive, the saved album, metadata None, 1 folder, stacking on, line gone. Damaged while the app ran (valid JSON, wrong shape): the line, then saved choices again after repair. **Try Again** itself: tests (`tryAgainReadsTheSavedSettings`, `onlyATryAgainThatWorksReplacesTheChoices`) and M8 |
| 6 | The first pass's parts | Script, suites (T6) | Pass, as in the first pass. 429: 4 requests in all, 0 imported. Lone 500: 5 of 6. Two 500s: stops at IMG_0002. Unreadable folder: Activity and alert as before. Sweep: the two old, rightly named files removed, 8 others kept. Refresh: empty, zeros, cut and mode 000 kept and due, deleted done, changed serial read; all done after repair. Preset delete under `failwrites`: warned, still listed |
| 7 | Import with #396 and #400 merged | Script (T7) | Pass. Folder import, exposure 1, relaunch, contrast 10 and exposure 0.5, relaunch: values kept, a parameter added to the stored stack in between kept, originals' hashes unchanged |
| + | Stop ends a waiting Retry Failed | Script (T8), Test | Pass. With a save held, without Stop: "Checking “Home”…", then the photo is sent. With Stop: no job at once, 0 requests 8 s later. `stopEndsARetryThatWaits` |

**The five saves** (item 3). "develop" is the same script there.

| Save | Failed save, on the branch | `develop` | Quick succession |
|---|---|---|---|
| Folder map | Warning (`failwrites`); stored and shown map go back to the saved one | Nothing said; the sheet keeps the unsaved map | Two Done behind a held write (database lock): the later one stored (3 pairs). On `develop` the sheet opened next showed 1 pair while 3 were stored |
| Folder map, Publish pressed while it is saved | "The folder map couldn't be saved. Nothing was published." (picture), 0 requests; Publish comes back once the map is read. When the save succeeds late, the run uses the new map | Goes on to check the server and ask | |
| Remembered choices | Warning; the run goes on as chosen (Archive); the next opening shows Timeline | Nothing said | `choicesThenTheMadeAlbumAreSavedInOrder` |
| Album a run made | Warning; the next opening shows **None** | Nothing said | the same test |
| Save export preset | Not scriptable: `aPresetThatIsNotSavedIsSaid` | | `presetsAreSavedInOrder` |
| Delete export preset | Not scriptable: `aPresetThatIsNotDeletedStaysSelected` | | `aDeletedPresetWaitsItsTurn` |

The engineer's `PublishWriteTests` as first committed (`0c06eb00`, 9 tests), in the scratch copy of `develop`: all 9 fail, 38 issues (preset saves and deletions out of order and silent among them).

### Runs

| What | Result |
|---|---|
| Full `swift test`, once (`perl` alarm 1500 s) | 2323 tests in 285 suites (130.6 s) and 153 in 22 (14.3 s): 0 failed, 1 known issue (#346). No #376 hang; `temporaryFoldersPerLaunch` passed |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed (44 s) |
| `Scripts/build-app.sh` | Built, both builds |
| After the runs | No instance left; no file in the owner's library newer than the start; scratch preferences removed |

### Findings

None.

### Scripts

Scratch only (`…/scratchpad/qa401b/`, may be cleared). Copies of the bundle with their own identifiers; every launch ran the executable with `-ApplePersistenceIgnoreState YES --library-root <scratch> --debug-script "…"`. `SERVER` below is `import server fake start 0; import server fake fault permissions all; import server add Home fake`. A held write is a second process's `BEGIN IMMEDIATE` on the scratch catalog for under 5 s; a failed one is `failwrites all` or a trigger on `remotePublishSettings`.

- **T1.** `addfolder $M; SERVER` (6 assets); `import open; import dest $D; import toggle 0; import toggle 4; import toggle 5; import run; sidebar all; selectall; publish sheet; publish map open; publish map add $M /mnt/photos; publish map done; publish originals; publish album new QA-A; publish start; publish wait; publish results`, then again with `publish answer skip` and `publish answer newcopy`; `publish stacking off; publish show archive; publish album existing Trip; import server fake fault answer POST /assets 400 2; publish start; publish answer newcopy; publish results retry`; `publish photos fake authorized; publish destination photos; publish start`, skip, new copy, `publish photos fail other`, retry; `import server fake uploads; import server fake requests since; publish photos print`.
- **T2.** A second copy of `FakeImmichServer` in its own process, so it outlives the app. Server holds the upload's answer: `publish start; wait 600`, `kill -9` of that launch. Next launch: `focus IMG_0001; metadata caption …; publish sheet; publish serversheet edit; … field key fake; … submit; publish stacking off; publish start; publish wait; publish results`. Lost answers, one launch: `import server fake fault lose POST /assets 99; publish start; publish wait; …fault clear; publish results retry; publish wait; publish results`.
- **T3.** `publish map add $M2 /mnt/b; publish map done` under `failwrites all`; `publish start` under a trigger `WHEN NEW.choices IS NOT NULL`, then `WHEN NEW.choices LIKE '%"existing"%QA-Made%'`; `publish map done; publish start` with a held write and a trigger; the same without the trigger; `publish map done; publish map open; publish map add …; publish map done` under one held write.
- **T4.** A second server added as `Away` (`publish serversheet field address fakehost`, the same fake named `localhost`, so requests show which was asked). `import server fake fault slowcheck 1500; publish press; publish server Away` (or `publish destination photos`); `fault hold on; publish start; publish sheet; publish server Away; fault hold off; publish wait; publish results retry`; `publish press; publish show archive; publish album new QA-Late; publish description Late; publish settings metadata none`.
- **T5.** One launch saves (Archive, a new album, metadata None, a folder map). With the app closed, `update remotePublishSettings set choices = 'x'` (then `folderMap = 'x'`). Next launch: `publish sheet; publish serversheet edit; …key; publish start; publish map open; publish originals nowait; publish stacking off; publish show archive; publish album new QA-Unread; publish start; publish answer newcopy; publish results`, with `preset windowshot` pictures. Then repair and damage while open (`publish server Home` reads again, as picking the server does).
- **T6.** The first pass's S2, S5, S6 (`b429`, `b500lone`, `b500two`), S7 and S8. The FAT32 image now needs 40 MB, and the files' creation dates set back with `SetFile -d` as well as their modification dates.
- **T7.** `addfolder $M; key return; adjust exposure 1`; add `qaLaterParameter` to the stored stack; `adjust contrast 10; adjust exposure 0.5`; `expect adjust exposure 0.5; expect adjust contrast 10`.
- **T8.** A 400 on one upload, then a held write: `key 3; publish results retry; publish stop; import server fake requests since; wait 8; publish job`, and once without `publish stop`.

### Not checked

- A real Immich server and the real Photos library (not allowed).
- The **Try Again** button, saving and deleting a preset in the sheet, and Return or a click racing a pop-up pick: no script command reaches them.
- The CI toolchain build was not repeated; `status.md` records it for `8c49f47e`.

### For a person

P1 to P4 were done by the owner (as relayed for this pass) and stand: the merges and fixes since change no file of the import window or the preset manager. #396 touches how a preset keeps parameters this build doesn't know, which P4 does not exercise.

Three checks are open: M6, M7, M8. Each line is pasted on its own into zsh. Every launch uses a scratch library. Quit each copy with ⌘Q; never double-click or `open` it (that would open your real library), and don't rate, edit, duplicate or undo in these windows (a scripted window has undo grouping off).

Set up once:

```
mkdir -p $HOME/gus-qa401b && (cd /Users/randy/Projects/Gus/.claude/worktrees/audit-smaller-integrity && Scripts/build-app.sh && rm -rf $HOME/gus-qa401b/Gus.app && ditto build/Gus.app $HOME/gus-qa401b/Gus.app && swift run -c release photobench generate --output $HOME/gus-qa401b/gen --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800)
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $HOME/gus-qa401b/Gus.app/Contents/Info.plist && codesign --force --deep --sign - $HOME/gus-qa401b/Gus.app
```

**P5 (M6).** The form while saves are pending. In one Terminal window:

```
rm -rf $HOME/gus-qa401b/lib-m6 $HOME/gus-qa401b/go && $HOME/gus-qa401b/Gus.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $HOME/gus-qa401b/lib-m6 --debug-script "await grid; addfolder $HOME/gus-qa401b/gen; waitimport; await writes; await keyboard; selectall; publish photos fake authorized; import server fake start 0; import server fake fault permissions all; import server add Home fake; publish sheet; publish cancel; print messages; await file $HOME/gus-qa401b/go 900; await keyboard; key 3; publish sheet nowait"
```

A sheet opens and closes by itself. Don't click the app. Put a second Terminal window beside it and, within 15 minutes, paste this (it holds the scratch catalog for 4.5 s while the app rates the photos and opens the sheet):

```
(printf "BEGIN IMMEDIATE;\n.shell touch $HOME/gus-qa401b/go\n.shell sleep 4.5\nROLLBACK;\n") | sqlite3 $HOME/gus-qa401b/lib-m6/Library/catalog.sqlite
```

Look for: **Publish 6 Photos** with a spinner alone and **Publish** dimmed; after about 4 s the destination and form appear by themselves. Then switch **Destination** between **Apple Photos** and **Home** a few times: the form should not visibly blink. **Cancel**, ⌘Q. To check Escape during the spinner, run both lines again and press it (click the app first).

**P6 (M7).** Keyboard focus. Turn on **System Settings ▸ Keyboard ▸ Keyboard navigation**, then:

```
rm -rf $HOME/gus-qa401b/lib-m7 && $HOME/gus-qa401b/Gus.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $HOME/gus-qa401b/lib-m7 --debug-script "await grid; addfolder $HOME/gus-qa401b/gen; waitimport; await writes; selectall; publish photos fake authorized; import server fake start 0; import server fake fault permissions all; import server add Home fake; publish sheet; publish serversheet add; publish serversheet field name Away; publish serversheet field address fakehost; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish server Home"
```

The sheet stays open. Click its title to make the app active. Tab to **Destination**, open it with Space, choose **Away** with the arrows and Return, and once the form is there press Tab. Look for: the focus ring carries on from the pop-up or near it, and does not vanish. **Cancel**, ⌘Q, turn the setting off again.

**P7 (M8).** Saved settings that can't be read.

```
rm -rf $HOME/gus-qa401b/lib-m8 && $HOME/gus-qa401b/Gus.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $HOME/gus-qa401b/lib-m8 --debug-script "await grid; addfolder $HOME/gus-qa401b/gen; waitimport; await writes; selectall; import server fake start 0; import server fake fault permissions all; import server add Home fake; publish sheet; publish map open; publish map add $HOME/gus-qa401b/gen /mnt/test; publish map done; await writes; publish show archive; publish start; publish wait; publish results close"
```

When the sheets have gone (6 photos published to the fake server), damage what was saved, in a second Terminal window:

```
sqlite3 $HOME/gus-qa401b/lib-m8/Library/catalog.sqlite "UPDATE remotePublishSettings SET choices = 'x' || choices;"
```

In the app choose **File ▸ Publish…**. Look for: the line and **Try Again** under **Destination**, wrapping cleanly; **Publish** dimmed; **Timeline**; under **Stacking** no folder count, **Edit Folder Map…** and **Check Originals** dimmed, and "To publish without stacking, turn off Stack with original." Turn **Stack with original** off (Publish comes on) and on again (dimmed). Click **Try Again**: the line stays. Then repair:

```
sqlite3 $HOME/gus-qa401b/lib-m8/Library/catalog.sqlite "UPDATE remotePublishSettings SET choices = substr(choices, 2);"
```

Click **Try Again**: the line goes, **Archive** is selected, the folder map counts 1 folder and **Publish** is on. **Cancel**, ⌘Q.

Clean up:

```
rm -rf $HOME/gus-qa401b && defaults delete me.sesser.gus.debugtest
```

### Not filed

- The debug script's `publish press` starts `confirm()`, not the button's `press()`, so a pick and a press in one instant can't be staged: the model tests cover both orders.
- C28 and C29 (code review, dropped as nits) were not tried again.

No new follow-up is proposed; the first pass's two are unchanged.

## Owner sign-off (2026-12-23)

The owner signed off on #401 at `ba018028` (source as QA's second pass tested it, `8c49f47e`), after the hand checks P1
to P4 (2026-12-22) and being given P5 to P7 (M6 to M8). Recorded as the owner's word, without a result per check.

Accepted with the sign-off: after saved publish settings can't be read the form shows first-run choices, publishing then
needs stacking turned off, and the line asks for a check; a failed save from the Publish sheet clears the window's Undo
history; a partly empty metadata answer still replaces stored location and similar fields, as before; adjustment values
already stored are left unchecked (owner's ruling of 2026-12-22); the nits C28 and C29 are dropped.

Filed from this issue: #426 (ExifTool dying during an import). Not filed, by the owner's choice: the sidebar after Stop
on a server import. Not decided: the `temporaryFoldersPerLaunch` test race.
