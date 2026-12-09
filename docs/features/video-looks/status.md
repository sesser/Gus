Issue: #369 · Complexity: Hard

# Video looks: status

Owner: swift-macos-engineer. Branch `feature/video-looks`.
Spec: the PRD (issue #100 body; this slice's requirements R7 to R11, R15, and
R13 and R14 for looks; criteria AC6, AC7, AC13 for presets on a selection,
AC14, AC15) and
[`../video-editing-export/design.md`](../video-editing-export/design.md) §1, §2,
§10, §13, §14, §16 and §17. Slice 1 (`video-trim-export`, #368) is merged.

**State: In progress** (2026-12-09). No longer blocked on HDR: #373 (PR #377,
merged into this branch at `95b9f7f`) gave the app its own HDR to SDR
conversion, `VideoFrameCompositor`, and a look on an HDR clip now renders
inside it (`292bac4`). The PhotoCore foundation is built and tested, AC7
included for HDR clips (see "What is built"). What remains is the whole app
layer, not started: the inspector's Look section (name, Choose Look-Up
Table…, Remove Look, Show Original / Show Adjustments, the HDR caption, the
skipped-parts caption), Adjust ▸ Apply Preset for videos and Adjust ▸ Video ▸
Remove Look, the loupe's playback and paused frame through the look
composition (R13, including a trimmed clip's `AVMutableComposition`), the
look-up table browser with a video in the loupe, View ▸ Show Original for
videos, the Activity row for skipped parts, the grid badge words, strings,
VoiceOver, and `docs/USER_GUIDE.md`.

## App layer: stages

| Stage | What | State |
|---|---|---|
| 1 | PhotoCore for the UI: `VideoLook.Note` (what a preset left out), `VideoLook.removing(from:)`, `VideoLoupePicture` (source, look, original) and `VideoLookRenderer.composition(for:picture:)`, `VideoLoupeAsset` (the trimmed range the loupe plays, moved from the app), `VideoEditState` Show Original, HDR and the note, `CatalogItem.videoEditParts` (§17.11) | Done, tested (`VideoLoupeLookTests`) |
| 2 | Inspector Look section, Presets section for videos, look-up table browser for videos | Not started |
| 3 | Loupe playback through the look composition, live look changes, Show Original and `\` | Not started |
| 4 | Menus, Apply Preset on videos, Remove Look, grid words, strings, user guide | Not started |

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

## What is built (PhotoCore only, tested)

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

## Acceptance criteria (state so far)

| Criterion | Check | State |
|---|---|---|
| AC6 (R8, R9) | `VideoLookTests.aPresetGivesOnlyItsColorAndToneParts`, `aPresetWithNothingForVideoGivesNoLook`, `everyPartIsAppliedOrNamed`, `whiteBalanceIsTheRelativeKind`, `groupsThePresetDoesNotSetAreLeftOut` | Model tested; Activity row and Look section caption not built |
| AC7 (R7, R13, R22) | `VideoLookRenderingTests.theExportMatchesTheLoupe` (SDR, within 3 levels, measured 1), `anHDRClipWithALookExportsAsTheLoupeShowsIt` (HDR, frame 0 and 0.5 s within 4 levels; 50 apart before `292bac4`), `theOriginalOfAnHDRClipIsItsSDRExport`, `aLookKeepsFrameTimesAndOrientation`, `aLookReachesTheFramesOfAnEmptyEdit` (SDR and HDR) | PhotoCore passes; the loupe's playback not built |
| AC13 (R11) | `VideoLookTests.aPresetReachesPhotosAndVideosAsOneChange` (two videos and a photo, one write, one undo write restores all three), `videosAreKeptApartOnlyWhenTheCommandTakesThem` | Model tested; the app command not built |
| AC14 (R14) | `VideoLookRenderingTests.thePosterShowsTheLook`, `aSmallPosterShowsTheLookOfTheFullOne` (SDR and HDR, long edges 96, 160, 256), `VideoLookTests.theItemKnowsItsLook` | Poster and item tested; badge words not built |
| AC15 (R10) | `VideoLookTests.aLookReplacesTheWholeLook` | Tested |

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

**Determinism.** Structural: each test writes its own clip in its own
temporary folder; every export, frame read and poster runs under `Deadline`
(frame reads through `HDRVideoTests.frames`, off the cooperative pool), and
the suite has `.timeLimit(.minutes(10))`; nothing compared depends on timing
or pool order. The references are the same renderer and context on the same
input. Runs: `swift test --filter "VideoLookRenderingTests|HDRVideoTests|VideoLookTests"`
20 of 20 passed idle and 10 of 10 with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`
(a cooperative pool of one thread). That bounds a flake rate near 1 in 10
(about 30 runs), not lower.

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

No linter is configured in the repository.

**The merge's conflicts were resolved by hand** (`Sources/PhotoCore/Export/VideoExporter.swift`,
the type's doc comment; `Sources/PhotoCore/Video/VideoFrames.swift`,
`poster`), so the second code review pass covers the resolution:
`git show --remerge-diff 95b9f7f`. `poster` takes the look's composition
when given one, else the export's composition for an HDR clip, else none.
Pipeline version: 15 exactly once, from develop (#373); this branch had no
bump of its own, and `292bac4` changes no look-less picture.

## Design questions

None blocking yet; the app layer is not started. Two wordings the design
leaves to "and so on" will need a ruling when it is: the Auto white balance
skip ("White Balance (Auto)" is the proposal, beside the design's "White
Balance (Kelvin)"), and the grid tooltip and VoiceOver word for a video with a
look (§6 names only "Trimmed").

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

- Dehaze takes its airlight from each frame, so a bright object entering
  the frame can shift a dehazed look slightly from frame to frame. It is the
  photo pipeline's math per frame (R7); a fixed airlight for a whole clip
  would be a later refinement if it shows in practice.
- A poster of a clip with a look renders the look on the full-size frame
  before making it smaller (one 4K look render per 4K thumbnail, then
  cached). That is the price of the small poster matching the large one;
  its time was not measured.

## README

Nothing: no new requirement, build command or folder.
