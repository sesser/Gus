Issue: #401 · Complexity: Hard

# Smaller integrity items from the 2026-12-14 audit: status

Bug fix, branch `bug/audit-smaller-integrity`, cut from `develop` at `06ace366`.
One signed commit per part.

**Status: Done**, with two remainders that are not this branch's to decide or
touch: the writes in `PublishModel.swift` (part 5, #400 has the file) and range
checks on stored stacks (part 7, question Q2).

| Part | Commit | State |
|---|---|---|
| 1 Sidecar overwritten after a failed re-read | `8e4290c5` | Done |
| 2 Metadata refresh marks a failed batch as done | `6fdd7a2f` | Done |
| 3 Left-over `.download-…` files | `561055e9` | Done |
| 4 429, 500 and 408 during a server import | `038c3258` | Done |
| 5 Preset writes beside the write chain | `ec500659` | Done for presets; `PublishModel.swift` remains |
| 6 Unreadable folders left out in silence | `bfe71995` | Done |
| 7 Preset file limits and ranges | `e6e6cc89` | Done for preset files; stored stacks stopped, Q2 |

No migration, no pipeline version bump, no golden change, nothing added to the
network allowlist, no dependency (part 7 uses Apple's Compression framework).

## Bug

Each part: how to reproduce, what happened, the cause, what was built, and the
test with how it was shown to fail without the fix.

### 1. `SidecarFiles.write` could replace another app's sidecar

- **Reproduce:** a sidecar that exists but can't be read at the moment of
  writing (permissions, a dangling link, a read error, malformed XML), then
  change the photo's rating.
- **Expected / actual:** the file is left alone and the write is reported /
  the file was replaced by a packet holding only this app's values.
- **Cause:** a failed read was treated like a missing file, so writing started
  from an empty packet.
- **Built:** only a name that is truly absent (checked without following
  links) gets a new packet. Anything else that can't be read or parsed throws.
  The change stays queued, and Activity says "Could not write N sidecar files."
  as it does for other failed writes.
- **Tests:** `SidecarSyncTests`: `aSidecarThatCannotBeReadIsNeverReplaced`,
  `writingNeverReplacesWhatItCannotRead`. Against the unfixed code both failed
  (10 issues; the file had become a 507-byte packet).

### 2. A failed metadata batch was marked as done

- **Reproduce:** ExifTool crashes during the refresh that follows an update.
- **Expected / actual:** those photos are read again later / up to 64 photos
  were marked current and never read again.
- **Cause:** the read's error was swallowed and the whole batch stamped.
- **Built:** `StaleMetadataRefresh`. A failed batch is read again file by file;
  what reads is saved, and only the files that fail alone stay due.
- **Chosen, so it can't loop:** one run walks the ids once and never goes back.
  A batch in which every file fails ends the run (the reader is broken, not the
  files). What is still due is tried at the next run: a launch, or a volume
  change. A file whose disk was disconnected stays due; a cancelled run marks
  nothing.
- **Tests:** `StaleMetadataRefreshTests` (4). With the old logic put back in the
  new type (the error swallowed) all 4 failed (12 issues).

### 3. Crashed server imports left hidden files

- **Reproduce:** kill the app while a server import downloads.
- **Expected / actual:** the partial file goes at some point / it stayed in the
  person's folder for good.
- **Built:** `RemotePartialFiles`, swept at the start of each server import.
- **The rule.** A file is removed only when all of these hold:
  - it is directly in that import's destination folder (never a subfolder);
  - its whole name is `.download-<UUID>.<extension>`, the UUID in the upper-case
    form Foundation writes and the extension one the app imports;
  - it is a regular file (not a link or folder), owned by the user, with one
    hard link;
  - the newest of its modification, status change and creation times is more
    than 24 hours ago, so a download running in another copy of the app is safe.
- **Tests:** `RemotePartialFileTests` (4). With the sweep call removed,
  `anImportSweepsItsDestination` failed; the other three test the rule itself.

### 4. A busy server was asked for every remaining photo

- **Reproduce:** a server or proxy that answers downloads with 429.
- **Expected / actual:** the import eases off / every remaining download was
  tried at once and counted as that photo's failure.
- **Owner's ruling (2026-12-22):** back off, then stop.
- **Numbers:** 408, 429 and 500 on a download: up to 3 more tries for the same
  photo, after 2, 10 and 30 s. `Retry-After` (seconds or an HTTP date) makes a
  wait longer, never shorter, and at most 60 s; so one photo waits 3 minutes at
  most. A header that is negative, past, over 64 bytes or unreadable is
  ignored. If the photo still fails the run stops, the photo is counted as
  failed, and the rest are never asked for.
- Stop during a wait ends it at once. The window shows the existing "Waiting
  for …" line meanwhile. The wait is injected (`RemoteImporter(wait:)`), so no
  test sleeps. Retries send the same allowlisted request.
- 502 to 504 and an unreachable server keep 1, 2 and 4 s. Publishing is
  unchanged.
- **Tests:** `RemoteBusyTests` (6), `ServerImportTextTests` (1). With no status
  counted as busy (the old behavior) 4 of the 6 failed (42 issues); the other
  two test the header's parsing and the waits' arithmetic.

### 5. Preset changes bypassed the write chain

- **Reproduce:** rename or delete a preset while the catalog refuses writes.
- **Expected / actual:** a warning, and the list shows what is saved / nothing
  was said. A change could also overtake writes made before it.
- **Cause:** `Task { try? await … }` in the four changes. Since #404 they live in
  `PresetLibraryModel.swift`, not `PresetActions.swift`.
- **Built:** `update`, `delete`, `renameCollection` and `deleteCollection` go
  through `LibraryModel.persist`, with #399's failed-save warning (existing
  text). The list is read when no write is left. After a failed rename the name
  field in the preset manager returns to the saved name.
- **Tests:** `PresetWriteTests` (2, each on all four changes). Against the
  unfixed code both failed (84 issues; the four failure cases ended at the time
  limit because no warning came).

### 6. Unreadable folders were left out in silence

- **Reproduce:** import a folder or card with a subfolder you may not open.
- **Expected / actual:** it is named / the import looked complete.
- **Cause:** `FileScanner`'s error handler returned "go on" and dropped the error.
- **Built:** `FileScanner.scan` returns the files and what could not be read. A
  folder import adds those to its failures ("Could not import: N"). The import
  window shows an alert and a warning in Activity naming up to 10 paths, when
  the source is scanned: before the import, so a card is not erased as fully
  copied. It says each path once per source. A source that can't be read at all
  is now an error, not an empty source. Hidden folders are still skipped.
- **Shared lines (#398 also edits two of these files; its lines are others):**
  - `SourceScanner.swift`: the `scan` function and a new `SourceScan` above it.
    #398 changed the sort at the end of `shots(from:)`.
  - `CardImportModel.swift`: one property after `leftOut`, one line in
    `rescan`, three lines in its scan task, and `reportUnreadable` before
    "MARK: Selection". #398 changed `startImport`, the quit check and `finish`.
  - `docs/USER_GUIDE.md` and `Localizable.xcstrings`: added text.
  - `CopyImporter.swift` is not touched.
- **Tests:** `UnreadableFolderTests` (4), `UnreadableSourceTests` (1, library
  app and importer). With the handler dropping errors again, and the check of the
  source itself removed, all 5 failed (10 issues).

### 7. Preset files: no output limit, no range check

- **Reproduce:** import a preset file of a few kilobytes that unpacks to
  gigabytes, or one with an exposure of 1e300.
- **Expected / actual:** refused; brought into range / memory filled; the value
  was stored and rendered.
- **Built, size:** contents are decompressed 1 MiB at a time and refused past
  1 GiB ("too large" in the list of files not imported). That holds about 100
  of the largest usual look-up tables. Export has the same limit, so the app
  never writes a file it would refuse to read.
- **Built, range:** `EditStack.clampedToParameterRanges()` in the new
  `Edits/ParameterRanges.swift`, from `Adjustments.moduleDescriptions`. Its one
  caller is `PresetFile.adjustmentPresets`. Values are clamped, as the two other
  preset importers already do. Unknown kinds, newer versions and undescribed
  parameters stay as they are, so this does not work against #396.
  `Adjustments.swift` is not touched.
- **Stopped:** stacks and presets already in the catalog are not range checked.
  See Q2. `storedStacksAreUntouched` pins that they load and hash as before.
- **Tests:** `PresetFileLimitTests` (7). With both limits and the clamp removed
  the 3 tests of the fix failed (7 issues); the other 4 check that valid files,
  values and stored stacks are unchanged.

## Runs

| When | Command | Result |
|---|---|---|
| Baseline, `06ace366` | `swift build --build-tests` | Complete, 93.58 s. No full test run was made before the change |
| All parts | `swift test` | 2360 tests passed (2256 in 282 suites, 170.8 s; 104 in 20 suites, 14.7 s), 0 failed, 1 known issue (#346). An earlier full run exited 0 but its log was lost (another session shares the scratch folder), so it is not counted |
| All parts, CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, 125.15 s; no warning in a file this branch changes |

No scripted app check was run, `Scripts/build-app.sh` was not run, and the new
alerts have not been looked at.

**Determinism.** The new tests share no state and use no clock: waits and the
sweep's date are injected, the app-model tests wait on observed changes, and
each has its own temporary folder or library. The one exception is
`aChangeWaitsForTheWritesMadeBeforeIt`: with the fix it can't fail, because the
chain is held; without it, it relies on the stray write landing within 20 reads,
which it did for all four changes.

## Manual checks

- **M1.** Import window, a folder with a locked subfolder
  (`chmod 000 <folder>/<sub>`): the alert names the subfolder, and its title and
  list read well.
- **M2.** Preset manager: rename, move and delete still show at once.
- The busy-server alert is not easy to reach on a real server; its wording is
  under **New wording**.

## New wording (for the designer)

1. Server import, alert title: "“‹server›” kept answering with an error (429)".
2. Its message: "‹N› photos were imported before the import stopped. The server
   could not send ‹photo› after several tries. Photos already imported are
   marked, so importing again later takes only the rest. If the same photo fails
   again, leave it out."
3. Import window, alert and Activity: "Some of “‹source›” can't be read, so
   photos in it are left out:", then the paths, one per line, and the existing
   "And ‹N› more."
4. Activity: "Could not export the presets: their look-up tables make the file
   too large. Export fewer presets at a time."
5. Preset import, a refused file's reason: "too large" (in English in code, as
   the other reasons are).

`docs/USER_GUIDE.md` has a sentence or two for parts 4, 6 and 7.

## Known limits

- The sweep runs only when another server import goes into the same folder.
- There is no limit on a whole run's waiting: a server that throttles every
  photo but answers in the end makes a long import, with Stop working at once.
- A server asking for more than a minute is asked again after a minute, three
  times, and then the import stops.
- An unreadable folder is named in an alert, but the import can still be
  started and the card ejected.

## Open questions

- **Q1 (owner).** 500 is on the ruling's list, and some servers answer it for
  one broken photo every time. Such a photo now stops every import that includes
  it until it is left out; the alert names it. Is that right for 500?
  Recommendation: keep it, as ruled.
- **Q2 (owner).** A stored stack with an out-of-range value (a hand edit, an
  older preset file) loads and renders with that value. Clamping it on reading
  would change the picture and its render hash; refusing it would turn editing
  off for the photo. Recommendation: leave stored stacks alone. New
  out-of-range values can no longer come in through a preset file, and
  `photocli` already checks its ranges.

## Remains

- `PublishModel.swift`, after #400: `saveFolderMap`, `savePublishChoices` and
  `rememberMadeAlbum` are `Task { try? await … }`; saving and deleting an export
  preset there also drop their errors.

## Not filed

- `ExportModel` (deleting an export preset), `KeywordSuggestionModel` (storing
  suggestions) and `CardImportModel` (saving and deleting a metadata preset)
  also drop write errors. Not named in the issue.
- `docs/features/immich-import/status.md`, **Retries and timeouts**, says other
  statuses are counted and the job goes on. That is no longer so for 408, 429
  and 500 (part 4). Left as that feature's record.

## Proposed SCOPE text

For the product manager at Ship; `docs/SCOPE.md` is not edited here.

- **Immich import**, after "stops it after bounded retries and says which,
  keeping what verified": "A download answered with 408, 429 or 500 is asked for
  again after 2, 10 and 30 s (or the server's `Retry-After`, at most 60 s), then
  the import stops and names the photo (#401). A download a crash left behind
  (`.download-<UUID>.<ext>`, the user's own, over a day old) is removed by the
  next server import into that folder."
- **XMP sidecars**: "A sidecar that exists but can't be read is never replaced;
  the write is reported and stays queued (#401)."
- **Metadata**: "A failed refresh batch is read again file by file; files that
  still fail stay due for the next launch or volume change (#401)."
- **Import**: "Folders that can't be read are counted as failures in a folder
  import and named by the import window before the import (#401)."
- **Presets**: "A preset file may hold 1 GiB decompressed, on export too; its
  out-of-range values are clamped. Stacks in the catalog are not range checked
  (#401)."
