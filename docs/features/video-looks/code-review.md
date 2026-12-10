# Video looks: code review

Owner: code-reviewer. Date: 2026-12-09. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/video-looks`, `05c237f..0bda95e` (merge base with
`origin/develop` `05c237f`; 8 commits, 40 files), including the second pass on
the hand-resolved merge `95b9f7f` (`git show --remerge-diff`) and `292bac4`.
Build and tests: `swift build --build-tests` clean. Every suite the branch
adds passed every run. Video tests fail intermittently when the branch's new
suites run alongside develop's (C1):

| Run set | Code | Runs | Failed |
|---|---|---|---|
| `HDRVideo\|VideoExport` | develop `05c237f` (scratch worktree, since removed) | 30 | 0 |
| 13 suites: `HDRVideo\|VideoEditState\|VideoExport\|VideoTrim\|BatchEdit\|LocalizationTests\|BrandingTests\|AdjustmentPreset\|HelpBook\|Guide\|Deadline` | develop | 20 | 0 |
| The same 13 suites | this branch | 20 | 0 |
| The same 13 suites plus `VideoLook\|VideoLoupeLook` (16 suites, 126 tests) | this branch | 21 | 3 |
| `VideoLook\|VideoLoupeLook\|HDRVideo\|VideoExport` | this branch | 30 | 3 |
| Full `swift test` (2058 tests) | this branch | 6 | 1 |

Commits are signed (`%G?` = G on all eight).

## Verdict

Not ready for QA. C1 is a blocker: with the branch's new video suites in the
run, video tests fail about 1 run in 10, and develop's own video tests fail
too. With the same suites, develop and this branch run clean. C2 and C3 are
small fixes in the loupe. Apart from these, the work is sound: the stored
format, the never-write-over rule on mixed selections, one write per preset,
the merge resolution and `292bac4`'s compositor changes are correct. No
pipeline version bump is needed.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Blocker | `Tests/PhotoCoreTests/VideoLookTests.swift:314` (`VideoLookRenderingTests`), `Tests/PhotoCoreTests/VideoLoupeLookTests.swift:146` (its extension) | The new rendering suite writes HEVC/HLG and H.264 fixtures, exports them and reads frames, in parallel with `HDRVideoTests` and `VideoExportTests`. Run together, VideoToolbox work fails at random, in the branch's tests and develop's alike. Without the new suites, the same runs are clean on both develop and the branch (table above). The branch's source alone does not cause it. The tests' combined load (most likely the hardware encoder and decoder sessions) does. | Failures seen: `VideoExportTests.variableFrameRatesAreKept` at `:114` (`probe.firstFrame` nil: `Probe.read`'s `try? generator.image(at: .zero)` failed), 3 times. `VideoExportTests.hdrSourcesExportAsStandardDynamicRange` and `aTrimmedClipPlaysItsLookAsItExports(hdr: true)`, `NSCocoaErrorDomain 512`: `SyntheticVideo.write`'s `pixelBufferPool` is nil after the writer failed, which hides `writer.error`. `HDRVideoTests.onlyHDRSourcesTakeTheCompositor`, `AVFoundationErrorDomain -11800` / `-12902`, in a full run. Rates: 3/30, 3/21, 1/6, against 0/50 without the new suites. Every one fails CI or the pre-push run at random. Fix: keep the video suites from running against each other (for example one shared serial trait or lock across `HDRVideoTests`, `VideoExportTests` and `VideoLookRenderingTests`, or fewer parallel encodes), then show it with a run count: about 30 clean runs of the 4-suite set rules out 1 in 10. | `docs/WORKFLOW.md` **Determinism claims**; **Follow-ups** (a flaky test that fails more than 1 in 10 local runs blocks development) |
| C2 | Should fix | `Sources/PhotoApp/Model/VideoEditor.swift:156`, `:172`; `Sources/PhotoApp/Loupe/VideoLoupe.swift:457-464` | Show Original stays on when trim mode starts, but `canShowOriginal` needs `!isTrimming`, so nothing can turn it off. `beginTrimming` reads `model.video.picture` (`.original`) and gives trim mode the look-less picture. Review is the same: `canEdit` needs `!isReviewing`, while a photo's Show Original keeps working in review (`LibraryMenuState.canShowOriginal` for photos ignores review). | A video with a look; press `\` (Original badge on); press ⌘T. Trim mode plays without the look, the caption still says **Original** and its help says "Press \ to show it again", but `\`, View ▸ Show Adjustments and the section's button are all dimmed or ignored. The look can't be seen in trim mode until it ends. This goes against §10.4 (trim mode shows the look), and `docs/USER_GUIDE.md:319-320` says Show Original "is off while the trim handles are up". Review: Show Original on, then enter review, and it is stuck on the same way. Fix: end Show Original when trim mode starts (`edits.setShowsOriginal(false)` with the trim request), and settle review with the designer (Question 1). | Design §10.4; `status.md` Design question 1 |
| C3 | Should fix | `Sources/PhotoApp/Loupe/VideoLoupe.swift:342-348` (`follow`), with `VideoEditor.open` | The first player item is built before the video's stack is read. While `VideoEditState` is `.loading`, `look` is nil, so `follow()` calls `show(nil, picture: .source)`. The look's composition goes on only when `VideoEditor.read` finishes: the stack, every frame time (`VideoFrameTimes.load`) and now `VideoFrames.isHDR`. | Open an HLG clip that has a look. The first frame is drawn as decoded, in HDR, and dims when the read lands. Press Space at once and it plays without its look until then, for longer the longer the clip (frame-time read). R13 says "the loupe plays the video as it will export" and §10.4 says "never drops the look". `status.md`'s "no frame plays without the look" holds only after the read. Fix: in `follow()`, build no item while `video.state` is loading (offline, unreadable and failed still show at once). That is a few lines. | PRD R13; design §10.4 |
| C4 | Nit | `Sources/PhotoApp/Model/PresetActions.swift:86-91` | `presetLook` writes the "Videos skipped: …" Activity row and the VoiceOver announcement when the command starts, before anything is written. | A preset with Color Alignment (measured per photo) and Grain, on photos and videos; press Stop during the measuring. Nothing is written, yet Activity says "Videos skipped: Grain." Move the report into `then`, or accept it. | Design §10.3 |

## Questions

1. (Designer) Show Original in review: photos allow it, videos don't
   (`VideoEditor.canEdit` includes `!isReviewing`). Should a video's Show
   Original work in review, as a photo's does? It is a way of looking, not
   an edit. C2's fix depends on the answer.
2. (Designer) Design question 1 in `status.md` (Show Original dimmed in trim
   mode). If it is kept, Show Original has to end when trim mode starts
   (C2), or the dimmed state can't be left.

## Checked and fine

- **Merge `95b9f7f`, the resolution.** The `VideoExporter` doc comment
  merges both sides correctly. `VideoFrames.poster` takes the look's
  composition, else the HDR export composition, else none. As merged, an SDR
  look's poster was still shrunk by the generator, which `292bac4` fixes
  (`limit`). The merged `fit` mutated a composition built in place, which was
  safe; `292bac4` now fits a `mutableCopy`.
- **`292bac4`.** The compositor now finishes the full-size frame and an
  empty edit's black, then applies Lanczos. For a composition without
  `finish` the Core Image graph is identical to develop's: the same crop
  rectangle and the same `clampedToExtent`, Lanczos and crop, and black
  cropped to the full size then scaled is still black. So look-less HDR
  posters and exports don't change; develop's
  `smallPostersOfAnHDRClipAreTheFullPosterMadeSmaller` passes. `VideoLookRenderer`
  routes as follows: no look gives the export's composition, HDR goes
  through the compositor with `finish`, and SDR through the Core Image
  handler. The duplicate context is gone. The lock still covers only the VT
  session and pool, and `finish` runs outside it.
- **Pipeline version and goldens.** No bump needed: no look-less picture
  that is cached or exported changes. SDR posters without a look take the
  same generator path. `jpegData(decoded:stack: .identity)` in place of a
  trim-only stack gives the same result, because
  `AdjustmentRenderer.render` returns the input for default adjustments, and
  that is what a trim-only stack reads as. SDR Show Original's composition
  is loupe-only, never cached. No golden or tolerance changed. Poster keys
  follow the render hash, which now covers the `videoLook` operation.
- **Stored format.** `VideoEdits` reads trim plus look only. A header
  without modules, modules without a header, duplicates, a disabled header,
  a newer kind version or a module outside `VideoLook.groups` all make the
  stack unreadable, never rewritten. `EditStack.decode` refuses a malformed
  `videoLook`. Defaults are left out (`VideoEdits(look: nil).editStack ==
  .identity`). Every photo module is kind version 1, as the reader expects.
- **Mixed selections (R11).** `BatchEdit.select(.include)` keeps offline
  videos (owner's ruling). In `changeAdjustments(…, videos:)`, one
  `changeEditStacks(stacks:)` call writes photos and videos together. A video
  `VideoLook.replacing` can't read is left out of both `before` and `after`
  and counted once (a `Set`-backed counter). Stacks that don't decode are
  reported as videos, not photos. Undo writes `before` through `persist`,
  and `showEditStacks` reaches `video.catalogChanged` before `then` notes the
  preset. A preset with nothing for video and no photos registers no undo
  step (R9). The lens question passes `commandTargets`, videos included.
- **Loupe swaps.** `show` and `showPicture` all run on the main actor. A
  cancelled task can't write after its check, because nothing suspends
  between the check and the assignment. A picture changed during `show` is
  applied when the item lands. The trim-mode task re-reads the newest
  picture, `show` and `tearDown` cancel `picturing`, and identity checks on
  `item.asset` keep a late composition off another item.
- **Single-video writes.** `applyLookTable` and `removeLook` go through
  `canEdit` (state ready, so the stack reads) and one
  `applyVideoStack(…, undoingTo:)` on `persist`. `save` writes nothing when
  the edits are unchanged.
- **Posters (R14)** take the look's table from the generator's
  `AdjustmentRenderer`, as export does (`ExportJob.lookTables`). The
  browser's base image is a 720 px look-less poster built in
  `Task.detached`.
- **Menus.** `canApplyPreset`, `canRemoveLook`, `canShowOriginal` and
  `showsOriginal` are read through `LibraryMenuState` and `@FocusedValue`.
  `\` in the video loupe goes through the local monitor; the toolbar's
  Original toggle stays photo-only.
- **Project rules.** Strings: every new UI string is in the catalog, with a
  plural for the new count (`LocalizationTests`, `BrandingTests` pass). The
  inspector uses `AppKitScrollView` and `AppKitButton`. The debug-script
  commands `lut` and `removelook` open an undo group (`changesVideo`). No new
  dependency. No migration. XMP, `ImagePairing` and masters are not touched.
  The user guide's new `###` topic and its `#video-looks` links match the
  Help Book build (Help Book tests pass).
- **Test assertions.** The new tolerances are derived in comments (3 levels
  SDR, 4 levels HDR, 2 for posters), and none was loosened. The three "fails
  without the fix" tests are recorded in `status.md`. Every export,
  composition frame and poster in the new suites runs under `Deadline`, and
  HDR reads go through `HDRVideoTests.frames` (`Deadline.blocking`, off the
  pool). No hang was seen in any run. Their determinism within one suite
  holds (each test has its own clip and folder). Across suites it does not
  (C1).

## Not filed

- `photocli develop --reset exposure` (or `--set`) on a video with a look
  can leave a `videoLook` header without modules. The stack is then
  unreadable for videos, so editing is off and export refuses it. Nothing
  is overwritten or lost from the record, `develop` has had no video guard
  since slice 1, and it is a developer tool.
- A look whose look-up table is missing from the library renders without
  it, and the Look section gives no warning (a photo's Effects section
  does). Applying a missing table is refused; only an imported preset can
  get there.
- `VideoExportTests.Probe.read` (a frame read, and `VideoFrameTimes.load`)
  runs outside `Deadline` in `anHDRClipWithALookExportsAsTheLoupeShowsIt`
  and `aLookKeepsFrameTimesAndOrientation`. That is develop's convention for
  `Probe`, the frames are decoded without a composition, and a hang would
  still fail by the suite's time limit.
- `SyntheticVideo.write` throws `CocoaError(.fileWriteUnknown)` when the
  pool is gone, which hides the writer's real error. That is develop's
  fixture; it is noted here because it made C1 harder to read.
- Setting a custom-compositor composition on a live `AVPlayerItem` (the
  look goes on while an HDR clip plays) is shown only in scripted launches,
  which read the item's composition through a generator. Manual check 2 in
  `status.md` covers it on screen.

## Follow-up

Second pass, 2026-12-09: `0bda95e..d74b1fe` (`a0897e8`, `bf899f8`,
`995a625`, `d74b1fe`; all four signed).

**What I ran:**
- `swift build --build-tests` on `HEAD`: clean.
- `swift test --skip-build --filter "Video"` (89 tests in 15 suites, every
  video suite and the gate's): 30 runs, 30 passed, 7.1 to 7.3 s each.
- Full `swift test` once: 2062 tests in 265 suites passed, 128 s, with
  1 known issue (`RAWDecodeTests`, #346, not this branch).
- `bf899f8` alone in a scratch worktree (since removed): it builds
  (`swift build --build-tests`, 56 s). No intermediate commit breaks the
  build, so a bisect over a merge commit is not a concern. It would not
  matter much anyway, since only `HEAD`'s tree is tested before the merge.

| # | Result | Commit | Evidence |
|---|---|---|---|
| C1 | Fixed | `a0897e8` | `Tests/PhotoCoreTests/Support/VideoWork.swift` gives every test case of the seven video suites one FIFO gate, through a recursive `TestScoping` trait on `HDRVideoTests`, `VideoExportTests`, `VideoExportJobTests`, `VideoLookRenderingTests` (with its extension in `VideoLoupeLookTests.swift`), `VideoTests` and `VideoTrimTests`, plus `aPresetReachesPhotosAndVideosAsOneChange`. Those are all the test files that write or read video (`grep SyntheticVideo`). No test carries the trait at both suite and test level, so the gate, which can't be re-entered, is never taken twice. Checked against the risks: waiters are continuations in an actor, so they are suspended and block no pool thread. A test that throws, is cancelled or exceeds its `Deadline` leaves through the `catch`. A case cancelled while it waits stays queued and runs when its turn comes, so the queue never stalls. `scopeProvider` returns nil for the suite and for a parameterized function as a whole, so they never wait on their own cases. Result: 30 of 30 clean with every video suite in the run, against 3 of 30 for the four suites before. At the measured 1 in 10, 30 clean runs rule it out at about 95%. The time limits are not at risk: the gated suites now run one at a time in about 7 s here, far inside `.timeLimit(.minutes(10))` even on a slower runner. `VideoWorkTests` can fail: without the trait, `isBusy` is false; the FIFO handoff test checks the gate's state before and after. |
| C2 | Fixed | `bf899f8` | `VideoEditState.trimmingBegins()` clears Show Original and is called first in the loupe's `beginTrimming`, which every route to trim mode reaches (⌘T, the menu, the inspector, the accessibility action and Trim… from the grid, all through `trimRequest`). Trim mode then reads `.look`. Review: under the owner's ruling (design review N8), `canShowOriginal` no longer comes from `canEdit`, so it works in review and is still dimmed while trimming. The toolbar toggle, context menu, VoiceOver actions and `\` all read `canShowOriginal`. Tested by `VideoLoupeLookTests.startingTrimModeEndsShowOriginal`, which fails without `trimmingBegins`. |
| C3 | Fixed | `bf899f8` | In `follow()`, `VideoEditState.playsNow(itemHasLook:)` builds no item while the read is pending for a clip the catalog says has a look. A clip with no look, or offline, still plays at once. `phase` is observed, so the read's landing runs `follow()` again. A failed read (`loadFailed`) sets `.offline`, so the clip shows rather than staying blank (see Not filed). Tested by `VideoLoupeLookTests.aClipWithALookWaitsForItsRead`. |
| C4 | Fixed | `bf899f8` | `reportVideoNote` (Activity, announcement and the Look section's caption) now runs in `then`, after the write and after `showEditStacks` has adopted it. A Stop during measuring writes nothing and says nothing. A videos-only selection with nothing for video reports at once, since there is no write (R9). |

**New code in `995a625` (design review I2 to I6, N4, N7, N8):** no new
findings.
- The context menu's look items and Apply Preset read the same state as the
  menu bar (`canApplyPreset` keeps `!isComparing`).
- The toolbar's Original toggle switches on `showsLoupeVideo`.
- For a video, the Presets view switch shows List without overwriting the
  stored choice.
- The Look heading's reset follows the Trim heading's pattern, and
  `HeadingResetTests` counts it (5 to 6).
- New strings are in the catalog: "Show the video with its look again (\\)",
  "showing original", "Videos can't be saved as presets.", "Presets are
  listed by name for videos."
- The user guide's new sentences match the behavior.
- Data safety is unchanged: the new commands call the same `removeLook`,
  `toggleOriginal` and `applyAdjustmentPreset`.

**Not filed (second pass):**
- `PresetListRowButton.configure` skips its update when name, mark and
  inset are unchanged, and `forVideo` is not part of that check. A reused
  row would keep "Applied to this photo" for a video. I found no path that
  reuses a row across the photo and video Adjust views (they are separate
  branches of `AdjustView`), so it is a latent trap, not a failure.
- If a clip with a look never finishes its edit read, the loupe stays
  blank; before C3's fix it played without the look. If the read fails
  (frame times unreadable), the clip shows as offline and plays as decoded.
  A local file's read does not plausibly hang, and the failure path is
  slice 1's.
- "Applied to this video" now serves the browser's mark and the preset row,
  but the catalog comment names only the browser.

**Verdict after the second pass: all four findings fixed, none open, no new
findings.** Ready for qa-tester (after the designer's second pass on
`995a625`, if it hasn't run).

### Third pass: `bdb0985` (the owner's finding in the look-up table browser)

2026-12-09. Reviewed `bdb0985` alone (signed); `99c3c04` and `34b938c`
change only docs.

**What I ran:**
- `swift build --build-tests` on `HEAD` (`bdb0985`): clean.
- `swift test --skip-build --filter "Cube|LUT|Lut|LookTable"`: 13 tests in
  4 suites passed. `LookTableBrowserTests` ran its 2 default tests; the
  opt-in `LUT_SAMPLE_MONO` test was skipped without the variable.
- Full `swift test` once: 2066 tests in 266 suites passed, 128 s, with
  1 known issue (`RAWDecodeTests`, #346).

**The fix is correct for photos and videos.**
- A double-click now calls `doubleClick(_:to:)`, which chooses the tile and
  applies it once, through `apply(_:to:)`.
- `apply(_:to:)` still checks `target.canApply` first, then `isAvailable`,
  so a missing table is refused with its Activity row. This holds for the
  video path (`apply(_:video:)`) and the photo path (`apply(_:editor:)`).
- The Apply button and Return call `applyChoice(to:)`: the last table
  chosen. It is dimmed, as before, while nothing is chosen or the target
  can't apply.
- SwiftUI's double tap is declared before the single tap, so a double-click
  does not also fire the single tap. It applies once.
- Apply after a double-click applies the same table again, which changes
  nothing:
  - Video: `VideoEditor.save` compares the read edits and writes nothing,
    because `applyVideoStack` showed the new stack synchronously.
  - Photo: the editor's committed change is the same value.
- Cancel and Esc only dismiss.
- For photos, the only behavior that changed is that a double-click now
  also highlights its tile. Single click, Apply and Remove from Photo are
  unchanged.
- The debug command `lutwindow` is in `DebugScript`'s `changing` set, so
  `lutwindow click|doubleclick` (and `apply`) run inside an undo group, and
  the posted events are handled during the command's sleep, inside that
  group.
- No new UI strings; the debug prints are not UI.

**The test.** `applyAppliesTheTableDoubleClickedLast` tests
`LookTableBrowserChoice`'s contract: it fails if a double-click does not
choose its table. It cannot catch the sheet going back to calling
`apply(entry, to:)` directly from the tile; SwiftUI gestures can't be driven
from `swift test`. The scripted `lutwindow doubleclick` run in `status.md`
(failed before the fix, passes after) covers that wiring. That is
acceptable. The cube test's checks are derived from its own table (Rec. 709
weights, so grey within 1e-3).

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Should fix | `Sources/PhotoCore/Edits/LookTableBrowserChoice.swift`; `Sources/PhotoApp/Model/LookTableLibraryModel.swift:77` (`reload`), `:303-328` | The choice holds a copy of the `LookTableEntry` as it was when clicked. `reload()` never refreshes it from the reloaded collections, and only `deleteEntry` clears it. Managing a table while it is chosen leaves Apply working from the old copy. This was already so on develop for photos (`selection` was the same kind of copy), but this commit moved the choice into `LookTableBrowserChoice`, so this is now the place to fix it, and the fix is small. | Click "Film A" (color space sRGB). Open Manage and set Film A's color space to another one. Press Back, then Apply (or Return). The photo's or video's look gets `entry.lookTable(…)` with the **old** color space (`LookTableEntry.lookTable` copies `colorSpace`), so the table renders in the wrong space, while the browser now shows the new one. Likewise, delete the chosen table's collection, press Back, then Apply: a table no longer listed is applied (`isAvailable` passes, because removing from the library keeps the file). A rename gives the look the old name. Fix: on `reload`, re-resolve the choice by `rowID` against the new collections: take the fresh entry, or drop it when it is gone (and test it in `LookTableBrowserTests`). | Correctness of the fix's own state (`docs/WORKFLOW.md` **Follow-ups**, 1: code the diff touches, small, no risk area) |

**Questions:** `status.md`'s Design question 1 (should the choice end when
the sheet closes) is for the designer. If the answer is to clear it at
close, C5 still matters for Manage, which is a page of the same open sheet.

**Not filed (third pass):** none.

**Verdict after the third pass:** the owner's finding is fixed. C5 is open
(Should fix, small). C1 to C4 stay fixed.

### Fourth pass: `5d3c8b4` (C5 and design §17.13)

2026-12-09. Reviewed `5d3c8b4` (signed); `cb69772` is the third pass's docs.

**What I ran:**
- `swift build --build-tests` on `HEAD` (`cb69772`): clean.
- `swift test --skip-build --filter "Cube|LUT|Lut|LookTable"`: 16 tests in
  4 suites passed.
- Full `swift test` once: 2069 tests in 266 suites passed, 129 s, with
  1 known issue (#346).
- In a scratch worktree at `5d3c8b4` (since removed; the repository was not
  touched), I emptied `reset()` and `refresh(from:)`. All three new tests
  then failed, with 7 issues: `closingTheSheetLeavesNothingChosen` 2,
  `aReloadRefreshesTheChoiceOrDropsIt` 4, `aBuiltInChoiceSurvivesAReload` 1.
  This matches `status.md`.

| # | Result | Commit | Evidence |
|---|---|---|---|
| C5 | Fixed | `5d3c8b4` | `LookTableLibraryModel.reload()` ends with `choice.refresh(from:)`, and every Manage change reaches it, because `change` awaits the write and then calls `reload()`. `refresh` looks the pick up by `rowID`, and a built-in table (no row) by its identifier. Each case: **Color space changed in Manage**: the fresh entry is taken, so Apply's `entry.lookTable(…)` carries the new space (tested, `.proPhoto`; scripted `lutwindow colorspace` with `print` showed proPhoto after Back). **Rename**: same path, the new name (tested). **Collection deleted**: the row is no longer listed, so the pick is cleared and Apply is dimmed (tested). **Same file in another collection**: that is another row, so it is never taken for the pick (tested). **Built-in table**: found by identifier, and cleared when not listed (tested). A click made while a reload is pending is kept: the reload reads the catalog first and refreshes afterwards, from a list that includes the clicked row. |

**Design §17.13 (the pick cleared when the sheet closes):**
- **Apply then dismiss:** the Apply button calls `applyChoice(to:)`, which
  applies synchronously, and only then calls `dismiss()`.
  `.onDisappear { sheetClosed() }` runs after the sheet has gone, so it
  cannot clear the pick before Apply reads it.
- **A double-click as the sheet closes:** a double-click passes its own
  entry (`doubleClick(entry, to:)` returns it) and applies at once, so a
  later reset can't change what it applied.
- **Import and Manage keep the pick:** `.onDisappear` is on the sheet's
  outer view, and the pages switch inside it. That view already carried
  `onDisappear { page = nil }`, and Manage has always worked with it. The
  scripted run in `status.md` (select, Manage, colorspace, Back, print)
  shows the pick kept.
- **Cancel and Esc** dismiss the same way, so they reset the pick and apply
  nothing.

**The debug command `lutwindow colorspace <space>`** changes catalog data:
the table's color space, not a photo, and not undoable (`change` notes that
library changes have no undo). `lutwindow` is in `DebugScript`'s `changing`
set, so it runs inside an undo group anyway. An empty group is discarded, so
nothing breaks.

**Not filed (fourth pass):**
- Two reloads in flight at once (the sheet's `.task` and a Manage change)
  can land out of order. The older list would then win for both
  `collections` and the pick. This was already the case for `collections`,
  and the next change reloads again.
- `aBuiltInChoiceSurvivesAReload` does not separate "found by identifier"
  from "any built-in": its list holds one built-in table. That is a
  weakness, not a failure.

**Verdict after the fourth pass: C1 to C5 are all fixed, none open, no new
findings.** Ready for qa-tester to confirm the browser changes.

### Fifth pass: `f40e625` (QA finding Q1)

2026-12-09. Reviewed `f40e625` (signed) only: the fix for `qa.md` Q1
("Videos skipped: …" said for a video the write left out).

**What I ran:**
- `swift build`: clean. `swift test --filter
  "VideoLookTests|VideoLoupeLookTests|LocalizationTests|HelpBook|BrandingTests"`:
  74 tests in 6 suites passed.
- Full `swift test` once: 2071 tests in 266 suites passed, 127 s, with
  1 known issue (#346).
- In a scratch worktree at `f40e625` (since removed; the repository was not
  touched), I made both `isSaid` cases return `true` and set
  `videoEditsAreUnreadable = false` for a stack that decodes. Both new tests
  failed, with 4 issues: `aNoteIsSaidOnlyForVideosThePresetCouldChange` 3,
  `theItemKnowsItsEditsCannotBeChanged` 1. Both tests are pure functions on
  values (no I/O, no timing), so they are deterministic by construction.

**Findings:** none.

**Checked and fine:**
- **`isSaid` matches what the write does.** `written` is
  `Set(change.after.keys)`. `changeEditStacks(stacks:)` puts every video
  whose transform gives a stack into `after`, including one that already
  had the same look, and `VideoLook.replacing` gives nil exactly when
  `VideoEdits.read` fails. So `.skipped` is said exactly when a readable
  video was in the write. A video given the same look again still gets the
  note, which is right.
- **Grid and loupe.** Both go through `applyingAdjustmentPreset`, and so
  through `reportVideoNote`. The loupe's Look section note
  (`video.noted`) and the VoiceOver announcement sit behind the same
  `isSaid` guard as the Activity line. When there are photos, the note runs
  in the write's `then`, so a Stop during measuring still says nothing
  (C4 kept). For a videos-only preset with nothing for video, it runs at
  once with no write (R9 kept, run E).
- **Photos plus videos.** If the preset has a video look, an unreadable
  video is counted by the write's own `unreadableVideos`. `reportVideoNote`
  adds no second line, because its new line needs `change == nil`. If the
  preset has nothing for video, the write gets `videos: nil`, so the new
  line is the only count and nothing is counted twice.
- **`CatalogItem.videoEditsAreUnreadable`.** It is set in `setVideoEdits`
  in both branches: a stack that doesn't decode gives true, and otherwise
  it is `VideoEdits.read == nil`. That is the same test the write uses
  (`counted`, plus `result.unreadable`). Both item queries build items
  through `item(from:)` from the existing `videoStackColumn`, so there is
  no new column and no second decode, and the catalog query costs nothing
  extra. `showSavedEditStack` updates it after every save, batch write and
  undo. A stack can't become unreadable from inside this build, because
  `before` never holds an unreadable stack, so the flag can't go stale
  between reloads. Offline videos: the flag comes from the catalog's stack
  and doesn't depend on the volume, and the write treats offline videos
  the same way (the owner's ruling).
- **The engineer's addition** (the "N videos were left unchanged…" line
  when no write takes the videos). It reuses the existing plural entry
  `VideoText.unreadableLeftAlone`. It is a warning and is announced through
  `report`, and it fires only when `change == nil`, so it never duplicates
  the write's line. Without it, run F (only an unreadable video, a preset
  with nothing for video) would say nothing at all.
- **Localization:** no new strings. The guide quotes the catalog's
  singular `one` variant word for word. `LocalizationTests` and
  `BrandingTests` pass.
- **Guide:** the new sentences in the Presets bullet of "Video looks" are
  accurate. "Edits a newer version of the app made" is narrower than the
  code, which also covers a damaged stack, but it names the case a person
  will actually meet.
- **Concurrency:** `reportVideoNote` and `unchangeableVideos` run on the
  main actor (the `LibraryModel` extension, and the `@MainActor`
  `then`), and read only `items`.

**Questions (for the designer, not blocking):**
- With a preset that has nothing for video, an unreadable video now gets
  the warning "1 video was left unchanged: its edits can't be changed in
  this version." (runs F, I and J). It replaces "“Name” has nothing that
  applies to video.", which the old code said. Both are true, but the new
  warning hints that the video would otherwise have changed. In run I
  (unreadable plus readable) both lines appear. This is the engineer's
  addition beyond the brief: is it the wording the designer wants?

**Not filed (fifth pass):**
- A video whose duration couldn't be read (`image.duration` NULL) has its
  stack left out of the item queries (`videoStackColumn`). If such a video
  also had an unreadable stack, the path with no write would treat it as
  readable: "nothing applies" would be said and the new line would not
  appear. This needs a clip AVFoundation can't time *and* a newer build's
  stack. The cause is older than this branch (`videoIsEdited` and
  `videoTrim` have the same gap), and the write path still counts such a
  video correctly.
- The test inputs don't tell "a video was written" apart from "a video was
  changeable" for `.skipped`. In the app the two sets are always the same
  (see above), so this is a weakness of the tests, not a failure.

**Verdict after the fifth pass:** Q1 is fixed in the grid and the loupe.
There are no new findings, and C1 to C5 stay fixed. Ready for qa-tester to
re-check Q1.

### Sixth pass: `3f3827c` (CI fix: a preset test under Swift 6.2.4)

2026-12-09. Reviewed `3f3827c` (signed) only: `VideoLookTests.swift`
(+5 −1) and the account in `status.md` ("CI failure: a preset test under
Swift 6.2.4").

**What I ran** (scratch copies under the session scratchpad; the
repository was not touched):
- The unfixed test (`3f3827c` with `VideoLookTests.swift` from `3f3827c~1`),
  built with Xcode 26.3 (Swift 6.2.4) in its own scratch path:
  `aPresetReachesPhotosAndVideosAsOneChange` fails at the photo check,
  `photo.exposure.ev == 1 && photo.sharpen.amount == 40 → false`, as on CI.
  The failure is decided at compile time (one function emitted for two
  closures), so one failing run of the unfixed binary shows it.
- A standalone probe package (the status.md probe) under both compilers:
  `second` is 1 under 6.2.4 and 6.4.2. The same closure built outside
  `#require` gives 2, and so does the same code with no enclosing closure.
  An `#expect` whose argument holds the closure in a call
  (`#expect(f(make { … }))`) collides too. `#expect(make { … } == 1)` does
  not, because the operator expansion numbers its closures differently.
- An independent mechanical check: raw SIL (`-emit-silgen -wmo` with
  `-sil-print-debuginfo`, using each module's own swiftc arguments from the
  6.2.4 build), with every `function_ref` to an explicit closure (symbol
  ending `fU…_`) grouped per calling function and per source location. A
  closure referenced from two different source locations in one function is
  the collision. On the unfixed `PhotoCoreTests` it finds exactly one:
  `closure #2 (inout Adjustments) -> () in closure #1 … aPresetReachesPhotosAndVideosAsOneChange()`,
  referenced from `VideoLookTests.swift:264` and from the `#require`
  expansion buffer. At `3f3827c` it finds 0 in all 12 modules (`PhotoCore`,
  `PhotoFixtures`, `PhotoUI`, `PhotoApp`, `PhotoImporter`, `PhotoCLI`,
  `PhotoBench`, `HelpBook`, `HelpBookCompiler`, `AppIconCompiler`,
  `StringCatalogCompiler`, `PhotoCoreTests`). This agrees with the
  engineer's table for 6.2.4. I did not repeat the 6.4.2 count. 6.4.2 builds
  through Swift Build, which records no swiftc arguments to reuse.
- `grep` of `Sources/` (Swift only) for freestanding macros: `#selector`,
  `#available`, `#isolation` (takes no argument), and `#` words inside
  strings and comments only. No `#Preview`, `#Predicate`, `#expect` or other
  expression macro that takes an argument, so the trigger can't occur in
  product code under either compiler.
- `.github/workflows/release.yml` selects Xcode 26.3, so the SIL check
  above covers the toolchain shipped builds use.
- At `3f3827c`: `swift build --build-tests` clean under 6.4.2 and 6.2.4
  (`--scratch-path .build-xcode26.3`). `swift test --filter VideoLookTests`
  passed 3 of 3 runs on each, 23 tests each time. This commit changes no
  timing, shared state or pool order. The test's only known flake source is
  video work (C1, serialized by `.videoWork`), which the commit doesn't
  touch, so the structural argument holds without a larger count.

**Findings:**

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C6 | Should fix | `Tests/PhotoCoreTests/VideoLookTests.swift:273`; `docs/features/video-looks/status.md:588-590` | The new guard `#expect(look != old)` compares whole `VideoLook`s, and `VideoLook`'s synthesized equality includes `name` (`VideoLook.swift:28`). The two presets are named "Old" and "New", so the guard passes even when both carry the same adjustments, which is exactly the failure it was added for. `status.md` says it "fails at once" in that case, and it doesn't. | Shown, not reasoned: I added `#expect(look != old)` to the unfixed test (`#require` inline, so the collision is still there) and built it with 6.2.4. The guard passed and only the photo check failed. With `#expect(look.adjustments != old.adjustments)` in its place, the same build fails at the guard (line 269 there) and at the photo check. Fix: compare `look.adjustments` with `old.adjustments`, and correct the status.md sentence. That is one line in each file. | `docs/WORKFLOW.md` **Determinism claims** / the reviewer's "Tests" check: a check that is claimed to catch a failure must fail without the fix |

**Checked and fine:**
- **The explanation holds.** The cause is a closure-name collision between
  a closure written in a macro argument and a later closure of the same
  type, both inside an enclosing closure. It is a compiler naming bug, so
  one body runs for both call sites. The probe, the unfixed test and the SIL
  count all agree, and the photo's stack really is Old's tone curve.
- **The fix does not weaken the test.** Old's preset has the same values
  as before, now in its own statement. `old`, the before-stacks, the write,
  the video and photo checks and the undo checks are unchanged. Under 6.2.4
  the photo check, which failed, passes because New's closure now runs its
  own body. Apart from C6, the test is as strong as before.
- **"Shipping code is not affected"** is supported for the release
  toolchain by my own SIL check (0 collisions in every product module), and
  for both compilers by the grep: product code has no expression macro that
  takes an argument, and every collision seen needs one.
- **The comment in the test** is accurate and points to `status.md`.
- **Ship's record:** the commit changes no behavior or scope, so Ship
  doesn't need to run again (`docs/WORKFLOW.md` step 6). It changes no
  behavior, so it doesn't go back to qa-tester or the owner either.

**Not filed (sixth pass):**
- About 220 test closures sit inside `#expect`/`#require` within a closure.
  None collides today (0 in the SIL count), but a new one could fail the
  same way. A CI guard would be new test infrastructure for a bug seen
  once, and the comment in the test names the pattern.
- `status.md`'s "`#expect` instead of `#require` does the same" is true
  only for some argument shapes (probe above). It is a side remark in an
  account, not a claim the fix rests on.
- Reporting the compiler bug upstream is the owner's call (as `status.md`
  says). Nothing in this repository depends on it.

**Verdict after the sixth pass:** the CI fix is correct. The diagnosis and
the "product code is not affected" claim both check out independently. One
Should fix (C6): the added guard can't catch the failure it was added for,
because it compares the looks' names too. That is a one-line fix in the
test and one sentence in `status.md`. C1 to C5 stay fixed.

### Follow-up (sixth pass): `2594440`

2026-12-09. Reviewed `2594440` (signed, good signature) only.

- **C6: Fixed** in `2594440`. `VideoLookTests.swift:273` now reads
  `#expect(look.adjustments != old.adjustments)`. That is the exact
  expectation I built into the colliding (unfixed) layout under 6.2.4 in the
  sixth pass, where it failed at the guard as well as at the photo check.
  The engineer reports the same result, so I did not rebuild it.
  `Adjustments` is `Equatable` (the test already compares it with
  `photoBefore`), so the guard compares values only. The `status.md`
  sentence now describes the guard correctly and records the first version
  and C6. Nothing else changed.
- At `2594440`: `swift test --filter VideoLookTests` passed (23 tests, 2
  suites) under Swift 6.4.2 and under Swift 6.2.4
  (`DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer`,
  `--scratch-path .build-xcode26.3`), one run each. Determinism: this is the
  structural argument from the sixth pass. The commit changes only a
  comparison between two values already computed, with no timing or shared
  state, so one run per toolchain is enough.

**Verdict after the follow-up:** C1 to C6 are fixed, and there are no open
findings. The CI fix is complete. The commit changes no behavior, so it
doesn't go back to qa-tester or the owner.
