Issue: #286 · Complexity: Hard

# Export gain-map photos in HDR: implementation status

Owner: swift-macos-engineer. Branch `feature/gain-map-hdr-export`, from
`develop` at ce5aaa2 (plus the roadmap move d430fc3 and the design b45f367).
Spec: the PRD (issue #286's body, approved and revised 2026-11-28 for RI-1 to
RI-4) and `design.md`; evidence from spike #311
(`docs/features/gain-map-hdr-writing/spike.md`, pull request #315, not on this
branch).

**State: Blocked** (2026-11-28) on requirements issue RI-E1 below. The PRD's
first step was to measure the unmeasured points before building the feature on
them. AC4 and AC6 hold for every source kind with path B and the original's
headroom stated, and the stated headroom is exact; AC16's fitted half fails for
sources with Apple's gain map only (0.052 to 0.068 stops against a limit of
0.05). As instructed, the work stops there: nothing beyond the measuring core
(the renderer's HDR path, the path B writer, the setting's field) is built.

States: Not started · In progress · Done · Blocked · Deferred.

## Baseline

| What | Command | Result |
|---|---|---|
| Build, tests included | `swift build --build-tests` | clean (pre-existing warnings in `SmartAlbumTests` and `VirtualCopiesTests` only) |
| Full suite, before any change | `swift test` | 1678 tests in 229 suites passed, 105 s |

## Step 1: the measurements the PRD asked for first

Environment: macOS 27.2.1, Apple M4 Pro, this branch's code (not a probe). All
numbers are the PRD's **difference**: stops RMS over means of 8 × 8 pixel
blocks of linear Display P3 luminance, blocks under 0.005 of SDR white in either
picture skipped. Files are written by the real export path
(`ExportRenderer.export(…, hdr: true)`: today's SDR file, the gain map attached
by our own code, path B) and read back by ImageIO / Core Image.

Sources (`HDRExportFidelityTests.source`): synthetic gain-map files 1600 × 1200
with a × 4 patch in a × 1.5 picture: `iso` (ISO 21496-1 only, HEIC, EXIF 6,
headroom 2.35, ceiling 4.00, so its gain map goes brighter than its stated
headroom), `appleHEIC` (Apple's only, EXIF 6, headroom 4), `appleJPEG` (Apple's
only, JPEG), `both` (Apple's and ISO, as iPhone files since iOS 18 carry them,
HEIC, EXIF 6; new fixture `HDRTestImages.writeBothGainMaps`), and `ultraHDR`:
the public Pixel 6 Pro Ultra HDR sample spike #311 used
(`MishaalRahmanGH/Ultra_HDR_Samples`, `Originals/Ultra_HDR_Samples_Originals_01.jpg`,
4080 × 3072, headroom 6.31), downloaded again to the session scratchpad, opt-in
with `ULTRAHDR_SAMPLE=<path>`, never committed.

**The owner's iPhone files were not available**: the one path the repository
records (`/Users/randy/gus-qa/heic-exposure-bright/photos/IMG_0546.HEIC`, in
`docs/features/heic-exposure-bright/`) no longer exists; nothing else was
searched. So no real iPhone file was measured.

### AC4: HDR reading against the reference (limit 0.05)

Reference: the renderer's own HDR picture, the gain map applied last at full
brightness to the export's base before encoding (after resize and output
sharpening). `edited` is exposure +0.4, contrast +20, a crop with a quarter
turn and 3° of Straighten, Distortion 60 (manual) and one heal spot.

| Source | plain, full, P3 | plain, full, sRGB | edited, full, P3 | edited, 900 px, sharpened, sRGB | plain, 1000 px, sharpened, P3 |
|---|---|---|---|---|---|
| iso | 0.0017 | 0.0136 | 0.0094 | 0.0108 | 0.0111 |
| appleHEIC | 0.0093 | 0.0025 | 0.0074 | 0.0063 | 0.0085 |
| appleJPEG | 0.0108 | 0.0028 | 0.0084 | 0.0090 | 0.0114 |
| both | 0.0112 | 0.0021 | 0.0109 | 0.0090 | 0.0127 |
| ultraHDR | 0.0028 | 0.0093 | 0.0067 | 0.0107 | 0.0092 |

**Holds everywhere** (largest 0.0136). Stating the original's headroom clips
nothing: the `iso` source states 2.35 while its gain map reaches 4.00; edited
(+0.4 EV) its brightest pixel reads back at 3.17 against the reference's 3.11
(0.0094), so pixels above the stated headroom survive. The brightest value
read back is up to 14% over the reference's on the Ultra HDR file (7.0 against
6.31 plain; JPEG overshoot under the gain, as the spike saw); on block means it
does not show.

### AC6: watermark, HDR reading against SDR reading under its opaque parts (limit 0.05)

A mark of three opaque bands (white, mid gray, red) and a white band at 50%,
45% of the long edge, top left, over the bright part.

| Source | Under the opaque parts | Blocks | Elsewhere (shows the test can tell) |
|---|---|---|---|
| iso | 0.0022 | 2838 | 0.774 |
| appleHEIC | 0.0022 | 2838 | 1.038 |
| appleJPEG | 0.0024 | 2838 | 0.646 |
| both | 0.0022 | 2838 | 1.038 |
| ultraHDR | 0.0033 | 19323 | 1.481 |

**Holds everywhere.**

### AC5 (Black & White part)

RMS of log2(R/G) and log2(B/G) of the HDR reading of a Black & White export:
0.00000 for every source, with the HDR reading still above 1.2.

### AC16: stated headroom, and the fit to smaller displays (limit 0.05)

| Source | Stated / original headroom | Fitted to 1.5 | Fitted to 2 |
|---|---|---|---|
| iso | 2.3535 / 2.3535 | 0.0016 | 0.0016 |
| appleHEIC | 4.0 / 4.0 | **0.0516** | **0.0651** |
| appleJPEG | 4.0 / 4.0 | **0.0548** | **0.0683** |
| both | 2.3535 / 2.3535 | 0.0113 | 0.0113 |
| ultraHDR | 6.3060 / 6.3060 | 0.0025 | 0.0026 |

"Fitted": the file's base with its gain map applied by Core Image
(`applyingGainMap(_:headroom:)`) at the display's headroom and limited to it,
against the app's HDR version for that display
(`PreviewGenerator.gainMapHDRImage(…, displayHeadroom:)`, which the loupe
shows), full size, no watermark or sharpening.

**The stated headroom is exact for every source. The fit fails for sources
with Apple's gain map only.** The cause, measured
(`appleOnlyMapsAreFittedByAnotherRule`): Core Image fits an Apple gain map to a
display of headroom D by a linear rule, gain 1 + (G − 1)(D − 1)/(H − 1), and an
ISO 21496-1 one by a log rule, G^(log D / log H), from the same full-brightness
gain G. Predicted from the app's own full-brightness HDR version (no export
involved):

| Source | D | App's fit against the log rule | against the linear rule |
|---|---|---|---|
| appleHEIC | 1.5 | 0.0510 | 0.0004 |
| appleHEIC | 2 | 0.0642 | 0.0004 |
| appleJPEG | 1.5 | 0.0510 | 0.0004 |
| appleJPEG | 2 | 0.0641 | 0.0003 |
| iso | 1.5 | 0.0003 | 0.0435 |
| iso | 2 | 0.0002 | 0.0248 |

The two rules agree only at D = 1 (SDR) and D = H (full brightness). An ISO
21496-1 file (ruling 2: ISO only) is always fitted by the log rule, so no ISO
export whose full-brightness version matches (AC4) can match the loupe's fit of
an Apple-only photo at a partial headroom. This is independent of path A or B
and of the stated headroom. In a × 1.5 region of a headroom-4 photo the gap is
0.07 stops at D = 2 (the export about 5% brighter there than the loupe).
Photos with both maps (iPhone, iOS 18 and later) are fitted by the ISO rule in
the loupe too, and pass (0.011).

The test keeps the 0.05 limit; the Apple-only cases of its fitted half are
wrapped in `withKnownIssue("RI-E1 …")` so the suite stays usable while the
ruling is open (a known issue that stops failing is reported, so it can't go
stale). That wrapper is to be removed or changed by the ruling.

## Built so far (the measuring core only)

- `Sources/PhotoCore/Export/GainMapAttachment.swift`: path B. `JPEGSegments`
  walks marker segments from SOI to the first SOS only (fill bytes skipped,
  every length bounds-checked, scan data never walked: spike trap 6);
  `GainMapParts` takes from Core Image's JPEG its MPF index (byte order, IFD,
  NumberOfImages = 2, MPEntry of 32 bytes, gain map offset and size checked
  against the data, the gain map picture checked to start with SOI, end with
  EOI and hold its own ISO 21496-1 segment) and the ISO version marker (at most
  256 bytes); `attach` refuses a base without its EOI at the end or that
  already holds an index, inserts the patched index and the marker after APP0
  and APP1, appends the gain map, and refuses a result past 32-bit offsets.
- `ExportRenderer`: one `pictures` function makes the base (the same graph as
  before) and, with a gain map, the HDR picture (gain map placed over the same
  decode, resized with the base, `GainMap.fullHDR` after resize and output
  sharpening, the watermark drawn over both); `export(…, hdr:)` throws
  `noUsableGainMap` or `hdrFailed` rather than write SDR; `gainMapSource` has
  Core Image derive the gain map stating the original's headroom (macOS 26);
  `write(…, attaching:)` writes today's file to its hidden temporary name,
  attaches into a second hidden name and moves that into place, removing both
  on every path. The SDR path's calls are unchanged. `hdrFault` is the debug
  script's failure switch (design §13.2), not yet wired.
- `PreviewGenerator.rendering(…, placing:)`: the gain map placed over the same
  decode as the render (`Rendering.placedGainMap`, internal).
- `ExportSettings.hdr` (key `hdr`), decoded with a default of off and encoded
  only when on. Checked: `develop`'s `ExportSettings.swift` and this branch's,
  compiled side by side, encode default and customized settings to identical
  JSON (so presets and publishing's picture digest are unchanged with it off).
- `HDRTestImages.writeBothGainMaps` (fixture).
- Tests: `HDRExportFidelityTests` (AC4, AC5's Black & White part, AC6, AC16,
  RI-E1), `GainMapAttachmentTests` (bytes kept, reads back, malformed and
  randomly corrupted inputs refused).

## Not built yet (waits for RI-E1)

Everything else in the PRD and design: R1 and R7 availability rule and its
captions, R3/AC1 and AC3 and AC8 and AC17 checks, R9/AC9 job integration
(naming, existing files, Stop), R10/AC10 header counts, R11/AC11 Activity lines
and the debug-script fault, R12/AC12 presets, R13/AC13 `photocli`, R14/AC14
publishing (setting kept out of the digest and the render, the publish line,
DQ-1), the Adjust tab help tag (§10), the strings (§11), keyboard and
VoiceOver (§12), the user guide and debug-script commands (§13), and the
healed-spot area check the PRD's open questions ask for.

## Latest results

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean, no new warnings |
| Fidelity, with the Ultra HDR sample | `ULTRAHDR_SAMPLE=<path> swift test --filter HDRExportFidelityTests` | AC4, AC5, AC6, RI-E1 pass; AC16 passes with 4 known issues (RI-E1) |
| Writer | `swift test --filter GainMapAttachmentTests` | 3 passed |
| Export, publish, gain map suites | `swift test --filter "ExportJobTests\|ExportTests\|ExportMasterProtection\|ExportRequest\|Publish\|GainMap\|HDRChoice"` | 202 tests in 28 suites passed |

The full suite, the bundle build and the Xcode 26.3 build are not run yet:
they belong to Done.

## Requirements issues

### RI-E1. AC16's fit can't be met for sources with Apple's gain map only

What I hit: AC16 asks the export, fitted by the system's gain map rule to
displays of 1.5 and 2, to be within 0.05 of the app's HDR version fitted to the
same headroom, for each source kind. For Apple-only sources it is 0.052 to
0.068 (tables above). The loupe fits an Apple map by Apple's linear rule (Core
Image's, measured to 0.0004); any ISO 21496-1 file is fitted by the log rule.
The PRD rules out Apple-style gain map metadata (non-goals, ruling 2). AC4 and
AC16's headroom half hold for every kind.

Options:

- (a) **Accept as measured for Apple-only sources**: AC16's fitted half applies
  to sources with an ISO map (ISO only, both kinds, Ultra HDR); for Apple-only
  ones the export's fit is recorded as up to about 0.07 stops brighter in mid
  gains than the loupe's on displays between SDR and the photo's headroom,
  exact at SDR and at full brightness. Cost: none in code; the AC16 test drops
  its known-issue wrapper for a recorded expectation, and the user guide says
  so in one sentence.
- (b) State another headroom for Apple-only sources, chosen to bring the fit
  closer. Breaks AC16's headroom half and R5's "states the original photo's
  headroom", moves the full-brightness point, and no single value fixes both
  1.5 and 2. Cost: more measuring; likely still not within both halves.
- (c) Also write Apple's gain map, so viewers that read it fit like the loupe.
  A non-goal today; viewers given both maps were seen to use the ISO one (the
  `both` source), so it may not help. Cost: high (a second auxiliary picture
  and maker tags in our writer), untested in viewers.
- (d) Change the loupe (#282) to fit Apple-only maps by the ISO log rule, so
  the export matches what the loupe shows. Changes shipped behavior for those
  photos at partial headroom (0.05 to 0.07 stops in mid gains). Cost: medium,
  a #282 change with its own review.

Recommendation: (a). The gap comes from the format the PRD requires, not from
this writer; it is small (about 4 to 5% in mid-gain areas), is zero at SDR and
at full brightness, and does not touch photos with both maps, which is what
iPhones have written since iOS 18.

## Design questions

None so far. I read the PRD as revised for RI-1 to RI-4 against `design.md`
and found no conflict in what the measuring core touches; the rest is checked
when it is built.

## README

Nothing yet.
