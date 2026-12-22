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
