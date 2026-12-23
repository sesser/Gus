Issue: #401 · Complexity: Hard

# Smaller integrity items from the 2026-12-14 audit: status

Bug fix, branch `bug/audit-smaller-integrity`, cut from `develop` at `06ace366`.
One signed commit per part.

**Status: Done**; the findings of the first three review passes
are fixed, and the fourth passed it for QA (below). Part 5's writes in
`PublishModel.swift`, which waited for #400, were added after that review
(`0c06eb00`). The fifth pass sent them back (fixed in `ab67aef5`), and so did
the sixth and the designer's third (`8045fce2`), and the seventh and the
designer's fourth; their findings are fixed in `8c49f47e`, which has not been
reviewed yet.

| Part | Commits | State |
|---|---|---|
| 1 Sidecar overwritten after a failed re-read | `8e4290c5` | Done |
| 2 Metadata refresh marks a failed batch as done | `6fdd7a2f`, `a12491ef`, `b54c66e6`, `88007a22`, `ec5454eb`, `77b73067` | Done |
| 3 Left-over `.download-…` files | `561055e9`, `4311b45d` | Done |
| 4 429, 500 and 408 during a server import | `038c3258`, `0d6ffb98`, `20455eff` | Done |
| 5 Preset writes beside the write chain | `ec500659`, `787c15d7`, `c9cfdc68`, `0c06eb00`, `ab67aef5`, `8045fce2`, `8c49f47e` | Done |
| 6 Unreadable folders left out in silence | `bfe71995`, `013f5b2d`, `c3385dce` | Done |
| 7 Preset file limits and ranges | `e6e6cc89` | Done, for preset files only, by ruling Q2 |

No migration, no pipeline version bump, no golden change, nothing added to the
network allowlist, no dependency (part 7 uses Apple's Compression framework).

## Owner's rulings, 2026-12-22

- **Part 4:** back off, then stop.
- **Q1, revises part 4 for 500 only:** after the retries a 500 is that photo's
  failure and the import goes on. It stops only when the next photo ends in 500
  too. 429 and 408 stop as before.
- **Q2, item 7:** values already stored in the catalog are left alone. Only
  preset files are clamped. Item 7 is done to that extent.

## Review findings, first pass

| # | Outcome |
|---|---|
| C1 | Fixed, `787c15d7`. A write states only what changed (`AdjustmentPresetChange`: name, collection or one group) and is applied to the row as the catalog holds it when its turn comes (`Catalog.changeAdjustmentPreset`). A preset deleted meanwhile stays deleted. The list also shows each change at once, also while the chain is busy. Turning a group off and on again now keeps its values. Test: `changesMadeWhileAWriteRunsAreAllSaved` (five changes from one old copy, then a collection rename); a version of it with four changes failed on the unfixed code (2 issues) |
| C2 | Fixed, `013f5b2d`. A folder import's Activity row names what the scan couldn't read after the counts, up to 10 paths for each folder, in D2's wording (`ImportSummary.unreadable`). Test: `aFolderImportNamesItInActivity`, failed on the unfixed code |
| C3 | Fixed, `a12491ef`. A master the reader had nothing for is done with when its volume is still mounted; it stays due only when the volume went away. Tests: `unreadableIsDoneWith`, failed on the unfixed code; `unpluggedStaysDue` keeps the other half |
| C4 | Fixed, `a12491ef`. The protocol's comment says that a reader's own failure is thrown and that nothing is then known about the batch |
| D1 | Fixed, `013f5b2d`. Title and message with one **OK**, through `serverAlert`; its type keeps its name. Test: `theFolderIsNamedOnceBeforeTheImport`, failed on the unfixed code |
| D2 | Fixed, `013f5b2d`, as written |
| D3 | Fixed, `0d6ffb98`, as written. It still reads right: the alert appears for 429 and 408, and for a second 500 in a row, and names the photo the import stopped at |
| D4 | Fixed, `0d6ffb98`: the designer's first sentence; the rest is new, for ruling Q1 (**New wording**, 6) |
| D5, D6, D7 | Fixed, `013f5b2d` and `7c5361fc`, as written |
| Hardening: sweep by path | Done, `4311b45d`: one directory descriptor, `fstatat` without following links, `unlinkat`. No new test: the existing four cover the behavior, and the race it closes can't be staged |
| Hardening: xz decoder memory | Nothing to set: the Compression framework has no memory limit. Measured on macOS 27.3 with files whose header claims a dictionary of up to 4 GiB: that only reserves address space (68-byte file: 1 MB used). What it really uses grows with the decompressed bytes (904 MB for 900 MB), which the 1 GiB limit bounds. So reading the largest allowed file takes about 2 GB at worst |

## Review findings, second pass

| # | Outcome |
|---|---|
| C5 | Fixed, `c9cfdc68`: saving and importing presets wait for the write chain first. Tests: `anImportAfterARemovalIsKept`, `aSaveAfterADeletionIsKept`; on the unfixed code both failed, the new preset gone. The other preset writes (change, delete, rename and delete a collection) already go through the chain; there is no further one |
| C6 | Fixed, `b54c66e6`; the rule is in part 2. Tests, with the app's ExifTool reader and with ImageIO: `unopenedFileKeepsItsValues`, `lockedFolderStaysDue`; also `accessLostDuringTheRead` and `unopenedVideoStaysDue`. All four failed on the unfixed code (16 issues). The existing `unreadableIsDoneWith` (a deleted file on a mounted volume) and `unpluggedStaysDue` still pass. Found on the way: with a locked file in the batch, a broken reader no longer ended the run; `aBrokenReaderEndsTheRunPastALockedFile` failed before that was fixed |
| C7 | Fixed, `c9cfdc68`: a group turned on is listed once it is saved, with its values; until then the preset shows it off. Every other change still shows at once. Test: `aGroupTurnedOnIsShownWithItsValues`, failed on the unfixed code (2 issues); `changesMadeWhileAWriteRunsAreAllSaved` now expects this |
| C8 | Done, **Known limits** |
| D8 | Fixed, `20455eff`, as written; one key with plural forms. Test: `twoPhotosInARowAreSaid`, failed on the unfixed code; it also checks that 408 and 429 keep their message |
| D9 | Fixed, `20455eff`, as written |
| D10, D11 | Fixed, `c3385dce`, as written |

## Review findings, third pass

| # | Outcome |
|---|---|
| C9 | Fixed, `ec5454eb`: `F_SETNOSIGPIPE` on ExifTool's input pipe, so the write throws. The signal's own disposition is untouched. Test: `exifToolDies`, with a script in ExifTool's place that dies on one of three files: the other two are read, that one stays due. On the unfixed reader the test process ended with signal 13 in 3 of 3 runs. Other subprocess pipes: below |
| C10 | Fixed, `77b73067`: an empty answer (ExifTool's name-only entry, or none from ImageIO or AVFoundation) for a file that opens never removes stored values. The photo stays due. If it would remove nothing, the photo is done, so one without metadata is read once. "Remove" is found by applying the answer to a copy of the row, not from a list of fields. Tests, with both readers: `damagedFilesKeepTheirValues` (empty, zeros, cut to 60 bytes; read once the good files are back), failed on the unfixed code (9 issues); `noMetadataIsDone`; also `deletedKeepsItsValues`. These last two hold what was already right |
| C11 | Changed, `77b73067`: failures are no longer counted. After a failed batch the reader is asked for a photo that doesn't exist. One that works has no answer; a broken one fails, and the run ends there. Videos don't matter, and files that kill ExifTool never keep the run from later photos. No rule at all would cost about 2 s for each stale photo at every launch while ExifTool is broken. `develop` had no rule: it marked every failed batch done. Tests: `aBrokenReaderEndsTheRun` (now with a video and a locked file in the batch; 3 issues on the unfixed code), `failingFilesDoNotEndTheRun` (2 issues) |

**Subprocess pipes in the repository** (every use of `Process` and `Pipe`):

| Where | Writes to a pipe? |
|---|---|
| `ExifToolMetadataReader` | Yes, in two places (the command, `close`), one pipe: fixed |
| `HelpBookWriter`, twice (`hiutil`; build tool and tests, not the app) | No, reads only |
| Tests: `MergeSafetyTests`, `HDRExportJobTests`, `InAppHelpTests`, `Deadline` | No |

Cloud-only files were judged by reading only, by the reviewer: opening one may
start its download, off the main thread, as the readers did before.

## Review findings, fourth pass

Ready for QA; two Nits.

| # | Outcome |
|---|---|
| C12 | Dropped on this branch. Each ended ExifTool session leaves one file descriptor open (the read end of its output pipe), the same as on `develop`; it takes about 100 crashes in one session of the app to matter. The fix is in the proposed issue |
| C13 | Done: the limit on partial answers is under **Known limits** and in the proposed SCOPE text |

**For the owner.** With C9 fixed, an Immich import during which ExifTool dies now
stores that photo without metadata, in silence and marked as read, where
`develop` was killed before storing it. The proposed issue covers it.

## Review findings, fifth pass

C14 to C17 come from `0c06eb00`: the sheet's reads waited for the write chain
while the form could still be used. All are fixed in `ab67aef5`.

| # | Outcome |
|---|---|
| C14 | The form is off, with **Cancel** on, from the opening, or from picking a server, until that server's saved choices are in it (`formIsOff`). Each load of the form has a number, and only the newest may change it. Tests: `theFormIsOffUntilTheSavedChoicesAreIn`, `theFormIsOffWhileAServerIsChosen` |
| C14, other late loads found and closed | (a) The opening's own choice of server can't replace a later one: `theOpeningDoesNotReplaceAServerChosenMeanwhile`. (b) A saved server that changes while the sheet opens doesn't bring back the last opening's server: `aServerChangeDuringTheOpeningChoosesNothing`. (c) A recheck that keeps the form as it is, overtaking a load, would have kept the previous server's choices: it now loads this server's, `onlyTheNewestLoadTurnsTheFormOn`. (d) A folder map kept while saved settings are being read: they are read again (`WriteChain.read`); its test is C22's |
| C15 | With a new server's id the map becomes empty and not loaded. **Edit Folder Map…** is dimmed, and the page neither opens nor saves, unless the map is loaded and is that server's. A map that can't be read isn't taken for an empty one either. Tests: `aFolderMapIsNeverSavedOverAnotherServers`, `aFolderMapThatIsNotReadCannotBeEdited` |
| C16 | A saved preset is selected only if none was picked, saved or loaded since. Tests: `aPresetPickedDuringASaveStaysPicked`; `theLastPresetSavedIsSelected` |
| C17 | Stop ends the wait at once (`WriteChain.settledUnlessCancelled`): nothing was sent, and the run stays as it was. **Quit:** Stop and Quit, and a quit while a publish is ending, wait for the run for at most 15 s. A retry at this wait now ends at once, so the quit goes on. Tests: `stopEndsARetryThatWaits`, `stoppableWait` |
| C18 | Corrected in the table under part 5 |

**Shown to fail without the fix.** On the model of `0c06eb00`, with `formIsOff`
and `canEditFolderMap` answering as its sheet did: every test above but three.
Among them the other server's map was really saved over. The three:
`theLastPresetSavedIsSelected` holds what was already right; `stoppableWait` tests
a new function; `aServerChangeDuringTheOpeningChoosesNothing` fails with its guard
removed. So does `onlyTheNewestLoadTurnsTheFormOn` for (c), and
`theOpeningDoesNotReplaceAServerChosenMeanwhile` without the load number.

## Review findings, code review's sixth and design's third pass

The bar: photos are published only with the server, visibility, album, metadata
setting and folder map the form showed when **Publish** was pressed. All in
`8045fce2` (one of its tests waited wrongly and is corrected in the next commit).

| # | Outcome |
|---|---|
| C19 | What a run uses is taken in the button's own action, before anything else can run (`PublishModel.Pressed`: photos, choices, description, share link, folder map), and is the only thing the check, the question and the run read. For Apple Photos too. The cases are below. Tests: `theRunHasTheValuesOfThePress` (a change during the check, and one while the question is up), `aMapThatIsNotSavedGivesThePublishUp`, `aMapThatIsNotSavedAsksNothing`, `aMapSavedDuringThePressIsUsed`, `aMapThatIsNotSavedIsUnknownUntilRead` |
| C20, D12 | As the designer wrote it: the line under **Destination** with **Try Again**, no folder count and no "No original can be found yet" while the map isn't loaded, **Publish** (with the line as its hint) and **Check Originals** off while **Stack with original** is on. The model enforces it (`canPublish`, `canCheckOriginals`). Damaged JSON, in the map or the choices, counts as not read (`Catalog.publishSettings` throws). Nothing is written over what couldn't be read: the map can't be edited, and a run without stacking doesn't remember its choices. Tests: `anUnreadMapIsNotPublishedWithAsEmpty`, `tryAgainReadsTheSavedSettings`, `damagedSettingsAreNotReadAsNone` (map, choices) |
| C21 | A read that fails while the folder map page is open closes the page, and the line shows: the edit is lost, but not in silence. Test: `aFailedReadClosesTheFolderMapPage` |
| C22 | Test: `aFolderMapKeptDuringAReadStays`, five rounds. With a plain read in place of `WriteChain.read` it failed 5 of 5 |
| D13 | `begin()` forgets the server, its map and the failed read. Test: `aLaterOpeningForgetsTheLastServer` |
| D14 | The form stays on for a load that keeps the person's choices, decided after the `choicesServiceID` test; **Publish** and **Edit Folder Map…** wait. Test: `aLoadThatKeepsTheChoicesLeavesTheFormOn`. C14's tests are unchanged and pass |

**C19, case by case**

| When | What happens |
|---|---|
| The map's save is still on its way at the press | Publish waits for it, showing Checking…, before it contacts the server. **Cancel** ends the wait. Only with **Stack with original** on: a run without it uses no map |
| That save fails | The Publish is given up: no request, no question, no run. The sheet says so beside the buttons (D16), Activity has the existing failed-save warning, and the form shows the saved map |
| The save fails before the press | The map shown is then unknown until the saved one is read: **Publish** is off for that moment |
| The question is up | No map save can be on its way: the question comes only after the wait |
| The run has started | It keeps the values of the press, whatever fails later |

**Shown to fail without the fix.** On the model of `e34fb175`, with the new
names answering as it behaved, every test in the first table but two. C22's holds what was
right: see its row. `aMapThatIsNotSavedIsUnknownUntilRead` was written after
and fails with its one line removed.

## Review findings, code review's seventh and design's fourth pass

All in `8c49f47e`.

| # | Outcome |
|---|---|
| C23 | The destination (the server's record as shown, or Apple Photos) is part of `Pressed`, taken with everything else in the button's action, where `canPublish` must hold for it. Choosing a server or Apple Photos gives up a Publish being confirmed (`cancelSheetWork`). So a pick and a press in one moment publish nothing, whichever task runs first. Tests: `aServerPickedAtThePressGetsNothing`, `applePhotosPickedAtThePressGetsNothing` (both orders; to and from Apple Photos; what each destination received, and both servers' saved choices) |
| C24 | After a failed read the form's choices count as the person's. A **Try Again** that fails leaves them; so does a change of the server in the import window, which also leaves the line, since those choices still aren't the saved ones. Only a **Try Again** that works (or picking the same server again in **Destination**, if that read works) fills the form. Test: `onlyATryAgainThatWorksReplacesTheChoices` |
| C25, D15 | The line's second sentence, as the designer wrote it |
| C26 | The retry of a run without stacking neither waits for nor reads the folder map. Test: `aRetryWithoutStackingNeedsNoMap` |
| C27 | An album made by a run over unread settings isn't remembered, by its **Retry Failed** either. Test: `aRunOverUnreadSettingsRemembersNoAlbum` |
| D16 | "The folder map couldn't be saved. Nothing was published." beside the buttons; not after **Cancel**; gone at the next press or when another destination is chosen. Tests: `aMapThatIsNotSavedIsSaidOnlyWhereItApplies`, `aMapThatIsNotSavedGivesThePublishUp` |
| D17 | The line under **Folder map**, as written; no test of its own |
| D18 | The guide's text, as written |

**Shown to fail without the fix:** with `PublishModel.swift` as before, every test
named here fails, in every order (32 issues).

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
- **When a photo is done (C3, C6).** Each file is opened and its first byte read,
  before and after the reader runs:
  - it opens both times and the reader didn't fail: read, its answer is stored,
    unless the answer is empty and would remove stored values: then the file is
    damaged, and the photo stays due with its values (C10);
  - "no such file" with the volume mounted: deleted, done, nothing stored;
  - anything else (no permission, an I/O error, a share that dropped, the volume
    gone): still due, its answer is dropped and the stored values stay.
- **What the readers say about a file they can't open.** ExifTool gives an entry
  holding only the name, which emptied latitude, longitude, camera serial and
  35 mm focal length when stored (on `develop` too). ImageIO gives no answer.
  AVFoundation, for videos, gives none either (tested).
- **Chosen, so it can't loop:** one run walks the ids once and never goes back.
  It ends early only when the reader fails even for a photo that doesn't exist
  (C11). What is still due is tried at the next run: a launch, or a volume
  change. A cancelled run marks nothing.
- **ExifTool dying** ended the whole app before C9's fix, so none of this was
  reached with the real reader.
- **Tests:** `StaleMetadataRefreshTests` (14; those of C3, C6 and C9 to C11
  above). With the old logic put back in the new type (the error swallowed) the
  first 4 failed (12 issues).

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
- **Owner's rulings (2026-12-22):** back off, then stop; for 500, only when two
  photos in a row end in it.
- **Numbers:** 408, 429 and 500 on a download: up to 3 more tries for the same
  photo, after 2, 10 and 30 s. `Retry-After` (seconds or an HTTP date) makes a
  wait longer, never shorter, and at most 60 s; so one photo waits 3 minutes at
  most. A header that is negative, past, over 64 bytes or unreadable is
  ignored. If the photo still fails with 429 or 408 the run stops, the photo is
  counted as failed, and the rest are never asked for.
- **500.** The photo is counted as failed with the existing text ("‹photo›: the
  server could not provide the original (500).") and the import goes on. The
  end is that of any import with failures: "Imported ‹N› photos. 1 could not be
  imported." The edges:
  - "The next photo" is the next download attempted. A photo skipped because it
    is in the library already, or because the destination can't be written, is
    not one, and doesn't reset the count.
  - A download that ends any other way resets it: one that arrives (even if its
    check then fails), a 404, another counted status, a local write error.
  - The last answer decides: 500, 500, 500, then 429 is a 429 and stops at once.
  - When two in a row stop the run, both are listed as failures and the alert
    names the second.
- Stop during a wait ends it at once. The window shows the existing "Waiting
  for …" line meanwhile. The wait is injected (`RemoteImporter(wait:)`), so no
  test sleeps. Retries send the same allowlisted request.
- 502 to 504 and an unreachable server keep 1, 2 and 4 s. Publishing is
  unchanged.
- **Tests:** `RemoteBusyTests` (11), `ServerImportTextTests` (2; the second is D8's). With no status
  counted as busy (the old behavior) 4 of the first 6 failed (42 issues); the
  other two test the header's parsing and the waits' arithmetic. Of the five
  for the revised 500 rule, four failed on the code before it (14 issues); the
  fifth, `theLastAnswerDecides`, keeps what already held.

### 5. Preset changes bypassed the write chain

- **Reproduce:** rename or delete a preset while the catalog refuses writes.
- **Expected / actual:** a warning, and the list shows what is saved / nothing
  was said. A change could also overtake writes made before it.
- **Cause:** `Task { try? await … }` in the four changes. Since #404 they live in
  `PresetLibraryModel.swift`, not `PresetActions.swift`.
- **Built:** `change`, `delete`, `renameCollection` and `deleteCollection` go
  through `LibraryModel.persist`, with #399's failed-save warning (existing
  text). The list is read when no write is left. After a failed rename the name
  field in the preset manager returns to the saved name.
- **Tests:** `PresetWriteTests` (6; those of C1, C5 and C7 above). The first two, each on all four
  changes, both failed against the
  unfixed code (84 issues; the four failure cases ended at the time
  limit because no warning came).

**The Publish sheet (`PublishModel.swift`), after #400 was merged.**

- **Reproduce:** keep two folder maps in a row, or save two presets under one new
  name in a row; or do any of the five while the catalog refuses writes.
- **Expected / actual:** the later one is saved, one preset, a warning / in the
  tests the older folder map landed last, there were two presets of one name, and
  nothing was said.
- **Built:** all five writes go through `LibraryModel.persist`, as the preset
  manager's do: it is the one place that has the window's order and #399's warning
  (existing text). A preset is looked up by name in its turn. The sheet, the
  preset list and a retry read what is saved only when no write is left, so a map
  just kept is not replaced by the one before it. #400's runs, records, lookup and
  results text are unchanged.
- **When a save fails:** one warning in Activity ("The change couldn't be saved.
  …" with the reason), as for every failed save, so Undo is cleared too. Nothing in
  the sheet itself: Activity is behind it until it closes. Then:

  | Write | What the app holds afterwards |
  |---|---|
  | Folder map (**Done**) | Goes back to the saved map; if that changes it, Check Originals' result is cleared. A Publish pressed with it is given up (C19). If the saved map can't be read either, the sheet says so (D12) |
  | Choices remembered when a run starts | Go back to the saved ones. The run goes on with what was chosen; the next opening shows the saved choices |
  | Album a run made | The open form keeps it, since it is on the server. The next opening shows no album: the run's own choices were saved before it, without the new one |
  | Save an export preset | Not listed, not selected; the form keeps its settings |
  | Delete an export preset | Still listed and selected (before, the selection went) |

- **Tests:** `PublishWriteTests` (37; the reviews' are listed above). The first 9,
  the sheet on a `FakeImmichServer`: order for
  each write behind a held one, and a failure of each, made by a database trigger
  on that table only, so a run's own records are saved meanwhile. They failed on
  the unfixed model (38 issues; the five failure cases at the time limit, because
  no warning came). The album's order was checked by putting that write alone back
  beside the chain: the album was not remembered.
- **The merge of `develop` didn't build** (`7767fbeb`): #400's log switch in
  `ImmichPublishing.swift` lacked this branch's `RemoteError.busy`. Fixed first,
  `9fcfed15`; publishing never gets that answer, only downloads do.

### 6. Unreadable folders were left out in silence

- **Reproduce:** import a folder or card with a subfolder you may not open.
- **Expected / actual:** it is named / the import looked complete.
- **Cause:** `FileScanner`'s error handler returned "go on" and dropped the error.
- **Built:** `FileScanner.scan` returns the files and what could not be read. A
  folder import adds those to its failures ("Could not import: N") and names
  them (C2). The import
  window shows an alert and a warning in Activity naming up to 10 paths, when
  the source is scanned: before the import, so a card is not erased as fully
  copied. It says each path once per source. A source that can't be read at all
  is now an error, not an empty source. Hidden folders are still skipped.
- **Shared lines (#398 also edits two of these files; its lines are others):**
  - `SourceScanner.swift`: the `scan` function and a new `SourceScan` above it.
    #398 changed the sort at the end of `shots(from:)`.
  - `CardImportModel.swift`: one property after `leftOut`, one line in
    `rescan`, three lines in its scan task, a comment, and `reportUnreadable` before
    "MARK: Selection". #398 changed `startImport`, the quit check and `finish`.
  - `docs/USER_GUIDE.md` and `Localizable.xcstrings`: added text.
  - `CopyImporter.swift` is not touched.
- **Tests:** `UnreadableFolderTests` (4), `UnreadableSourceTests` (2; the first in
  library app and importer, the second is C2's). With the handler dropping errors again, and the check of the
  source itself removed, the first 5 failed (10 issues).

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
  Ruling Q2. `storedStacksAreUntouched` pins that they load and hash as before.
- **Tests:** `PresetFileLimitTests` (7). With both limits and the clamp removed
  the 3 tests of the fix failed (7 issues); the other 4 check that valid files,
  values and stored stacks are unchanged.

## Runs

| When | Command | Result |
|---|---|---|
| Baseline, `06ace366` | `swift build --build-tests` | Complete, 93.58 s. No full test run was made before the change |
| All parts, before the review | `swift test` | 2360 tests passed (2256 in 282 suites, 170.8 s; 104 in 20 suites, 14.7 s), 0 failed, 1 known issue (#346). An earlier full run exited 0 but its log was lost (another session shares the scratch folder), so it is not counted |
| All parts, before the review, CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, 125.15 s; no warning in a file this branch changes |
| Review fixes | `swift test` | 2368 tests passed (2262 in 282 suites, 154.8 s; 106 in 20 suites, 10.7 s), 0 failed, 1 known issue (#346) |
| Review fixes, CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, 68.54 s |
| Review fixes | `Scripts/build-app.sh all` | Both bundles built, both Help Books accepted |
| Review fixes | `Scripts/test-app.sh` | 9 scenarios passed, 0 failed, 47 s. None covers the new alerts |
| Second pass, `c3385dce` | `swift test` | **Failed:** 2 tests of 2377 (5 issues), both in code this branch doesn't touch: `temporaryFoldersPerLaunch` (publishing's launch folders, #400's area) and `fallbackOnFailure` (a log line not readable within 60 s). The Mac was under heavy load (load average 70 to 90) |
| Second pass, `88007a22` | `swift test` | 2377 tests passed (2267 in 282 suites, 285.4 s; 110 in 20 suites, 10.5 s), 0 failed, 1 known issue (#346) |
| Second pass, `88007a22` | `swift test --filter "temporaryFoldersPerLaunch\|fallbackOnFailure\|StaleMetadataRefresh"`, 10 times | 10 of 10 passed, on a quieter Mac. The cause of the two failures is not established |
| Second pass, CI toolchain | as above | Failed at `c3385dce` (a test's list needed its type written out); at `88007a22` Build complete, 17.84 s (incremental) |
| Second pass, `c3385dce` | `Scripts/build-app.sh all` | Both bundles built, both Help Books accepted. `Sources/` is the same at `88007a22` |
| Second pass, `c3385dce` | `Scripts/test-app.sh` | 9 scenarios passed, 0 failed, 48 s |
| Third pass, `77b73067` | `swift test` | 2381 tests passed (2271 in 282 suites, 196.1 s; 110 in 20 suites, 10.3 s), 0 failed, 1 known issue (#346). Neither earlier failure came back |
| Third pass, `77b73067`, CI toolchain | as above | Build complete, 58.52 s; no warning in a source file this pass changes |
| Third pass, `77b73067` | `Scripts/build-app.sh all` | Both bundles built, both Help Books accepted |
| Third pass, `77b73067` | `Scripts/test-app.sh` | 9 scenarios passed, 0 failed, 45 s |
| `develop` merged, `7767fbeb` | `swift test --filter …` | **Didn't build** (part 5). With `9fcfed15`: the publish, preset, remote, failed-save and refresh suites, 423 tests passed |
| Publish sheet writes, `0c06eb00` | `swift test` | 2424 tests passed (2300 in 283 suites, 133.2 s; 124 in 22 suites, 11.4 s), 0 failed, 1 known issue (#346) |
| Publish sheet writes, `0c06eb00`, CI toolchain | as above | Build complete, 99.47 s; no warning in a file this step changes |
| Publish sheet writes, `0c06eb00` | `Scripts/build-app.sh all` | Both bundles built |
| Publish sheet writes, `0c06eb00` | `Scripts/test-app.sh` | 9 scenarios passed, 0 failed, 50 s. None covers a failed save from the Publish sheet |
| Fifth pass, `ab67aef5` | `swift test` | 2435 tests passed (2301 in 283 suites, 136.1 s; 134 in 22 suites, 15.9 s), 0 failed, 1 known issue (#346) |
| Fifth pass, `ab67aef5`, CI toolchain | as above | Build complete, 24.63 s (incremental); again at `853fcfde`, which changes one test only |
| Fifth pass, `ab67aef5` | `Scripts/build-app.sh all` | Both bundles built |
| Fifth pass, `ab67aef5` | `Scripts/test-app.sh` | 9 scenarios passed, 0 failed, 46 s. None opens the Publish sheet |
| Fifth pass, `ab67aef5` | One launch of a copy of the bundle on a scratch library: `publish sheet` twice, with the fake server | On the second opening `loading true` and Publish dimmed until the saved choices were in; then the folder map page opened and 3 photos were published. Text output only: the dimmed form was not looked at |
| Fifth pass, `853fcfde` | `swift test --skip-build --filter "PublishWriteTests\|WriteChain"`, 10 times | 10 of 10 passed |
| Sixth pass, `8045fce2` | `swift test --filter …` | **1 test failed** at its time limit: `aMapThatIsNotSavedIsUnknownUntilRead` waited for a property that isn't observed. The commit was made all the same, by mistake; `9805e49e` corrects the test, not the app |
| Sixth pass, `9805e49e` | `swift test` | 2447 tests passed (2301 in 283 suites, 154.9 s; 146 in 22 suites, 13.5 s), 0 failed, 1 known issue (#346) |
| Sixth pass, `9805e49e` | `swift test --skip-build --filter "PublishWriteTests\|WriteChain"`, 10 times | 10 of 10 passed, load average about 30 |
| Sixth pass, `9805e49e`, CI toolchain | as above | Build complete, 30.40 s; no warning in a file this pass changes |
| Sixth pass, `9805e49e` | `Scripts/build-app.sh all` | Both bundles and both Help Books built |
| Sixth pass, `9805e49e` | `Scripts/test-app.sh` | 9 scenarios passed, 0 failed, 50 s. None opens the Publish sheet |
| Sixth pass, `9805e49e` | One launch of a copy of the bundle on a scratch library with the fake server, the stored folder map damaged while it ran | D12's line and **Try Again** show under **Destination** (window picture looked at); with stacking on Publish is dimmed and refused, without it Publish is on; the damaged text was left as it was. **Try Again** was not pressed there |
| Seventh pass, before the commit | `swift test --filter …` (publish, preset, remote, help and others) | **1 of 566 failed**, `temporaryFoldersPerLaunch` (2 issues); then 8 of 8 repeats passed, and `8c49f47e` was committed |
| Seventh pass, `8c49f47e` | `swift test` | 2476 tests passed (2323 in 285 suites, 126.2 s; 153 in 22 suites, 14.5 s), 0 failed, 1 known issue (#346) |
| Seventh pass, `8c49f47e` | `swift test --skip-build --filter "PublishWriteTests\|WriteChain"`, 10 times | 10 of 10 passed |
| Seventh pass, `8c49f47e`, CI toolchain | as above | Build complete, 43.51 s; no warning in a file this pass changes |
| Seventh pass, `8c49f47e` | `Scripts/build-app.sh all` | Both bundles and both Help Books built |
| Seventh pass, `8c49f47e` | `Scripts/test-app.sh` | 9 scenarios passed, 0 failed, 45 s. None opens the Publish sheet |
| Seventh pass, `8c49f47e` | One launch of a copy of the bundle on a scratch library with the fake server, the stored choices damaged while it ran | Window pictures looked at: D15's line wraps to two lines above **Try Again**; no folder count, D17's line, **Edit Folder Map…**, **Check Originals** and **Publish** dimmed. Publish was refused and the damaged text left as it was. D16's line was not looked at |

The new alerts have not been looked at.

**Determinism.** The new tests share no state and use no clock: waits and the
sweep's date are injected, the app-model tests wait on observed changes, and
each has its own temporary folder or library. The one exception is
`aChangeWaitsForTheWritesMadeBeforeIt`: with the fix it can't fail, because the
chain is held; without it, it relies on the stray write landing within 20 reads,
which it did for all four changes. The same
holds for C5's two tests and the order tests of `PublishWriteTests`: with the fix the order is fixed by the held chain;
without it, they rely on the write beside the chain landing within their reads.
The fifth pass's tests hold the chain too. `stopEndsARetryThatWaits` presses Stop
after a number of reads, by which the retry should have reached its wait; if it
had not, the test would pass without testing the wait (`stoppableWait` tests that alone).

## Manual checks

All open; none has been done. M1 to M4 are described in `review.md`.

- **M1.** The unreadable-folders alert, for a folder with a locked subfolder.
  `chmod 000 <folder>/<sub>` locks it; `chmod 755` opens it again.
- **M2.** The same with more than 10 locked subfolders.
- **M3.** The busy-server alert, if a server or proxy can be made to answer 429;
  and, after D8, two 500s in a row.
- **M4.** The preset manager. With C7, a group turned on may show a moment later
  when another save is still running.
- **M5.** **File ▸ Add Folder Without Copying…** on the folder of M1: the Activity
  row shows the counts, the sentence and each path on lines of their own, none
  cut off.
- **M6** (the dimmed form and the blink; step 2 as revised in the designer's fourth
  pass). In the sign-off copy, on a throwaway library with a few thousand photos
  and a server saved:
  1. **File ▸ Publish…**, choose the server, **Cancel**.
  2. **Edit ▸ Select All**, **File ▸ Duplicate** (⌘D), then at once ⌥⌘E. While the
     copies are being saved, the sheet shows a spinner alone under **Publish ‹n›
     Photos**, **Publish** is dimmed and Escape closes; the server and its form then
     appear by themselves. If the copies are saved before you see it, that is a pass.
  3. With the sheet open, switch **Destination** between **Apple Photos** and the
     server a few times. The form should not visibly blink. Press **Cancel** (nothing
     is published), then **Edit ▸ Undo** to remove the copies.
- **M7** (keyboard). With **System Settings ▸ Keyboard ▸ Keyboard navigation** on,
  Tab to **Destination**, choose another server from the keyboard, and after the
  form comes on press Tab. The focus should carry on from the pop-up or near it, not
  vanish.
- **M8** (saved settings that can't be read). In the sign-off copy, on a throwaway
  library with a server saved:
  1. **File ▸ Publish…**, **Edit Folder Map…**, **Add Folder…**, pick any folder,
     type `/mnt/test` under **On the server**, **Done**, **Cancel**. Nothing is
     uploaded.
  2. In Terminal, with the throwaway library's folder in place of `LIBRARY`:

     ```
     sqlite3 "LIBRARY/Library/catalog.sqlite" "UPDATE remotePublishSettings SET choices = 'x';"
     ```

  3. **File ▸ Publish…**. The line and **Try Again** are under **Destination** and
     wrap cleanly; **Publish** is dimmed. Under **Stacking** there is no folder
     count, and **Edit Folder Map…** and **Check Originals** are dimmed.
  4. Turn **Stack with original** off: **Publish** comes on. Turn it on again:
     dimmed.
  5. With the sheet still open, run:

     ```
     sqlite3 "LIBRARY/Library/catalog.sqlite" "UPDATE remotePublishSettings SET choices = NULL;"
     ```

  6. **Try Again**. The line goes, the folder count is back and **Publish** comes
     on. **Cancel**.

## New wording

All of it is the designer's, as written: the unreadable alert's title and
message, the Activity row, both busy alerts' messages, and the guide's texts D6,
D7 and D9 to D11. Passed as written before: the busy alert's title, the export
warning, "too large".

In the publish sheet, all the designer's (D15 to D17; three entries in the String
Catalog, **Try Again** was there):

- "The saved choices and folder map for “‹server›” couldn't be read. Check the
  choices below before you publish."
- "To publish without stacking, turn off Stack with original."
- "The folder map couldn't be saved. Nothing was published."

The guide has D18's text, under **Publishing to an Immich server**.

## Known limits

- The sweep runs only when another server import goes into the same folder.
- There is no limit on a whole run's waiting: a server that throttles every
  photo but answers in the end makes a long import, with Stop working at once.
- A server asking for more than a minute is asked again after a minute, three
  times, and then the import stops.
- A server with many broken photos that are never next to each other: each costs
  its waits (42 s), and the import goes on.
- Reading the largest allowed preset file (1 GiB decompressed) can take about
  2 GB of memory. The Compression framework has no memory limit to set.
- A photo that never opens, or that is damaged where the catalog has values,
  stays due for good. It is tried at each launch and volume change. The log
  counts such photos; nothing is shown.
- Stored values are safe from a file that can't be read or gives an empty answer,
  not from a partly empty one. If a file opens and its answer holds anything, even
  only the pixel size, the answer replaces the location, camera serial, 35 mm focal
  length, flash, exposure and flash compensation, white balance, exposure program
  and metering mode, also with nothing where it has none. The lens and the
  descriptive fields are kept; the refresh never touches capture date, camera or
  size. As on `develop`: it can't be told from a deliberate edit outside the app,
  such as removing the location.
- Each ended ExifTool session leaves one file descriptor open (C12), as on
  `develop`.
- The Publish sheet's form is off while the window's pending saves finish: usually
  for milliseconds, longer while photos are being removed or duplicated. Only
  **Cancel** works then. A Publish pressed right after **Done** on the folder map
  waits for the same saves.
- Damaged saved settings stay damaged: **Try Again** can't mend them. Without
  stacking the server can be published to; with it, only after the server is
  removed and added again, which drops what was saved for it. The guide says so.
- After a failed read the form shows first-run choices (Timeline, no album,
  stacking on) and Export's current file settings, which may differ from the saved
  ones, location included. **Publish** needs stacking turned off, and the line asks
  for a check of the choices. What such a run used isn't remembered.
- A single damaged value inside readable choices still reads as its default
  (`PublishChoices` decodes key by key, as before). The form shows it.
- A photo that kills ExifTool costs about 4 s at each of those runs (once in its
  batch, once alone), in the background.
- What an earlier version already emptied for a file it couldn't open or read (C6, C10) is not
  brought back: those photos are marked as read until the next reader revision.
- An unreadable folder is named in an alert, but the import can still be
  started and the card ejected.

## Open questions

None. Q1 and Q2 are ruled (**Owner's rulings**), and the designer has ruled on the
Publish sheet's (third and fourth pass).

## Other callers of the metadata reader

Checked for C6's fault; nothing changed. What happens when ExifTool dies was
tried with a script in its place (a throwaway test); the rest is by reading. Every insert marks the
photo as read, whatever the reader said.

| Caller | Result |
|---|---|
| `Importer` (folder import) | A file that can't be opened fails while it is hashed, is counted as a failure and never reaches the reader. Only one that stops opening between the two is stored without metadata. **ExifTool dies:** the whole folder's import fails |
| `RemoteImporter` (Immich) | The file is the app's own download, so it opens. But a reader's failure is dropped (`try?`): if ExifTool crashes on it, the photo is imported without metadata, named from what the server says, marked as read and never read again (tried: 2 imported, no failure listed, no camera or date) |
| `SourceScanner`, then `CopyImporter` (card) | An unreadable file scans without metadata, and its copy fails later. One that is unreadable during the scan only is copied, named by its file date, and stored without metadata. **ExifTool dies:** the scan of the whole card fails ("Could not read ‹card›: …"), so one such file keeps the card from being imported |
| `SidecarSync` (a changed original) | The file was hashed just before. If it stops opening in between, empty values are flagged for review; nothing is overwritten |
| `HDRMergeJob` | Reads the file it has just written |

## Proposed issue

The reviewer agrees that it clears the filing bar.

**One file that ExifTool dies on costs an import its metadata, or the whole
import** (Type `Bug`). Until C9's fix these ended the app.

- From Immich: the error is dropped, and the photo is stored without date, camera
  and location, marked as read, with no failure listed. No later run repairs it.
- From a card or a folder: the error fails the whole scan or import, with a
  message that names no file ("ExifToolMetadataReader.Failure error 0").
- From a card, also without a crash: a file that can't be read during the scan but
  can when it is copied is stored without metadata, marked as read.
- Another photo can pay for it: all of the app's reads share one reader, so a call
  waiting on the same ExifTool process fails too when another call's file kills
  it. A metadata refresh can so cost an innocent photo its metadata during a
  server import, or fail a card's scan.
- Each ended ExifTool session leaves one file descriptor open: the read end of its
  output pipe is never closed (`ExifToolMetadataReader.Session`, `deinit`). About
  100 crashes in one session of the app reach the usual limit of 256.
  `try? output.close()` there, tried by the reviewer, fixes it (C12).

Expected: the other photos are imported with their metadata; one without an answer
is imported, said, and stays due; and the refresh also fills the fields it leaves
out today (capture date, camera, size); no descriptor is left open. *Reason:* metadata missing from the
catalog for good, in silence, or a card that can't be imported.

## Remains

Nothing to build. When #398 merges, one line conflicts, in the debug script's
`ImportDebugCommands.swift`: keep #398's `pendingDeletion?.files.count` and this
branch's `alertText ?? serverAlert?.title`. Build after that merge: a clean one
has already hidden a build failure once.

## Not filed

- `fallbackOnFailure` failed once, in one of the full runs, under load (**Runs**).
  Below the bar unless it fails again.
- `temporaryFoldersPerLaunch` has now failed twice (**Runs**, second and seventh
  pass), in code this branch doesn't touch. It is up to the owner whether to file it.
  A guess: a process another test starts at that moment shares the lock for an instant.
- `ExportModel` (deleting an export preset; saving one is said, but is not ordered), `KeywordSuggestionModel` (storing
  suggestions) and `CardImportModel` (saving and deleting a metadata preset)
  also drop write errors. Not named in the issue.
- `docs/features/immich-import/status.md`, **Retries and timeouts**, says other
  statuses are counted and the job goes on. That is no longer so for 408, 429
  and 500 (part 4). Left as that feature's record.

## Proposed SCOPE text

For the product manager at Ship; `docs/SCOPE.md` is not edited here.

- **Immich import**, after "stops it after bounded retries and says which,
  keeping what verified": "A download answered with 408, 429 or 500 is asked for
  again after 2, 10 and 30 s (or the server's `Retry-After`, at most 60 s). Then
  429 and 408 stop the import and name the photo; a 500 is that photo's failure,
  and stops the import only when the next download ends in 500 too (owner's
  ruling, #401). A download a crash left behind
  (`.download-<UUID>.<ext>`, the user's own, over a day old) is removed by the
  next server import into that folder."
- **XMP sidecars**: "A sidecar that exists but can't be read is never replaced;
  the write is reported and stays queued (#401)."
- **Metadata**: "A failed refresh batch is read again file by file; files that
  still fail, that can't be opened, that hold nothing where the catalog has
  values, or whose volume went away keep their stored values and stay due for the
  next launch or volume change. ExifTool dying doesn't end the app. A
  partly empty answer still replaces the location, camera serial, 35 mm focal
  length, flash, exposure and flash compensation, white balance, exposure program
  and metering mode: it can't be told from a deliberate edit outside the app
  (#401)."
- **Import**: "Folders that can't be read are counted as failures in a folder
  import and named in Activity, and named by the import window in an alert before
  the import (#401)."
- **Publish**: "A run has the values the sheet showed when Publish was pressed.
  What the sheet remembers (folder map, choices, a made album) and
  its export presets are saved in order with the window's other changes, and a
  failed save is said in Activity. Saved settings that can't be read, or are
  damaged, are said in the sheet and never written over; stacking waits for them (#401)."
- **Presets**: "A preset file may hold 1 GiB decompressed, on export too; its
  out-of-range values are clamped. Stacks in the catalog are left as they are
  (owner's ruling, #401)."
