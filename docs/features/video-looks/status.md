Issue: #369 · Complexity: Hard

# Video looks: status

Owner: swift-macos-engineer. Branch `feature/video-looks`.
Spec: the PRD (issue #100 body; this slice's requirements R7 to R11, R15, and
R13 and R14 for looks; criteria AC6, AC7, AC13 for presets on a selection,
AC14, AC15) and
[`../video-editing-export/design.md`](../video-editing-export/design.md) §1, §2,
§10, §13, §14, §16 and §17. Slice 1 (`video-trim-export`, #368) is merged.

**State: Blocked** (2026-12-08): on a spike for HDR sources (see "HDR to SDR
is not one conversion"). The look itself renders identically in the loupe and
the export; AVFoundation's HDR to SDR conversion before it does not. The
PhotoCore foundation is built and tested (see "What is built"); the app layer
(inspector, menus, loupe, LUT browser, Show Original, user guide, strings) is
not started.

## Spike question

The PRD asked whether a spike was needed on (a) how one look renders
identically in the loupe's playback and in export, leaving ffmpeg (#371)
open, and (b) what playback speed is reachable at 4K. Both were first judged
settled with a throwaway probe (a temporary test file run against the real
`PhotoCore`, then deleted; nothing committed), on an M4 Pro, macOS 27.2.1.
(b) stands. (a) stands for SDR sources and for the look itself, but not for
HDR sources: see "HDR to SDR is not one conversion", found while writing the
AC7 test.

**Approach.** A look is rendered by one function, `AdjustmentRenderer.render`
(the photo pipeline) over each frame, inside an `AVVideoComposition` built
with `videoComposition(with:applyingCIFiltersWithHandler:)` and finished with
the app's own Core Image context (extended linear Rec. 2020, half float, the
photo working space). The same composition object is set on the loupe's
`AVPlayerItem`, on the export's `AVAssetReaderVideoCompositionOutput`, and on
an `AVAssetImageGenerator` where a single frame is needed. Its color
properties are Rec. 709, so AVFoundation converts an HDR source to SDR before
the look sees it (the conversion slice 1's export already uses).

**(a) Identical rendering.**

| Probe | Result |
|---|---|
| HLG source, CI composition with 709 properties: the largest value of `sourceImage` (linear Rec. 2020) | 0.993: already SDR, tagged `kCGColorSpaceCoreMedia709` |
| HLG source: identity CI composition against slice 1's export composition, same frame | max difference 1/255, mean 0.16: the look starts from exactly the picture a look-less export has |
| SDR source, heavy look: frame from `AVAssetImageGenerator` against the same frame from `AVAssetReader`, same composition | max difference 1/255, mean 0.02 (8-bit rounding) |
| Rotated source (90°): CI composition | render size 240x320, frame upright |

So for an SDR source, playback, export and a single frame agree to 8-bit
rounding by construction: one composition, one render function, one context.
(The HLG rows above compared two single-frame reads; a sequential read
differs, below.) ffmpeg
(slice 4) stays open: it can be fed frames read through this same
composition (`AVAssetReader` gives the looked, SDR frames as pixel buffers),
so ffmpeg only encodes and never renders a look. No look math needs a second
implementation.

**(b) Speed at 4K.** 3840x2160, 30 fps H.264, 90 frames read through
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

Every color and tone part plays 4K far above real time. Dehaze and
Shadows/Highlights each measure the frame (a reduced copy and an
edge-preserving upsample) and together bring a look with everything to about
30 fps: real time at 24 and 30 fps on this Mac, with frames dropped on slower
Macs or 60 fps clips. Design §10.4 allows that ("Playback may drop frames at
4K but never drops the look; a paused frame is full quality"): AVPlayer drops
late frames, never the look. No spike is needed.

One property of per-frame rendering to keep in mind: Dehaze takes its
airlight from each frame's brightest dark-channel value, so a bright object
entering the frame can shift the dehaze slightly from frame to frame. It is
the photo pipeline's math applied per frame (R7: a look looks as on a photo);
see Not filed.

## Build and tests

| When | Command | Result |
|---|---|---|
| Baseline, before any change | `swift build --build-tests` | clean (already built at `01bcd39`) |

Later results are under "Build and test results" below.

## HDR to SDR is not one conversion

Found writing AC7's HDR test (`anHDRClipWithALookExportsAsTheLoupeShowsIt`),
then probed with throwaway tests (deleted) on synthetic HLG and on three of
the owner's real iPhone HDR clips (the QA copies in
`~/gus-video-qa/shoot/iphone`, read only).

AVFoundation converts an HDR source to Rec. 709 SDR (the composition's color
properties, slice 1's export and this slice's look composition alike) one way
for a frame decoded alone, and another way for every frame after the first of
a sequential read. Same composition, same frame, same source image values
going in:

| Read | Value of one HLG ramp pixel as the look sees it (linear) |
|---|---|
| `AVAssetImageGenerator` (paused loupe, posters), any time | 0.258 |
| `AVAssetReader`, first frame of the read | 0.258 |
| `AVAssetReader`, every later frame (the export) | 0.154 |

`AVPlayer` (read through `AVPlayerItemVideoOutput` after a seek) gives the
generator's values. Real iPhone clips, the plain slice 1 export composition,
frames compared at 64x36 (mean and largest difference per channel, 8-bit):

| Clip | Frame 0: sequential vs single | Frames 1, 2, 30, 60: sequential vs single |
|---|---|---|
| IMG_0629 | 0.4, max 2 | 27 to 28 darker on average, max 58 to 62 |
| IMG_0631 | 0.4, max 1 | 27 darker on average, max 47 to 49 |
| IMG_0634 | 0.4, max 2 | 24 darker on average, max 41 to 42 |

What it means:

1. **On `develop` today (slice 1):** every HDR export writes its first frame
   about 25 levels brighter than the rest: a one-frame flash at the start of
   every iPhone HDR export, and the rest of the clip in the darker
   conversion. Which of the two is "right" beside QuickTime Player is AC11's
   open person check. Probed: synthetic HLG export, frame 0 against frames at
   0.1, 0.2, 0.45 s, with and without a trim: [8, 48, 82, 116, 145, 174, 202,
   229] then [0, 42, 73, 97, 117, 140, 171, 208] (green, across the ramp).
   Proposed below as a Bug.
2. **This slice:** AC7 ("for any clip with a look, a frame of the export
   matches the same moment in the loupe") can't hold for HDR clips while
   AVFoundation does the conversion: the paused loupe and the poster show the
   brighter conversion, the export the darker one. The difference is
   AVFoundation's, before the look, and the same with no look. iPhone HDR is
   the PRD's primary footage, so this is the main case of the slice, not an
   edge.
3. **Slice 4 (ffmpeg):** ffmpeg fed from the same reader gets the reader's
   frames, so R22 (both encoders alike) holds either way; R23 and AC11 carry
   the same question.

The fix is to own the conversion: read HDR frames unconverted and tone-map
them to SDR in Core Image deterministically (for example `CIToneMapHeadroom`
to a headroom of 1, macOS 15+), the same way for every frame, in the export
and in the loupe. For the export that is a reader track output and a pixel
buffer adaptor instead of the composition output. For the loupe it is not
known: a composition with the source's own (HLG) color properties hands the
look an HDR image, but its output is then tagged HLG and the system converts
it again for an SDR display; tagging the output Rec. 709 needs a custom
compositor and has to be checked against what `AVPlayer` actually shows. That
uncertainty, and that it changes slice 1's shipped export output, is why this
needs a spike rather than a decision inside this slice.

### Proposed spike

- **Question.** How does the app convert HDR video to SDR so that the same
  frame comes out the same in the paused loupe, playback, posters and
  export, with no first-frame jump, and which conversion looks right beside
  QuickTime Player for iPhone HDR (including Dolby Vision)?
- **To try.** (1) Reader track output of the decoded HDR frames, tone-mapped
  in Core Image, written through a pixel buffer adaptor: deterministic per
  frame, check speed at 4K and against QuickTime. (2) For the loupe, a
  custom compositor or a CI composition with the source's color properties
  whose output is SDR and tagged Rec. 709, measured through
  `AVPlayerItemVideoOutput` and, for the screen, a person. (3) Whether any
  AVFoundation setting turns the sequential adaptation off (none found yet).
- **Time box.** 40 tool calls, then a checkpoint.
- **Proposed complexity of the fix:** Hard (export output, off-main work).

### Options for the owner

1. **Spike first** (recommended): slice 2 waits; the PhotoCore foundation on
   this branch stays as is (it is independent of the answer except for the
   conversion step in `VideoLookRenderer.composition`).
2. **Go on with slice 2 now, AC7 narrowed to SDR clips:** looks on HDR clips
   use AVFoundation's conversion as slice 1 does, with the paused frame and
   poster brighter than the export (about 25 levels on the owner's clips),
   and the first-frame bug filed separately. Needs a PRD revision of AC7.
3. **Go on with slice 2 and fix the conversion in it:** the spike's work
   inside this slice; it changes slice 1's export output, so it widens this
   slice's scope and review.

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
- `VideoLookRenderer`: the one composition (Rec. 709, the photo working
  space, the source track's frame timing) used for export, posters and,
  later, the loupe; `VideoExporter(lookTables:)` uses it for a video with a
  look; `ExportJob` passes the library's table store.
- Posters (`PreviewService.videoPoster`) render through the same
  composition when the video has a look (R14), and are encoded with no
  second pass of the stack.
- `Catalog.changeEditStacks(ofVersions:historyLabel:stacks:)`,
  `BatchEdit.select(_:videos: .include)` and `BatchEdit.stackChange`: a preset
  on a mixed selection as one write, so one undo step (R11).
- `CatalogItem.videoHasLook`; `VideoEditState` follows the look.

## Acceptance criteria (state so far)

| Criterion | Check | State |
|---|---|---|
| AC6 (R8, R9) | `VideoLookTests.aPresetGivesOnlyItsColorAndToneParts`, `aPresetWithNothingForVideoGivesNoLook`, `everyPartIsAppliedOrNamed`, `whiteBalanceIsTheRelativeKind`, `groupsThePresetDoesNotSetAreLeftOut` | Model tested; Activity row and Look section caption not built |
| AC7 (R7, R13, R22) | `VideoLookRenderingTests.theExportMatchesTheLoupe` (SDR, within 3 levels, measured 1), `theOriginalOfAnHDRClipIsItsSDRExport`, `aLookKeepsFrameTimesAndOrientation`; `anHDRClipWithALookExportsAsTheLoupeShowsIt` is a known issue (above) | SDR passes; HDR blocked |
| AC13 (R11) | `VideoLookTests.aPresetReachesPhotosAndVideosAsOneChange` (two videos and a photo, one write, one undo write restores all three), `videosAreKeptApartOnlyWhenTheCommandTakesThem` | Model tested; the app command not built |
| AC14 (R14) | `VideoLookRenderingTests.thePosterShowsTheLook`, `VideoLookTests.theItemKnowsItsLook` | Poster and item tested; badge words not built |
| AC15 (R10) | `VideoLookTests.aLookReplacesTheWholeLook` | Tested |

`VideoEditStateTests.aStackThisBuildCanNotReadTurnsEditingOff` used
`videoLook` as an operation a later build writes; this build now knows that
kind, so the test uses `videoAudio` (slice 3's) instead. Same intent.

## Build and test results

| When | Command | Result |
|---|---|---|
| Foundation | `swift build --build-tests` | clean; only the two test warnings from before (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) |
| Foundation | `swift test` | 2035 tests in 261 suites passed with 2 known issues (the one from before, `RAWDecodeTests` #346, and the HDR one above), 127 s |
| Foundation | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, exit 0; only the test warnings from before |

Xcode 26.3 is installed as `/Applications/Xcode_26.3.app`. No linter is
configured in the repository.

## Design questions

None blocking yet; the app layer is not started. Two wordings the design
leaves to "and so on" will need a ruling when it is: the Auto white balance
skip ("White Balance (Auto)" is the proposal, beside the design's "White
Balance (Kelvin)"), and the grid tooltip and VoiceOver word for a video with a
look (§6 names only "Trimmed").

## Requirements issues

1. **AC7 and HDR clips** (above): needs the spike's answer, or a revision
   narrowing AC7 to SDR clips (option 2).
2. **Offline videos and presets.** The PRD's assumption says "A video whose
   original is offline cannot be edited", but a preset applies to an offline
   photo (it reads no master). Should a preset on a selection reach an offline
   video (the look needs no master; its poster updates when it is back), or
   skip it with a message? Recommendation: reach it, as for photos.

## Proposed issues

- **Bug: HDR video exports start with one brighter frame.** Type `Bug`.
  Body: AVFoundation converts HDR to SDR one way for the first frame of a
  sequential read and about 25 levels darker (8-bit, on average; up to about
  60) for every later frame, so every HDR export from slice 1 (#368) begins
  with a one-frame flash, and the paused loupe and posters show the brighter
  conversion while the export has the darker. Measured on synthetic HLG and
  three real iPhone clips (`docs/features/video-looks/status.md`, "HDR to SDR
  is not one conversion"). Reason: wrong export output on the PRD's primary
  footage; it already affects `develop`.

## Not filed

- Dehaze takes its airlight from each frame, so a bright object entering
  the frame can shift a dehazed look slightly from frame to frame. It is the
  photo pipeline's math per frame (R7); a fixed airlight for a whole clip
  would be a later refinement if it shows in practice.

## README

Nothing: no new requirement, build command or folder.
