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

## Third pass

Date: 2026-12-22, by a fresh reviewer. Reviewed: `8ceae06d`..`742f41e5` (5 code
commits and a status commit, all signed), with the whole diff from `develop` as
context.

### Verdict

**Back to the engineer**, for one Must (C9) and one Should (C10). C5 to C8 and D8
to D11 are closed. Both new findings are on `develop` too, and both are in part
2's own subject: when ExifTool crashes the app is killed, so part 2's fix never
runs with the real reader; and a file that opens but holds nothing still has its
stored values emptied. Each has a fix of a line or two that I tried.

### C5 to C8

| # | State |
|---|---|
| C5 | Fixed, `c9cfdc68`. Both cases keep the preset; with the two waits removed both tests fail. A save and an import waiting together behind a held write that then **fails** both land. The main actor stays free meanwhile (longest turn 18 ms for a 10 ms sleep). No deadlock: nothing on the write chain calls either. A write that never ends holds them for good, as it holds every other change in the window |
| C6 | Fixed as written, `b54c66e6`. With the two checks undone, all five new tests fail (18 issues). What is left of the same loss: C10 |
| C7 | Fixed, `c9cfdc68`; its test fails without the fix |
| C8 | Done |

### New findings

| # | Severity | Where | Finding | Failure |
|---|---|---|---|---|
| C9 | Must | `Sources/PhotoCore/Metadata/ExifToolMetadataReader.swift:322` (`close`) | When ExifTool dies, the reader drops the session, whose `deinit` writes to the dead process's pipe. That raises SIGPIPE, which nothing in the app ignores, so the whole process is killed at once. `try?` doesn't catch a signal. The file is the same on `develop`. | ExifTool killed while reading: the test process ended with signal 13 in 5 of 5 runs of the reader alone, and in the run of `StaleMetadataRefresh` with the app's readers. So "read again file by file" is never reached. The photo stays due, so the app would be killed again at each launch. Imports use the same reader. The branch's tests miss it because `CrashingReader` only throws |
| C10 | Should | `Sources/PhotoCore/Metadata/StaleMetadataRefresh.swift:99` | A file that opens but has no readable content counts as read. ExifTool answers with only the file's name, and that is stored: C6 (b) by another way. | Empty file, a file of zeros (a failed copy or sync), a JPEG cut to 60 bytes: with ExifTool, latitude, longitude, camera serial and 35 mm focal length are emptied and the photo is done. If the good file comes back they stay empty until the next reader revision. ImageIO loses them for the cut file only. As on `develop` |
| C11 | Nit | `Sources/PhotoCore/Metadata/StaleMetadataRefresh.swift:85` | The rule that ends a run looks at one batch, and counts videos, which ExifTool doesn't read. | (a) ExifTool installed but broken, one video in each batch: the run never ends early. Each photo costs a start and about 2 s (9 photos: 12 starts, 24 s), at every launch. C9 hides this today. (b) A batch where only two files open and ExifTool crashes on both ends every run there, so later photos are not reached until the others open |

**C9, fix tried:** `fcntl(fd, F_SETNOSIGPIPE, 1)` on the write end of the input
pipe in `Session.init`. The write then throws, which the code already handles. The
real reader with a crash on one of three files: 2 read, 1 left due, no early end.
The ExifTool and refresh suites pass. It needs a test with a small script in
ExifTool's place that dies on input. It touches a subprocess, a risk area, but
part 2 doesn't work in the app without it.

**C9, how sure for the app:** I did not launch the app. No source sets a SIGPIPE
handler, and a small AppKit program has the default action (terminate) at start,
after launch and 2 s later.

**C10, fix tried:** don't store an answer equal to `ImageMetadata.empty`. All
three files then keep their values with both readers, and the suite passes. It also
covers a file that fails during the read but opens before and after it.

**C11, possible fix:** leave videos out of the count, and end only after several
reader failures in a row with no photo read between them.

### What was asked

- **The open.** Read-only, never creates, closed on every path (30 descriptors
  before and after 200 runs). Modification, status change and access times are
  unchanged. A named pipe, a folder in the file's place and a dangling link don't
  hang: the first two stay due, the link counts as deleted.
- **Cloud-only files** (by reading, not tried). Reading the first byte may start a
  download and wait for it, on a background thread, never the main one. The
  readers did the same before. If the download fails, the photo now stays due.
- **A file replaced between the two opens:** the answer is of one or the other, as
  on `develop`; the refresh never compared content.
- **Always unreadable files:** one failed open each per run and one log line per
  run. Ids only go up, so they don't hold up the rest, except C11 (b).
- **Two damaged files at the head of a batch** don't end a run while any other
  file of the batch is read. **ExifTool dead with one file** doesn't end it early,
  but there is nothing more to do. `develop` had no such rule: it marked every
  batch done.
- **Values emptied by an earlier version** are recorded under **Known limits**.
  Acceptable: the right values are not in the catalog any more.
- **D8 to D11.** Texts as the designer wrote them. One new key with plural forms;
  408 and 429 keep their message; the test fails without the change.
- **`fallbackOnFailure`.** Not affected by this branch: it changes no decoding,
  preview or `decode` log code. The test waits for the log daemon to show a line
  and gives up after 60 s, so load is the likely cause, not a proven one.
- **`temporaryFoldersPerLaunch`.** The branch doesn't touch that code. Its lock can
  be shared for an instant by a process started at that moment, and the new
  ExifTool tests start two more, so they could add slightly to the odds.
- **The two other callers.** Both readings are right, and this branch makes neither
  worse. One correction: until C9 is fixed, an ExifTool crash during a server
  import kills the app instead of storing the photo without metadata. After the
  fix, the proposed issue describes what happens. It clears the bar (missing
  catalog data).

### What I ran

| What | Result |
|---|---|
| `swift build --build-tests` | Passes |
| Full `swift test`, once | 2267 tests in 282 suites (176.9 s) and 110 in 20 suites (10.6 s): 0 failed, 1 known issue (#346). Neither of the two earlier failures came back; no #376 hang |
| C5, C6, C7 and D8 undone in a scratch copy | 10 tests fail |
| Probe tests in the copy | C9, C10 and C11 as described; the rest as above |

**Determinism.** I accept `status.md`'s structural argument for the new tests, C5's
two included. No run count was made. C9 is not a matter of chance: the reader sees
the end of the output only after every process holding the pipe has gone.

### Not verified

- The app was not launched: C9 in the app itself, the alerts and Activity rows.
- A real iCloud file, a network volume, macOS privacy refusals, a real server.
- The Xcode 26.3 build, the bundles and `Scripts/test-app.sh` were not repeated.

### Not filed

- A photo cut in the middle of its metadata can give a partial answer, which is
  stored over fuller values. As on `develop`; the file really says no more. By
  reading only.
- Without ExifTool installed, the C6 tests run with ImageIO alone, so the emptied
  values are then not covered.

## Fourth pass

Date: 2026-12-22, by a fresh reviewer. Reviewed: `b155738b`..`f74421f7` (2 code
commits and a status commit), with the diff from `develop` as context.

### Verdict

**Ready for QA.** C9, C10 and C11 are fixed. Two new Nits, neither blocking.

### C9 to C11

| # | State |
|---|---|
| C9 | Fixed, `ec5454eb`. With the `fcntl` removed, `exifToolDies` ends the test process with signal 13 in 3 of 3 runs |
| C10 | Fixed, `77b73067`, for an empty answer. A partial answer still overwrites: acceptable, see below |
| C11 | Fixed, `77b73067`. Both cases of the third pass now end as they should |

With C10 and C11 undone and C9 kept, 3 of the 14 refresh tests fail (14 issues).

### New findings

| # | Severity | Where | Finding | Failure |
|---|---|---|---|---|
| C12 | Nit | `Sources/PhotoCore/Metadata/ExifToolMetadataReader.swift:333` (`deinit`) | The read end of ExifTool's output pipe is never closed, so every ended session leaves one open file descriptor. The same code is on `develop`, where a crash ended the app first. | 25 crashes: 12 descriptors grew to 36. A photo that kills ExifTool costs two per run, a broken ExifTool two. The usual limit for an app is 256, so it takes about 100 crashes in one session to matter. `try? output.close()` in `deinit`, tried in a copy: the count stays at 11 and the reader and refresh suites pass |
| C13 | Nit | `docs/features/audit-smaller-integrity/status.md`, **Known limits** | The limit on partial answers is not recorded. | A reader of `status.md` or the proposed SCOPE text takes stored values to be safe from any damaged file. They are safe from an unreadable or empty one only |

### C9: what was asked

- **Where it is set.** On the write end the app holds, in `Session.init`, before
  the process starts and before any write. Every session is made there, so one
  made after a crash has it too. The signal's own action is still the default.
- **Both write sites.** A write to a dead process's pipe throws "Broken pipe".
  The command write turns that into `processExited`; `close` ignores it. Closing
  twice is harmless. A command larger than the pipe's buffer, to a tool that dies
  without reading, fails after 2 s and doesn't hang.
- **No hang after a crash.** The blocked read ends when the watchdog shell exits,
  2 s at most. There is no timeout for an ExifTool that hangs without dying, as
  on `develop`.
- **No leaked process.** After six crashes: one live session and no zombie. Four
  seconds after `shutdown`: none.
- **New session, no tight loop.** The next file gets a new process. A file that
  always kills it is tried twice per run, about 2 s each.
- **Other pipe writers.** None, confirmed by a search of `Sources` and `Tests`.

### C10: partial answers

"Empty" means the whole answer equals `ImageMetadata.empty`. If it holds
anything, even only the pixel size, all of it is applied and the photo is done.
Field by field, when the new answer lacks a value the catalog has:

| Fields | Result |
|---|---|
| Latitude, longitude, camera serial, 35 mm focal length, flash fired, exposure and flash compensation, white balance, exposure program, metering mode | **Emptied** |
| Lens | Kept (a new value replaces it) |
| Artist, copyright, caption, usage terms, creator contact, title, alt text, extended description, job title | Kept (the catalog's value always wins) |
| Capture date, camera make and model, size, ISO, shutter speed, aperture, focal length | Never touched by the refresh |

`develop` does the same for these fields. **I judge it acceptable**, for three
reasons:

- **It can't be told from a deliberate edit.** A photo whose location the person
  removed gives exactly such an answer, and its old location must go. Checked with
  `exiftool -gps:all=` and `-all=`, with both readers: the stored values go and
  the photo is done.
- **Real damage rarely gives one.** I cut a JPEG, a HEIC and a PNG every 32 bytes
  up to 16 KB, and blanked single 4 KB blocks. The JPEG was always empty or
  complete. The HEIC was partial only when cut between about 1.7 and 2 KB, the PNG
  between 64 and 384 bytes. No blanked block gave a partial answer. Cut or
  zero-filled at 10 to 99 % of its length, each was complete; a TIFF was empty.
- Telling them apart needs a new rule (the file's size, or ExifTool's warnings),
  which is more than this fix.

These were synthetic files; no camera raw was tried.

### C11: the question to the reader

- The path is `/<random UUID>/none.jpg`: at the root, never in a library, and
  nothing is created. The name is a photo's, so it goes to ExifTool, not to
  AVFoundation, also for a batch with videos.
- Real ExifTool: no answer, no failure, 0.08 s. ImageIO: the same, at once.
  ExifTool missing, or exiting at once: fails after 2 s.
- A broken ExifTool with 9 photos in batches of 3: 2 starts, 4 s, the run ends.
- A batch where both photos kill ExifTool: both stay due and the photo after them
  is read (6 s).
- If an import crashes the shared ExifTool at that moment, the question can fail
  and the run ends early. Nothing is lost; the next run goes on.

### Imports when ExifTool dies: is C9's fix strictly better?

Better overall, with one exception the owner should know.

| Import | `develop` | Now |
|---|---|---|
| Folder, card | The app is killed | The import or scan fails with a message; the app lives |
| Immich server | The app is killed before the photo is stored | The photo is stored **without metadata, in silence, marked as read**, and the import goes on |

For that one photo a loud failure became a silent, lasting one. The app dying on
every attempt was still worse. The proposed issue covers it. Add one fact to it:
all of the app's reads share one reader. A call that is waiting on the same
ExifTool process when another call's file kills it fails too (shown with the
reader). So a photo that kills ExifTool in a refresh can also cost an innocent
photo its metadata in a server import running at that moment, or fail a card's
scan.

### What I ran

| What | Result |
|---|---|
| Metadata, ExifTool and refresh suites | 40 tests passed |
| Full `swift test`, once | 2271 tests in 282 suites (133.2 s) and 110 in 20 suites (10.5 s): 0 failed, 1 known issue (#346). No #376 hang; neither `temporaryFoldersPerLaunch` nor `fallbackOnFailure` failed |
| `exifToolDies` without the fix, in a copy | Signal 13, 3 of 3 |
| C10 and C11 undone, in a copy | 3 tests fail, 14 issues |
| Probe tests, in a copy | As described above |

**Determinism.** `exifToolDies` has a structural argument: the script dies before
it answers, and the reader sees the end only after every process holding the pipe
has gone. It takes about 4 s and uses no clock of its own. The other new tests
share no state and wait on nothing.

### Not verified

- The app was not launched. The import results are from reading, the engineer's
  trial and the reader alone, not from a server or card import.
- A photo that really crashes ExifTool: a script stood in for it.
- Partial answers from camera raws or videos.
- The Xcode 26.3 build, the bundles and `Scripts/test-app.sh` were not repeated.

### Not filed

- A healthy photo can give a partial answer when ExifTool was used before and is
  no longer installed: ImageIO reads fewer maker notes, so the next refresh after
  a reader revision empties a serial number or flash compensation only ExifTool
  can read. As on `develop`; by reading only.

## Fifth pass

Date: 2026-12-22, by a fresh reviewer. Reviewed: `7767fbeb`..`7ff872d2` (2 code
commits and a status commit), and the merge `7767fbeb` for conflicts that compile.

### Verdict

**Back to the engineer.** The merge is sound and #400's guarantee holds. The five
writes are in order and a failed one is said. But the reads that now wait for the
write chain leave the Publish form usable meanwhile, and what comes after the wait
undoes or misplaces what the person did (C14, C15). Both are new with `0c06eb00`.

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C14 | Should fix | `Sources/PhotoApp/Model/PublishModel.swift:299`, `:410`, `:838`; `Sources/PhotoApp/Views/PublishSheet.swift:80` | `begin()` and `choose()` wait for the whole window's write chain, then set the server and the form. The form is off only while Publish is confirmed, not while it loads, so from the second opening in a launch it can be used during the wait. | Chain busy, sheet opened, the person picks server B and Archive. When the chain ends the sheet shows server A and Timeline, and Publish becomes available: the photos can go to another server, or be more visible, than was picked, and a publish can't be taken back. With the model before `0c06eb00` the same steps end on B and Archive | State that drifts between two sources |
| C15 | Should fix | `PublishModel.swift:394`, `:410`, `:707` | `choose()` sets the new server's id before the wait and its folder map after it. **Edit Folder Map…** stays on, so the page opens with the previous server's map under the new server. | Server A to B while the chain is busy, open the folder map, **Done** at any later time: A's map is saved over B's (B's `/srv/b` became `/srv/a`), with no warning. Before `0c06eb00` the same steps kept B's map; the gap was one catalog read | Same |
| C16 | Nit | `PublishModel.swift:874` | The saved preset is selected when its write lands, whatever was picked since. | Save as "Web" behind a busy chain, then pick "Print": the pop-up ends on Web, shown as modified, with Print's settings. **Update** would then write Print's settings into Web. Select it only if the selection is still what it was at the save | Same |
| C17 | Nit | `PublishModel.swift:1485` | Stop on a Retry Failed doesn't end the wait for the chain (`settled()` ignores cancellation). | The run stays at Stopping until the chain is empty. Nothing is sent, and a quit gives up after 15 s | Stop ends a run at once |
| C18 | Nit | `docs/features/audit-smaller-integrity/status.md`, failure table | Two rows are inexact. | After a failed album save the next opening shows **no album**, not "the album remembered before": the run's own choices were saved first, without the new album (the test expects `.none`). After a failed folder map, Check Originals' result is cleared; it doesn't start again | |

**How long the chain can be busy.** Usually milliseconds, so C14 and C15 are rare.
But some of its work is slow enough that the app shows an Activity job for it after
half a second: removing photos from the library (which also waits for the sidecar
being written) and duplicating. Writing a merged photo's sidecar to a slow share is
on it too. Publish… can be opened during all of these.

**A fix for both:** keep the form off, with Cancel on, until the chosen server's
settings are loaded (`isLoading`, and the same for `choose()`). Each needs a test
with a held chain, as `folderMapsAreSavedInOrder` has.

### The merge

- **`RemoteError.busy` never reaches publishing.** Only `DownloadSink` makes it,
  and only the import downloads. Publishing's requests go through `MemorySink` and
  see 408, 429 and 500 as `PublishFailure.refused` with the status.
- **#400's lookup.** "Not there" comes only from a 2xx answer that was read to its
  end. Tried with a lost upload and the lookup answering 400, 404, 408, 429, 500
  and 503, with no retries and with three: 12 of 12 sent nothing again and kept the
  attempt. 429 and 503 are asked again, the others once, as on `develop`.
- **Back-off.** `busyDelays` and `Retry-After` are read by the import only.
  Publishing keeps 1, 2 and 4 s. That is right: this issue's rulings are about
  downloads.
- **The sweep** takes only `.download-<UUID>.<ext>` files in an import's
  destination. Publishing's files are in the temporary folder under other names.
- **`Catalog.swift`**, changed on both sides: both changes are there and
  independent.
- **String catalog:** 2116 keys at the base, 2123 and 2128 on the two sides, 2135
  merged. No duplicate key, none lost, none changed on both sides.
- **Guide:** both Help Books build (59 and 3 topics).
- **Import path:** `SourceScanner.swift`, `CardImportModel.swift`,
  `RemoteImporter.swift` and `RemoteHTTPSession.swift` are as they were before the
  merge.

### The write chain: what was asked

- **Clearing Undo and reloading after a failed save.** Harmless to the photos: the
  values stay (a rating of 3 was still 3), but the unrelated Undo step is lost. The
  cause is usually the whole catalog (a full disk), and the preset manager does the
  same. A chain of its own for publishing would keep Undo, and its waits would
  never depend on photo edits, but it needs its own warning text. I would keep
  `persist` and fix C14 and C15; the wording is the designer's open question.
- **Can the reload disturb a run?** No. A run works from its own copy of the
  photos, choices and folder map, and writes its records beside the chain.
- **Deadlock.** None found. Nothing on the chain waits for a run or for
  `settled()`: the preset writes list with `listPresets`, which doesn't wait, and
  the read after a failure is started outside the chain.
- **Waiting forever.** Only if a write never ends. While the chain is busy the
  sheet opens at once but can't publish.

| After a failure | Checked |
|---|---|
| Folder map | Goes back to the saved one: test. A later map queued behind the failed one wins: by reading |
| Choices | Saved ones kept, the run completes: test |
| Made album | The open form isn't touched: by reading. The catalog has no album: test; see C18 |
| Save a preset | Not listed, not selected, settings kept: test |
| Delete a preset | Still listed and selected: test |

### What I ran

| What | Result |
|---|---|
| Publish, remote, server import, preset, failed-save, guide and localization suites | 271 and 47 tests passed, #400's suites and `PublishWriteTests` among them |
| Full `swift test`, once | 2300 tests in 283 suites (123.9 s) and 124 in 22 suites (11.5 s): 0 failed, 1 known issue (#346). No #376 hang |
| `PublishWriteTests` on the model before `0c06eb00`, in a copy | All 9 fail, 35 issues (`status.md` says 38). The 3 order tests for the map, the choices and the deletion fail on order alone; 6 reach the time limit |
| Probe tests in the copy, on both models | C14, C15 and C17 as described; C16 on the new model only |

**Determinism.** I accept `status.md`'s structural argument for `PublishWriteTests`:
the held chain fixes the order. No run count was made.

### Not verified

- The app was not launched. That the form can be used while it loads is from
  `PublishSheet.swift`, and the probes drive the model, not the controls.
- C14 and C15 with a real slow write: the chain was held by the test.
- A real server, the real Photos library, the Xcode 26.3 build, the bundles and
  `Scripts/test-app.sh`.

### Not filed

- `PublishCause` would call a `busy` answer unreadable. It can't get one today.
- If the presets can't be read right after a save or deletion, the list shows
  empty. As before.

`/security-review` need not run again for this diff: no request, parser, file
writing or key handling changes; in `Remote/` only a log word does.

## Sixth pass

Date: 2026-12-22, by a fresh reviewer. Reviewed: `75ff61f2`..`e34fb175` (the fixes
of C14 to C18, one test change, status), with all of `PublishModel.swift`.

### Verdict

**Back to the engineer**, for two Shoulds. C14 to C18 are fixed as described, and
no late load replaces a choice any more. But a run can still use a folder map
other than the one shown when **Publish** was pressed (C19), and a map that can't
be read is still published with as an empty one (C20). Both need a failing
catalog, so they are rare; what they publish can't be taken back.

### C14 to C18

| # | State |
|---|---|
| C14 | **Fixed.** Off from the opening or a pick until that server's choices are in. The model enforces it: `canPublish` is false while loading, for a server and for Apple Photos, and `confirm()` tests it. The view only dims the controls |
| C15 | **Fixed** for another server's map: id and map change together, and the page neither opens nor saves for a map that isn't that server's. A map that can't be read: C20 |
| C16 | **Fixed** |
| C17 | **Fixed.** The stream ends once, whichever comes first; nothing is resumed twice and no continuation is held. A stopped wait leaves one small task until the chain is empty, which is harmless. Only the run's own task cancels it (Stop, Stop and Quit), so the quit's 15 s wait ends at once here |
| C18 | **Fixed** |

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C19 | Should | `PublishModel.swift:828`, `:1267` | `start()` takes the form's values after the server check, not at the press. While Publish is being confirmed, `showSavedSettings` can still put the folder map back after a failed save. | **Done** with map B behind a busy chain, then **Publish** (it is on). B's save fails during the check: the map goes back to A and the run looks for originals under `/srv/a`, though the form showed B. Reproduced: "at press `/srv/b`", run started, searched `/srv/a`. The photo can be stacked with the wrong original, or not at all. The same gap is open while the Skip or New Copy question is up. New with `0c06eb00`; the fifth pass missed it | What is published is what was shown |
| C20 | Should | `PublishModel.swift:495`, `:1267`; `PublishSheet.swift:522` | After a failed read of the saved settings the run still uses the empty map, and the form shows first-run choices (Timeline, no album) as if they were the remembered ones. | One failed read, then a working catalog: the sheet says "No folders", **Edit Folder Map…** is dimmed without a reason, **Publish** is on. Reproduced: the photo went up, no original was looked for, "1 are not stacked: no original was found", while `/srv/a` was saved. Retry Failed calls itself off in this case (#400). On `develop` too, but C15's fix is meant to close it. The designer's D12 is the same finding with wording and a **Try Again**; doing D12 closes this | #400's rule for the retry |
| C21 | Nit | `PublishModel.swift:800` | **Done** after such a failed read closes the page and drops the edit without a word. | Page open, the server's address changes in the import window, the recheck can't read the map, **Done**: nothing saved, nothing in Activity (reproduced from the recheck on). Keep the page open, or let D12's line say it | A failed save is said |
| C22 | Nit | `PublishWriteTests.swift` | The engineer's case (d), a map kept while settings are being read, has no test. It can be made to fail; recipe below. | With a plain read in place of `WriteChain.read`, the form went back to the older map in 20 of 20 tries, while the newer one was saved. With the fix, 0 of 20 | A fix has a test |

**A fix for C19:** take what the run will use (choices, map, description, share
link) at the press, and carry it through the question. Or give the Publish up when
the map changes while it is confirmed, as for a changed address (D-15). A test:
hold the chain, refuse the map's save, keep B, `holdCheck` on the server, press,
open the chain, wait for A, release the check.

**The test for C22:** save map A, open the page with B, start
`choose(service, keepingChoices: true)`, wait for `isLoading`, block the main
thread briefly so the read finishes, then **Done**. This is also the only way to
reach (d): the page can't be opened during a load, only be open when one starts.

### Every assignment to the form's choices

| Assigned by | Can it land after the person's choice? |
|---|---|
| `choose()`, all of them, in `show` | No. Only the newest load, and the form is off until it lands |
| `begin()`'s own choice of server | No. It gives up if any load or choice came after it |
| `choosePhotoLibrary()` | No. In one step, at the pick; it ends any load on its way |
| `serversChanged()`: server removed | Yes, on purpose (D-13): server, album and map are cleared, Publish is off |
| `serversChanged()`, `recheckSavedServer()`: connection changed | Choices kept if they are this server's, else its own are loaded. The map is read again |
| Back from the Server sheet | The load starts in the same step in which the sheet goes, so nothing can be chosen before it |
| `showSavedSettings()` | The map only, and only when no newer save is waiting. **During a Publish being confirmed too: C19** |
| `finish()`: a made album | Only when the form names the same album, or the sheet is closed. Unchanged by this diff |
| `savePreset()` | Preset name only, and not after a later pick, save or load. `listPresets()` clears it if the preset is gone |
| `closeSettingsPage`, `applyPreset`, `useWatermark` | The person's own steps, at once |

**Late loads the engineer closed:** (a), (b) and (c) checked, each with its test;
(d) checked with a probe (C22).

**Stuck on or off?** No. Tried with the chain held: closed and opened again during a
load, the chosen server removed during a load, a server change during the opening.
Each time the form came on with the right server or stayed without one. A load that
throws turns the form on (C20). No caller of `choose()` runs in a task that is
cancelled. A write that never ends would keep the form off, with **Cancel** on.

### `stopEndsARetryThatWaits`

The weakness is real but one-sided: if Stop came early, the test would pass without
testing the wait. It never failed to test it here: in 25 of 25 runs of the suite the
retry was at its wait before Stop, and without the fix the test failed 3 of 3 times.
`stoppableWait` covers the wait itself, but not that the retry uses it, so both are
needed. Good enough as it is.

### What I ran

In a copy of the branch, never here.

| What | Result |
|---|---|
| `PublishInterruptionTests`, `PublishLookupTextTests`, `PublishWriteTests` (19), `WriteChainTests`, `PublishModelTests`, `PresetWriteTests` | 74 passed (39 and 35) |
| Full `swift test`, once | 2435 tests (2301 in 283 suites, 134.9 s; 134 in 22 suites, 17.9 s): 1 known issue (#346) and 1 failure caused by the copy, which had no `.git`: `InAppHelpTests` asks git what is ignored. With a `git init` there its 26 tests pass. No #376 hang |
| `PublishWriteTests` on the model of `75ff61f2`, with `formIsOff` and `canEditFolderMap` answering as its sheet did | 8 of 19 fail (45 issues): the tests for C14 (4, with (a) and the newest load), C15 (2), C16 and C17. In C15's the other server's map was really saved over |
| The fix without the opening guard; without the `choicesServiceID` test | Only `aServerChangeDuringTheOpeningChoosesNothing` fails; only `onlyTheNewestLoadTurnsTheFormOn` fails |
| Stoppable wait: 3000 chains, 3 waiters each, stopped at varying moments | 3371 ended, 5629 stopped, each once; every chain idle afterwards |
| Probes for C19 to C22 and for a stuck form | As above |

**Determinism.** I accept the structural argument for the held-chain tests: the
held write fixes the order. `PublishWriteTests` and `WriteChainTests` also passed 20 of
20 runs, with a load average of about 15 to 20.

**#400 is untouched:** the diff changes no attempt row, lookup or kept upload, and
its suites pass. The retry still reads the map again and calls itself off if it can't.

### Not verified

- The app was not launched; the dimmed form was not looked at (the designer's M6, M7).
- C19 and C20 with a real failing disk: the test refused the write, and renamed the
  table for one read.
- A real server, the real Photos library, the Xcode 26.3 build, the bundles and
  `Scripts/test-app.sh`.

### Not filed

- A damaged stored map (bad JSON) still decodes as an empty one in
  `Catalog.publishSettings` and can be saved over. Takes a damaged database; the
  designer notes it too.
- A server saved again while the opening is reading the list: if the older read
  landed last, the sheet would stay at Checking… until it is opened again. Nothing
  is sent. By reading only; as before this diff.
- `PublishWriteTests` works on a `PublishModel` of its own, so closing the sheet
  through the library doesn't reach it. A test of closing must call `sheetClosed()`.

The designer's D14 (leave the form on for a recheck) is safe for C14 if it is
decided after the `choicesServiceID` test and `canPublish` stays off.

`/security-review` need not run again: no request, parser, file writing or key
handling changes.

## Seventh pass

Date: 2026-12-22, by a fresh reviewer. Reviewed: `3f2c0a57`..`d3dd2cae` (the fixes
of C19 to C22 and D12 to D14), with all of `PublishModel.swift`, and the merge
`ca34488d` for whether it builds and passes.

### Verdict

**Back to the engineer**, for one Must and one Should. The merge is sound. C19 to
C22, D13 and D14 are fixed as described, but the press doesn't hold the
destination: a run can go to a server the sheet didn't show, with the other
server's choices (C23). And after a failed read, choices the person makes can be
replaced (C24). Both are new with `8045fce2`, and both fixes are small.

### C19 to C22, D12 to D14

| # | State |
|---|---|
| C19 | **Fixed for everything but the destination** (C23). Photos, choices, description, share link and map come from the press, for a server and for Apple Photos, through the check, the question and the run |
| C20, D12 | **Fixed.** `canPublish` and `canCheckOriginals` refuse, so the model enforces it. What Try Again does to the form: C24 |
| C21 | **Fixed** |
| C22 | **Fixed.** The test does what the sixth pass's recipe says |
| D13 | **Fixed** |
| D14 | **Fixed.** Decided after the `choicesServiceID` test; Publish and **Edit Folder Map…** stay off. C14's and C15's tests are unchanged and pass |

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C23 | Must | `PublishModel.swift:1223`, `:1224` (`requestPublish`), `:58` (`Pressed`); `PublishSheet.swift:123`, `:288` | `Pressed` has no destination. `requestPublish` reads `photoLibraryChosen` and `service` when its task gets its turn, and `choose()` doesn't give up a Publish being confirmed. A pick in **Destination** is a task too, so a pick followed at once by **Publish** gives: press (server A shown), then `choose(B)`, then the run on B. | Reproduced on the model: the form showed Home, Timeline; the photo went to **Away** as Timeline, though Away's saved choice was Archive, and Away's saved choices were then replaced by Home's. The same with a pick of Apple Photos: the photo went there. Before `8045fce2` the order is safe: `confirm()` checked `canPublish` in its own turn and started nothing (`confirm()` still does) | The bar: the server the form showed |
| C24 | Should | `PublishModel.swift:571`, `:512` | After a failed read `choicesServiceID` stays nil, so every later load of that server fills the form again, also one that fails again. | Reproduced. (a) After a failed read the person sets Archive, metadata None, stacking off, and presses **Try Again**, which fails too: Timeline, metadata All, stacking on, although nothing was read. Damaged settings do this on every press. (b) The same choices, then the server's address changes in the import window: the form goes to the saved Timeline and metadata All, the line disappears and **Publish** is on. The guide says the sheet "keeps your choices" then. By reading, **Edit Server…** does the same. Before `8045fce2` the choices stayed | C14: no late load replaces a choice |
| C25 | Nit | `PublishText.swift:922` | The known limit, below: the line doesn't say that the form isn't showing the saved choices. | Archive saved, one failed read, **Stack with original** turned off, **Publish**: the photos go to the Timeline, as the form shows | |
| C26 | Nit | `PublishModel.swift:1712` | The retry reads the folder map even for a run without stacking, and a damaged map now throws. | Reproduced: a run without stacking has a failed photo, the stored map is damaged: **Retry Failed** checks the server, sends nothing, says nothing and stays offered, every time. Read the map only when `run.choices.stacking` | The sheet itself allows that run without the map |
| C27 | Nit | `PublishModel.swift:1527` | A run started over unread settings doesn't save its choices, but the album it makes is saved over the remembered one. | Reproduced: album "Saved" and Archive stored, one failed read, a run without stacking to a new album "Trip": "Trip" and Archive are stored. The write reads the row itself, so nothing else is lost. `status.md` says such a run remembers nothing | Nothing is written over what wasn't read |

**How likely is C23?** Rare: the second event must be waiting when the first is
handled, as with Return on the pop-up and Return again while the app is busy.
That it can happen at all I checked with a small AppKit program: of two events
already queued, the second was handled before the first one's main-actor task in 50
of 50 tries. It is the reason `press()` is in the button's action. Not tried in the
app. It needs no failing catalog, unlike C19 and C20.

**A fix for C23:** put the destination (the server record, or Apple Photos) in
`Pressed` and use only that; and let `choose()` and `choosePhotoLibrary()` give up a
Publish being confirmed, as a changed address does, so a person who has just picked
another destination publishes nowhere. A test needs no gate:
`Task { await publish.choose(away) }`, `publish.press()`, then
`Task { await publish.confirm(pressed) }`.

**A fix for C24:** on a failed read, fill the form only if it was not already filled
for this server by an earlier failed read. For (b), load the saved choices only from
**Try Again**, or only while the person has changed nothing.

### The known limit: first-run choices after a failed read

- **The bar holds.** What runs is what the form shows, and the form shows Timeline.
- **It takes a deliberate step.** First-run choices turn stacking on, so **Publish**
  is off until the person turns **Stack with original** off.
- **The line is a little short.** It says the saved choices couldn't be read, not
  that the form shows others. It is at the top of a form that scrolls, and only
  **Publish**'s hint repeats it. File settings are Export's current ones too, so
  photos can carry a location the saved choice left out.

I would accept it, as C25 (Nit), once C24 is fixed. Better: a second sentence in
the line. That is the designer's and the owner's to decide. Refusing Publish
altogether would lock out a server whose settings are damaged until it is removed.

**Try Again that works** replaces the form with the saved choices: the person asked
for that, so it is a fair exception to C14. One that fails, or a change in another
window, is not (C24).

### C19: what was asked

| Read after the press | Is it the form's? |
|---|---|
| `photoLibraryChosen`, `service` | **Yes: C23** |
| `serviceID` after the check, `photoLibraryChosen` after each wait | Only to give up |
| `savedChoices` in `start()` | No: the remembered share link pair, for what is saved |
| `savedSettingsUnread` in `start()` | No: only whether the choices are saved |
| `photoLibrary`, `editor.watermarks` | No: the launch's library and the watermark store |

- **The wait.** With the chain held, the server got no request from the press on (4
  before, 4 during, 4 after). Cancel ended it at once with the chain still held: no
  run, no question. The map itself was saved afterwards, as **Done** promised.
- **Can it hang?** Only behind a write that never ends, and Cancel ends it.
- **Stacking off.** No wait: the run completed with the chain held, and searched for
  no original.
- **Retry Failed** uses the run's own server, settings, album, visibility and
  stacking, never the form's. The folder map is the one saved now (R23), after
  pending saves. It still refuses for a removed server or a changed address, and is
  called off if the map can't be read (#400); see C26.

### C20: what was asked

**What counts as damaged.** Text that isn't JSON, is empty, is `null` or isn't of the
right kind, and a map with one bad pair. No row, or an empty column, is "nothing
saved". Older choices with keys missing still read, `{}` too. One bad value inside
readable choices reads as its default without the line (`"visibility":"hidden"` gives
Timeline): a stated limit.

| Write | While the settings are unread |
|---|---|
| Folder map, **Done** | Blocked: the page can't be opened, and a failed read closes it |
| **Done** while a recheck is still reading | Allowed. The page was opened on the map as read |
| Choices, when a run starts | Not saved |
| Album a run made | **Saved: C27** |
| Export presets | Not the server's settings |

### `aMapThatIsNotSavedIsUnknownUntilRead`

It tests what it says. The failed save marks the map unknown and starts the restore in
one step, and the second held write keeps both until the test goes on, so the polled
state can't be missed. With the one line of the fix off it fails, so it doesn't pass
vacuously.

### What I ran

| What | Result |
|---|---|
| `swift build`, merged tree | Complete |
| Full `swift test`, once, merged tree | 2470 tests (2323 in 285 suites, 127.8 s; 147 in 22 suites, 13.3 s): 0 failed, 1 known issue (#346). No #376 hang |
| Publish (#400's too), write chain, preset, adjustment, import, failed-save, help and localization suites, in a copy | 384 and 91 passed |
| `PublishWriteTests` (31) with one fix switched off at a time, in the copy | Table below |
| `PublishWriteTests` and the write chain's, 20 times | 20 of 20, load average about 7 to 22 |
| Probes for C23, C24, C26, C27, the wait and the stored shapes | As above |
| Both Help Books from the guide, in the copy | Built: 59 and 3 topics |

| Fix switched off | Tests that fail |
|---|---|
| The run takes the press's values | `theRunHasTheValuesOfThePress` |
| Waiting for the map's save | `aMapThatIsNotSavedGivesThePublishUp`, `aMapThatIsNotSavedAsksNothing`, `aMapSavedDuringThePressIsUsed` |
| Giving up when that save fails | `aMapThatIsNotSavedGivesThePublishUp`, `aMapThatIsNotSavedAsksNothing` |
| The map is unknown after a failed save | `aMapThatIsNotSavedIsUnknownUntilRead` |
| Publish refuses without the map | `anUnreadMapIsNotPublishedWithAsEmpty`, `damagedSettingsAreNotReadAsNone`, `aMapThatIsNotSavedIsUnknownUntilRead` |
| Choices not saved over unread ones | `anUnreadMapIsNotPublishedWithAsEmpty`, `damagedSettingsAreNotReadAsNone` |
| Damaged JSON throws | `damagedSettingsAreNotReadAsNone` |
| D14 | `aLoadThatKeepsTheChoicesLeavesTheFormOn` |

**Determinism.** The held-chain tests rest on the structural argument (the held write
fixes the order), which I accept. The 20 runs are support, not proof of a rate.

**#400 is untouched:** no attempt row, lookup or kept upload changes, nothing in
`Remote/` does, and its suites pass.

### Not verified

- The app was not launched. C23 was shown on the model and with a separate AppKit
  program, not by pressing keys in the sheet.
- The line, **Try Again** and the dimmed form were not looked at.
- That C23 and C24 are new with `8045fce2`: from the old code by reading.
- A real server, the real Photos library, the Xcode 26.3 build, the bundles and
  `Scripts/test-app.sh` since the merge.

### Checked and fine

- The merge: no conflicts, 2136 keys in the String Catalog, the new one with the
  server's name as its argument.
- `DebugPublishCommands.swift` is still wholly in `#if DEBUG_SCRIPT`.
- The guide's two new sentences match the behavior.

### Not filed

- Apple Photos' remembered choices, if damaged in the preferences, read as none and
  are replaced by the next run. As before this branch.
- A Publish given up because its map wasn't saved says nothing in the sheet: the
  engineer's open question to the designer.

`/security-review` need not run again: no request, parser of outside files, file
writing or key handling changes.

## Eighth pass

Date: 2026-12-22, by a fresh reviewer. Reviewed: `a8197b67`..`c45a9df3` (the fixes
of C23 to C27 and D15 to D18), with all of `PublishModel.swift` and
`PublishSheet.swift`.

### Verdict

**Ready for the QA recheck.** C23 to C27 are fixed. I found no way for a photo to go
anywhere, or with any settings, other than what the form held at the press. Two new
Nits, C28 and C29; neither needs to hold the branch.

### Is the design coherent now?

**From the press to the last request: yes.** This part is no longer a patchwork.

- **One value.** `press()` runs in the button's own action and takes everything,
  the destination included, in one turn.
- **One place that decides.** `press()` refuses unless `canPublish` holds, in the
  model, whatever the button shows. Both ways into a run (straight, or by the
  question) go through `start` or `startPhotoLibrary`, which take only `Pressed`.
- **No live form reads.** What is still read afterwards only gives up, or says what
  to remember (table below).
- **It fails safe.** Two independent guards stop a changed destination: the captured
  record, and choosing gives the Publish up. With either one switched off the tests
  still pass; with both off they fail.

**Filling the form: still a patchwork.** What the form holds, and for whom, is spread
over about ten properties (`loadNumber`, `openingLoad`, `isLoading`,
`loadKeepsChoices`, `choicesServiceID`, `choicesWereRead`, `folderMapServiceID`,
`unreadServiceID`, `savedChoices`, and `serviceID`). C14, C15, C20, C24 and now C28
all come from there. If another fault is hiding, it is in that half.

**Why that need not hold the branch.** A fault there can show the wrong choices, but
not publish anything other than what is shown, since the press takes what is shown.
That separation is new with `8045fce2` and `8c49f47e`, and it is what the earlier
passes lacked. My advice is to ship this part, not split it off. If the form's loading
is changed again, replace those properties with one state value first.

### C23 to C27, D15 to D18

| # | State |
|---|---|
| C23 | **Fixed.** `press()` is called in the button's action, before the `Task`; Return is that same button's default-action shortcut, so it runs the same action. Either order of a pick and a press publishes nothing. Two leftovers without harm: C29 |
| C24 | **Fixed.** One load path the rule doesn't cover: C28 |
| C25, D15 | **Fixed.** One string, in the catalog, with the server's name as `%@` |
| C26 | **Fixed.** Without stacking the retry neither waits for nor reads the map |
| C27 | **Fixed**, for the run and its **Retry Failed** |
| D16 | **Fixed.** Cleared by the next press, by choosing another server or Apple Photos, and by a new opening; not set after **Cancel**. Picking the same server again leaves it |
| D17 | **Fixed. No test of its own is needed:** it is one line in the view, shown on `savedSettingsUnread`, which is tested, and `LocalizationTests` covers the string. M8 step 3 should name it |
| D18 | **Fixed.** The guide's text matches the behavior; both Help Books build |

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C28 | Nit | `PublishModel.swift:534`, `:584` (`choose`) | Picking the same server again, when its choices had been read before and this read fails, fills the form with first-run choices. `choicesServiceID` is cleared before the read, so the C24 rule doesn't see that the form was already filled. | Reproduced on the model: Archive, metadata None, stacking off; the server picked again with a failing read: Timeline, metadata All, stacking on. The line shows and says to check the choices, and **Publish** is off until stacking is turned off. A second failed pick keeps the choices. Fix: note before the reset whether the form was this server's, and fill in the `catch` only if it wasn't | C24: saved choices replace the person's only when they are read |
| C29 | Nit | `PublishModel.swift:540`, `:613`, `:1157`, `:1357` | Choosing a destination gives up a Publish being confirmed, but not its Skip or New Copy question, and opening the Server sheet gives up neither. | Reproduced on the model: the question for Home is up, Away is chosen; the sheet shows Away with the question for Home, and **New Copy** publishes to Home, with Home's values. The question names Home, and Home was shown at the press, so the bar holds. I found no way to do it by hand: the alert covers the sheet, and the form is off while confirming. Fix: `question = nil` in both `choose` functions | One rule for a Publish not yet started |

### Every live read after the press

| Read | What for |
|---|---|
| `confirming`, `serviceID`, `photoLibraryChosen` | Only to give up |
| The server's row in the catalog, before the check and again before the start | Only to give up |
| `savedSettingsUnread`, `savedChoices` in `start` | Only whether and what to remember (the share link's pair). They are the captured server's: choosing another gives the Publish up |
| `photoLibrary`, `editor.watermarks`, the preview generator | The launch's own; not in the form |
| The photos' edits | As they are when each photo is rendered, as in Export. Not in the form |

**Which row is written.** The remembered choices and a made album go to the captured
server's row. Checked with Away chosen while a run to Home was going: Home got its
choices and the album, Away's row did not change. A removed server's id is never used
again (`AUTOINCREMENT`), and a write for a missing server does nothing.

**The captured record gone stale**, changed in the catalog right after the press:

| Change | Result |
|---|---|
| Address | Nothing sent, no run; the sheet says the connection changed |
| Certificate | The same, by reading: one comparison covers both |
| Removed | Nothing sent, no run; the import window's reload then says the server was removed |
| Renamed | Published, as it should be: same address and key. The run keeps the old name |

**Retry Failed** uses the run's server, settings, choices and album. The server is
found by its uuid, refused if its address changed, and checked against its saved row.
Only the folder map is read as saved now (R23). **The results sheet**'s Create Link
uses the run and its own form.

### `temporaryFoldersPerLaunch`

**A test race, not a product fault.** Confidence: high for the mechanism, about 95 %
that it is what failed here (I have not caught the test itself failing).

- **Mechanism.** The lock belongs to the open file, not to the process. When any other
  test starts a process, the child holds a copy of every open file for a moment, until
  its program starts and close-on-exec takes effect. If the test closes its lock in
  that moment, the lock is still held, and the cleanup rightly leaves that folder.
- **Shown.** With the real `makeLaunch` and `removeLeftovers`, 1000 rounds each: 0 left
  behind with no processes starting, 15 with one thread starting `/usr/bin/true`, 0
  again without. In all 15 the folder and its lock file both stayed, which is the two
  issues seen here, and the next cleanup removed them. The same steps outside the app:
  0 of 5000 without, 684 with one thread, 2213 with four.
- **In the app** the worst case is a leftover folder that waits for the next launch.
  The other direction, removing a running copy's folder, can't come from this.
- **A fix, for whoever takes it:** let the test repeat the cleanup until the folder is
  gone. The product needs none.

### What I ran

| What | Result |
|---|---|
| Full `swift test`, once, in this worktree | 2476 tests (2323 in 285 suites, 125.3 s; 153 in 22 suites, 14.1 s): 0 failed, 1 known issue (#346). No #376 hang. #400's suites are in it |
| `PublishWriteTests` in a copy, with one thing switched off at a time | Table below |
| `PublishWriteTests` and the write chain's, 10 times, in the copy | 10 of 10, load average about 5 to 12 |
| Probes for C28, C29, the stale record and the rows written | As above |
| `Scripts/build-app.sh all`, in the copy | Both bundles; Help Books of 59 and 3 topics |

| Switched off | `PublishWriteTests` (37) |
|---|---|
| `PublishModel.swift` as at `a8197b67`, with only the new field added so the tests compile | 32 issues: the six new tests and `aMapThatIsNotSavedGivesThePublishUp` |
| C23, both guards | `aServerPickedAtThePressGetsNothing`, `applePhotosPickedAtThePressGetsNothing` |
| C23, either guard alone | None fail: each covers for the other |
| C24, fill at every failed read; or let a kept load end the line | `onlyATryAgainThatWorksReplacesTheChoices`, each time |
| C26 | `aRetryWithoutStackingNeedsNoMap` |
| C27 | `aRunOverUnreadSettingsRemembersNoAlbum` |
| D16, no reason | `aMapThatIsNotSavedGivesThePublishUp`, `aMapThatIsNotSavedIsSaidOnlyWhereItApplies` |
| D16, reason also after Cancel; or not cleared by choosing | `aMapThatIsNotSavedIsSaidOnlyWhereItApplies`, each time |

**Determinism.** The new tests rest on a structural argument, which I accept: a held
chain, or both orders of the two tasks given as arguments. The 10 runs are support, not
a rate. The tests of C14, C15, C19 and C20 are unchanged but for one added check of
D16's line.

### Not verified

- The app was not launched. That the press comes first in the button's action, by click
  and by Return, is from reading the view; no key was pressed in the sheet.
- Whether SwiftUI calls the pop-up's setter when the ticked server is picked again
  (C28 needs that by hand).
- The press takes what the model holds. After a pick of Apple Photos, a Return in the
  moment before the sheet redraws would publish with its settings not yet drawn. By
  reading only; a server can't do this, since its check comes between.
- The look of the new lines; a real server; the real Photos library; the Xcode 26.3
  build and `Scripts/test-app.sh` (the engineer's results stand).

### Not filed

- `temporaryFoldersPerLaunch`: the owner's decision, with the cause above.

`/security-review` need not run again: no request, parser of outside files, file
writing or key handling changes.
