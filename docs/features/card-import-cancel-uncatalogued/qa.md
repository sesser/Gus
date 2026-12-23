# A stopped card import, and duplicates in one import: QA

Owner: qa-tester. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/card-import-cancel-uncatalogued` at `707e79fe`, on an Apple silicon
Mac, macOS 27.3 (26C62), bundles linked with the macOS 27.3 SDK. Compared with
`origin/develop` at `cd1043ec`, built from a `git archive` copy outside the
checkout.

## Verdict

**Pass with notes.** #398, both owner rulings and the four data-loss fixes hold
in both built apps. One Should (Q1): the fix for C6 does not work for a card
pulled from the standalone importer when few files are left, so importing that
card again with `{counter}` names copies files twice. `develop` does the same,
and nothing is lost.

| Run | Result |
| --- | --- |
| Full `swift test` | 2,281 tests in 278 suites and 114 in 19, passed; 1 known issue (#346); no retry |
| `swift test --filter "CopyImportTests\|CardImportModelTests"` | 32 and 9 tests, passed |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed |
| `Scripts/build-app.sh all` (branch, and `develop` copy) | all four bundles built |

## Acceptance criteria

The criteria are the **Bug** section of `status.md`, the owner's two rulings on
the issue, and the review findings. "Script" means a run of the built bundles,
both apps unless said otherwise (see **Scripts**).

| AC | How | Evidence | Result |
| --- | --- | --- | --- |
| Bug 1 on `develop` | Script | S1: Stop left 10 files and 0 catalog rows; Stop and Quit left 50 and 0 | Reproduced |
| 1. Stop: every copied file is cataloged | Test, Script | `aStopCatalogsWhatWasCopiedAndTheNextImportTakesTheRest`, `aStopWhileAFileIsReadLeavesNothingOfIt`, `aStopWhileACopyIsCheckedLeavesNothingOfIt`, `aFailedCatalogWriteEndsTheImportWithNoStrayCopies`; S1: 5 files, 5 rows | Pass |
| 1. A RAW+JPEG pair is never split | Test, Script | `aStopInAPairFinishesThePair`; S2: 8 rounds stopped part way, 0 single files | Pass |
| 1. `{counter}` goes on after a Stop (library); the importer finds its copies again (C2) | Test, Script | `anImportThatEndsEarlyKeepsItsCounter`, `theImporterFindsWhatAnEndedImportCopied`; S1: then 55 more, 60 distinct, none `-1`; S3: importer, 9 then 60 distinct, `0001` to `0060` | Pass |
| 1. A stopped import writes its preset sidecars | Test, Script | `aStopStillWritesThePresetsSidecars`; S4: importer 7 of 7, library 6 of 6, creator also in the catalog | Pass |
| 1. Stop and Quit: all cataloged, nothing asked or said | Test, Script | `nothingIsAskedOrSaidWhileQuitting`; S5: both apps quit with no question in the way, library 41 files and 41 rows, sources intact. "To Activity only" can't be seen in an app that has quit: the test | Pass |
| 2. Card pulled mid-import: files equal rows | Test, Script | `aPulledCardKeepsWhatWasCopied`; S6: library 14 files, 14 rows, "25 could not be copied"; importer counts match the disk | Pass |
| 2. The importer keeps its counter (C6) | Test, Script | `aPulledCardKeepsTheImportersCounter` passes; S6: the built importer moved the counter on in 7 of 7 runs with 22 to 24 files left, and kept it in 3 of 3 with about 2,400 left | **Fail** (Q1) |
| Bug 2 on `develop` | Script | S7: 6 files copied, 4 rows, all 6 sources deleted | Reproduced |
| 3. Ruling: the same content twice is copied once | Test, Script | `theSameContentTwiceIsCopiedOnceAndCounted`, `theSameNameAndContentTwiceIsOneImport`, `aPairWithOneKnownFileBringsTheOther`, `withoutACatalogTheSameContentIsCopiedOnceToo`, `contentThatCameIntoTheLibrarySinceTheScanIsNotCopied`; S7: 4 files, 4 rows | Pass |
| 3. Counts and strings (D1) | Test, Script | `duplicatesAreCountedApartFromTheImportedFiles`; S7: "Imported 3 files. 1 duplicate was not copied.", "Imported 4 files. 2 duplicates were not copied." (subtitle text and, in the library app, Activity); "Imported 2 files. 1 could not be copied. 1 duplicate was not copied." | Pass |
| 3. A left-out duplicate stays, and the question says so (D2) | Test, Script | `theDeletionQuestionNamesTheDuplicates`; S7: "1 duplicate was not copied and is not deleted.", "2 duplicates were not copied and are not deleted."; the copies stayed | Pass |
| 4. C1 on `develop` | Script | S8: "Delete 4 files", all 4 lost, both variants | Reproduced |
| 4. Ruling (C1): a source that is its own destination is never deleted; D6 sentence | Test, Script | `aSourceThatIsItsOwnDestinationIsNeverDeletable`, `aHardLinkedHalfOfAPairIsNotDeletable`, `aSourceFoundUnderAClashSuffixIsNotDeletable`, `aSourceWhoseNameDiffersOnlyInCaseIsNotDeletable`, `aSourceThatCannotBeComparedIsNotDeletable`, `theFileAtTheDestinationOutlivesItsTwin`, `importingTheImportersFolderInPlaceOffersNothingForDeletion`, `aFileKeptInPlaceIsNamedOnce`; S8: no question, "4 files were already in the destination folder and are not deleted.", all there | Pass |
| 5. C5 on `develop` | Script | S9: a folder served over WebDAV and mounted: emptied | Reproduced |
| 5. C5: one file through two mounts is kept | Test, Script | `twoMountsMayShowOneFileUnlessBothAreLocal`, `oneFileIsNeverTwo`; S9: mount to local path and back, both apps, 3 of 3 kept each time | Pass |
| 5. A volume that can't be read keeps the file | Test | the two `nil` cases of `twoMountsMayShowOneFileUnlessBothAreLocal`; not staged in an app | Pass |
| 6. C7 on `develop` | Script | S10: a second card with the same names was emptied and ejected, never imported | Reproduced |
| 6. Another card, same or other names (D11) | Test, Script | `aCardPutInPlaceOfTheImportedOneIsNotTouched`, `deleteAfterTheSourceWentAway`; S10: "No files were deleted. “CAMERA” was removed or replaced after the import.", that card untouched and still mounted | Pass |
| 6. No card | Test, Script | S10: the same sentence; the imported card still has its 3 photos | Pass |
| 6. The same card put back | Test, Script | S10: emptied, ejected, no alert | Pass |
| 6. One file changed (C10, D12) | Test, Script | `aSourceThatChangedAfterItsCopyIsNotDeleted`, `aSourceReplacedWhileItIsCopiedIsNotDeleted` (C9); S10: "1 file no longer matches what was copied and was not deleted.", the others deleted | Pass |
| 6. Folder source renamed away (D11) | Test, Script | S11: "No files were deleted. “ren” was removed or replaced after the import.", all 3 in the moved folder | Pass |
| 6. Library app, import window closed during the copy | Test, Script | S12: the question, still the first card's, came with a second card in; Delete refused with the D11 sentence, both cards untouched | Pass |
| 7. Ordinary imports as on `develop` | Script | S13: 9 imports per build (card, folder, delete on and off, pairs, a library that has some of the photos, `{counter:4}`): destination files and hashes, files left on the source, catalog rows and alert texts identical | Pass |
| 8. Merge with `develop` (#400) | Test, Script | `git diff origin/develop HEAD` holds only #398's files; publish suites in the full run; `test-app.sh` (it has no publish scenario); S14: 5 photos to the fake Photos library and 5 to the fake server | Pass |
| D3, D4, D7, D9, D13: the guide in each book | Script | S15: each built Help Book holds its own variant of both paragraphs and not the other's. How it reads on screen: P3 | Pass |
| D5: the importer's quit question counts copied files | Test, Script | `theSameContentTwiceIsCopiedOnceAndCounted` (`filesImported`); S5: "Files copied and checked so far: 8 of 60." | Pass |
| D8: no question during Stop and Quit | Test | `nothingIsAskedOrSaidWhileQuitting` | Pass |
| D10, C8 | Read | Record and guide wording; the price of C5 is the owner's open question in `status.md` | Pass |
| C3 | Read | Not changed, agreed by the code reviewer; needs a race between two imports | Not tested |
| C4 | Test, Script | As D5 | Pass |

The new tests can't compile against `develop` without a wrapper, so I showed
each bug in `develop`'s built apps instead (the engineer and two code reviewers
record the tests failing without the fix).

## Findings

### Q1 (Should): a pulled card can still move the standalone importer's counter

`Sources/PhotoUI/Import/CardImportModel.swift`, `startImport`:
`cardIsGone = !result.failures.isEmpty && !FileManager.default.fileExists(atPath: source.url.path)`.

**Steps.** A FAT32 image named CAMERA with 39 DNGs of 23 MB under
`DCIM/100TEST`. Standalone importer: that card as source, a local destination,
Subfolders `in`, File names `{counter:4}`, Import. When about 16 files are in
place, `hdiutil detach -force /Volumes/CAMERA`. Attach the image again and
import.

**Expected.** The counter stays; the second import finds the 16 in place and
copies 23. 39 files.

**Actual.** "Imported 16 files. 23 could not be copied.", the counter is 40,
and the second import writes `0040` to `0078`: 55 files, 39 distinct. 7 of 7
runs (one with Eject on). `develop` does the same (9 pulled, 48 files, 39
distinct).

**Cause.** A volume being force-unmounted fails reads before its mount point is
gone (measured: 12 to 33 ms, "Device not configured" while `/Volumes/CAMERA`
still existed). The files left fail within that time, the import ends, and the
folder is still there. With about 2,400 files left the run outlasts it and the
counter is kept (3 of 3; importing again then gave 3,000 distinct). A card
pulled out of a reader was not tried.

**Scope.** Only a File names template with `{counter}` in the standalone
importer (the default is `{name}`). Duplicate files, no loss.

**The test** removes the source folder before the import starts, so it can't
see this. `status.md` ("For a pulled card") and the code review ("C6 fixed") say
more than holds. A direction, not tried: test whether a file that failed is
still there, rather than the source folder. Or the owner accepts it as a known
limit, and `status.md` says so.

## Scripts

`$S` is `/private/tmp/claude-501/s/284674967493/scratchpad/qa398` (a reboot may
clear it). Each bundle was a copy with an identifier of its own
(`….qa398b` for the branch, `….qa398d` for `develop`), re-signed ad hoc, and
run as `<copy>/Contents/MacOS/<name> -ApplePersistenceIgnoreState YES
--library-root $S/libs/<run> --debug-script "…"`, never through `open`. The
importer ignores `--library-root`; every run set `import dest` first, and its
default destination pointed into `$S`. Photos came from `photobench generate`:
`fx/big` (60 DNGs, 4000x3000), `fx/pairs` (24 pairs), `fx/mixed` (4 JPEG, 1
DNG, 1 HEIC, 2 pairs). "Card images" are FAT32 images named CAMERA with
`DCIM/100TEST`, attached with `-nobrowse` only while no other copy of the app
was running.

In the importer the scripts start `wait 1;`; in the library app
`await grid; import open; wait 1;`, shown below as `OPEN;`. "out/x" is
`$S/out/x`. `T` is `import template folder in; import template file {counter:4}`
and `N` is `import template folder in; import template file {name}`.

**S1, Stop in the library app.**
`OPEN; import source $S/fx/big; import dest out/s1; T; import start; await file $S/out/s1/in/0005.DNG 60; import stop; await writes; import print; import alert; quit`
then, in a new launch:
`await grid; expect items 5; import open; wait 1; import source $S/fx/big; import print; import dest out/s1; T; import run; await writes; import print; expect library 60; quit`
Branch: "Import cancelled. Photos copied so far are in the library.", 5 files
and 5 rows, then 60 of each. `develop` (S1 and the S5 script): 10 files, 0 rows;
50 files, 0 rows.

**S2, pairs.** `OPEN; import source $S/fx/pairs; import dest out/pr; T; import start; await file $S/out/pr/in/<file> 60; import stop; quit`
with `<file>` = `0001.DNG`, `0004.DNG`, `0007.JPG`, both apps, a fresh library
each. 12 to 24 of 48 files, every DNG with its JPEG, rows equal to files.

**S3, Stop in the importer.** `wait 1; import source $S/fx/big; import dest out/s2; T; import start; await file $S/out/s2/in/0009.DNG 60; import stop; import print; import alert; quit`
then the same with `import run; import print` in place of the start and Stop.
9 files, counter still 1, then 60 distinct.

**S4, sidecars.** A preset with creator "QA Person" chosen beforehand
(importer: `defaults write … import.metadataPresets` and `import.metadataPreset`;
library: a row in `importPreset` of the scratch catalog). The S1 and S3 scripts
up to `import stop`, plus `await writes; wait 3` in the library app. Every copy
had its `.xmp` with the creator.

**S5, Stop and Quit, and closing the importer's window.**
`…; import delete on; T; import start; await file $S/out/q/in/0006.DNG 60; import terminate; import alert; import alert Stop and Quit; wait 30; quit`
Library: "Quit While Importing? | The rest is not copied." Importer: "Stop
Importing from “big”? | Files copied and checked so far: 8 of 60. The rest stay
on “big”." The same with `import close` in the importer: "13 of 60".

**S6, card pulled.** `OPEN; import source /Volumes/CAMERA; import dest out/pull; T; import start; await import 90; wait 2; import print; import alert; import alert OK; await file $S/go/pull 90; wait 3; import source /Volumes/CAMERA; wait 1; import run; wait 2; import print; quit`
A shell loop ran `hdiutil detach -force /Volumes/CAMERA` once 6 or more files
were in place (13 to 17 by the time it took effect), read the counter with
`defaults read`, attached again and touched `go/pull`. In the library app the
second `import run` had no shots (see **Not filed**).

**S7, duplicates.** Source: two JPEGs, a pair, and a copy of each JPEG.
`OPEN; import source $S/src/d2; import dest out/d2; N; import delete on; import run; await writes; import alert; import alert Delete; wait 1; import print; expect library 3; activity open; activity snapshot $S/logs/d2-activity.png; quit`
The importer's run had three JPEGs and one copy. The activity snapshot reads
"Import from “d2” / Imported 4 files. 2 duplicates were not copied." The failure
line came from a source with one unreadable file (`chmod 000`) and one copy.

**S8, C1.** The importer fills `out/c1/dated` (folder template
`{capture:yyyy}/{capture:yyyy-MM-dd}`), then the library app imports that dated
folder with the same destination and `import delete on; import run; await writes; import print; import alert; import alert Delete; …`.
Second variant: the importer with source and destination the same folder,
`import template folder` (empty), `{name}`, delete on.

**S9, C5.** `httpd` with `mod_dav` on `127.0.0.1:8765` serving `$S/dav/share`,
mounted at `$S/dav/mnt` with `mount_webdav`.
`OPEN; import source $S/dav/mnt; import dest $S/dav/share; import template folder; import template file {name}; import delete on; import run; import alert; import alert Delete; wait 2; import alert; quit`
and with source and destination swapped.

**S10, card swap.** Card images A (imported), B (same names, sizes and dates,
other bytes) and C (other names).
`OPEN; import source /Volumes/CAMERA; import dest out/c7; N; import delete on; import eject on; import run; await writes; import alert; await file $S/go/c7 120; wait 2; import print; import alert Delete; wait 4; import print; import alert; quit`
While the question was up the shell swapped A for B or C, pulled it, pulled and
re-attached it, or appended a byte to `IMG_00002.JPG`, then touched `go/c7`,
and listed every card afterwards.

**S11, renamed folder.** `OPEN; import source $S/src/ren; import dest out/ren; N; import delete on; import run; import alert; await file $S/go/ren 60; import alert Delete; wait 2; import alert; quit`
with `mv $S/src/ren $S/src/ren-moved` while the question was up.

**S12, window closed.** `OPEN; import source /Volumes/CAMERA; import dest out/c7closed; N; import delete on; import eject on; import start; import close; wait 25; await writes; import alert; await file $S/go/c7closed 120; wait 3; import print; import alert; import alert Delete; wait 4; import print; import alert; quit`
with a 39-DNG card swapped for C. A window list showed the import window close
during the copy and come back with the question as soon as the copy ended.

**S13, ordinary imports.** Per app, for a folder with `DCIM` and one with a
subfolder, delete off and on:
`OPEN; import source <src>; import print; import dest <out>; import delete <on|off>; import run; [await writes;] import alert; import alert Delete; wait 2; import print; import alert; quit`
and in the library app, four of the files first with `{counter:4}`, then the
whole card with delete on. Compared with `diff`: no difference.

**S14, publishing.** Library of 5 JPEGs.
`wait 2; selectall; import open; wait 2; import server fake start 6; import server fake fault permissions all; import server add Home fake; publish photos fake authorized; publish sheet; publish destination photos; publish start; publish wait; publish results; publish activity; publish results close; publish sheet; publish server Home; publish start; publish wait; publish results; publish activity; publish photos print; quit`
"Published 5 photos." to each. The key store was in memory.

**S15, Help Books.** The HTML under
`Contents/Resources/Help.help` of each built bundle, tags stripped, searched for
one sentence of each variant.

Not in a script's reach: `snapshot` draws the alerts blank (glass), so every
alert text above is from `import alert`.

**After the runs.** No image of mine attached (`hdiutil info`), the WebDAV share
unmounted and its server stopped, no instance of either app running, no
`.partial` or hidden file in any destination, my preference domains deleted.
Nothing in `~/Library/Application Support/Gus/Library` is newer than the start
of this pass.

## Not checked

- A real card and reader, pulled by hand (P6, P7).
- A real SMB, NFS or AFP server: WebDAV stood in.
- A volume whose facts can't be read, in an app: unit test only.
- A crash or force quit in the middle of a shot: by construction only.
- A change of time zone with a card out (C10's known limit).
- How alerts, the subtitle and the Help Viewer look (P1 to P5).

## For a person

M6 deletes files from a real card: use cards holding only throwaway shots.

### Set-up

Run these in one Terminal window. Each line is one command.

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/card-import-cancel-uncatalogued && Scripts/build-app.sh all
Q=$HOME/gus-398-qa; mkdir -p $Q/photos $Q/out-library $Q/out-importer $Q/dup $Q/inplace $Q/m5/sub
ditto "build/Gus.app" "$Q/Gus.app" && ditto "build/Gus Importer.app" "$Q/Gus Importer.app"
plutil -replace CFBundleIdentifier -string me.sesser.gus.qa398 "$Q/Gus.app/Contents/Info.plist" && codesign --force --deep --sign - "$Q/Gus.app"
plutil -replace CFBundleIdentifier -string me.sesser.gus.importer.qa398 "$Q/Gus Importer.app/Contents/Info.plist" && codesign --force --deep --sign - "$Q/Gus Importer.app"
swift run -c release photobench generate --output $Q/photos --jpeg 4 --dng 0 --heic 0
P=$Q/photos/Shoot-001
cp $P/IMG_00001.JPG $P/IMG_00002.JPG $P/IMG_00003.JPG $Q/dup/ && cp $P/IMG_00001.JPG $Q/dup/copy.JPG
cp $P/IMG_00001.JPG $P/IMG_00002.JPG $P/IMG_00003.JPG $Q/inplace/
cp $P/IMG_00001.JPG $Q/m5/one.JPG && cp $P/IMG_00001.JPG $Q/m5/two.JPG && cp $P/IMG_00002.JPG $Q/m5/sub/three.JPG
```

Start the library app only with `--library-root`, as below, never by
double-clicking the copy.

### P1 and P2 (M1, M2): the subtitle and the question

```zsh
defaults write me.sesser.gus.qa398 import.destination -string "$Q/out-library"
"$Q/Gus.app/Contents/MacOS/Gus" --library-root "$Q/lib-m1"
```

File > Import from Card or Folder, then File > Choose Folder, `~/gus-398-qa/dup`.
Turn on **Delete originals from “dup”** and import.

- **P2:** "Delete 3 files from dup?" reads as one message and wraps cleanly:
  checked, already in the library not deleted, "1 duplicate was not copied and
  is not deleted." Press **Keep Them**.
- **P1:** at the window's default size the subtitle shows all of "Imported 3
  files. 1 duplicate was not copied." with no ellipsis.

Quit, then the same in the importer (File > Choose Folder):

```zsh
defaults write me.sesser.gus.importer.qa398 import.destination -string "$Q/out-importer"
"$Q/Gus Importer.app/Contents/MacOS/Gus Importer"
```

### P3 (M3): the two Help Books

```zsh
open "$Q/Gus.app/Contents/Resources/Help.help/Contents/Resources/en.lproj/importing-from-a-card-or-folder.html" "$Q/Gus.app/Contents/Resources/Help.help/Contents/Resources/en.lproj/import-options.html"
open "$Q/Gus Importer.app/Contents/Resources/Help.help/Contents/Resources/en.lproj/importing-from-a-card-or-folder.html" "$Q/Gus Importer.app/Contents/Resources/Help.help/Contents/Resources/en.lproj/import-options.html"
```

These open the pages in the browser. The library book's Stop paragraph ends
"…importing the card again takes only the rest." and the importer's "They stay
in the destination folder." Each Import options paragraph ends with its own
variant, never both. (Help in the copy may show the installed app's book, which
has the same book identifier.)

### P4 (M4): nothing to delete, both apps

```zsh
defaults write me.sesser.gus.qa398 import.destination -string "$Q/inplace"
defaults write me.sesser.gus.qa398 import.folderTemplate -string ''
defaults write me.sesser.gus.qa398 import.fileTemplate -string '{name}'
"$Q/Gus.app/Contents/MacOS/Gus" --library-root "$Q/lib-m4"
```

Import `~/gus-398-qa/inplace` with delete on. One alert, on the import window
and in front: "Imported 3 files. 3 files were already in the destination folder
and are not deleted." No question; the subtitle reads "Imported 3 files";
`ls $Q/inplace` still shows 3. Quit, then the importer:

```zsh
defaults write me.sesser.gus.importer.qa398 import.destination -string "$Q/inplace"
defaults write me.sesser.gus.importer.qa398 import.folderTemplate -string ''
defaults write me.sesser.gus.importer.qa398 import.fileTemplate -string '{name}'
"$Q/Gus Importer.app/Contents/MacOS/Gus Importer"
```

### P5 (M5): the longest question, library app

```zsh
defaults write me.sesser.gus.qa398 import.destination -string "$Q/m5"
defaults write me.sesser.gus.qa398 import.folderTemplate -string ''
defaults write me.sesser.gus.qa398 import.fileTemplate -string '{name}'
"$Q/Gus.app/Contents/MacOS/Gus" --library-root "$Q/lib-m5"
```

Import `~/gus-398-qa/m5` with delete on. "Delete 1 file from m5?" and four
sentences that wrap cleanly and read as one message. Press **Keep Them**.

### P6 (M6): a real card

Quit the installed Gus and Gus Importer first: an inserted card opens the import
window of any copy that runs. Then:

```zsh
defaults delete me.sesser.gus.qa398 import.folderTemplate; defaults delete me.sesser.gus.qa398 import.fileTemplate
defaults write me.sesser.gus.qa398 import.destination -string "$Q/out-library"
"$Q/Gus.app/Contents/MacOS/Gus" --library-root "$Q/lib-m6"
```

For each, import a card with **Delete originals** and **Eject** on and stop at
the question. The library app never offers a photo it already has, so shoot a
few new ones for each round, or start with another `--library-root`.

- (a) Put in another card of the same camera with the same volume name, press
  Delete: "No files were deleted. “‹name›” was removed or replaced after the
  import.", and nothing is gone from that card, which stays mounted.
- (b) Pull the card, press Delete with the slot empty: the same sentence.
- (c) Pull it, put it back, press Delete: no alert, the files are deleted, the
  card is ejected.
- (d) With the card in, change one file on it, press Delete: "1 file no longer
  matches what was copied and was not deleted." Put the card in again (it is
  ejected): only that file is left.

### P7 (optional, after Q1 is fixed): a real card pulled mid-import

In the importer set File names to `{counter:4}`, start an import of a full card,
pull it when only a few files are left, put it back and import again. Every
photo is in the destination once.

### Clean up

```zsh
defaults delete me.sesser.gus.qa398; defaults delete me.sesser.gus.importer.qa398; rm -rf "$HOME/gus-398-qa"
```

After a fix, rebuild and repeat the `ditto`, `plutil` and `codesign` lines: a
rebuild does not update the copies.

## Not filed

- After a card is pulled mid-import, the library app shows an empty grid when the
  same card goes back in, until Rescan (the source is unchanged, so no new
  scan). Same on `develop`; code the branch doesn't touch; rare, nothing lost.
- With the import window closed during a copy, it came back with the question
  when the copy ended, not only with the next card as `status.md` says. Safe.
- With Eject on, a card is ejected also when a file was kept. As before.
- `Scripts/test-app.sh` has no publish scenario; publishing was checked by its
  suites and S14.
- The RAW goldens are skipped on macOS 27.3 (made on 27.2.1). Unrelated: the
  branch changes no rendering.

No follow-up issues proposed.

## Follow-up

Q1: **Fixed** (see **Second pass**). No sign-off yet.

## Second pass

Owner: qa-tester. Date: 2026-12-22. A recheck after `7c08acc3` (Q1),
`53df8b12` (C11) and the merge of `develop` with #396 and #400 (`aeb401da`).
Tested: `8d975b2d`, same Mac, macOS 27.3 (26C62), `Scripts/build-app.sh all`.
Compared with the first pass's build of `707e79fe` (before the fixes) and of
`develop` at `cd1043ec`, whose card import code is that of today's
`origin/develop` (`a38a7071`).

### Verdict

**Pass.** Q1 is fixed and C11 holds in the built importer. The neighbours, the
delete path and the merge behave as before. No new finding. P7 needs new
commands (below); P1 to P6 stand.

| Run | Result |
| --- | --- |
| Full `swift test` | 2,306 tests in 280 suites and 116 in 19, passed; 1 known issue (#346); exit 0, no retry |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed |
| `Scripts/build-app.sh all` | both bundles and their Help Books built |

### Q1: Fixed

Standalone importer, `{counter:4}`, a FAT32 card image in `/Volumes/CAMERA`,
`hdiutil detach -force` part way, attached again, imported again. Script T1.

| Card | Cut-off imports, then imported again | Files left at the pull | Result |
| --- | --- | --- | --- |
| 39 DNGs of 24 MB | 31 | 1 to 23 | 31 of 31: 39 files, 39 distinct, `0001` to `0039` |
| 3,000 JPEGs | 3 | 1,975 to 2,107 | 3 of 3: 3,000 files, 3,000 distinct, `0001` to `3000` |
| `707e79fe` (before the fix), 39 DNGs | 7 | 3 to 22 | 7 of 7 failed: 56 to 75 files, 39 distinct, counter 40 |

- The counter stayed in all 38 cut-off imports of the branch: the 34 above and 4
  whose second import had no photos to run on (next bullet).
- After a long import the card put back shows an empty grid until Rescan
  (**Not filed**). Three 3,000-file runs did not rescan, so nothing was imported
  the second time; T1 then got `import rescan`, and the three in the table used
  it. One 39-file run had no source chosen the second time, most likely because
  a `-nobrowse` image isn't in the app's card list; not seen again.
- In 10 more attempts the copy had finished before the detach took effect. No
  card was pulled, so the second import copied the card again under `0040` on,
  as `develop` does. They are not counted.
- "Eject when done" on (2 of the 31): the card put back was ejected after the
  second import.

### C11: holds

Three RAW+JPEG pairs from a folder, the last pair's RAW or JPEG padded to
500 MB, the **destination** image forced off while that file was being copied,
attached again, imported again. Script T2.

| Destination | In `/Volumes` | On a folder | Result |
| --- | --- | --- | --- |
| FAT32 | 7 | 2 | counter kept; 6 files, 6 distinct, `0001` to `0003`, the source's content |
| ExFAT | 4 | 2 | the same |
| APFS | 4 | 2 | the same |

21 of 21. (A further run, on an image made too small, kept the counter and then
ran out of space in the second import.) Before the fix (`707e79fe`) 4 of 4 and `develop` 1 of 1 moved the
counter to 4 and wrote 10 or 11 files with 6 distinct. Two ExFAT runs missed the
pull (the import had ended) and are not counted.

### The neighbours

| Case | Branch | `develop` | Result |
| --- | --- | --- | --- |
| Ordinary import of 5, then 3, both apps | `0001` to `0008`, counter 9 (library: 8 rows) | the same | Pass |
| Unreadable file third of 5, then 3 more, both apps | `0001 0002 0004 0005`, then `0006` to `0008`; counter 9 | the same | Pass |
| Unreadable file last of 5, then 3 more, both apps | `0001` to `0004`, then `0006` to `0008`; counter 9 | the same | Pass |
| Stop, importer, then again (T3) | 13 files, counter still 1; then 60 distinct, `0001` to `0060` | 14 files, the same | Pass (the counter stays, as ruled in C2) |
| Stop, library app, then again | 10 files, 10 rows, counter 11; then 60 files, 60 rows | 12 files, **0 rows** (#398) | Pass |
| Library app, card pulled, put back, Rescan, imported again, 6 runs (T4) | after the pull 26 to 36 files and as many rows; then 39 files, 39 rows, 39 distinct, no `-1` | not rerun | Pass |

In the last row the numbers have a gap where the files failed (up to `0052`), as
`status.md` says.

### The delete path

Both apps, a card of 3 photos, the card changed while the question was up (T5).

| At Delete | Result |
| --- | --- |
| Another card, same names, sizes and dates, other bytes | "No files were deleted. “CAMERA” was removed or replaced after the import."; that card unchanged and mounted, the imported one unchanged |
| The same card, put back | emptied and ejected, no alert |

### The merge with `develop`

Library app (T6): 5 JPEGs imported from a folder (5 files, 5 rows, content equal
to the sources), exposure +0.5 on one, "Published 5 photos." to the fake server,
and after a relaunch the edit and its preview were there.

### Scripts

`$S` is `/private/tmp/claude-501/s/284674967493/scratchpad/qa398b` (its
`scripts/` and `logs/` hold the drivers and every run; a reboot may clear it).
Each bundle was a copy with an identifier of its own, re-signed ad hoc, run as
`<copy>/Contents/MacOS/<name> -ApplePersistenceIgnoreState YES --library-root
$S/libs/<run> --debug-script "…"`, never through `open`. `<out>` is a folder of
the run, `<go>` a file the driver creates when it has changed the volume.

**T1, card pulled** (`scripts/q1.py`). The driver detaches the card when N files
are in place (6 to 26; 600 for the large card) and attaches it again before
`<go>`.

```
wait 1; import source /Volumes/CAMERA; import dest <out>; import template folder in; import template file {counter:4}; import eject off; import start; await import 200; wait 2; import print; import alert; import alert OK; await file <go> 200; wait 3; import source /Volumes/CAMERA; import rescan; wait 3; import print; import run; await import 250; wait 2; import print; import alert; quit
```

**T2, destination pulled** (`scripts/c11.py`).

```
wait 1; import source <pairs>; import dest <volume>/shoot; import template folder in; import template file {counter:4}; import start; await import 200; wait 2; import print; import alert; import alert OK; await file <go> 200; wait 2; import dest <volume>/shoot; import run; wait 1; import print; import alert; quit
```

**T3, Stop** (`scripts/neighbours.py <who> stop`); the library app starts with
`await grid; import open; wait 1;` and has `await writes;` after `import stop`
and `import run`.

```
wait 1; import source <60 DNGs>; import dest <out>; import template folder in; import template file {counter:4}; import start; await file <out>/in/0005.DNG 60; import stop; import print; import alert; import alert OK; await file <go> 60; import rescan; import run; import print; import alert; quit
```

The ordinary and unreadable-file runs (`neighbours.py <who> full|unreadable`)
are the same with `import run` twice, on two source folders.

**T4, library app, card pulled** (`scripts/libpull.py`).

```
await grid; import open; wait 1; import source /Volumes/CAMERA; import dest <out>; import template folder in; import template file {counter:4}; import start; await import 200; await writes; import print; import alert; import alert OK; await file <go> 200; wait 2; import source /Volumes/CAMERA; import rescan; wait 2; import print; import run; await writes; wait 1; import print; import alert; quit
```

**T5, card swap** (`scripts/swap.py`); the library app starts and waits as in
T3.

```
wait 1; import source /Volumes/CAMERA; import dest <out>; import template folder in; import template file {name}; import delete on; import eject on; import run; wait 1; import alert; await file <go> 120; wait 2; import alert Delete; wait 4; import print; import alert; quit
```

**T6, merge** (`scripts/merge.py`).

```
await grid; import open; wait 1; import source <src>; import dest <out>; import template folder in; import template file {name}; import run; await writes; import print; import alert; import close; await grid; expect library 5; await keyboard; focus IMG_00023; loupe; await loupe; await render; expect adjust exposure 0; adjust exposure 0.5; await render; await writes; expect adjust exposure 0.5; expect preview yes; grid; wait 1; selectall; import open; wait 2; import server fake start 6; import server fake fault permissions all; import server add Home fake; import close; wait 1; publish sheet; publish server Home; publish start; publish wait; publish results; publish activity; publish results close; quit
await grid; expect items 5; focus IMG_00023; loupe; await loupe; await render; expect adjust exposure 0.5; expect preview yes; quit
```

**After the runs.** No image attached (`hdiutil info`), no instance of either
app running, nothing in `~/Library/Application Support/Gus` newer than the start
of this pass, my preference domains deleted (empty plists remain).

### Not checked

- A real card and reader (P6, P7). The images were attached with `-nobrowse`,
  which the app's card list skips, so each was chosen by its path.
- A real SMB, NFS or AFP destination that drops.
- `develop`'s library app with a pulled card: first pass (S6), not rerun.

### For a person, after this pass

P1 to P6 and the set-up stand as written; the set-up builds this tip. I ran its
file lines in scratch, and the alerts of P2, P4 and P5 read as described. The
Clean up line also covers P7.

**P7 replaces the one above** (optional; a real card pulled mid-import, no M
number). Quit the installed Gus and Gus Importer first. Run each line:

```zsh
Q=$HOME/gus-398-qa; mkdir -p $Q/pull
defaults write me.sesser.gus.importer.qa398 import.destination -string "$Q/pull"
defaults write me.sesser.gus.importer.qa398 import.folderTemplate -string ''
defaults write me.sesser.gus.importer.qa398 import.fileTemplate -string '{counter:4}'
"$Q/Gus Importer.app/Contents/MacOS/Gus Importer"
```

With **Delete originals** off, import a full card and pull it when only a few
files are left. Put it back; if the grid is empty, press **Rescan** in the
toolbar; import again. Then:

```zsh
ls "$HOME/gus-398-qa/pull" | wc -l
shasum "$HOME/gus-398-qa/pull"/* | awk '{print $1}' | sort -u | wc -l
```

Both numbers are the number of photo and video files on the card.

### Not filed

- The importer, like the library app (first pass), shows an empty grid when a
  card pulled mid-import goes back in, until Rescan. `develop` does the same
  (1 run, 3,000 files); code the branch doesn't touch; nothing is lost.
- A destination forced off mid-copy keeps the hidden `.partial` file, and the
  next import leaves it there. It takes the space of one file. `develop` does
  the same.

No follow-up issues proposed.

## Owner sign-off (2026-12-23)

The owner signed off on #398 at `75c0c781` (source as QA's second pass tested it, `8d975b2d`), after being given the
hand checks P1, P2, P4, P5 and P6. Recorded as the owner's word, without a result per check; P3 (the Help Book pages)
and the optional P7 were not asked for.

Accepted with the sign-off: the card-swap deletion bug (C7, on `develop` too) is fixed on this branch; in the
standalone importer, re-running a stopped import to a network drive leaves the already-copied files on the card (C5);
a file left out as a duplicate is never deleted with the originals; and the known limits in `status.md` (an edit that
keeps a file's exact size and date while the question is up isn't noticed; a FAT32 card put back after a time-zone
change keeps every file; a read error on the last file looks like a pulled card; a full destination disk still moves
the importer's counter on).

Not checked by anyone: a real SMB, NFS or AFP destination that drops. #275 stays open for its Immich half.
