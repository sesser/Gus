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

None yet.
