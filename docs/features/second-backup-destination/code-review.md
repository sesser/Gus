# Checked backup copy on card import: code review

Owner: code-reviewer. Date: 2026-12-28. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/second-backup-destination`, 30cdc9a0..1d3e8549. Build and
tests: `swift build` clean; `swift test` passes, 2406 tests in 289 suites (1
known issue, #346) and 186 tests in 25 suites. The CI toolchain build, the
bundles and `Scripts/test-app.sh` were not run again.

## Verdict

Not ready. The copying itself is sound: I found no way for an original to be
deleted without both copies checked. But the summary can say "Every photo and
video on “‹card›” is backed up" when that is not so (C1, C2), and that sentence
is what the person erases a card on.

## Findings

C1 to C6 were each reproduced with a throwaway test in a copy of the branch
outside the repository.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Blocker | `BackupSummary.swift:167`; `CardImportModel.swift:18-20`, `:414` | `everythingBackedUp` is said of the whole card, but a card is scanned only below `DCIM`, and only for the extensions in `SupportedFormats`. Nothing counts the rest. | Card with `DCIM/100MSDCF/a.JPG`, `DCIM/100MSDCF/b.PEF` and `PRIVATE/M4ROOT/CLIP/C0001.MP4` (where Sony cameras put their videos), backup on a disk of its own: checkmark, `leftOut` 0, "Every photo and video on “Card” is backed up." The backup holds `a.JPG` alone. The footnote speaks of camera settings, not videos. The wording needs the designer (CQ1). | R7; design §9.3 line 7 |
| C2 | Should fix | `BackupImport.swift:151-180` | `startBackupImport` re-reads the shots after the folder check, but only a change of folder, source or destination sends it round again, not a rescan. A rescan (⌘R, or Show Videos) during the check empties `shots`; `apply(look)` then puts back the old coverage, so the action is an enabled `.backUp(n)` and an import of no shots runs. | Library app, a card whose 3 photos are in the library, Import pressed, rescan while the folder is checked (a sleeping disk makes that seconds): "All 0 files in this import are backed up", "Every photo and video on “Card” is backed up.", and the backup folder is empty. 5 of 5 runs. Besides fixing the start, a report with nothing covered should never give `everythingBackedUp`. | R7 |
| C3 | Should fix | `BackupImport.swift:145-180`; `BackupSection.swift:133`; `CardImportModel.swift:324-334`; `LibraryModel.swift:1214` | The start is not tied to the source it was pressed for. A card that mounts while the same-disk question is up (or during the check) becomes the source, and Import Anyway then imports that one, with the disk question skipped. | Question asked about "Card", a second card mounted, Import Anyway: everything on "Second" was imported, nothing from "Card". If the backup folder is on the new card's disk, the person was never asked about that. Stop when the source or its shots are not those the person pressed Import for. | R5; design §4 |
| C4 | Should fix | `BackupFolder.swift:104-108`; `CopyImporter.swift:496`, `:508` | A file found in the backup folder is compared with the source and with `item.copy`, but `copy` is nil for library files, so a hard link to the library's own copy counts as a backup. | Library photos in the destination, the backup folder filled with hard links to them (`cp -l`, `rsync --link-dest`), Back Up: 4 backed up, 4 already there, none missing, with one physical file each. `oneFileIsNeverTwoCopies` covers only the run without a catalog. The library copy is at the same path under the destination, so that is what to compare with. | Design §13 rule 1 |
| C5 | Should fix | `CardImportModel.swift:562` | The importer keeps `{counter}` only when a file is not backed up, not when one failed at the destination and its backup arrived. The sheet then says to import again. | File names `{counter:3}`, 3 photos, the second fails at the destination: the counter goes to 4. Importing again, as the sheet says, leaves 5 files in the destination and 6 in the backup folder for 3 photos. The advice in the sheet (same job code, same day) doesn't prevent it. `backup?.isComplete == false` in place of the `notBackedUp` test does. R16 as worded doesn't ask for this; the sheet's promise does. | R10, R16; design §9.3 |
| C6 | Nit | `CopyImporter.swift:409`, `:640-643` | When cataloging a shot fails, its new copies are removed, but `didCopy` has already counted them. | Insert refused for the pair b.DNG + b.JPG: neither is at the destination, and only `c.JPG` is listed under "Not copied to the destination". The headline and "Don't erase" are still right. | R7; design §9.1 |

## Questions

- **CQ1 (designer, with C1).** What should the summary say about a card? Either
  look for photos and videos outside `DCIM` and in formats the import doesn't
  read, and count them as not covered, or limit the sentence to what the import
  looked at. The user guide says to erase a card only when the summary says that
  every photo and video on it is backed up, so it follows the ruling.

RQ1 and DQ1 to DQ6 in `status.md` match the code.

## Checked and fine

- **R6.** A source is in `verifiedSources` only when it landed at the
  destination, was cataloged (library app) and `isBackedUp`; a twin counts only
  through content secured in this run. Its size and date are taken before the
  first read and compared again before deleting. A stopped or cut-off import
  asks nothing.
- **Verification.** The backup copy goes through the same `copySteps` as the
  primary: written to a hidden name, synced, read back with `F_NOCACHE`,
  hashed, then moved. Files found in place are read with `F_NOCACHE` too.
- **R3.** `moveItem` does not replace; names are free in both folders, or
  reported as taken.
- **R13, design §13 rule 2.** Folders below the backup folder are made one at a
  time, so the folder itself is never made again; inode and volume are checked
  before and after each copy. Tested with a real disk image.
- **R4.** Links, letter case, a destination not made yet and two mounts are
  handled; library photos are found by the catalog's path and by where it leads.
- **R9 and quit.** With a backup nothing within a shot checks for cancellation,
  and catalog calls run outside the cancelled task. `MainActorWait` with an idle
  limit gives up only after 10 s in which `work` stands still; it is tested with
  a stand-in clock. A quit that gives up leaves at most a hidden temporary file.
- **R11, R14.** Only destination paths reach the catalog and the sidecars.
- **No fork.** Both apps use the same `CardImportModel`, `CopyImporter` and
  window. Without a backup folder the copy path behaves as before.
- **Concurrency.** The folder check, coverage and copying run off the main actor.
- **Determinism claim in `status.md`.** The structural argument holds.
  `BackupImportModelTests` is nested in `CardImportModelTests`, whose
  `.serialized` trait covers child suites. Two tests in the target set
  `QuitGuard.allowsQuit`, both in there, and none calls `QuitGuard.ask`. The one
  other suite that makes a `CardImportModel`, `UnreadableSourceTests`, starts no
  import. No run count was made: one full run here passed.
- **Strings.** 81 new keys, none removed or changed.

## Not filed

- A copy cut off by an unplugged backup disk leaves its hidden `.partial` file
  there, and no later run removes it. It is never under a final name.
- When a file fails at the destination in an import without a backup, the
  importer's counter advances as in C5. That is how `develop` behaves.

## Follow-up

### Second pass (2026-12-28)

Reviewed: 1d3e8549..a9ea0520, fixes in cdd62065 and 72170549. `swift test`
passes: 2409 tests in 289 suites (1 known issue, #346) and 198 in 25. The app
was not launched, and the CI toolchain build and the bundles were not run again.

**Verdict.** C1 to C6 are fixed. Not ready for QA yet: C7 and C8 below are new,
both small and both from the fixes, and the designer's second pass has F1, F8
and F9 open. Nothing found copies, deletes or vouches for the wrong files.

| # | State | Commit | Without the fix |
|---|---|---|---|
| C1 | Fixed, as design §16.8 rules | 72170549 | `theSummarySpeaksOnlyOfWhatTheImportReads` fails |
| C2 | Fixed: a rescan drops the Import, and a run that covers no file never says backed up | 72170549 | `aRescanDuringTheCheckDropsTheImport` fails |
| C3 | Fixed: the source is held, an answer counts for its own press, and the volume is compared | 72170549 | Each of the three tests fails |
| C4 | Fixed | cdd62065 | `aHardLinkToTheLibrarysCopyIsNotABackup` fails |
| C5 | Fixed | 72170549 | `aRunThatLeavesFilesNotCopiedKeepsTheImportersCounter` fails |
| C6 | Fixed | cdd62065 | `copiesTheLibraryRefusesAreNotCounted` fails |

The last column was seen, not read: in a copy outside the repository each fix
was taken out alone and its tests run. The same holds for the tests of F1, F2
and F4, and for the two of §16.9, which `status.md` says had not been run that
way: `aRunThatCoversNothingIsNoBackup` fails without the headline, the warning
or the verdict condition, `aRunThatCoversNothingSaysSo` without the headline or
the Activity line.

#### New findings

Both were reproduced with throwaway tests in that copy.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C7 | Should fix | `BackupImport.swift:191-206`; `CardImportModel.swift:188-199` | While the folder is checked, nothing the person does releases the hold. Turning the backup off, or choosing another backup folder, takes effect only when the running check returns. | Import pressed with the backup folder on a share that has stopped answering, or a sleeping disk. Source, Rescan, Show Videos, selection and Import are dimmed for as long as the system waits. With the backup turned off, `holdsSource` is still true and another card can't be shown; the same after choosing another folder. Before 72170549 the source could still be changed. `review.md` says that turning the backup off drops the Import; it doesn't. Dropping the start (`dropBackupStart`) there does it. | Design §16.10 |
| C8 | Should fix, after CQ2 | `CardImportModel.swift:91`, `:829-830` | The subtitle is cleared whenever another source takes over, and after an eject `refreshSources()` takes any ejectable volume, card or not. | Importer, no backup folder, Eject on, an ejectable disk connected (a USB disk or a mounted disk image, perhaps the destination itself): the import succeeds, the card is ejected, the disk becomes the source, and nothing says that anything was imported. The importer has no Activity item, so the subtitle was the only message. On `develop` it stays; with line 91 taken out the test passes. | Design review F1 |

#### Question

- **CQ2 (designer, with C8).** What should the importer say after an import
  without a backup when another volume becomes the source? For example, keep
  the line when the app chose the next source itself after an eject and the
  line has no "Backup complete", or name the card in it.

#### The hold, checked

- It ends when copying starts, on a refusal's or the question's answer, on an
  error, and when the source changes or is scanned again. The one gap is C7.
- An unanswered question with the window closed keeps the hold; it is asked when
  the window opens, and a new press replaces it.
- A card that mounts is listed only. One that is pulled drops the Import: at
  once in the importer, through the volume check on the answer in the library
  app. A swap for a card of the same name is caught by that check.
- The volume check, the plan and the start of the copy run without a suspension
  between them, so no mount, rescan or click comes in between.
- The designer's F8 agrees with the model: with the question up, the state
  behind File ▸ Import Selected Photos is enabled, and a second press asks a
  second question. Whether Return reaches the menu under the alert was not tried.
- The designer's reopened F1 (a card of the same name) is right from the code.

#### Determinism

The structural argument in `status.md` still holds: the new model tests are in
the same serialized suite, and waits are on state or on gates the test opens.
The new core tests use folders and a catalog of their own. As a bound only, 5
runs of the model suite in a row passed.

`anHDRClipAfterAnEmptyEditExports`: nothing in this diff can plausibly cause it.
In PhotoCore only three `CardImport` files changed, and the video exporter uses
none of them. The three core tests added share no files or state with it; they
add a few seconds of load at most. It passed in the full run here. Its cause is
unknown.

#### Not filed

- `aCardMountedDuringTheQuestionDoesNotTakeOver` reads `model.shots[0]`
  unchecked, so without its fix it ends the whole test process instead of
  failing alone.

### Third pass (2026-12-28)

Reviewed: a9ea0520..HEAD (b7d27319) for `Sources/`, `Tests/` and the user
guide; fixes in 078e73e7 and 2fd4abec. `swift build` is clean and `swift test`
passes: 2409 tests in 289 suites (1 known issue, #346) and 206 in 26. The app
was not launched, and the CI toolchain build, the bundles and
`Scripts/test-app.sh` were not run again.

**Verdict.** C7, C8, F1, F8 and F9 are fixed. Not ready for QA yet, for one
small reason: C9, a gap between the C7 and F1 fixes. Once it is fixed with a
test, the branch is ready for QA from this side; C10 is a nit and need not hold
it.

| # | State | Commit | Without the fix |
|---|---|---|---|
| C7 | Fixed, as design §16.14 rules | 2fd4abec | `changingWhereTheCopiesGoDropsTheImport` fails, for the checkbox and for the folders |
| C8 | Fixed, as design §16.13 rules | 2fd4abec | `theLineNamesTheEjectedCard` fails |
| F1 | Fixed, apart from C9 | 2fd4abec, 078e73e7 | Each part taken out alone (the look in `refreshSources`, the clearing in `rescan`, the volume in `say`, the cache key) fails its test in `status.md` |
| F8 | Fixed: the menu item goes by `holdsSource` | 2fd4abec | `aCardMountedDuringTheQuestionDoesNotTakeOver` fails |
| F9 | Fixed, as design §16.12 rules | 2fd4abec | `aRunThatCoversNothingSaysSo` fails |
| Extra: Cancel shows a swapped card | Correct | 2fd4abec | `cancelAfterTheCardWasSwappedShowsIt` fails |
| Extra: a replaced scan leaves the new one's state alone | Correct | 2fd4abec | `theLineNamesTheEjectedCard` fails |

The last column was seen, in a copy outside the repository.

#### New findings

Both were reproduced with throwaway tests in that copy.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C9 | Should fix | `BackupImport.swift:193-195`; `CardImportModel.swift:190-197` | Changing the backup or the destination drops the Import and its hold, but doesn't look whether another card took the source's place meanwhile, as Cancel does (`dismissBackupAlert`). `refreshSources` skipped that look because of the hold, and nothing repeats it. | Library app: Import pressed, the backup disk is slow to answer, the card is swapped for one of the same name, the backup is turned off. The window still lists the first card's a, b, c; the second holds b, c, x. Import then copies the second card's b and c by the first card's list (so with its capture dates) and says "Imported 2 files. 1 could not be copied."; x is not imported. The stale list is the same after choosing another backup folder or destination, but with a backup on the next Import's check catches it. `showCardInPlace()` after the drop, in those callers and not in `dropBackupStart` (which `rescan` calls), should do it; not tried. The `catch` in `check` ends the hold without a look too. | Design §16.10, §16.14; design review F1 |
| C10 | Nit | `ImportCell.swift:433-463` | The thumbnail is stored under the size and date from the scan, whatever file is at the path when it is read. | A cell of card A loads while card B is in its place (scrolling during the hold, or with the window not told of the swap). B's picture is kept as A's, and A shows it when it is put back, until the cache is emptied or the app quits. Storing it only if the file still has the key's size and date after the read avoids it. | Design review F1 |

#### Checked and fine

- **Cache bound.** Still emptied above 4000 entries; the key change only means
  that a swapped card's old entries stay until then. A changed file has another
  key, so apart from C10 no stale entry is served. A cell cancels its load and
  clears its picture when the file under the same path changes.
- **Card identity.** Nothing at the source's place is not another card, and
  `source`'s `didSet` clears the scanned volume, so a change of source scans
  once. `refreshSources` on the same card scans nothing and keeps the line.
- **Drop while a question is up.** The answer then does nothing, as §16.10 says.
- **User guide.** The new paragraph matches the behavior and is in both books.
- **Determinism.** The structural argument holds for the new tests: the model
  tests are in the same serialized suite, and all wait on state, tasks or gates.
  As a bound only, 5 runs of the model and thumbnail suites in a row passed.

### Fourth pass (2026-12-28)

Reviewed: dbbc8cae..HEAD (2977af15) for `Sources/` and `Tests/`; fixes in
cbdeecbc and 7fd43d01. `swift build` is clean and `swift test` passes: 2409 tests
in 289 suites (1 known issue, #346) and 209 in 26. The app was not launched, and
the CI toolchain build, the bundles and `Scripts/test-app.sh` were not run again.

**Verdict.** C9, C10 and F10 are fixed, and there are no new findings. The branch
is ready for QA from this side.

| # | State | Commit | Without the fix |
|---|---|---|---|
| C9 | Fixed | 7fd43d01 | `theEndOfTheHoldShowsASwappedCard` fails: for the backup turned off, for both folders, and for the failing check, each with its own part of the fix taken out |
| C10 | Fixed | cbdeecbc | `aThumbnailReadFromAnotherCardIsNotKept` fails. `aThumbnailIsKept` fails when nothing is ever kept |
| F10 | Fixed; confirmed for the designer, both calls | 7fd43d01 | `aCardWithTheSameNameIsANewSource` fails for a mounted volume, with and without a backup |

The last column was seen, in a copy outside the repository. No test covers
`ImportWindow`'s mount receiver calling `volumeDidMount()`: it was read here, the
engineer's scripted run covered it, and M10 checks it in QA.

#### Checked and fine

- **A mount while an Import is held or copying.** `volumeDidMount()` does nothing
  to it: `showCardInPlace` stops at `holdsSource`, and `refreshBackup` touches
  neither the Import nor its check. Throwaway tests in the copy mounted a volume
  during the check, with the same-disk question up and while copying, the last two
  with another card in place. The Import and the list stayed. The answer to the
  question then copied nothing and showed the new card; the other two finished
  complete. With the `holdsSource` guard taken out, the question and copying cases
  fail, and so do `cancelAfterTheCardWasSwappedShowsIt` and
  `theEndOfTheHoldShowsASwappedCard`.
- **Any other volume mounting.** The same card, or nothing at the source's place,
  causes no scan and keeps the picks and the line. With a server as the source
  there is no card to look at.
- **Setting on, or the importer.** Two observers now look at the same card. The
  first scan records its volume, so the second look does nothing.
- **The end of the check.** When it goes on to copy, the look at the end does
  nothing, since the copy holds the source. A dropped Import's late answer is
  still ignored.
- **Thumbnails.** The size and date are read off the main thread, once for each
  picture read, with the tolerance the importer uses for dates.
- **Determinism.** Structural argument: the model tests are in the serialized
  suite and wait on a gate, a task or state; the thumbnail tests each use their
  own cache and folder, and set the dates they compare. As a bound only, 20 runs
  in a row of both suites passed.

#### Not filed

- A cell that loaded the second card's picture during a hold keeps showing it if
  the first card is put back, until the cell is reused or the grid is scanned
  again. Only the picture is wrong, and only after two swaps.

### Fifth pass (2026-12-28)

Reviewed: 6d3c0157..4b108b23 for `Sources/`, `Tests/` and the user guide:
0fec940f (links), bb900ad3 (QA Q1), cff8dde3 (R17, R18). `swift build` is clean
and `swift test` passes: 2420 tests in 290 suites (1 known issue, #346) and 216
in 26. The app was not launched, and the CI toolchain build, the bundles and
`Scripts/test-app.sh` were not run again. The design review's fourth pass
(801fbd63, docs only) came in meanwhile; its F11 and F12 are open too.

**Verdict.** Not ready for QA yet: C11 and C12 below are small, and both are
about the end of an import. R17, R18 and the link fix do what the PRD and the
design say. I found no way for the summary, the subtitle or Activity to say the
backup is complete while the look is unfinished or has found something, and no
way for it to change what is copied or deleted.

#### New findings

Both were reproduced with throwaway tests in a copy outside the repository.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C11 | Should fix | `CardImportModel.swift:648`, `:661`, `:698-701`; `BackupImport.swift:39` | The end of an import waits for the look with no limit, and Stop doesn't end the wait. Only Stop and Quit cancels the look. | Library app, 3 photos in both folders, the look held: after Stop the import still runs, the toolbar says "Stopping after this photo…" with no photo in progress, and the library lists no project. When the look ends, the question to delete the 3 originals comes up, though Stop was pressed. The scan usually leaves the look little to do, but the look also goes into packages, which the scan passes over, and a network folder that stops answering holds it until the system gives up. From the code, cancelling alone frees a slow look (it checks every 512 entries) but not one stuck in a system call: the wait itself has to end. The summary then says that some of the source can't be read, which §16.8 already provides for. | Design §7.2, §8.2, §16.8 |
| C12 | Should fix | `CardImportModel.swift:672` | After a Stop or a failed import the library app refreshes only its projects and counts, not its volumes or the list on screen. So Q1 is fixed for the sidebar only. | Stop an import into the existing project that is on screen, on a disk the library had no photos on: the project's count is 2 (1 without a backup), the grid shows 0, and after a reload the photos are listed as offline, though the disk is there. They stay so until a disk is mounted or unmounted, another import ends or the app starts again. The same on `develop`, by its code. With `didFinishCopyImport(error.result)` there, as a pulled card already gets, the test shows the photos, online. That also selects the project, as after a finished import. | QA Q1 |

#### Without the fix

Each piece was taken out alone in that copy and four suites run
(`BackupImportModelTests`, `BackupImportTests`, `BackupSummaryTests`,
`UnlistedFilesTests`).

| Taken out | Fails |
|---|---|
| The regular-file test | `aLinkToTheSameContentIsNotABackup` |
| The task of its own in `tellLibrary` | `aStoppedImportIsCompletedByTheNext`, `aStopDuringTheLastPhotoShowsTheImport`, `aStoppedServerImportUpdatesTheLibrary` |
| R17's condition | `theLibraryAppWarnsOfASecondCopyOnlyWhenOneCanCome` |
| The line on unlisted photos | `photosTheImportDoesNotListAreWarnedAbout` and five more |
| Unlisted photos making the row a warning | `photosTheImportDoesNotListAreAWarning` and two more |
| The wait for the look | `theLookThroughTheCardDoesNotHoldUpTheCopy` and ten more |
| An unfinished look counting as unreadable | `aLookThatFailedOrAStopIsSaid` |
| A running import keeping its own look | `theLookBelongsToTheScannedSource` |
| Passing over Photos libraries | `aPhotosLibraryIsNotLookedInto` |
| A rescan dropping the look | No result: the run hung and was cut off after 560 s |

#### Checked and fine

- **What the look touches.** It lists folders and asks for each match whether it
  is a regular file. It opens and writes nothing, and doesn't follow links below
  the source.
- **A card pulled during the look.** A FAT32 image detached by force 0 to 320 ms
  after the look began, 10 times: each time the look had either finished, with
  the right answer, or said that it couldn't read everything.
- **Who owns a look.** Every change of source, a rescan and a swapped card go
  through `rescan`, which drops it. Turning the backup off drops it too. The
  running import's own look is never cancelled by these. A look that is missing
  when copying starts is started then.
- **Deletion and ejecting** come after the look, also when it is slow, and only
  for files with both copies checked. What the look finds plays no part in them.
- **R17** matches the PRD: the library app, a token in the folder or file name
  template, and a file with a checked backup copy and no destination copy, copies
  the catalog refused included. The importer's line is unchanged.
- **What is listed and copied** is unchanged: `FileScanner.scan` and
  `CopyImporter` are not in the diff.
- **Strings, release bundles.** Both new strings are in the catalog. No code only
  for the script was added.
- **Determinism.** Structural argument: the new model tests are in the serialized
  suite and wait on gates, tasks or state; the look's tests use folders of their
  own. As a bound only, 5 runs in a row of 32 of the model tests passed.

#### Not filed

- With the destination on the source, outside `DCIM`, "They are not backed up" can
  be untrue of earlier imports there that are. It errs on the safe side.
- On a card, photos in the app's own formats inside a package in `DCIM` are
  neither listed nor warned about, as §16.15 accepts for a folder. I know of no
  camera that writes them.

### Sixth pass (2026-12-28)

Reviewed: aa64487d..4e3cec9b, fixes in 247b02e4. `swift build` is clean and
`swift test` passes: 2421 tests in 290 suites (1 known issue, #346) and 220 in
26. The app was not launched, and the CI toolchain build, the bundles and
`Scripts/test-app.sh` were not run again.

**Verdict.** C11, C12, F11 and F12 are fixed, and there are no new findings from
this side. QA waits for one thing: the designer's fifth pass (e468f590) came in
meanwhile with F13, the status text during the wait. It changes source, so it
needs a short confirmation here first.

| # | State | Without the fix |
|---|---|---|
| C11 | Fixed. Stop ends the wait at once, and nothing is asked, deleted or ejected; otherwise it ends after 60 s (design §16.17) | Not ending on Stop: `aStopEndsTheWaitForTheLook` fails. Such a Stop not taken for one: that test and `aStopDuringTheLastPhotoShowsTheImport`. No limit: `theWaitForTheLookHasALimit` |
| C12 | Fixed, stopped and failed, with and without a backup | Only the projects refreshed: `theLibraryShowsWhatAnUnfinishedImportCopied` fails in all four cases. The project selected with nothing copied: `aStopInTheFirstPhotoSelectsNoProject` |
| F11 | Fixed; confirmed for the designer | `photosTheImportDoesNotListAreAWarning` and three more |
| F12 | Fixed; the sentence is word for word §16.15's, in both books | "Both books say that an import passes over a Photos library" |
| A rescan dropping the look (no result in the fifth pass) | Tested | `theLookBelongsToTheScannedSource` fails, and no longer hangs |

The last column was seen, each part taken out alone, in a copy outside the
repository.

#### Checked and fine

- **A look that answers after the limit.** The summary keeps what it had when the
  wait ended. In a throwaway test the look answered, finding nothing, while the
  deletion question was up: the summary still said that some of the source can't
  be read, without "Backup complete", and the scan after it started a new look.
- **A second import started while the library takes in a stopped one.** Tried
  with the library held at that point: the first one's summary comes up while the
  second copies. The second keeps its own plan and look, ends complete with
  nothing copied twice, and its summary replaces the first one's.
- **The library window showing something else.** After a Stop or a failure it now
  goes to the import's project, as after a finished import, and stays where it is
  when nothing was copied. The refresh runs in a task of its own.
- **Stop and Quit.** Both ways to quit cancel the import first, which ends the
  wait, so dropping the separate cancel in `waitUntilStopped` loses nothing.
- **The two changed tests.** `aStopDuringTheLastPhotoShowsTheImport` follows design
  §16.17 and now also checks that nothing is asked or deleted. The help test lets
  only the words "a Photos library" through.
- **Determinism.** Structural argument: the new tests wait on gates, tasks or
  state, in the serialized suite, and the limit is zero or an hour, never raced.
  As a bound only, 20 runs in a row of 38 of the model tests passed.

#### Not filed

- For the sign-off: without a backup folder, too, the library window now goes to
  the import's project after a Stop. On `develop` it stays where it is.
- A look stuck in a system call keeps its thread until the system gives up. The
  scan of such a source does the same.

### Seventh pass (2026-12-28)

Reviewed: afeff5d6..0be1b32a, the fix in c790e85a. `swift build` is clean and
`swift test` passes: 2421 tests in 290 suites (1 known issue, #346) and 220 in
26. The app was not launched, and the CI toolchain build, the bundles and
`Scripts/test-app.sh` were not run again.

**Verdict.** F13 is fixed, confirmed for the designer, which closes the design
review. No new findings. The branch is ready for QA from this side.

| Part taken out alone, in a copy outside the repository | Fails |
|---|---|
| The line | `theLookThroughTheCardDoesNotHoldUpTheCopy` |
| Stop's line coming first | `aStopEndsTheWaitForTheLook`, both apps |
| Clearing the flag after the wait | `theLookThroughTheCardDoesNotHoldUpTheCopy` |

- **Words and place.** "Looking for other photos and videos…" is §16.17's text
  exactly, in the code and in the catalog. The toolbar and the Activity row both
  read it from `progressDetail`, in place of the file count and after Stop's
  line. The bar is unchanged, so it is full after a finished copy.
- **The flag.** It is set in one place, only when the look has no answer, and
  cleared on the next line after the wait. That wait can't throw and always
  returns: on an answer, after 60 s or on Stop. A finished and a failed import
  both go through it, and a change of source doesn't touch it. No other import
  can start before it is cleared, and without a running import no line shows.
- **With files not backed up** the triangle stays beside the new line and the
  count is away until the wait ends. §16.17 puts the line in place of the file
  count, and the summary then names the files.
- **After a failure** that ended the import early the line shows over a bar that
  isn't full. §16.17 doesn't change the bar, so this is as ruled.
- **Determinism.** Structural argument: the changed tests wait on the flag, with
  the look held by a gate. As a bound only, 5 runs in a row of the suite passed.
