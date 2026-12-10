Issue: #369 · Complexity: Hard

# Video looks: status

Owner: swift-macos-engineer. Branch `feature/video-looks`.
Spec: the PRD (issue #100 body; this slice's requirements R7 to R11, R15, and
R13 and R14 for looks; criteria AC6, AC7, AC13 for presets on a selection,
AC14, AC15) and
[`../video-editing-export/design.md`](../video-editing-export/design.md) §1, §2,
§10, §13, §14, §16 and §17. Slice 1 (`video-trim-export`, #368) is merged.

**State: Done** (2026-12-09, after the reviews). Every criterion this slice
owns (AC6, AC7, AC13 for presets on a selection, AC14, AC15) is built and
tested, and the app layer is in: the inspector's Look section, presets and
look-up tables for videos, the loupe playing the look, Show Original for
videos, Remove Look, the grid's words, strings and `docs/USER_GUIDE.md`
("Video looks"). Every finding of the code review and the design review is
fixed (see "Review findings"), and so is QA's Q1 (see "QA finding Q1").
A CI failure after Ship was a Swift 6.2.4 compiler bug in a test, fixed in
the test (see "CI failure: a preset test under Swift 6.2.4").
What only a person can check is listed under
"Manual checks".

## App layer: stages

| Stage | What | State |
|---|---|---|
| 1 | PhotoCore for the UI: `VideoLook.Note` (what a preset left out), `VideoLook.removing(from:)`, `VideoLoupePicture` (source, look, original) and `VideoLookRenderer.composition(for:picture:)`, `VideoLoupeAsset` (the trimmed range the loupe plays, moved from the app), `VideoEditState` Show Original, HDR and the note, `CatalogItem.videoEditParts` (§17.11) | Done, tested (`VideoLoupeLookTests`) |
| 2 | Inspector Look section, Presets section for videos, look-up table browser for videos, Apply Preset on videos (one write with photos), Remove Look on a selection | Done, `57a887b` |
| 3 | Loupe playback through the look composition (trimmed range too), live look changes on the same item, Show Original and `\`, the Original badge, the menus | Done, `3cc2f0d` |
| 4 | A look applied in trim mode keeps trim mode, the note announced to VoiceOver, grid words, user guide, `video items` | Done (this commit) |

How the app layer is put together:

- **Model.** `VideoEditor` (the loupe's video) reads `VideoEditState`'s look,
  HDR flag, Show Original and note; `applyLookTable`, `removeLook` and
  `toggleOriginal` act on it, each write one undo step through `persist`.
  Presets and grid Remove Look go through `changeAdjustments(…, videos:)`
  (`VideoStackChange`: the ids and a stack transform), so photos and videos
  are one catalog write and one undo step (R11).
- **Loupe.** The coordinator builds the item's range
  (`VideoLoupeAsset.range`) and its composition
  (`VideoLookRenderer.composition(for:picture:)`, the export's) before
  `replaceCurrentItem`; a new look, undo or Show Original sets
  `videoComposition` on the same item and re-seeks a paused player, so the
  time and play state are kept. A look that changes while an item is being
  built is applied when it lands.
- **Browser.** `LookTableTarget` (photo editor, video editor or none) gives
  the browser its preview key, base image, Apply and the applied mark; a
  video's base is its thumbnail frame without its look (`VideoFrames.poster`,
  720 px).
- **Menus.** `LibraryMenuState` gains `canApplyPreset`, `canRemoveLook` and a
  video-aware `canShowOriginal` / `showsOriginal`, read through focused
  values as before.

## Spike question

The PRD asked whether a spike was needed on (a) how one look renders
identically in the loupe's playback and in export, leaving ffmpeg (#371)
open, and (b) what playback speed is reachable at 4K. Both were judged
settled with a throwaway probe (a temporary test file run against the real
`PhotoCore`, then deleted; nothing committed), on an M4 Pro, macOS 27.2.1.
For HDR sources (a) needed the spike `hdr-video-sdr` (#374) and the fix #373;
see "HDR sources".

**Approach.** A look is rendered by one function, `AdjustmentRenderer.render`
(the photo pipeline) over each frame, inside one `AVVideoComposition`
(`VideoLookRenderer.composition(for:look:)`), finished with a Core Image
context in the photo working space (extended linear Rec. 2020, half float).
The same composition object goes on the loupe's `AVPlayerItem`, on the
export's `AVAssetReaderVideoCompositionOutput`, and on an
`AVAssetImageGenerator` where a single frame is needed. Each frame is
converted to Rec. 709 SDR the way a look-less export converts it, so the
look is the only difference between the two:

- **SDR source:** a Core Image handler composition
  (`videoComposition(with:applyingCIFiltersWithHandler:)`) with Rec. 709
  color properties; AVFoundation reads and writes the frames unconverted.
- **HDR source (HLG, PQ, iPhone Dolby Vision on HLG):** `VideoFrameCompositor`
  (#373) with no color properties: it converts each frame with one
  VideoToolbox transfer, the same way for every frame of every reading, and
  renders the look as the frame's `finish`.
- **No look** (Show Original's picture, design §10.4): the look-less export's
  own composition, `VideoExporter.composition` (slice 1's for SDR, the
  compositor for HDR).

**(a) Identical rendering.**

| Probe | Result |
|---|---|
| SDR source, heavy look: frame from `AVAssetImageGenerator` against the same frame from `AVAssetReader`, same composition | max difference 1/255, mean 0.02 (8-bit rounding) |
| Rotated source (90°): CI composition | render size 240x320, frame upright |
| HDR source through the compositor, any reading (generator, sequential read, read from an in point, player paused or playing) | max 0 (spike `hdr-video-sdr`, section 3) |

So playback, export and a single frame agree to 8-bit rounding by
construction: one composition, one render function, one context. ffmpeg
(slice 4) stays open: it can be fed frames read through this same
composition (`AVAssetReader` gives the looked, SDR frames as pixel buffers),
so ffmpeg only encodes and never renders a look (the spike's section 6: the
raw input must be declared Rec. 709). No look math needs a second
implementation.

**(b) Speed at 4K.** SDR: 3840x2160, 30 fps H.264, 90 frames read through
`AVAssetReader` (decode plus render, no encode), frames per second:

| Look | fps |
|---|---|
| No composition (slice 1's export path) | 302 |
| Identity CI composition | 161 |
| LUT and Exposure | 158 to 165 |
| Color only (WB, Exposure, Contrast/Whites/Blacks, Vibrance, Saturation, curve, Color Mixer, Color Grading, LUT) | 155 |
| Everything (the above plus Shadows, Highlights, Clarity and Dehaze) | 28 to 31 |
| Everything but Dehaze | 41.5 |
| Everything but Shadows and Highlights | 36 |
| Everything but Clarity | 28 |

HDR through the compositor (spike `hdr-video-sdr`, section 5, real iPhone
4K24 and 4K60 HEVC): no look 308 and 203 fps, a color look 316 and 249, color
plus Clarity and Dehaze 46 and 48.

Every color and tone part plays 4K far above real time. Dehaze and
Shadows/Highlights each measure the frame (a reduced copy and an
edge-preserving upsample) and together bring a look with everything to about
30 fps: real time at 24 and 30 fps on this Mac, with frames dropped on slower
Macs or 60 fps clips. Design §10.4 allows that ("Playback may drop frames at
4K but never drops the look; a paused frame is full quality"): AVPlayer drops
late frames, never the look.

One property of per-frame rendering to keep in mind: Dehaze takes its
airlight from each frame's brightest dark-channel value, so a bright object
entering the frame can shift the dehaze slightly from frame to frame. It is
the photo pipeline's math applied per frame (R7: a look looks as on a photo);
see Not filed.

## HDR sources

Writing AC7's HDR test found that AVFoundation's own HDR to SDR conversion
(a composition with Rec. 709 color properties, which slice 1 and this slice
first used) converts the first frame of every read one way and every later
frame about 25 levels darker, so the paused loupe and posters disagreed with
the export. The spike `hdr-video-sdr` (#374) found the mechanism and the
conversion; #373 built `VideoFrameCompositor` and fixed slice 1's exports
with it (its `status.md` has the measurements). This branch merged it
(`95b9f7f`) and renders an HDR clip's look in it (`292bac4`):

- `VideoLookRenderer.composition(for:look:)` gives an HDR source the
  compositor with the look as `finish`: one conversion, then the look, on
  every frame.
- The compositor finishes every frame, an empty edit's black included (it
  skipped `finish` there before), and finishes the full-size frame before
  `fit` shrinks it for a poster (it finished the shrunk frame before). A
  look's Clarity, Dehaze, Shadows and Highlights measure the frame they are
  given, so a look on the shrunk frame differed from the full-size one by up
  to 66 levels.
- The same shrink-after-the-look rule for SDR: with `maximumSize` set, the
  image generator handed the SDR look's Core Image handler an already-shrunk
  frame (up to 206 levels off). `VideoFrames.limit` now renders such a
  composition at full size and makes the image smaller after, with the
  Lanczos filter `fit` uses (`VideoFrames.smaller`); it is used by
  `VideoFrames.poster` and `VideoLookRenderer.frame`. Frames with no
  composition (an SDR clip with no look) are shrunk by the generator as
  before, and look-less HDR posters take `fit` as before, so no look-less
  picture changes and the pipeline version stays at develop's 15.

What the earlier measurements said about the paused loupe and posters of an
HDR clip (the brighter conversion, 25 levels above the export) no longer
holds: they are the export's picture now.

## What is built in PhotoCore (tested)

- `VideoLook` (`Sources/PhotoCore/Video/VideoLook.swift`): a look is one
  `videoLook` operation (source, name) and the photo modules it sets, in the
  video's edit stack. No migration, no new module, no pipeline version bump
  (stacks without a look render as before). `VideoLook.from(_:)` takes a
  preset's color and tone parts (R8: relative white balance only, Auto and
  Kelvin skipped; the LUT at the preset's strength) and names what it
  skipped; `lookTable(_:)` gives a table at full strength (R7);
  `replacing(in:with:)` replaces the whole look and keeps the trim (R10).
- `VideoEdits` reads and writes the look; a module a look can't hold, a look
  operation without modules (or modules without it), or a newer kind version
  makes the stack unreadable for videos, so it is never written over.
  `EditStack.decode` rejects a malformed `videoLook`. A slice 1 build refuses
  a stack with a look as a whole (its `VideoEdits` knows only the trim).
- `VideoLookRenderer`: the one composition (see Approach) used for export,
  posters and, later, the loupe; `VideoExporter(lookTables:)` uses it for a
  video with a look; `ExportJob` passes the library's table store.
  `VideoExporter.fillRenderSize` (slice 1's empty render size guard) now
  serves both.
- Posters (`PreviewService.videoPoster`) render through the same
  composition when the video has a look (R14), the look at full size before
  the poster is made smaller, and are encoded with no second pass of the
  stack.
- `Catalog.changeEditStacks(ofVersions:historyLabel:stacks:)`,
  `BatchEdit.select(_:videos: .include)` and `BatchEdit.stackChange`: a preset
  on a mixed selection as one write, so one undo step (R11).
- `CatalogItem.videoHasLook`; `VideoEditState` follows the look.

## Acceptance criteria

| Criterion | Check | State |
|---|---|---|
| AC6 (R8, R9) | `VideoLookTests.aPresetGivesOnlyItsColorAndToneParts`, `aPresetWithNothingForVideoGivesNoLook`, `everyPartIsAppliedOrNamed`, `whiteBalanceIsTheRelativeKind`, `groupsThePresetDoesNotSetAreLeftOut`; `VideoLoupeLookTests.aPresetSaysWhatItLeftOut`, `aNoteLastsUntilTheLookChanges`; scripted s1, s3, s5 (Activity row, Look section caption, announcement; nothing written for a preset with nothing for video) | Done |
| AC7 (R7, R13, R22) | `VideoLookRenderingTests.theExportMatchesTheLoupe` (SDR, within 3 levels, measured 1), `anHDRClipWithALookExportsAsTheLoupeShowsIt` (HDR, within 4 levels), `theOriginalOfAnHDRClipIsItsSDRExport`, `aLookKeepsFrameTimesAndOrientation`, `aLookReachesTheFramesOfAnEmptyEdit` (SDR and HDR), `aTrimmedClipPlaysItsLookAsItExports(hdr:)` (the loupe's trimmed range and composition against the export, SDR and HDR), `aClipWithoutALookPlaysAsDecoded`; scripted s1, s2, s4 (the player item's composition class and transfer, frames through it) | Done; smooth playback on screen is a manual check |
| AC13 (R11) | `VideoLookTests.aPresetReachesPhotosAndVideosAsOneChange`, `videosAreKeptApartOnlyWhenTheCommandTakesThem`; scripted s3 (two photos and three videos, one Apply Preset, one Undo and Redo restore and reapply all five; grid Remove Look one step) | Done |
| AC14 (R14) | `VideoLookRenderingTests.thePosterShowsTheLook`, `aSmallPosterShowsTheLookOfTheFullOne`, `VideoLookTests.theItemKnowsItsLook`, `VideoLoupeLookTests.theGridNamesWhatIsEdited`; scripted s3, s4 (tooltip and VoiceOver words) | Done |
| AC15 (R10) | `VideoLookTests.aLookReplacesTheWholeLook`, `VideoLoupeLookTests.removingALookKeepsTheTrimAndLeavesOthersAlone`; scripted s4 (a LUT replaces a preset's look, the trim kept) | Done |

Also tested in `VideoLoupeLookTests`: `thePictureFollowsTheLookAndShowOriginal`,
`showOriginalNeedsALookAndEndsWhenItChanges`,
`leavingTheVideoEndsShowOriginalAndTheNote`, `aLookDoesNotEndTrimMode`.

`VideoEditStateTests.aStackThisBuildCanNotReadTurnsEditingOff` used
`videoLook` as an operation a later build writes; this build now knows that
kind, so the test uses `videoAudio` (slice 3's) instead. Same intent.

**Tests that fail without the fix** (`292bac4`), each run on the unfixed
code on 2026-12-09:

| Unfixed | Fails |
|---|---|
| The merge's `VideoLookRenderer` (AVFoundation converts HDR before the look) | `anHDRClipWithALookExportsAsTheLoupeShowsIt` (largest difference 50 at 0.5 s; the composition is not the compositor), `theOriginalOfAnHDRClipIsItsSDRExport` |
| The merge's `VideoFrameCompositor` (no `finish` in an empty edit; `finish` on the shrunk frame) | `aLookReachesTheFramesOfAnEmptyEdit(hdr: true)` (0 against the look's black, 38), `aSmallPosterShowsTheLookOfTheFullOne(hdr: true)` (max 58 to 66) |
| `VideoFrames.limit` letting the generator shrink an SDR look's frames | `aSmallPosterShowsTheLookOfTheFullOne(hdr: false)` (max 149 to 172) |

`aLookReachesTheFramesOfAnEmptyEdit(hdr: false)` passes unfixed too:
AVFoundation calls the SDR look's handler for an empty edit's frames. It
guards the SDR path.

**Determinism.** Structural within a suite: each test writes its own clip in
its own temporary folder; every export, frame read and poster runs under
`Deadline` (frame reads through `HDRVideoTests.frames`, off the cooperative
pool), and the suite has `.timeLimit(.minutes(10))`; nothing compared depends
on timing or pool order. The references are the same renderer and context on
the same input.

**Correction (code review C1).** The record that stood here (20 of 20 runs
of `VideoLookRenderingTests|HDRVideoTests|VideoLookTests`, 10 of 10 with a
one-thread pool) left out `VideoExportTests`. With it, the reviewer saw 3
failures in 30 runs of the four suites and 1 in 6 full runs: run side by
side, the video suites' writers, exports and frame reads made VideoToolbox
fail at random (a writer without a pixel buffer pool, a frame read giving
nothing, AVFoundation -11800 and -12902), in this branch's tests and
develop's alike.

**The fix** (`a0897e8`): `.videoWork` (`Tests/PhotoCoreTests/Support/VideoWork.swift`),
a `TestScoping` trait on every suite that encodes or decodes video (HDR
video, Video export, Video export job, Video trims, Videos, Video look
rendering, and `aPresetReachesPhotosAndVideosAsOneChange`). Each test case
waits at one actor gate, suspended, never blocking a cooperative thread, so
other suites keep running in parallel. `VideoWorkTests` checks that a test
with the trait holds the gate and that a second comer waits for the first.
The video set takes about 7 s now.

Runs with the fix, the 9-suite set `HDRVideoTests|VideoExportTests|VideoExportJobTests|VideoLookTests|VideoLookRenderingTests|VideoLoupeLookTests|VideoTrimTests|VideoTests|VideoWorkTests`
(76 tests, the reviewer's four suites among them):

| Code | Runs | Passed | Time per run |
|---|---|---|---|
| `a0897e8` (the gate alone) | 30 | 30 | 7.1 to 7.3 s |
| `a0897e8`, `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` (a pool of one thread) | 10 | 10 | 7.1 to 7.4 s |
| `995a625` (every review fix) | 30 | 30 | 6.9 to 7.7 s |

Full `swift test` on `995a625`: 3 of 3 passed (2062 tests in 265 suites,
127 to 130 s, 1 known issue each, `RAWDecodeTests` #346). Three full runs on
`a0897e8` taken while I was editing sources failed in ways that are not this
fix's: each failed `HeadingResetTests`, which reads `Sources/PhotoApp/Views`
at run time and saw the new Look heading reset before the test binary
counted it; one also failed `GPUDemosaicDecodeTests.fallbackOnFailure`
(develop's test: the decode log line was not found in the unified log
within 60 s, during a 174 s run; see Not filed). No video test failed in any
of the 73 runs.

70 clean runs of the set with the reviewer's four suites in it, where the
reviewer saw 3 in 30 fail, puts the flake rate well below 1 in 10 (with 0
failures in 70, below about 1 in 23 at 95 % confidence), not lower than that.

## Scripted checks

A copy of the bundle with the identifier `me.sesser.gus.debugtest369`, a
scratch library made by `photobench generate --jpeg 2 --videos 2
--video-seconds 6` plus an ffmpeg HLG clip (`HLG_00005`, HEVC 10-bit), every
launch `--library-root` on it and `--debug-script`, not activated (no `open`).

| Run | What | Result |
|---|---|---|
| s1 | A preset with Exposure, Sharpening and Grain on a video in the loupe; Show Original; Undo, Redo | Look "Preset: Mix", note and Activity "Videos skipped: Sharpening, Grain."; the item's composition is Core Image's with Rec. 709; the frame through it is brighter than the look-less one; Show Original swaps in the export's look-less composition (frame equal to the source's), caption "Original", button "Show Adjustments"; Undo gives No Look and a bare item, Redo the look back |
| s2 | Inspector buttons; the HLG clip with the Warm table; the menus | Presets, Look, Trim in order, help tags as written; on HLG: HDR caption shown, the item's composition is `VideoFrameCompositor` (no color properties), Show Original keeps the compositor; Adjust ▸ Video ▸ Remove Look and View ▸ Show Original disabled without a key window (menu state needs one, as `ui-checks.md` says) |
| s3 | Grid: select all (2 photos, 3 videos), Apply Preset, Undo, Redo; a preset with only Grain; Remove Look, Undo | One step each way for all five; videos "Look applied" (tooltip and VoiceOver); the Grain preset: Activity "“GrainOnly” has nothing that applies to video.", videos untouched; Remove Look clears all three as one step |
| s4 | A trimmed video: Cool table, Show Original; the browser | "Trimmed, look applied" in the tooltip, VoiceOver label and loupe value; Show Original keeps duration 3.2 s and the position; the browser previews each table on the video's frame without its look, marks Cool, shows Remove Look |
| s5 | Trim mode, then a table, Undo, the Grain preset | Trim mode stays on through the look and its undo (it ended before the fix in stage 4); the look shows in trim mode; the note is announced |
| s6 (after the reviews) | A video with the Mix look: open it, Presets expanded, `buttons`, Show Original, `contextmenu video`, `video print`, Trim… then Cancel, review with Show Original | Right after opening, no player item (`shown -`), then the look; the Look heading has the reset; Show Adjustments' help "Show the video with its look again (\)"; the loupe's menu has Trim…, Show Adjustments, Remove Look; VoiceOver value "3 of 5, showing original", actions include Show Adjustments and Remove Look; Trim… ends Show Original (picture look, caption empty); in review Show Original turns on (picture original) |
| s7 (after the reviews) | Presets on a video with Thumbnails stored; the toolbar's Original item added; a photo after | List rows shown, stored choice still Thumbnails, both segments' help "Presets are listed by name for videos."; Save… help "Videos can't be saved as presets."; GrainOnly's tooltip "No settings", Mix's "Tone", Mix marked "Applied to this video"; a photo shows the thumbnails again; Adjust ▸ Video ▸ Remove Look comes after a separator |

What a scripted launch can't show: the glass panes in snapshots (checked with
`buttons` and `print`), the HDR picture on screen, playback smoothness, and
VoiceOver itself (only the strings it would read).

## Manual checks

For the owner, in the bundled app:

1. A video with a preset that has Clarity or Dehaze: playback at 4K (frames
   may drop, the look never does) and a paused frame.
2. Change the look while the video plays (a preset row, a table in the
   browser, Undo): the picture changes without a jump in time or a stop.
3. The Look section's layout: name, captions, the two button rows, between
   Presets and Trim.
4. An HDR (HLG) phone clip on an HDR display (the Mac's built-in one, not
   the Dell with HDR off): the picture dims when a look goes on, and the
   caption explains it.
5. Show Original with `\` on a video with the loupe focused, then ⌘T: the
   trim handles show the look; and `\` in review (F) on a video with a look.
6. The toolbar's Original item (Customize Toolbar…) on a video with a look:
   enabled, and it toggles (design review M4).
7. Presets with Thumbnails chosen: a video shows the list with the switch
   dimmed, a photo the thumbnails again (M3); right-click a video in the
   grid and in the loupe for Apply Preset, Show Original and Remove Look (M5).

## Build and test results

| When | Command | Result |
|---|---|---|
| Baseline, before any change | `swift build --build-tests` | clean (already built at `01bcd39`) |
| Foundation | `swift build --build-tests` | clean; only the two test warnings from before (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) |
| Foundation | `swift test` | 2035 tests in 261 suites passed with 2 known issues (`RAWDecodeTests` #346, and the HDR one), 127 s |
| Foundation | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, exit 0; only the test warnings from before |
| Merge `95b9f7f` (develop at `05c237f`), conflicts resolved | `swift build --build-tests` | clean, the two warnings from before |
| Merge `95b9f7f` | `swift test --filter` the video, look, deadline and `AutoToneTests` suites | 107 tests; one failure, `theOriginalOfAnHDRClipIsItsSDRExport`: develop's export composition now converts HDR in the compositor while the merge's look composition still let AVFoundation convert (a semantic conflict, fixed by `292bac4`) |
| `292bac4` | `swift build --build-tests` | clean, no new warning |
| `292bac4` | `swift test` | 2048 tests in 263 suites passed, 134 s, 1 known issue (`RAWDecodeTests`, #346, not this branch) |
| `292bac4` | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` (`Xcode_26.3.app` is a symlink to `Xcode-26.3.0.app`) | Build complete, exit 0; no warning in a file this branch touches |
| Stages 2 to 4 | `swift build --build-tests` after each stage, each stage's commit built alone | clean, no new warning |
| Stage 4 | `swift test` | 2058 tests in 264 suites passed, 125 s, 1 known issue (`RAWDecodeTests`, #346, not this branch) |
| Stage 4 | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (52.5 s), exit 0; only the two test warnings from before (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) |
| Stage 4 | `Scripts/build-app.sh all` | both bundles built and signed; the library Help Book has 55 topics ("Video looks" new), the importer's 3 |
| Review fixes `995a625` | `swift build --build-tests` | clean, no new warning |
| Review fixes `995a625` | `swift test`, 3 times | 2062 tests in 265 suites passed each time, 127 to 130 s, 1 known issue (`RAWDecodeTests`, #346) |
| Review fixes `995a625` | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (39.7 s), exit 0; only the two test warnings from before |
| Review fixes `995a625` | `Scripts/build-app.sh all` | both bundles built; library Help Book 55 topics, importer's 3 |
| Browser double-click fix | `swift test` | 2066 tests in 266 suites passed, 125 s, 1 known issue (`RAWDecodeTests`, #346); `LookTableBrowserTests` 3 run, the opt-in one skipped (passed with `LUT_SAMPLE_MONO` on the owner's file) |
| Browser double-click fix | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (45.0 s), exit 0; only the two test warnings from before |
| Browser double-click fix | `Scripts/build-app.sh all` | both bundles built |
| §17.13 and C5 | `swift test` | 2069 tests in 266 suites passed, 122 s, 1 known issue (`RAWDecodeTests`, #346) |
| §17.13 and C5 | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (18.0 s, incremental), exit 0, no warning |
| §17.13 and C5 | `Scripts/build-app.sh all` | both bundles built; Help Books 55 and 3 topics |
| QA Q1 | `swift test` | 2071 tests in 266 suites passed, 123 s, 1 known issue (`RAWDecodeTests`, #346) |
| QA Q1 | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (27.9 s), exit 0; only the two test warnings from before |
| QA Q1 | `Scripts/build-app.sh all` | both bundles built; `vtool -show-build`: minos 15.0, sdk 27.2 |
| CI fix (Swift 6.2.4 test) | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, exit 0; no warning in `VideoLookTests.swift` (recompiled) |
| CI fix | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift test --scratch-path .build-xcode26.3` (first full 6.2.4 run on this branch) | 2071 tests in 266 suites passed, 132 s, 1 known issue (`RAWDecodeTests`, #346); no other failure |
| CI fix | `swift test` (Swift 6.4.2) | 2071 tests in 266 suites passed, 128 s, 1 known issue (#346) |
| CI fix | `swift test --filter VideoLookTests`, 3 runs with 6.2.4 and 1 with 6.4.2 | 23 tests passed each time |

No linter is configured in the repository.

**The merge's conflicts were resolved by hand** (`Sources/PhotoCore/Export/VideoExporter.swift`,
the type's doc comment; `Sources/PhotoCore/Video/VideoFrames.swift`,
`poster`), so the second code review pass covers the resolution:
`git show --remerge-diff 95b9f7f`. `poster` takes the look's composition
when given one, else the export's composition for an HDR clip, else none.
Pipeline version: 15 exactly once, from develop (#373); this branch had no
bump of its own, and `292bac4` changes no look-less picture.

## Review findings

From `code-review.md` and `design-review.md` (both 2026-12-09), with the
owner's rulings relayed by the main session.

| Finding | Fix | Commit | Check |
|---|---|---|---|
| C1 (Blocker) video suites fail ~1 in 10 side by side | `.videoWork` gate on every video suite (see Determinism) | `a0897e8` | `VideoWorkTests`; the runs under Determinism |
| C2, design I1, N8: Show Original stuck on in trim mode; dead in review | Trim mode ends Show Original (`VideoEditState.trimmingBegins`, from the loupe's `beginTrimming`); `canShowOriginal` no longer built on `canEdit`, so it works in review (owner's ruling), still dimmed while trimming | `bf899f8` | `VideoLoupeLookTests.startingTrimModeEndsShowOriginal`; s6 |
| C3: first frames of a clip with a look played without it | No player item while the stack of a clip the catalog says has a look is read (`VideoEditState.playsNow`); a clip without one plays at once, as before | `bf899f8` | `VideoLoupeLookTests.aClipWithALookWaitsForItsRead`; s6 (no item, `shown -`, right after opening) |
| C4: "Videos skipped" said before anything was written | Said in `then`, after the write; at once only when nothing is written at all | `bf899f8` | code reading (the measuring Stop path has no scripted command) |
| I2 blank preset tiles for a video | List view while a video is focused, stored choice kept; switch dimmed, help "Presets are listed by name for videos." | `995a625` | s7 (`print presetsbar`, `preset view print`: stored stays Thumbnails, photo shows tiles again) |
| I3 toolbar Original dead for a video | Acts on the loupe's video; enabled by `canShowOriginal` | `995a625` | manual (a scripted launch can't read a SwiftUI toolbar toggle's state) |
| I4 context menus | Apply Preset by `canApplyPreset`; the video loupe's menu adds Show Original / Show Adjustments and Remove Look when they can act | `995a625` | s6 (`contextmenu video`) |
| I5 VoiceOver actions | Show Original / Show Adjustments and Remove Look in the video loupe's actions when they can act | `995a625` | s6 (`video print` actions) |
| I6 Look heading reset | `SectionHeader` reset "Remove Look" and the arrow button, as Trim's | `995a625` | s6 (`buttons`); `HeadingResetTests` counts six resets |
| N1 | Divider before Adjust ▸ Video ▸ Remove Look | `995a625` | s7 (`menuitems`: "after a separator") |
| N2 | Badge reads `VideoText.originalValue` | `995a625` | build |
| N3 | VoiceOver value "showing original" | `995a625` | s6 |
| N4 | Show Adjustments' help: "Show the video with its look again (\)" | `995a625` | s6 |
| N5 | Not changed: measured, the row is Remove Look 94 pt + 10 + Show Adjustments 117 pt = 221 pt in the 256 pt narrowest column | n/a | s6 (`buttons`) |
| N6 | Save…'s help for a video: "Videos can't be saved as presets." | `995a625` | s7 |
| N7 | A video's preset rows: tooltip lists only what a video takes ("No settings" when none); the row of the preset its look came from is marked, VoiceOver "Applied to this video" (every preset of that name, since names are unique only per collection) | `995a625` | s7 |
| N9 | No change asked | n/a | n/a |

## Owner's finding: the browser's double-click (2026-12-09)

**How it was found.** The owner, checking the bundled app: with a video in
the loupe, double-clicking Agfa Scala 200 (black and white) in the
look-up table browser applied it, but Apply then left Fuji Astia 100F
(colour) as the look.

**Steps (scripted, `lutwindow click|doubleclick <x> <y>`, added for this:
events posted into the sheet's window).** The two tables copied from the
owner's VSCO Film 04 folder into a scratch folder and imported into the
scratch library; MVI_00004 in the loupe; the browser on the VSCO
collection. Click Fuji Astia 100F, double-click Agfa Scala 200, click Apply.

| | Before the fix | After |
|---|---|---|
| After the double-click: look, highlighted tile | Agfa Scala 200, Fuji Astia 100F | Agfa Scala 200, Agfa Scala 200 |
| After Apply: look | **Fuji Astia 100F** | Agfa Scala 200 |
| Cancel (or Esc) after a double-click | the look stays as the double-click left it | the same |
| The same on a photo | (same code) | Agfa Scala 200 |

**Cause.** `LookTableBrowserSheet`'s tile applied its table on a double-tap
(`onTapGesture(count: 2)`) without choosing it, and a double-click does not
fire the single tap that sets the selection; Apply (and Return, its key)
applies the selection, which was still the tile clicked before, and the
selection outlives the sheet, so it can be one from an earlier visit. For
photos and videos alike. Closing the sheet with Cancel applies nothing
(checked above); the owner confirmed on a retest that the double-click was
the whole of it.

**The file is not the cause.** Agfa Scala 200.cube (a Lightroom export
plugin's table: `#` comments, `LUT_3D_SIZE 32`, `DOMAIN_MIN`/`DOMAIN_MAX`,
equal channels) imports and renders grey: the browser's preview of it on
the video is grey, `aLightroomExportedTableReadsAsWritten` checks a table
of the same layout, and `LUT_SAMPLE_MONO=<the owner's file> swift test
--filter LookTableBrowserTests` passed (`aRealBlackAndWhiteTableRendersGrey`,
opt-in, listed in `.claude/rules/testing.md`).

**Fix.** `LookTableBrowserChoice` (PhotoCore): a click chooses a table, a
double-click chooses it and gives it to apply, Apply applies the last
choice. `LookTableLibraryModel` keeps one (`click`, `doubleClick(_:to:)`,
`applyChoice(to:)`) and the sheet's tile and Apply button call them.
`LookTableBrowserTests.applyAppliesTheTableDoubleClickedLast` is the
owner's steps; the scripted run above failed before the fix and passes
after it.

**Follow-ups to the fix.**
- *Design §17.13 (the designer's ruling on the question raised here):*
  closing the sheet by any route (Apply, Cancel, Escape) clears the picked
  table, for photos and videos, so each opening starts with Apply dimmed;
  the Import and Manage pages are part of the same opening and keep it, and
  the collection pop-up and expanded panes are kept.
  `LookTableBrowserChoice.reset()`, called from the sheet's `onDisappear`
  (`LookTableLibraryModel.sheetClosed()`, next to clearing the page).
  Test: `closingTheSheetLeavesNothingChosen`.
- *Code review C5:* the choice was a copy of the table as clicked, never
  refreshed, so after a color space change in Manage, a rename or the
  collection's deletion, Apply used stale data. On every reload the choice
  is looked up again by its row (a built-in table by its identifier): the
  table as listed now, or nothing when it is gone
  (`LookTableBrowserChoice.refresh(from:)`). Tests:
  `aReloadRefreshesTheChoiceOrDropsIt`, `aBuiltInChoiceSurvivesAReload`.
- The three new tests fail with `reset` and `refresh` made empty (checked:
  7 issues), so they test the behavior, not only the type.
- Scripted (`lutwindow select`, `manage`, the new `colorspace <space>`,
  `back`, `print` with Apply's enabled state, and clicks on Cancel and
  Apply): a video's browser keeps the pick through Manage and shows the new
  color space (proPhoto) after Back; after Cancel, after Apply and (on a
  photo) after the sheet is closed, reopening shows nothing picked and Apply
  dimmed. Escape is the Cancel button's key (`.cancelAction`), the same
  dismissal; a scripted key goes to the library window, not the sheet, so
  it was not driven. Posted single clicks on a tile were lost in these runs
  while the person was using the Mac (SwiftUI resolves a single tap after
  the double-click interval; the double-click and the buttons worked), so
  the pick was made with `lutwindow select`, which calls the same model
  method as the tile.
- The guide's Video looks topic says a click and Apply, or a double-click,
  picks a table, and that each opening starts with none picked.

## QA finding Q1: skipped parts named for a video the preset never reached (2026-12-09)

**Finding (`qa.md` Q1, the owner chose to fix it here).** A video whose stack
holds an operation a later build wrote, in the loupe; Apply Preset Mix
(Exposure, a table, Sharpening, Grain). Activity said "1 video was left
unchanged: its edits can't be changed in this version." and also "Videos
skipped: Sharpening, Grain.", which reads as though the video took the rest.

**Cause.** `applyingAdjustmentPreset` said the note in the write's `then`
whatever the write changed; the write leaves such a video out, so the note
described a look nobody got. The same held in the grid (one route).

**Fix.** The rule is `VideoLook.Note.isSaid(videos:written:unchangeable:)`
(PhotoCore): what videos skipped is said only when the write changed one of
the preset's videos; that a preset has nothing for video (R9, code review
C4: said at once, with no write, for a videos-only selection) only when one
of the videos could have been changed. `CatalogItem.videoEditsAreUnreadable`
(set with the item's other video edits) tells which can't. When no write
takes the videos (a preset with nothing for video), the ones whose edits
can't be changed are counted with the same Activity line a write leaving
them out gives, so a preset on only such videos is not silent. The Look
section's note and the VoiceOver announcement follow the Activity line.
Tests: `VideoLoupeLookTests.aNoteIsSaidOnlyForVideosThePresetCouldChange`
(fails with the rule made "always say it", as the old code did: 3 issues),
`VideoLookTests.theItemKnowsItsEditsCannotBeChanged`. Guide: the Presets
bullet of "Video looks" says such a video is only counted.

**Scripted (bundle copy `me.sesser.gus.debugtest369q1`, a copy of QA's
scratch library per run, its preferences deleted before each).** MVI_00005
(version 6) is QA's unreadable video; its stored stack hashed `465fa5f7…`
before and after every run.

| Run | Route and selection | Preset | Activity | Written |
|---|---|---|---|---|
| A | loupe, MVI_00005 (the owner's case) | Mix | "1 video was left unchanged: …" only | nothing |
| B | grid, MVI_00005 | Mix | the same | nothing |
| C | grid, IMG_00002 and MVI_00005 | Mix | the same | the photo |
| D | grid, MVI_00004 and MVI_00005 | Mix | "1 video was left unchanged: …", "Videos skipped: Sharpening, Grain." | MVI_00004 |
| E | grid, MVI_00003 | GrainOnly | "“GrainOnly” has nothing that applies to video." (R9 kept), no undo step | nothing |
| F | grid, MVI_00005 | GrainOnly | "1 video was left unchanged: …", no undo step | nothing |
| G | loupe, MVI_00003 | Mix | "Videos skipped: Sharpening, Grain.", in the Look section and announced too | MVI_00003 |
| H | grid, IMG_00002 and MVI_00005 | GrainOnly | "1 video was left unchanged: …" | the photo |
| I | grid, MVI_00004 and MVI_00005 | GrainOnly | "1 video was left unchanged: …", "“GrainOnly” has nothing that applies to video.", no undo step | nothing |
| J | loupe, MVI_00005 | GrainOnly | "1 video was left unchanged: …", no undo step | nothing |

Before the fix (A observed by QA, run F; the rest read from the old code):
A, B and C also said "Videos skipped: Sharpening, Grain."; F, H and J said
"“GrainOnly” has nothing that applies to video." for a video that couldn't
take anything, and F, I and J did not say it was left unchanged. D, E and G
are unchanged by the fix.

## CI failure: a preset test under Swift 6.2.4 (2026-12-09)

**Failure.** CI (macOS 26, Xcode 26.3, Swift 6.2.4; run 48457962082) on the
pull request: `VideoLookTests.aPresetReachesPhotosAndVideosAsOneChange`,
`photo.exposure.ev == 1 && photo.sharpen.amount == 40 → false`. Here it
failed every time with Xcode 26.3's compiler and passed with the default
one (Swift 6.4.2).

**Which value was wrong.** The photo's stored stack after the write was
one Tone Curve operation (`rgb` 0, 0.2, 1, 1): the "Old" preset's values,
not "New"'s Exposure +1 and Sharpening 40. The preset called "New" carried
Old's adjustments, so the videos took Old's look too. The video checks
passed only because they compare each stack with the same, equally wrong,
`look`. `applied(onto:)`, `BatchEdit.stackChange` and
`changeEditStacks` did what they were given: the same steps run outside the
test's closure gave the right stack under 6.2.4.

**Cause: a Swift compiler bug, not product code.** The test built the Old
preset inside `#require(…)` (`#require(VideoLook.from(Self.preset("Old") { … }).look)`),
in the body of a closure (`withTemporaryDirectory`), and then built New with
a closure of the same type (`(inout Adjustments) -> Void`). A closure written
in a macro's argument is numbered in the macro's expansion, and that
numbering overlaps the enclosing closure's own. Under 6.2.4 both closures were
named `closure #2 (inout Adjustments) -> () in closure #1 …`: one mangled
name, so one function was emitted and both call sites ran Old's body. The
object file has a single symbol for the two; the SIL has two `function_ref`s to
it. Swift 6.4.2 numbered the same two #2 and #3 (its `#require` expansion's
own closures are numbered differently: #4 and #6 against 6.2.4's #3 and #5),
so it passed by luck. A probe collides the same way under both compilers:

```swift
static func make(_ change: (inout Int) -> Void) -> Int? { var v = 0; change(&v); return v }
@Test func probe() throws {
    try zzRun {
        let first = try #require(Self.make { $0 = 1 })
        let second = Self.make { $0 = 2 }
    }
}
```

`second` is 1 (`zzRun` is any function running a closure; `#expect` instead
of `#require` does the same). No collision in the test function's own body,
with the plain closure first, or with both closures in macros. When the two
closures differ in what they capture (`{ $0 = x }`), the SIL verifier catches
it and the compiler crashes ("function type mismatch"); with the same type
nothing is reported. I found no upstream report.

**Can shipping code misbehave?** Not from this bug, under either compiler.
Checked mechanically, not only by reading: raw SIL (`-emit-silgen`, whole
module) of every Swift module of the package, under 6.2.4 and 6.4.2, with
every `function_ref` to an explicit closure counted; a closure referenced
twice from the same function is the collision (default argument generators,
called at each call site by design, are left out). Results below. The release workflow builds with Xcode 26.3, so the 6.2.4 result is the
one that matters for shipped builds; the name is decided before any
optimization, so the debug check covers release builds. Product code also has
no freestanding macro that takes an argument (`#isolation` takes none), which
is what this needs.

| Toolchain | Modules | Closures named twice |
|---|---|---|
| 6.2.4, before the fix | `PhotoCoreTests` | 1, this test's (and the probe's, removed) |
| 6.2.4, after | the 11 package modules (`PhotoCore`, `PhotoFixtures`, `PhotoUI`, `PhotoApp`, `PhotoImporter`, `PhotoCLI`, `PhotoBench`, `HelpBook`, `HelpBookCompiler`, `AppIconCompiler`, `StringCatalogCompiler`) and `PhotoCoreTests` | 0 |
| 6.4.2, after | the same 12 | 0 |

Under 6.4.2 a first, looser count (any two references) also listed the
`@State` initial values of `PhotoUI` and `PhotoApp` views: 6.4.2 emits a
stored property's initial value into each initializer, so one closure is
referenced from two initializers. The rule above (two references from one
function) leaves those out and still finds the test's collision.

**Fix** (test only). Old's preset is built in its own statement, outside
`#require`, with a comment saying why; and the test now checks
`look.adjustments != old.adjustments`, so if the two presets' values were
ever the same again it fails at that line instead of passing its video
checks vacuously. (The first version compared `look != old`, which also
compares the looks' names, "New" and "Old", and so passed on the colliding
build too: code review C6.)

**Fails without the fix**: 31 of 31 runs with Xcode 26.3 (the main
session's count); it is a compile-time naming, not timing, so any run of the
unfixed build shows it.

## Design questions

None open. The designer's rulings (design-review.md, to go into design.md as
§17.12) accepted questions 1 to 5 asked at stage 4, with the changes built
above (I1, I6, N3, N4).

1. ~~Should the browser's choice end with the sheet?~~ Ruled in design
   §17.13: it clears at every close; built (see the owner's finding).

## Requirements issues

1. ~~AC7 and HDR clips~~: resolved by #373 and `292bac4`; AC7 holds for HDR
   clips as written, no revision needed.
2. ~~Offline videos and presets~~: ruled by the owner (PRD revision
   2026-12-08, R11, AC13): a preset on a selection reaches offline videos
   too, as the catalog write reaches offline photos; no offline exception.
   Built that way (`BatchEdit.select(_:videos: .include)` keeps offline
   videos).

## Proposed issues

None open. The bug proposed here earlier (HDR exports start with one brighter
frame) was filed as #373 and is fixed on develop.

## Not filed

- `GPUDemosaicDecodeTests.fallbackOnFailure` (develop's, #259) failed once in
  six full runs here: its fallback line was not in the unified log within
  60 s, during an unusually slow (174 s) run. It reads `OSLogStore`, which
  can lag under load; nothing in this branch touches decoding or logging.
  Once in six is under the bar; worth watching on CI.

- A preset with something for video on a selection of only videos whose
  edits can't be changed leaves an undo step ("Apply Preset Mix", runs A and
  B of Q1) that changes nothing: the write runs and finds nothing it may
  change. Undoing it is harmless; seen by QA too, not a finding there.

- Grid Remove Look on a selection with offline videos removes their looks
  too (the catalog write, as for presets under the owner's ruling).
- The browser's previews of a video are drawn on a 720 px poster frame
  without the look; a table's preview on the playing frame was not asked for.

- Dehaze takes its airlight from each frame, so a bright object entering
  the frame can shift a dehazed look slightly from frame to frame. It is the
  photo pipeline's math per frame (R7); a fixed airlight for a whole clip
  would be a later refinement if it shows in practice.
- The closure-naming bug behind the CI failure is the compiler's (both 6.2.4
  and 6.4.2 show it with the probe). A report to the Swift project with
  the probe above would be the owner's call; nothing here depends on it.
  Tests write about 220 closures inside `#expect`/`#require` within a
  closure; none collides today (the SIL count above), but a new one could.
  Writing such closures outside the macro avoids it; a CI check (the SIL
  count) would cost a whole-module SIL emission per run, more than it is
  worth for a bug seen once.
- A poster of a clip with a look renders the look on the full-size frame
  before making it smaller (one 4K look render per 4K thumbnail, then
  cached). That is the price of the small poster matching the large one;
  its time was not measured.

## README

Nothing: no new requirement, build command or folder.

## Summary for the issue

Model: claude-opus-5-5 · tier: hard
Built the app layer of video looks: the Adjust tab's Look section (name, HDR and skipped-parts captions, Choose Look-Up Table…, Remove Look, Show Original), presets on videos (in the loupe and on a mixed grid selection as one undo step, skipped parts in Activity, the section and VoiceOver), the look-up table browser for videos, Adjust ▸ Video ▸ Remove Look, View ▸ Show Original and `\` for videos, and the loupe playing the export's own composition on its player item (trimmed range, HDR compositor, live changes in place).
Grid tooltip and VoiceOver say "Look applied" / "Trimmed, look applied" (§17.11). User guide: new "Video looks" topic.
Review fixes: the video suites now take turns through one test gate (C1: 70 of 70 clean runs, where 3 in 30 failed); Show Original ends at Trim… and works in review; a clip with a look plays nothing before its look is read; the design review's I2–I6 and nits (list view for videos, toolbar item, context menus, VoiceOver actions, Look heading reset).
Tests: 2062 passed in each of 3 full runs (1 known issue, #346); CI toolchain build clean; both bundles build. Scripted checks s1–s7 passed.
Manual checks: 4K playback with a heavy look, live look changes while playing, Look section layout, HDR dimming on an HDR display, `\` and ⌘T, the toolbar Original item, the context menus.
Details: docs/features/video-looks/status.md
