Issue: #381 · Complexity: Hard

# Video format on the Info tab and a size mark in the grid: status

Owner: swift-macos-engineer. Branch `feature/video-format-info`.
Spec: the PRD (issue #381's body, R1 to R21, AC1 to AC16) and
[`design.md`](design.md).

**State: Done** (2026-12-10). Every criterion is built and has a test or a
scripted check; what needs a real camera file or a person is listed under
"Manual checks".

## What is built

- **PhotoCore `Video/VideoFormat.swift`.** `VideoFormat` (shown size, average
  frame rate, interlaced, video codec, audio tracks, HDR kind) and
  `VideoFormat.read(_:)`, which reads the original with AVFoundation off the
  main actor and stops its loads when the task is cancelled
  (`AVAsset.cancelLoading`). The codec is the format description's media
  subtype as four printable ASCII characters (design §3.3); the HDR kind is
  Dolby Vision for a `dvh1`/`dvhe`/`dva1`/`dvav`/`dav1` sample entry or a
  `dvcC`/`dvvC`/`dvwC` box in the sample description, else HLG or HDR10 from
  the transfer function (R3); interlaced when the description says two fields.
- **PhotoCore `Video/VideoFormatText.swift`.** `VideoFormatText.line` builds
  the Format line from the parts that could be read (design §3, §3.5), with the
  translated words passed in (`Words`), so all of the composition is tested
  here; `VideoSizeClass` and `CatalogItem.videoSizeClass` (R16, R17, from the
  catalog's size); `VideoFormatRows.rows`, the Info tab's state table (design §5),
  with each read tagged with the version it was made for.
- **Info tab** (`InspectorView`). A `.task(id:)` of its own, keyed by the
  focused version and its original's URL (nil when offline), reads the format
  after the same 60 ms coalescing as the other rows and stores it tagged; the
  rows are computed from the version the section describes, so another video's
  line never shows (AC11). Format and HDR are plain `InfoRow`s under Size.
- **Grid** (`PhotoCell`). A `sizeLayer` like the offline and copy marks
  (22 × 18 pt, `markBacking`, `markCornerRadius`), its text drawn once per label
  at 2× (`Badges.markText` in PhotoUI), at the image's bottom-leading corner;
  in a right-to-left layout with the strip hidden it stays at the left
  (design §6.3). Widened only if a translation needs it.
- **VoiceOver.** `PhotoAccessibility.gridLabel` adds the mark after "video"
  for grid cells only; the loupe and film strip keep `label(for:)` (design §7).
- **Strings.** New catalog keys `4K`, `HD`, `SD`, `no audio`, `No audio`,
  `+%lld audio tracks` and `%lld audio tracks` (plural); the comments of
  `Format` and `HDR` extended.
- **Debug script.** `video format`: the focused item's rows as the Info tab
  computes them from a read made then, each item's size mark and grid
  VoiceOver label, and the marks (text and frame) the visible cells draw.
- **Fixture** (`SyntheticVideo.Options`): `codec`, `frameDuration` (exact
  durations such as 1001/30000 s), `passthroughAudio` (tracks of any format
  written without encoding, so AC-3 is possible), and `dolbyVision`.
- **User guide**: the Videos topic describes the mark and the two rows.

## Findings from the platform (the PRD's engineer question)

- **HDR kinds can be told apart.** HLG and PQ are the format description's
  transfer function. Dolby Vision on a compatible base (an iPhone clip) is an
  `hvc1` sample entry with a `dvvC` box; profile 5 is a `dvh1`/`dvhe` entry.
- **macOS's HEVC encoder writes Dolby Vision on HLG by default.** On this Mac
  (macOS 27.2) an HLG encode through AVAssetWriter gets a `dvvC` box unless
  `kVTCompressionPropertyKey_HDRMetadataInsertionMode` is None; PQ gets none.
  So the HDR suites' HLG clips have always been Dolby Vision on HLG. The
  fixture keeps that default (`dolbyVision: nil`) so no existing test's file
  changes; `false` writes plain HLG and `true` attaches per-frame metadata
  (`VTHDRPerFrameMetadataGenerationSession`). By R3 an HLG clip encoded on a
  Mac by another app may show Dolby Vision, which is what it is.
- **Codecs.** Every name in design §3.3 is a media subtype AVFoundation
  reports; AC-3, E-AC-3 and Opus come through as `ac-3`, `ec-3`, `opus`.
  macOS has no AC-3 encoder, so the tests write AC-3 tracks as passthrough
  placeholder packets: the description is real, the sound is silence that
  doesn't decode.
- **Frame rate.** `nominalFrameRate` is the track's frames over its
  duration: 29.97003 for 1001/30000, 29.70 for a variable-rate clip of 60
  frames in 2.02 s (checked by experiment and in `frameRates`).
- **Interlaced.** Detected only when the description carries a field count
  of 2 (QuickTime `fiel`). An interlaced H.264 stream whose container doesn't
  say so shows `p`. AVCHD (MTS) is out of scope, so this should be rare.

## Acceptance criteria

| AC | Test or check | State |
|---|---|---|
| AC1 | `VideoFormatTextTests.wholeLines`; `VideoFormatFileTests.fourKWithAC3` (generated 3840×2160 60 fps H.264, AC-3 passthrough) | Tested |
| AC2 | `wholeLines`; `hdWithAAC` (1920×1080 120 fps HEVC, AAC) | Tested |
| AC3 | `hdrKinds` (format descriptions: HLG, PQ, HLG + `dvvC`, PQ + `dvcC`, `dvh1`, SDR); file `hdrKinds` (plain HLG, PQ, Dolby Vision on HLG, SDR) | Tested; a real iPhone clip is a manual check |
| AC4 | `catalogedVideo` (imported, then read from the catalog's path; no migration added) | Tested |
| AC5 | `rowStates` (offline: hidden; failed: hidden); `missingFile`; key includes the URL so reconnecting reads again | Tested; reconnecting a drive is a manual check |
| AC6 | `resolutions`; file `portrait` (rotated clip read as shown) | Tested |
| AC7 | `rates`; file `frameRates` (1001/30000, variable averaging 29.6, 240 fps) | Tested; a real slow-motion clip is a manual check |
| AC8 | `missingParts`, `codecNames`, `codeText`; file `unfamiliarAudio` (Opus shows `opus`) | Tested |
| AC9 | `audioTracks` (text); file `audioTracks` (none; AAC + AC-3) | Tested |
| AC10 | `editedVideoKeepsItsMark`; `catalogedVideo` (trim and sound removed: same read, same mark) | Tested |
| AC11 | `rowStates` (another version's read never shows; stale section holds the place); `cancelledRead`; responsiveness on a slow drive | Logic tested; arrowing on a network drive is a manual check |
| AC12 | `sizeClasses`, `noMark` (photos) | Tested |
| AC13 | `noMark` | Tested |
| AC14 | `catalogedVideo` (file removed: mark still from the catalog) | Tested |
| AC15 | `editedVideoKeepsItsMark`; scripted run B below (a trimmed, rated, picked 4K video and an offline 4K video, every mark in place) | Tested and checked |
| AC16 | Scripted run B: `accessibility AXImage` gives `A_4K60_AC3, video, 4K, 0:01, Trimmed` | Checked (no VoiceOver needed) |

Criteria that need a real camera file to be fully trusted: AC3 (an iPhone
Dolby Vision clip, and a camera's HLG and HDR10), AC7 (an iPhone slow-motion
clip: R8 depends on how the phone stores it), AC1 (a real AC-3 track, from a
camcorder or a converted file; the generated one has a real description but
silent placeholder packets), and interlaced video (no generated file).

## Build and tests

- Baseline (before any change, `b4bef70`): `swift build --build-tests` clean.
- `swift test` (full, at `2647a5f`): 2119 tests in 270 suites passed, 1 known
  issue (pre-existing), 122 s. The commit after it changes only a constant in
  `PhotoCell` (PhotoApp, no tests); the CI toolchain build below covers it.
- `swift test --filter VideoFormat`: 23 tests in 2 suites pass (13 on values,
  10 on generated files under `.videoWork`, each write and read under
  `Deadline`).
- `Scripts/build-app.sh`: builds, no warnings.
- **CI toolchain:** `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (Swift 6.2.4;
  `/Applications/Xcode_26.3.app` is a link to `Xcode-26.3.0.app`): Build
  complete, no warnings in the changed files. The one closure the trap could
  catch (`volumes.first { … }` in `catalogedVideo`) is outside `#require`.
- **After the review fixes** (this commit): full `swift test` 2119 tests in
  270 suites passed, 1 known issue (pre-existing), 121 s;
  `Scripts/build-app.sh` builds with no warnings; the Xcode 26.3 build
  (same command as above) is complete. The new expectations live in existing
  tests (`rates`, `codecNames`, `rowStates`), so the count is unchanged; each
  fails on the code before the fix (`ar_SA` gave `٦٠p`, the offline case gave
  `.reading`, `1e30` reached the `Int` conversion, `dvav` gave `dvav`).
- **Determinism.** The value tests have no shared state or timing. The file
  tests write and read their own clip in their own temporary folder, one at a
  time under `.videoWork`, and compare what AVFoundation reports about the
  file, not timing. `cancelledRead` starts the read only after the task is
  cancelled (its sleep ends only then), so it doesn't depend on which thread
  runs first.

## Scripted checks

Scratch library only: `photobench generate` (2 JPEGs, 1 video) plus six
generated clips (3840×2160 60p H.264 + AC-3, 1080×1920 HEVC + AAC, 640×480
silent, 1920×1080 HLG HEVC from the encoder's default, so Dolby Vision on
HLG, 1440×1080 with AAC + AC-3, 7680×4320), imported with `photobench
import`, and a 4K clip on a disk image imported and then detached. The bundle
was copied with its own identifier (`…debugtest381`), re-signed ad hoc, and
run from a shell with `--library-root` each time, never activated.

- **Run A** (`focus <clip>; video format` for each): `4K/60p H.264/AC-3`;
  `1080/30p HEVC/AAC` (portrait); `640×480/25p H.264, no audio`;
  `1080/30p HEVC/AAC` with HDR `Dolby Vision`; `1440×1080/24p H.264/AAC, +1
  audio track`; `7680×4320/24p HEVC, no audio`; a JPEG: rows hidden; the
  offline clip: `online false rows hidden`.
- **Run B** (rating 3, pick, trim in the loupe, back to the grid at 211 pt):
  the trimmed, picked, rated 4K clip keeps its 4K mark at the image's bottom
  left, with stars, flag, length and edited mark (snapshot looked at); the
  offline clip shows the offline mark and 4K together. Every mark is 22 × 18
  pt. VoiceOver labels from `accessibility AXImage` include the size after
  "video"; photos have none.
- **Sizes**: at 80 pt (strip hidden) and 110 pt (no File Info row) every
  video's mark shows at the bottom left, clear of the flag at the bottom right.
- **Right to left** (`-AppleTextDirection YES
  -NSForceRightToLeftWritingDirection YES`): at 211 pt the mark is at the
  bottom right (x 179 in a 211 pt cell); at 84 pt it stays at the left (x 10).

## Manual checks (for a person)

- The Info tab with a video focused: the Format row under Size, HDR under it
  for an HDR clip, both selectable; while arrowing quickly through videos the
  Format label stays in place (empty value) and the line that appears always
  belongs to the selected video (AC11). Photos' Info tab unchanged.
- Arrowing through videos on a slow network drive stays responsive (R14, AC11).
- An offline video: no Format row and no error; connect the drive and select
  it again: the row appears (AC5).
- Real camera files: an iPhone HDR clip shows `HDR Dolby Vision` (AC3); a
  camera's HLG and an HDR10 file show `HLG` and `HDR10`; an iPhone slow-motion
  clip shows the rate it is stored at (AC7, R8); a file with a real AC-3 track
  shows `AC-3` (AC1).
- The size mark's look in light and dark appearance and with a selected cell
  (design §6.2): white on the dark backing, same as the offline mark.

## Review findings (2026-12-10)

| # | From | Finding | Fix |
|---|---|---|---|
| C1 = F2 | code-review.md, review.md | `dva1`, `dvav` and `dav1` had no names (design §11.1) | `VideoFormatText.names`: `dva1`, `dvav` → `H.264`, `dav1` → `AV1`; `codecNames` covers them. Fixed |
| F1 | review.md | Arrowing between two offline videos flashed an empty Format row: `rows` tested for a trailing section before the focus's online state | `VideoFormatRows.rows` checks `focusedIsOnline` first; `rowStates` adds offline focus with a trailing section (with and without a read). Fixed |
| Q1 → §11.2 | code-review.md, design ruling | The rate's digits followed the locale (`٦٠p` in `ar_SA`) | `VideoFormatText.rate` formats with the locale's numbering system set to `latn` (`latinDigits`), so its separator goes with Latin digits; `rates` tests `de_DE` (`29,97p`), `ar_SA` and `fa_IR` (`60p`; 29.97 with four ASCII digits), `ar_SA@numbers=arab`, and a whole line in `ar_SA`. Fixed |
| S1 (low) | security review | `Int(rate.rounded())` after only finite and > 0: a crafted file's rate near 4.6e18 is close to the conversion's trap | `rate` gives nil above `maximumRate` (10 000 frames a second); `rates` tests 1e30, `Float.greatestFiniteMagnitude`, infinity, 10 000 and 10 001. Fixed |
| N1, N2 | review.md | Guide: "at the bottom of its picture"; "an iPhone's HDR clips are Dolby Vision" | "in the bottom-left corner of its thumbnail"; "are usually Dolby Vision". Fixed |

## Design questions

None open. The question on Dolby Vision on H.264 or AV1 was ruled in design
§11.1 and is fixed (C1 above).

## Requirements issues

None.

## README

No change: no new requirement, build command or layout change.

## Not filed

- The Info section's other rows (Size, File…) trail the focus by the
  existing 60 ms coalescing; the Format row holds its place for that moment
  rather than show another video's line. Existing behavior, not this feature's.
- Interlaced video is detected only when the container says two fields; an
  interlaced H.264 stream in MP4 without that shows `p`. AVCHD is a non-goal,
  so this should be rare.

