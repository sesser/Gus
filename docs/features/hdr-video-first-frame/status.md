Issue: #373 · Complexity: Hard

# HDR video exports start with one brighter frame: status

State: **Done** (2026-12-08, at `2f3aabb` plus this file)

Branch `bug/hdr-video-first-frame`, off `develop` at `01bcd39`. Owner:
swift-macos-engineer. Built from the spike `hdr-video-sdr` (#374,
`docs/features/hdr-video-sdr/spike.md` on branch `docs/spike-hdr-video-sdr`),
whose recommended conversion the owner kept after the by-eye check (later
frames match the original).

## Bug

**Steps to reproduce.** Export an HDR video (an iPhone clip, HLG with Dolby
Vision, or any HLG or PQ file) with File ▸ Export…, with or without a trim.
Step through the exported file from its first frame (QuickTime Player, right
arrow).

**Expected.** Every frame is converted to SDR the same way: a still scene
stays still, and the first frame looks like the second. The grid's poster and
the loupe's frame of an offline clip show the picture the export has.

**Actual.** The first frame of every HDR export, and of every trimmed one, is
brighter than all the frames after it: 25 to 29 levels of average luma on four
of the owner's iPhone clips (table below), a one-frame flash. Posters were a
third conversion again: AVFoundation's single-frame SDR (`AVAssetImageGenerator`
without a composition), mean 9 to 12 levels off the export, up to 134 at single
pixels.

**Root cause.** Slice 1 (#368) converts with an `AVVideoComposition` whose
color properties are Rec. 709, so AVFoundation converts HDR frames to SDR
before anything sees them. It converts the first frame of every read (a
sequential read, a read started at an in point) one way and every later frame
another way, and no setting turns that off (spike, sections 1 and 2). Posters
used no composition at all, so the generator's own SDR conversion.

**Fix.** HDR sources go through a custom compositor
(`Sources/PhotoCore/Video/VideoFrameCompositor.swift`) on a composition with
no color properties. The compositor says it supports HDR source frames, so
AVFoundation hands it every frame as decoded and converts nothing; it converts
HLG and PQ frames with one VideoToolbox pixel transfer per frame to Rec. 709
(half float), turns the frame upright, and writes BGRA tagged Rec. 709. That
transfer is the conversion slice 1 already gave every frame after the first
(within 2 levels). The export's reader and the poster's image generator take
the same composition (`VideoExporter.composition`), so every reading gives the
same pixels. SDR sources keep slice 1's composition and posters as before: their
output does not change.

**Tests that fail without the fix** (`Tests/PhotoCoreTests/HDRVideoTests.swift`,
suite "HDR video to SDR"). Run on the unfixed wiring (`VideoExporter.swift` and
`VideoFrames.swift` as on `develop`, the new compositor file present but unused)
on 2026-12-08: 4 of 5 tests failed with 16 issues.

| Test | Unfixed | Fixed |
|---|---|---|
| `anHDRExportOpensOnTheSamePictureItContinuesWith(pq:)`: export, frame 0 against 1, 2 and the last, whole and trimmed (mean < 1) | PQ: mean 30.9, max 84 (fails); HLG: mean 0.1 (passes, see below) | mean ≤ 0.2 for both |
| `everyReadingOfAnHDRClipIsTheExportsPicture(pq:)`: the export composition's sequential read, frame 0 against 1, 2, 19; a read from 0.6 s against frame 6; the poster against frame 10; a single frame at 1.75 s against frame 17 (max ≤ 2) | PQ: 30.8 mean, max 78 on every comparison; HLG poster mean 7.3, max 12 (fails) | max ≤ 2 |
| `onlyHDRSourcesTakeTheCompositor`: an HDR source's composition has the compositor and no color properties; an SDR one keeps slice 1's | fails | passes |
| `aRotatedHDRClipExportsUpright`: four marked points of a rotated HLG clip land where the track's transform puts them (a ramp and a black band, so a turn and a mirror are both caught) | passes (guards the new code's orientation) | passes |
| `eachFrameIsFinishedByItsInstruction`: the instruction's hook (for #369) darkens every frame | passes (does not touch the routing) | passes |

The synthetic HLG ramp does not show the export jump (mean 0.1 before and after;
it is a full-range ramp with no Dolby Vision data, and an ambient viewing
environment written on its frames changed nothing). The jump does show with
synthetic PQ, and on the real iPhone clips:

**Real clips** (the owner's QA copies in `~/gus-video-qa/shoot/iphone`, read
only; probe test not committed; exported with `VideoExporter`, H.264,
original size). Mean luma of frames 0, 1, 2, 3, 30, 60, drawn in sRGB:

| Clip | Shipped export (`~/gus-video-qa/out`) | This fix | Export time |
|---|---|---|---|
| IMG_0634, 1080p30, rotated | 122.3, 97.5, 97.5, 97.6, 98.1, 98.7 | 97.5, 97.6, 97.6, 97.6, 98.3, 98.7 | 1.2 s, 211 frames |
| IMG_0629, 1080p60 | 171.9, 143.3, 143.1, 143.4, 144.9, 145.3 | 143.0, 143.5, 143.4, 143.6, 145.3, 145.2 | 5.0 s, 1110 frames |
| IMG_0628, 4K24 | 158.4, 132.1, 131.9, 132.4, 132.2, 135.0 | 131.5, 131.9, 131.8, 132.0, 132.1, 134.7 | 9.0 s, 525 frames |
| IMG_0631, 1080p, rotated | 171.4, 143.0, 142.8, 143.1, 143.4, 143.5 | 142.7, 143.0, 142.9, 143.1, 143.6, 143.5 | 5.3 s, 1152 frames |

Frame 0 now matches the rest; later frames are within 0.4 of the shipped
picture; rotated clips come out upright. A ProRes 422 HQ HLG copy of IMG_0629
(10-bit 4:2:2, made with ffmpeg in the scratchpad) exports with the same
lumas as the HEVC original (142.8, 143.4, …) and no jump, so a format other
than iPhone HEVC reaches the compositor unconverted too.

## What changed

- `Sources/PhotoCore/Video/VideoFrameCompositor.swift` (new): the compositor,
  its instruction (`VideoFrameInstruction`: track, upright transform, an
  optional per-frame `finish`), `composition(for:track:finish:)`, `isHDR`,
  and the shared Core Image context (`video-frames`: Metal, extended linear
  Rec. 2020, half float, as `RenderEngine`).
- `Sources/PhotoCore/Export/VideoExporter.swift`: `composition(for:track:)`
  takes the compositor for an HDR track; the SDR branch and the zero render
  size guard are slice 1's, unchanged.
- `Sources/PhotoCore/Video/VideoFrames.swift`: `poster` sets the export's
  composition on its generator for an HDR clip; SDR as before. This covers
  the grid's thumbnails and the loupe's preview tier (`PreviewService.prepare`),
  the loupe's full-size frame of an offline clip (`fullResolutionImage`), and
  the import window's cells (`ImportCell`, not cached).
- `Sources/PhotoCore/Preview/PreviewCacheKey.swift`: pipeline version 15 (own
  commit), `Tests/PhotoCoreTests/AutoToneTests.swift` pins it.
- `Sources/PhotoFixtures/SyntheticVideo.swift`: `pq` (PQ instead of HLG) and
  `marked` (black top quarter) options for HDR clips; defaults leave every
  existing fixture as it was.
- `Tests/PhotoCoreTests/HDRVideoTests.swift` (new): the five tests above.

Commits: `8e7f95d` the fix and its tests, `e9e3775` the pipeline bump (own
commit, one-line reason), `2f3aabb` the hook test's bound derived from -1 EV.

Not changed: the loupe. It plays with no composition, so an HDR clip plays in
HDR as design §1 and §3 say (no look exists yet); nothing in the shipped loupe
converts HDR to SDR. `docs/USER_GUIDE.md`: what it says (HDR videos are
exported in SDR, play in HDR, the poster is the thumbnail) stays true.

### Implementation notes (the spike's list)

1. The composition's color properties are nil (set explicitly).
2. Output buffers are tagged Rec. 709 and drawn in the space CoreVideo makes
   from those tags (`kCGColorSpaceCoreMedia709`); posters come back in it.
3. Orientation: AVFoundation's instruction transform (from
   `videoComposition(withPropertiesOf:)`) with the top-left to bottom-left
   flips; checked by `aRotatedHDRClipExportsUpright` and the rotated real clips.
4. Converted into half float from a `CVPixelBufferPool` (made again when the
   frame size changes), not 8-bit.
5. Only HLG and PQ frames are converted; others go to Core Image as they are.
6. Per-composition state reaches the compositor through the instruction. The
   VideoToolbox session and pool sit behind an `OSAllocatedUnfairLock` with
   unchecked state (they are not `Sendable`; the lock is the only access).
   Both types are checked `Sendable` with no `@unchecked`.
7. Source pixel formats: the decoders' own (10- and 8-bit 4:2:0, 4:2:2 and
   4:4:4 10-bit, half float, BGRA), so no frame is converted before the
   compositor (a format outside the list would be converted by AVFoundation).
8. Every request is finished inside `startRequest`, so nothing is ever
   pending and `cancelAllPendingVideoCompositionRequests` has nothing to do.
   A failed transfer fails the request (the export then fails with
   AVFoundation's reason) rather than writing an unconverted frame.

### Cached posters: regenerated (pipeline version 15)

The CLAUDE.md rule: a change to how an existing stack renders bumps
`PreviewCacheKey.currentPipelineVersion`. Posters of HDR videos cached under
version 14 are the generator's own conversion, mean 9 to 12 levels off the
new posters on real clips (up to 134 at single pixels), so the grid would keep
showing the old picture beside an export that no longer matches it. A key
cannot say which videos are HDR (that takes reading the file), so this is a
plain bump, as for #219 and #346: every photo's preview is made again on
demand and version 14's folder is removed at launch. The picture digest
`PublishJob.pictureDigest` includes the version, but it is only recorded,
never compared, so publishing is not affected. No golden changes (they are
photos).

## How #369 plugs in

`feature/video-looks` (`bf824e3`) will merge this branch. Its changes and this
fix's touch the same three places:

- `VideoLookRenderer.composition(for:look:)`: replace its
  `videoComposition(with:applyingCIFiltersWithHandler:)` and Rec. 709 color
  properties by `VideoFrameCompositor.composition(for: asset, track: track,
  finish: …)`, with `finish` rendering the look:
  `{ renderer.render(look, to: $0, context: RenderContext()) }` (the compositor
  crops to the frame). For every source with a look, SDR included (the spike:
  an SDR frame through the compositor is within about a level of today's).
  Drop `VideoLookRenderer.context`: the compositor draws with
  `VideoFrameCompositor.context`, the same configuration.
- `VideoExporter.export`: keep `bf824e3`'s `if let look … else
  Self.composition(…)`; `Self.composition` now does the HDR routing, so a
  look-less HDR export is already right. No conflict expected there (this
  branch changed the type's doc comment, which `bf824e3` also edits: take
  both sentences).
- `VideoFrames.poster`: `bf824e3` adds `through looks:` and sets
  `generator.videoComposition` when given; this branch sets it for an HDR clip.
  Resolve as: the look composition when there is a look, else this branch's
  HDR composition, else none. A textual conflict here is certain (same lines).
- Tests: `anHDRClipWithALookExportsAsTheLoupeShowsIt` should lose its
  `withKnownIssue`; `theOriginalOfAnHDRClipIsItsSDRExport` compares with
  `VideoExporter.composition`, which for an HDR clip is now this compositor,
  so it is expected to hold as written once the look composition uses the
  compositor too (not run here; the spike's experiment deleted that function,
  this branch keeps it).
- The loupe (R13, with a look): the trimmed player item is an
  `AVMutableComposition`; build the video composition for that asset and its
  track ID (not measured, the spike's open point).
- `PreviewService.videoPoster` from `bf824e3` needs no change.

## Acceptance (the Bug section)

| Check | How | Result |
|---|---|---|
| An HDR export's first frame is converted as the rest | `anHDRExportOpensOnTheSamePictureItContinuesWith`, `everyReadingOfAnHDRClipIsTheExportsPicture`; real clips above | Pass |
| A trimmed HDR export too | both tests (trim from 0.3 s, read from 0.6 s) | Pass |
| Posters and single frames are the export's picture | `everyReadingOfAnHDRClipIsTheExportsPicture` | Pass |
| SDR output unchanged | `onlyHDRSourcesTakeTheCompositor`; slice 1's suites unchanged and passing | Pass |
| Rotated HDR clips upright | `aRotatedHDRClipExportsUpright`; IMG_0634 and IMG_0631 | Pass |
| PQ (HDR10) | the PQ cases of both tests | Pass |
| By eye: an HDR export in QuickTime Player opens with no flash | for a person (below) | Open |

**For a person.** Export one of the iPhone HDR clips from a scratch library
with the bundled app and step through its first frames in QuickTime Player:
no brighter first frame. Check a grid thumbnail of an HDR clip after the
first launch (it is made again; it should look like the export's frames).

## Determinism

Structural: the new tests share nothing (each writes its own clip in its own
temporary folder) and wait only on AVFoundation's completion; nothing they
compare depends on timing or pool order. The conversion is one VideoToolbox
transfer and one Core Image render of the same input; the unfixed numbers
above were identical in both runs of the unfixed wiring. Bounds: the export
check (mean < 1) is 5 times the largest fixed mean seen (0.2) and 22 to 31
times below the unfixed PQ mean; the uncompressed checks (max 2) are met with
means of 0.02 to 0.07.

Runs: `swift test --filter "HDRVideoTests|VideoExportTests|VideoTests|VideoTrimTests"`
45 times on this branch (20 idle, 25 with every core busy, from a build or 14
`yes` processes). No assertion in the new suite failed in any of them. Two
runs ended in a crash and one hung, all three inside slice 1's export of an
SDR clip with sound, not in the new code: see "Pre-existing: video export
crashes or hangs under load" below.

## Pre-existing: video export crashes or hangs under load

Found while repeating the suites. `Transcode.pump` (slice 1,
`VideoExporter.swift`, untouched by this fix) sometimes dies or blocks inside
AVFoundation's `-[AVAssetReaderOutput copyNextSampleBuffer]` when the Mac is
busy:

| Tree | Idle | Every core busy |
|---|---|---|
| `develop` `01bcd39`, `VideoExportTests|VideoTests|VideoTrimTests` | 20 of 20 clean | 3 of 20 crashed (SIGTRAP in `CFDictionaryGetValue` under `CMVideoFormatDescriptionMatchesImageBuffer`) |
| this branch, the same plus `HDRVideoTests` | 20 of 20 clean | 1 of 20 crashed (SIGSEGV in `FigVisualContextGetEarliestSequentialImageTime`); separately 1 hang in 5 runs during the Xcode 26.3 build: the video pump blocked in `copyNextSampleBuffer`, the stuck export `aTrimIsExactToTheFrame`'s `out.mp4` (SDR source with sound, slice 1's composition) |

Every stack is the video pump's `copyNextSampleBuffer` on an SDR source; the
compositor never appears. Cause not found (export reading is a risk area, so
not touched on this branch). Proposed as an issue in the report: a flaky test
(3 in 20 under load) and a crash or endless export a person can hit while the
Mac is busy. A SIGSEGV on CI would look like the known runner crash (#77) and
be retried once.

## Build and test

| When | Command | Result |
|---|---|---|
| Baseline, `01bcd39` | `swift build --build-tests` | clean, 53 s |
| Unfixed wiring, new tests | `swift test --filter HDRVideoTests` | 4 of 5 fail, 16 issues (table above) |
| `e9e3775` | `swift test` | 2020 tests in 260 suites passed, 128.8 s, 1 known issue (`RAWDecodeTests`, #346's `withKnownIssue`, not this branch) |
| `2f3aabb` | `swift test --filter "HDRVideoTests|VideoExportTests|VideoTests|VideoTrimTests"` | 32 tests pass; 45 repetitions, see Determinism |
| `2f3aabb` | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` (Swift 6.2.4; `Xcode_26.3.app` is a symlink to `Xcode-26.3.0.app`) | clean, exit 0, 78.7 s; no warning in a file this branch touches |

No new warnings from the default toolchain either (the two test warnings in
`SmartAlbumTests` and `VirtualCopiesTests` are in files this branch doesn't
touch).

## Questions

None open.

## README

Nothing: no change to requirements, build commands or repository layout.

## Not filed

- Synthetic HLG doesn't reproduce the first-frame jump; only PQ and real
  iPhone clips (with Dolby Vision data) do. A committed HLG fixture that shows
  it would need real-clip metadata; not worth more fixture code when PQ
  covers the mechanism.
