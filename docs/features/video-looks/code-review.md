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

(Confirmations of fixes, filled in on the second pass.)
