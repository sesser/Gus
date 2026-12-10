# Video trim and export: code review

Owner: code-reviewer. Date: 2026-12-08. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/video-trim-export`, b77a662..baed14d (commits 13e8a1e,
7e3ed69, 4cd23ab, 0821fc8, baed14d). Build and tests: `swift build` clean, no
warnings; `swift test` 2005 tests in 258 suites passed (1 known issue, from
before this branch), 129 s. CI toolchain build taken from `status.md`, not rerun.

## Verdict

Almost ready. The core is sound: trim storage, frame snapping, the exporter,
master protection, metadata levels and the menus all hold, and every criterion
in this slice has a test. One state bug in `VideoEditor` (C1) should be fixed
before QA. C2 and C3 are small.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoApp/Model/VideoEditor.swift:82-90` and `:253-256` | `catalogChanged` adopts a stack while `state == .loading`, but the load task then overwrites `stack` and `trim` with the stack it read when the video opened. | Trim video A (I at 2.0 s), go to another item, come back to A and press ⌘Z before A's frame times finish loading (one pass over the sample table; longer for long clips or network volumes). The undo writes A's earlier stack (no trim), and `catalogChanged` adopts it. Then `read` returns `.ready(oldStack, …)` and sets `stack` and `trim` back to In 0:02. The loupe plays 2.0 s to the end and the inspector shows In 0:02.00, while the catalog, grid badge and History have the whole clip. The next I or O starts from the stale trim and registers the stale stack as its undo target. Fix: once the load completes, keep a stack adopted while loading (or read the stack after the frame times). About 5 lines; a scripted check can cover it. | Correctness: two sources of truth that drift; Undo: "each step records exactly what it changed" |
| C2 | Nit | `Sources/PhotoApp/Views/LibraryToolbar.swift:49` | The toolbar Export button's help still reads "Export the selected photos". Design §7 says "Export the selected photos and videos", and the button now exports videos too. | Hovering Export with only videos selected says it exports photos. | design §7; `Localizable.xcstrings` needs the new key |
| C3 | Nit | `Sources/PhotoApp/Views/LibraryMenuContext.swift:253` (`canTrim` in the grid), `VideoEditor.swift:311` (`trimVideo`) | In the grid, Trim… is enabled for a focused video whose edits this build can't read. Design §4 says it should be dimmed when "the edits are unreadable". | Focus a video whose stack holds a later build's operation and press ⌘T. The loupe opens and nothing happens, because `trimsWhenReady` is cleared on `.unreadable`. The item already knows the answer: `videoIsEdited && videoTrim == nil`. | design §4 |

## Questions

None for the designer or product manager. Design question 1 in `status.md`
(what an MP4 can hold) is the designer's call; the code matches option (a).

## Checked and fine

- **Edit stack.** `videoTrim` v1 is a new operation, not a module, so
  `AdjustmentParameters.swift` is not involved. It holds whole ticks, has its
  bounds checked (`≤ 2^53`, timescale `1…Int32.max`, `end > start`, no
  unknown keys), and a malformed trim makes `EditStack.decode` refuse the
  stack, so it is never written over. `VideoEdits` refuses any operation or
  kind version it doesn't know and is the only writer, so a later slice's look
  or audio is never dropped. No trim gives `EditStack.identity`, and the render
  hash follows the trim. `Adjustments` keeps the operation as it is (test).
- **Pipeline version.** No bump is needed. For identity stacks, the poster time
  (`posterTime(in: 0..<duration)`) and tolerances are what they were before, so
  no existing render changes. No goldens were touched. The trimmed poster's
  tolerances keep it inside the range.
- **Migrations, branding, persisted names.** No migration. `videoTrim`,
  `timescale`, `start`, `end` and `export.video` are generic. The one string
  with the app name goes through `AppBranding.displayName`. `LocalizationTests`
  and `BrandingTests` pass.
- **Masters.** `VideoExporter` writes a hidden `.partial` file beside the
  destination and moves it into place only when complete. A Stop or failure
  removes it and the writer's `.sb-` leftovers. Removal is by exact
  `.<name>.<UUID>.partial` prefix, so nothing else in the folder can match.
  Names, Keep Both, Replace and master protection go through the same
  `ExportNaming.entries` as photos, with per-item extensions and one `{seq}`.
  `replacingInTheMastersFolderWritesANumberedName` checks the master's bytes,
  mtime and folder listing (AC1, AC8).
- **Exporter.** The reader's `timeRange`, `startSession(atSourceTime:)` and
  `endSession(atSourceTime:)` give a file exactly as long as the range. The
  composition takes the source's frame timing, so VFR is kept. Rec. 709 color
  properties are on both the composition and the writer. Output is 8-bit 4:2:0,
  H.264 High or HEVC Main. Output sizes are even, never enlarged, and the short
  side is the target. I probed `endSession`, `markAsFinished` and
  `finishWriting` after a bad append: they don't raise, and the failure shows
  as status `.failed` after `finishWriting`, which `run` turns into an error.
- **Concurrency.** `Transcode`'s `@unchecked Sendable` reason holds: each
  output and input pair is touched only on its own serial queue, `cancel` only
  calls the two cancel methods, and `run` touches the writer only before and
  after the pumps. `PumpBox` resumes its continuation once. The export progress
  lock pairs `finished` with the parts. Frame times and the stack are read off
  the main actor (`nonisolated static read`), and the reader loop checks
  cancellation.
- **Undo and `persist`.** `applyVideoStack` writes on the `persist` chain and
  registers its inverse with the stack it replaces. A press that changes
  nothing makes no step. History revert reads the snapshot, refuses a stack
  this build can't read, and is one step. `changesVideo` opens an undo group for
  the debug-script commands that write (`in`, `out`, `reset`, `press`).
- **Menus.** The Video submenu reads `LibraryMenuState` through the focused
  value. I and O go through `canByKey`. During trim mode, `bareKeysActive`
  turns off every bare key and ⌘⌫ Remove from Library (`canByKey`), and
  Export, Duplicate and Publish are dimmed. Publish still uses the photo-only
  `ExportTargets.resolve` and `canExport`. ⌘T, I and O clash with no existing
  shortcut or culling key. `autoenablesItems = false` on the video loupe's
  context menu changes nothing else: every other item is an `ActionMenuItem`
  with its own target.
- **Item queries.** Both `SELECT`s add the 17th column, and `item(from:)` is
  their only decoder. Photo stacks are not loaded (`CASE WHEN image.duration
  IS NOT NULL`).
- **Metadata (R25).** `.none` writes nothing. `.copyright` writes creator and
  copyright only. `.noLocation` leaves out both location keys. No rating, flag
  or label is ever written. Tested for MOV and MP4.
- **Tests.** Every criterion in this slice maps to a test that fails without
  the change: AC1, AC3 (CFR and VFR, frame index at the in point), AC8, AC10,
  AC11 (synthetic HLG part), AC12, AC13 (duplicate part), AC14 (duration
  part). Changed tests reflect changed requirements; none was loosened:
  `HeadingResetTests` counts one more reset, and `VirtualCopiesTests` and
  `EditHistoryTests` drop the "videos are left out" rule that R12 replaced.
- **Determinism.** `stoppingLeavesNothing` and
  `anOfflineVideoIsNamedAndTheRestAreWritten`: the engineer ran the first 30
  times (sized to a 1-in-10 flake). I ran both together 30 more times
  (`swift test --skip-build --filter "stoppingLeavesNothing|anOfflineVideoIsNamedAndTheRestAreWritten"`),
  and all 30 passed. With the engineer's 30, that is 60 clean runs, which rules
  out a flake of about 1 in 20 or more at roughly 95%. Structural argument for the first: the encode would have
  to finish between the first >5% report and `task.cancel()`, and even then
  `Task.checkCancellation()` after `run` throws before the move. For the
  second: each video reports one value per frame, so a fractional value is
  certain for any clip of two frames or more.
- **Dependencies, network, subprocess.** None added. `VideoToolbox` is an
  Apple framework.

## Not filed

- A build without this slice caches a trimmed video's poster from the whole
  clip under the trimmed render hash. Moving back to this build would show it
  until the cache is cleared. Only after a downgrade, and the cache is
  disposable.
- Shift-I and Shift-O also set points (`handle` checks only ⌘, ⌥ and ⌃). They
  do no harm, and no other command uses them.
- Clips with more than one video track (iPhone Cinematic mode carries a
  disparity track): the exporter takes the first video track, and the loupe's
  trimmed composition copies every video track, disabled ones included. A
  synthetic two-track probe (second track disabled) showed the first track in
  the composition, so I have no failure to report. Worth including one
  Cinematic clip in the AC11 person check.
- `DuplicateTargets.canDuplicate` is `contains { _ in true }`; this is only
  style.

## Follow-up

Second pass, 2026-12-08: commit ef5863e (baed14d..ef5863e; cc274a3 holds only
the two review files). Build and tests: `swift build` clean; `swift test` 2014
tests in 259 suites passed (1 known issue, from before this branch), 127 s.

| # | Result | Commit | Notes |
|---|---|---|---|
| C1 | Fixed | ef5863e | The read state moved to PhotoCore's `VideoEditState`. `loaded(_:frames:)` keeps a stack adopted while loading (`self.stack ?? stack`), and `catalogChanged` still adopts during `.loading`. Traced the reported case (Undo lands while A loads): `adopt(identity)` sets trim nil, and the read's older trimmed stack is dropped. Also traced the orders where the read takes its stack after the write lands: either the stacks are the same, or `catalogChanged` for that write runs after `loaded` and adopts it, because every landed write is followed by its `catalogChanged` on the `persist` chain. A stack adopted while loading that this build can't read leaves the phase `.unreadable`, and the late `loaded` is ignored, which is right. `aWriteWhileLoadingOutlivesTheRead` fails under the old rule (the read's stack wins): `trim` would be `trimmed` and `stack` would be `trimmedStack`. It is deterministic by construction (pure value type, no time or I/O). The loupe's `follow()` compares `trim` with `shownTrim`, so the wider observation (the stack is no longer `@ObservationIgnored`) rebuilds no player. |
| C2 | Fixed | ef5863e | "Export the selected photos and videos", with its catalog key renamed. |
| C3 | Withdrawn | n/a | Design ruling 17.9 (written after this review, and §17 wins over §4) keeps Trim… enabled in the grid for unreadable edits: the loupe opens and says why. |

I also checked the rest of ef5863e (design review F1 to F7, the Nit, the owner's
MOV ruling) and found nothing to file:

- **F1.** `answer` checks the watermark only when `photoCount > 0`. A mixed
  export still stops on a missing watermark, as photos do, and the job fails
  the photo as `.missingWatermark` and writes the video. The test fails if
  `requiredWatermark` ignores `exportsPhotos`. The app's own `photoCount > 0`
  call is not tested; it is one expression. Publish still uses the old
  `settingsIssue` (photos only), so it is unchanged.
- **F3.** No item in the video loupe menu sets `isEnabled` by hand, so with
  `autoenablesItems` back to its default, every `ActionMenuItem` is enabled
  through its own target, as before this branch.
- **F4, F5, F2.** Each new string has a catalog entry, and the plural ones have
  `one` forms. The orphaned keys that were deleted have no remaining use in
  `Sources/`, and `LocalizationTests` passes.
- **F6.** The caption shows only with videos, Format MP4 and Include All
  metadata or All except location (`losesMetadata(at:)`, tested for all four
  levels and both formats).
- **MOV first.** The default is MOV everywhere: the property, the initializer,
  missing or unknown keys when decoding, and `ExportRequest`'s default
  parameter. That parameter only matters for `photocli export`, which doesn't
  export videos. The remembered choice keeps its key (`export.video`, generic),
  so a choice saved before this commit still loads. Each test that changed an
  output name now has a container that matches its format: the exporter picks
  the file type from `settings.format`, not the extension. The H.264 case is
  written as an explicit MP4, so both containers stay covered. The new tests
  are deterministic by construction: a per-test `UserDefaults` suite removed in
  `defer`, and pure values.
- Not filed: design.md §8 and §16 still say MP4 is the first-time format
  (status.md Design question 5). That file is the designer's to update; the
  code follows the owner's ruling.

Third pass, 2026-12-08: commit 56841d9 (design review F8), checked and fine. The
Format pop-up now lists MOV, then MP4; the tags are unchanged and the
`VideoExportSettings` default is `.mov`, so it opens on the first row. The
labels are still `verbatim`, so the string catalog is unaffected. The status.md
build table matches the engineer's run (2014 tests). Not re-run: a reorder of
two picker rows.

Fourth pass, 2026-12-08: commit 462c1ed (QA Q1: no test failed when exported
sound was out of step), checked and fine. Build and tests: `swift build
--build-tests` clean; `swift test` 2015 tests in 259 suites passed (1 known
issue, #346, from before this branch), 126 s.

- **The test closes Q1.** `soundStaysInStepWithThePicture` finds each 1 kHz
  burst inside the trim at its source time minus the in point (tolerance half a
  30 fps frame), counts out the bursts outside the trim, and checks the frame
  on screen there, for MOV and MP4 at a constant rate and MOV at a variable
  one. In a scratch copy with the onsets printed, the export measured exactly
  [1.0, 3.5] (both formats) and [0.25, 0.85] s. With the exporter's audio
  buffers shifted one 30 fps frame late (scratch copy only, nothing in the
  repository touched), the test failed all six timing checks ([1.033, 3.533]
  and [0.283, 0.883]) while the old `aTrimIsExactToTheFrame` still passed,
  which is the gap Q1 named.
- **Fixture.** `toneBursts` defaults to nil, and then `sounds(at:)` is true
  for every frame, so the samples are the same as before and no other caller
  changes. A burst spans 2,400 samples and every 1 ms detection block holds a
  whole 1 kHz period, so no block inside a burst reads as quiet. Bursts are
  seconds apart, well past the 20 ms of silence the detector needs.
- **Determinism.** The engineer gives a structural argument: the test reads
  only files it wrote, with no timing, shared state or pool order. It holds,
  and the measured margin (0 ms of 16.7 ms) leaves room for AAC encoder
  differences between macOS releases. I also ran the test 30 times, and all
  30 passed; that rules out only a flake rate above about 1 in 10.

Fifth pass, 2026-12-08: commits 65612d0 (temporary diagnostic) and ee73256
(CI fix: macOS 26 writes no iTunes list in an MP4, so the capture date was
lost), reviewed together as 2af6794..ee73256. Checked and fine, no findings.
Build and tests on macOS 27.2: `swift build --build-tests` clean; `swift test`
2015 tests in 259 suites passed (1 known issue, #346, from before this branch),
119 s. ee73256 is not pushed yet, so no macOS 26 CI run covers it: the last
two runs are at 2af6794 and 65612d0.

- **The date is left out where it should be.** `.none` returns before
  anything is added and `.copyright` returns after the creator and copyright,
  so neither `©day` nor `udta/date` can reach those levels. The test checks
  `udta/date` and `©day` both nil at "copyright only" and no metadata at all at
  "none", for both formats. At "all" and "all except location" the MP4 gets the
  date twice, `©day` and `udta/date`, and the per-identifier duplicate check
  still keeps the library's values ahead of the original's.
- **Location is unchanged.** It uses the same identifier
  (`quickTimeUserDataLocationISO6709`, still tagged `und`, read back as
  `uiso/loci`) and is still added only at `.all`. The test still checks that
  "all except location" has neither `loci` nor a common location item.
  `VideoMetadataReader` still reads location only from the MOV key, as SCOPE
  says.
- **The `identifiers(for:)` refactor** keeps every other field as it was: one
  identifier each, nil-to-empty for make, model and keywords on MP4, the empty
  string check before any item is made.
- **What `udta/date` holds** (scratch AVAssetWriter program under the
  scratchpad, the product's items, macOS 27.2): the box is the bare string
  (`date 32 2024-05-01T10:00:00+0200`), with the `und` tag ignored, the same
  shape macOS 26 wrote in the diagnostic. `AVURLAsset.creationDate` gave
  08:00 UTC for `+02:00`, `+0200`, `Z` and fractional forms. Without the
  `udta/date` item, the same program read back no `uiso/date`, and
  `creationDate` was the time of writing. So the new date and `creationDate`
  checks fail without the fix, as status.md says.
- **The diagnostic shows macOS 26 reads the date back.** The CI log of
  65612d0 has `read uiso/date = 2024-05-01T08:00:00Z type …raw-data`, so
  `stringValue` works there despite the raw data type, and the test's
  `string(.isoUserDataDate)` should pass. (The copy of that log in the
  scratchpad lost the start of those three lines; the CI log itself is
  complete.)
- **Still open, for CI to settle.** Neither the diagnostic nor this review
  shows that macOS 26 *maps* `udta/date` to `AVURLAsset.creationDate`, or that
  it writes the box when the item carries a language tag (the diagnostic's
  items carried none). The test checks both on MP4 at "all" and at "all except
  location", with no gate on the system, so the next macOS 26 run settles
  them. If `creationDate` fails there, the guide's new sentence (only apps
  that read the header date an MP4 by the export) and status.md's "on both
  systems" are wrong for macOS 26 and need rewording, not a looser test.
- **The iTunes branch of the test** runs only when the file has an iTunes
  list. That is deliberate: on macOS 26 the 3GPP and ISO checks are what
  remain. On 27.2 the branch runs and checks all five items.
- **Determinism.** No new timing or shared state: the test still reads only
  files it wrote.
- **Docs.** The guide drops software from the MP4 list and the "this app
  dates it by the export" clause, which is consistent with the fix. The
  sheet caption ("some apps may date them by the export") is still true.
  SCOPE.md's MP4 date line is the product manager's file: an uncommitted
  edit to it was already in the working tree at review time.
- Not filed: the diagnostic test was added and then removed on the branch,
  so nothing of it is left to review.
