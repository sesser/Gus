# Smaller integrity items: code review

Issue: #401. Owner: code-reviewer. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/audit-smaller-integrity`, `06ace366`..`6e7679f8` (8 commits, all signed).
Build and tests: `swift build --build-tests` passes; one full `swift test` passes
(2256 + 104 tests, 0 failed, the 1 known issue is #346).

## Verdict

**Back to the engineer**, for two Should findings; no Must. All seven parts do
what the issue asks, and nothing found loses a photo, a sidecar or a file that
isn't the app's. C1 is a small regression the branch introduces in part 5. C2 is
a gap left in part 6.

## Findings

### Part 5: preset writes

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should | `Sources/PhotoApp/Model/PresetLibraryModel.swift:103` | Each change saves a whole preset row copied from the list, and the list is now read again only when the write chain is empty. While an earlier write runs (a paste onto many photos), the list stays old, so the next change to the same preset is built from the old row and undoes the previous one, with no warning. | With a write held on the chain: rename "Bright" to "Renamed", then **Move To** "Other". Saved on the branch: `Other/Bright` (the rename is lost). With `develop`'s file and the same steps: `Other/Renamed`. Two **Include** toggles in a row build their second row from the same old list. | A change made is saved, or said |

Possible fixes: make each write change only its own field on the row as the
catalog holds it when the write's turn comes, or put the change in `presets` at
once and let `refresh` correct it. The second also makes rename, move and delete
show at once while the chain is busy (manual check M2). Needs a test: two
different changes to one preset behind a held write.

### Part 6: unreadable folders

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C2 | Should | `Sources/PhotoCore/Import/Importer.swift:111`, `Sources/PhotoApp/Model/FolderImportModel.swift:200` | A folder import counts an unreadable folder as one failure and names it only in the system log. | A folder of 4,000 photos with a locked subfolder of 500 ends with "Imported: 3500. … Could not import: 1." That reads as one bad file. `status.md` gives "it is named" as the expected behavior, and only the import window does that. `summary.failures` already has the paths; `FolderImportQueue.record` keeps only the count. | Issue item 6; Bug section, part 6 |

### Part 2: metadata refresh

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C3 | Nit | `Sources/PhotoCore/Metadata/StaleMetadataRefresh.swift:54` | "Out of reach" is tested on the file, so a master deleted in the Finder on a mounted disk stays due for good. | After a reader update, every such master is sent to ExifTool and then ImageIO again at each launch and each volume change, with an error in the log each time. Before, it was tried once. Testing whether the volume is still mounted would keep the unplugged-disk case. | – |
| C4 | Nit | `Sources/PhotoCore/Metadata/MetadataReader.swift:5` | The protocol says "Only cancellation is thrown". This fix depends on readers throwing other errors (`ExifToolMetadataReader.Failure`). | A reader written to that comment would swallow a crash and bring the bug back. | – |

Parts 1, 3, 4 and 7: no findings.

## The engineer's questions

- **Q1 (500 stops the import).** The code does what the owner ruled. My view: it
  is right for 429 and 408, which are about the server, and too strict for 500,
  which can be about one photo. One such photo costs 42 s and ends the import.
  The window then reads the server again with nothing selected, so the person
  selects again without it, and ten such photos take ten rounds. An option that
  still protects a struggling server: after the retries, count a 500 as that
  photo's failure and go on, and stop when the next photo also ends in 500. This
  is the owner's to decide, not a finding.
- **Q2 (stored stacks).** I agree with leaving them. Clamping on read changes the
  picture and the render hash, which needs a pipeline bump. This leaves half of
  issue item 7 undone by choice, so the owner should confirm it.

## Overlap with other branches

`git merge-tree` of this branch with #398 (`f86d7f20`), #396 (`607346c4`) and #400
(`c734b702`) is clean for each, `CardImportModel.swift`, `SourceScanner.swift`, the
String Catalog and the user guide included. The meanings don't clash with #398
either: `startImport` clears the alert text before `finish` reads it. The merged
trees were not built.

## What I ran

| What | Result |
|---|---|
| `swift build --build-tests` | Passes |
| Full `swift test`, once | 2256 tests in 282 suites (269.7 s) and 104 in 20 suites (10.2 s): 0 failed, 1 known issue (#346) |
| Every fix undone, new suites run | Tests of all seven parts fail: sidecars 2, refresh 4, sweep 1, busy server 4, preset writes 2, folders 5, preset files 2. The other new tests check rules or unchanged behavior |
| Rename, then move, behind a held write | Branch loses the rename; `develop`'s file keeps it (C1) |
| Preset file just under 1 GiB, packed to 156 KB | Read in 3.4 s; the test process's peak memory rose by about 1 GiB |
| Sidecar that is a symbolic link | See **Not filed** |
| `Scripts/build-app.sh` | Passes: the guide is accepted, 59 topics in the library app's Help Book. The importer's bundle was not built |

The undone fixes and the probes ran in a copy of the sources in the scratch
folder; nothing in this worktree was changed but this file.

**Determinism.** I agree with `status.md`'s structural argument: own folders and
libraries, injected waits and dates, waits on observed changes. No run count was
made and no flake is suspected.

## Not verified

- The app was not launched: no scripted check, and the alerts were not seen.
- The Xcode 26.3 build was not repeated.
- What a real Immich server answers for a photo it can't read (Q1).
- The sweep on a network volume. By reading, an owner or date that differs there
  means a file is kept, not removed.

## Checked and fine

- **Sidecars.** Unreadable, malformed, zero-byte and dangling-link files all
  throw before the write. The change stays queued, is skipped for the rest of the
  run and tried again by the next one, with one Activity line per run, as other
  failed writes. It is not flagged for review, as an unreadable sidecar never was.
- **Refresh.** Ids only go up, so a run ends. Good files in a bad batch are saved.
  A crash of any of the ExifTool processes gives the single-file reads a fresh one.
  Offline volumes are never asked for.
- **Sweep.** The name matches what `RemoteImporter` writes: only names with a
  photo extension are listed. Links, folders, hard links, other users' files and
  anything touched in 24 hours are kept. If a clock jump or a Mac asleep for a day
  made it take a running download, that photo fails and is counted; nothing else
  is lost.
- **Back-off.** `Retry-After` in seconds, as a date, negative, huge and garbage;
  at most three retries in all, mixed errors included; the same request; the
  allowlist is unchanged; Stop ends a wait at once; photos imported before the
  stop are kept and counted, their sidecars written. Only import downloads give
  `.busy`, so publishing, thumbnails and the connection check are unchanged.
- **Preset writes.** Order and the failed-save warning; the name field returns to
  the saved name. A failed preset save also empties photo undo, as #399 does for
  every failed save.
- **Unreadable folders.** Both import windows, with and without a library; hidden
  folders and packages stay skipped; progress counts are not affected. The alert
  is only state on the model, so it doesn't hold up a script's commands.
- **Preset files.** The limit is checked for each 1 MiB piece before it is kept.
  Ranges come from `moduleDescriptions`, so they can't drift. Clamping is the right
  choice: the Lightroom and Luminar mappings, Auto and the controls stay inside the
  same ranges, so a preset the app wrote comes back unchanged. The one value not
  held to its range there is a Lightroom grading hue, which is 0 to 360 anyway.
- No migration, pipeline bump, golden, dependency, or change to `CLAUDE.md`,
  `SCOPE.md` or the README. Four strings added by hand, none changed.

## Not filed

- A sidecar that is a symbolic link is not seen as a sidecar, and a write puts a
  regular file in the link's place. The file it led to is untouched. As before
  this branch, and rare.
- Another app's save in the instant between reading a sidecar and replacing it is
  still lost. As before this branch; the window is one read and one write.
- No test covers `LibraryModel` calling `StaleMetadataRefresh`; the type is tested.
- The 1 GiB limit is not applied to a preset file that isn't compressed. Such a
  file can't grow when read.
- `PresetLibraryModel.save` and preset imports still write beside the chain. They
  report failures, and the issue doesn't name them.

## Follow-up

(After the engineer's fixes.)

## Second pass

Date: 2026-12-22, by a fresh reviewer. Reviewed: `e641ae96`..`06e492fb` (6 code
commits and a status commit, all signed), with the whole diff from `06ace366` as
context. The designer's `438d1aa3` arrived meanwhile and changes only `review.md`.

### Verdict

**Back to the engineer**, for two Should findings; no Must. C1 to C4 are closed
as they were written, and the 500 rule and the sweep are right. C5 is the same
kind of loss as C1, on the two preset writes that still go beside the chain. C6
is a hole in part 2: it can blank catalog values. It is on `develop` too.

### C1 to C4

| # | State |
|---|---|
| C1 | Fixed, `787c15d7`. Behind a held write: rename then move, rename then delete, delete then rename, two renames, move then rename or delete the old collection. The list at once, and the catalog afterwards, are right in all six. When the first of two changes fails, only that one is taken back. Presets have no undo |
| C2 | Fixed, `013f5b2d`. The count is still one per folder, but the path is named in the same Activity row, up to 10 per folder added |
| C3 | Fixed as reported, `a12491ef`: a deleted file is done with, a disk that went away leaves its photos due. The new test for "gone" is too wide: C6 |
| C4 | Fixed, `a12491ef` |

### New findings

| # | Severity | Where | Finding | Failure |
|---|---|---|---|---|
| C5 | Should | `Sources/PhotoApp/Model/PresetLibraryModel.swift:77` (`save`), `:188` (`runImport`) | Deleting now waits for the write chain, but saving and importing presets don't. A new preset can reach the catalog before a delete queued earlier. It takes over the old row (same name and collection), and the delete then removes it. | With a write held on the chain: remove collection "Pack", then import its file again. The report says 1 imported; afterwards there is no preset. The same when deleting "Bright" and then saving a new "Bright" from the loupe. Nothing is said. With `develop`'s order of writes both presets survive, so this is new on the branch. A save from the grid is safe: it waits for the chain to read the photo |
| C6 | Should | `Sources/PhotoCore/Metadata/StaleMetadataRefresh.swift:60` | A file that is there but can't be opened counts as read. Any error on a mounted volume counts as "deleted". | (a) Folder without permission, ImageIO or ExifTool: 2 photos checked, 0 due, though neither was read. (b) File without permission, the app's own reader: ExifTool answers with an entry holding only the file's name, which is stored as metadata. Latitude, longitude, camera serial and 35 mm focal length became empty in the catalog, and the photo is no longer due. Neither is tried again until the next reader revision |
| C7 | Nit | `Sources/PhotoApp/Model/PresetLibraryModel.swift:110` | A group turned back on is shown at once, but the listed preset no longer has that group's values: a list read from the catalog leaves out the values of groups that are off. | Light off, saved; then Light on while a write runs. Until the chain is empty the preset lists Light with exposure 0 instead of 1, so applying or exporting it then uses defaults. The catalog keeps the right value |
| C8 | Nit | `status.md`, **Known limits** | The xz memory note is only in the table of review findings. | Reading the largest allowed preset file can take about 2 GB. That belongs under **Known limits** |

**C5, fix tried:** `await library.writes.settled()` before the write in both
places. Both cases then keep the preset and `PresetWriteTests` passes. Needs a
test for each.

**C6, fix tried:** after the read, open the file. If it opens, it was read. If the
error is "no such file" and the volume is mounted, it is gone. Anything else stays
due, and its answer is not stored. Both cases are then right and
`StaleMetadataRefreshTests` passes. Needs a test for each.

C6 (b) is as before this branch: `develop` stores the same answer the same way.
It needs an update that raises the reader revision and files that can't be opened
at that moment. Refused access to an external disk or a network share after an
update may be such a case; I showed it with file permissions only. A share that
drops for a moment gives (a), if its mount point still answers. Not tried.

### What was asked about the fixes

- **500 rule.** All the stated edges hold, by reading and by test. Also tried:
  - The count is a local of one run: a lone 500 at the end of one run and another
    at the start of the next don't add up.
  - A download that arrives damaged resets it.
  - Stop during the second photo's wait gives "stopped", the first photo's failure
    and no files.
  - After runs with failures, the photos imported equal the catalog's rows and the
    files in the folder, and no `.download-` file is left.
  - Only `DownloadSink` gives `.busy`, and only the importer downloads. A 500 on a
    listing, an asset or a thumbnail is a plain status, as before.
  - The limit stated (42 s for each broken photo with a good one after it) follows
    from the ruling.
- **Sweep.** Correct line by line. The folder is closed on every path after it
  opens (13 descriptors before and after 900 sweeps, those of a missing folder and
  of a file included). Links to a file and to a folder, a named pipe and a
  read-only folder are left alone. A destination that is itself a link is swept
  where it leads, which is where the downloads go. The names are listed by path
  before the folder is opened; if the path changed in between, the checks still run
  on the folder that is open. The existing tests cover the rule: following links,
  or dropping the one-name check, fails `sweep`. No test covers the race, and I
  agree none can.
- **Alert (D1, D2).** Title and message are two strings, both in the catalog by
  hand. Neither has a number; "And N more." and the server alert keep their plural
  forms. `LocalizationTests` passes.
- **xz.** Leaving it is acceptable: the person picks the file, the output is
  bounded, and nothing can be set. The engineer's measurements were not repeated.
- **Overlap.** `PublishModel.swift` is unchanged. This branch's edits are small:
  `CardImportModel.swift` +18 −2, `SourceScanner.swift` +17 −4 (#398's: 66 and 4
  changed lines). `git merge-tree` with #398 (`f4e5811a`), #400 (`42f03c38`) and
  #396 (`185ae993`) is clean.

### What I ran

| What | Result |
|---|---|
| `swift build --build-tests` | Passes |
| Full `swift test`, once | 2262 tests in 282 suites (179.3 s) and 106 in 20 suites (12.9 s): 0 failed, 1 known issue (#346). No #376 hang; "A launch removes only the temporary folders…" passed |
| Fixes undone in a scratch copy, three variants | The new tests fail for C1, C2, C3, stopping at a lone 500, never stopping at two, and not starting the count again |
| Probe tests in the copy | C5, C6 and C7 fail as described; the other cases above pass |

**Determinism.** The new tests share nothing and use no clock (injected waits,
own folders, waits on observed changes), so I accept `status.md`'s structural
argument. No run count was made.

### Not verified

- The app was not launched; the alerts and the Activity rows were not seen.
- The Xcode 26.3 build, the bundles and `Scripts/test-app.sh` were not repeated.
- A real server, a real network volume, and macOS privacy refusals.

### Not filed

- `status.md`, **Runs**: a blank line splits the table, so its last four rows don't
  show as a table.
