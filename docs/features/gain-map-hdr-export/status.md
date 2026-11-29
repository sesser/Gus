Issue: #286 · Complexity: Hard

# Export gain-map photos in HDR: implementation status

Owner: swift-macos-engineer. Branch `feature/gain-map-hdr-export`, from
`develop` at ce5aaa2 (plus the roadmap move d430fc3, the design b45f367 and the
docs-only merge 5563f3b that brought in spike #311's
`docs/features/gain-map-hdr-writing/spike.md`).
Spec: the PRD (issue #286's body, approved and revised 2026-11-28 for RI-1 to
RI-4), the owner's ruling on RI-E1 below, and `design.md`.

**State: Done** (2026-11-28, again after the first code review and the
security review: every finding fixed, see **Code review, first pass, and
security review**). Every criterion is built and tested except AC15 and AC18,
the owner's by-eye checks (steps under **For the owner**).

States: Not started · In progress · Done · Blocked · Deferred.

## Rulings since the first pass

- **RI-E1** (owner, 2026-11-28, option (a), accept as measured): AC16's fitted
  half (display headroom 1.5 and 2) applies to sources with an ISO gain map.
  For sources with Apple's map only, the export may show up to about 0.07 stops
  brighter than the loupe between SDR and the photo's headroom (exact at SDR and
  at full brightness), and the user guide says so in a sentence. AC16's headroom
  half and AC4 apply to every source kind. The 0.05 limit is unchanged wherever
  it applies. (The PRD on the issue may not carry this ruling yet.)

## Baseline

| What | Command | Result |
|---|---|---|
| Build, tests included | `swift build --build-tests` | clean (pre-existing warnings in `SmartAlbumTests` and `VirtualCopiesTests` only) |
| Full suite, before any change | `swift test` | 1678 tests in 229 suites passed, 105 s |

## What was built

PhotoCore:

- `Export/HDRExport.swift`: `HDRExportRule` (R1, R7: offered on macOS 26 or
  later; available for JPEG in sRGB or Display P3; `writesHDR`, `sdrReason`)
  and `HDRExportNotice` (R10, design §5.1: the header line's case from the
  settings, the photos exported and those with HDR on). Pure functions; the
  platform answer is a parameter, so tests cover "before macOS 26" (§6).
- `ExportJob`: the export writes HDR when `HDRExportRule.writesHDR`; each photo
  then follows its own choice (`EditStack.hdrChoice`). `ExportSummary` counts
  `writtenInHDR`; `Failure.Reason` gains `hdrFailed` and `noUsableGainMap`
  (R11, never written in SDR instead). `hdrOffered` is injectable for tests.
- `ExportActivityReport.suggestsSDR`: a failure in HDR, listed or not, ends the
  row with the SDR advice once (design §9).
- `ExportRenderer` (from the first pass, reviewed again): the HDR picture is the
  gain map placed over the same decode, resized with the base, applied last at
  full brightness after resize and output sharpening, the watermark drawn over
  both; `gainMapSource` has Core Image derive the gain map stating the
  original's headroom; `write(…, attaching:)` encodes the export to memory,
  attaches the gain map there with `GainMapAttachment` (path B), writes the
  result once to the hidden name (exclusive create) and moves it into place
  (since security review L1; before, it re-read a first hidden file). The
  `hdrFault` switch is now wired to the debug script.
- `photocli export`: an `hdr` object (`requested`, `written`, `files`, and when
  the setting is on but ruled out, `sdrReason` (`format`, `colorSpace`,
  `formatAndColorSpace`, `system`) and a `message` saying what to choose).
- Publishing (R14): `PublishJob.pictureDigest` sets `hdr` false before
  encoding, so the setting never changes the digest; the upload calls the
  renderer with `hdr: false` explicitly; `PublishChoices.firstRun` turns the
  setting off for a server never published to (design §8, DQ-1).

PhotoApp:

- `ExportSettingsSections` takes a required `offersHDR` (Export true, the
  publish sheet's File Settings false). **Include HDR**, last in File Type, a
  system check box with its caption 4 pt below, dimmed with its stored value
  and §4's caption when the format or color space rules HDR out, absent before
  macOS 26 or where the host doesn't offer it. The caption is the box's
  VoiceOver hint (the caption text itself is hidden from VoiceOver so it isn't
  read twice). One function, `HDRText.includeHDRControl`, decides what the view
  shows and what the debug script prints.
- `ExportHeader`: the line from `ExportModel.hdrNotice` (information, or
  `IssueText` with the triangle when the setting is on and ruled out),
  announced at medium priority when it appears or its words change while the
  sheet is up, not when it opens (design §12).
- `ExportModel`: Activity lines for the two failures, the SDR advice once, and
  `hdrFault` for the debug script.
- Publish sheet: the information line under Files' Settings row while the
  settings have Include HDR on (`PublishText.hdrSettingLine`).
- `HDRText.checkboxHelp`: §10's new text (the Adjust tab's HDR check box help
  tag and VoiceOver hint).
- Strings (§11): 13 added, the two "Exports are SDR" strings replaced; plural
  forms as the design gives.
- Debug script (§13.2): `export set hdr=on|off`, `export hdrfail
  on|nogainmap|off`, `export print` (`hdr control …` and `hdr notice
  info|warning|none '…'`, replacing the old notice line), `export run` (adds
  `hdr <n>`, each HDR file, and the SDR advice), `publish preset apply <name>`,
  `publish print` (adds `hdrSettingLine '…'`), `publish settings open` (prints
  `hdr control absent`).

Tests: `HDRExportRuleTests` and `HDRExportJobTests` (new),
`HDRExportFidelityTests` (RI-E1 ruling, end points, all-metadata case, spot
area), `GainMapAttachmentTests` (first pass).

`docs/USER_GUIDE.md`: Export's HDR item, the header line, failures in
Activity, the Apple-only sentence (RI-E1), publishing's File Settings, the
gain-map HDR section and `photocli export`'s `hdr` object.

## Acceptance criteria

Environment for every number: macOS 27.2.1, Apple M4 Pro. Tests in
`Tests/PhotoCoreTests/`: `HDRExportFidelityTests` (fidelity),
`HDRExportJobTests` (files through the job, `photocli`, publishing),
`HDRExportRuleTests` (rules), `GainMapAttachmentTests` (the writer).

| AC | Status | Test or check |
|---|---|---|
| AC1 (R1, R3) | Done | Against the previous build: `develop` at ce5aaa2 built in a scratch copy (`swift build -c release --product photocli`) and this branch's `photocli` exported the same six photos of one scratch library (three gain-map photos, two with HDR on, one with an exposure edit; three plain JPEGs, one edited), long edge 800 with Standard sharpening, at metadata **None** and **All**: with Include HDR off, all 12 files were byte for byte equal to the previous build's in that run; with it on, the four photos without HDR on too. At All that equality is what happened, not something the export guarantees: the IPTC block's record order can differ between two exports, even in one process (code review C1, #302), so at All AC1's own terms (picture and profile byte for byte, the same fields and values) are what holds. Within one run: `HDRExportJobTests.onlyPhotosWithHDROnGetAGainMap` (metadata None: the whole files byte for byte; All: picture from the frame header to the end, profile and JFIF segments byte for byte, the same metadata blocks at the same sizes, the same ImageIO fields and values; library fields on three of the four photos, so the IPTC block has six records to reorder). |
| AC2 (R2) | Done | `onlyPhotosWithHDROnGetAGainMap`: the two photos with HDR on read back with an ISO 21496-1 gain map and headroom above 1 (the original's within 1%), the others with none. `commandLine` (AC13) too. Debug script S2: `hdr 2`. |
| AC3 (R4) | Done | `keepsTheSDRExport` (every metadata level, two qualities, Display P3, 240 ppi) and `onlyPhotosWithHDROnGetAGainMap`: the HDR file with its two inserted segments and its gain map taken out has the SDR export's compressed picture (frame header, Huffman and quantization tables, restart interval, scan) and color profile byte for byte; at metadata None the whole stripped file is the SDR export byte for byte (no IPTC block is written there). Also against the previous build's files (AC1's check): the stripped files were byte for byte equal at None and All in that run. |
| AC4 (R5) | Done | `readsBackAsTheReference`: 5 source kinds × 6 cases (the first pass's five and a full-size Display P3 case at metadata All), largest 0.0136 (limit 0.05). Tables below. |
| AC5 (R5) | Done | No display, View setting or headroom of the screen reaches `ExportRenderer` or `ExportJob` (structural); `sameFileWhateverTheDisplay`: two HDR exports of one photo are the same file. Black & White: `blackAndWhiteStaysGray`, chroma 0.00000 for every kind. |
| AC6 (R6) | Done | `watermarkKeepsItsBrightness`: 0.0022 to 0.0033 under the opaque parts. |
| AC7 (R7) | Done | `ruledOutWritesSDR` (TIFF + P3, JPEG + Adobe RGB, JPEG + ProPhoto, TIFF + ProPhoto: no file with a gain map, `hdr.written` 0, `sdrReason` set), `commandLine` (TIFF: `sdrReason` `format`, message "…choose JPEG."), `commandLineObject` (each reason's words, never "can't"). Sheet: debug script S1 (dimmed, checked, each caption; header warning). S2: TIFF and Adobe RGB runs `hdr 0`. |
| AC8 (R8) | Done | `keepsTheSDRExport`, at every metadata level (both HDR photos now carry library fields: keywords, creator, copyright, caption, usage terms, title): the same ImageIO fields and values (dictionaries, so record order is not compared), the same metadata blocks at the same sizes, profile name and 240 ppi; nothing added but what describes the gain map. As the PRD words AC8 since RI-E2 was ruled: the SDR export's JFIF segment is in the HDR file byte for byte (`ExportParts.jfif`, asserted present in the SDR export, so the comparison is never of two absences), and ImageIO's `{JFIF}` entry is compared when it reports one and allowed to be absent (measured on macOS 27.2.1: it is absent for any file ImageIO reads as having a gain map). `onlyPhotosWithHDROnGetAGainMap` makes the same checks at None and All in sRGB. |
| AC9 (R9) | Done | `mastersAndStop`: into the masters' folder with Replace, the master's name is numbered (`apple-2.jpg`, `protectedMasters` 1), the master unchanged, no hidden file left; a stopped export writes nothing and leaves nothing. `failedHDRWritesNothing`: no partial or hidden file, an existing file under Replace left as it was. The existing master-protection suites pass unchanged (the HDR file goes through the same `ExportNaming` plan and the same hidden-name-then-move write). |
| AC10 (R10) | Done | `notice`: 2 HDR + 3 others gives "2 … in HDR, 3 in SDR"; off gives "2 photos have HDR on. This export is SDR."; only HDR photos; none; ruled out. Debug script S1 on two HDR photos and three others: `hdr notice info '2 photos will be written in HDR, 3 in SDR.'` with the setting on, `'2 photos have HDR on. This export is SDR.'` off, the warning with each caption when ruled out. |
| AC11 (R11) | Done | `failedHDRWritesNothing` (both faults), `originalWithoutAGainMapFails` (a real file without its gain map now), `originalGoneIsUnreadable`; `activityReport` (the advice once, listed or not). Debug script S2: `export hdrfail on` and `nogainmap`: the two photos listed with §9's lines, the advice once, the three others written, no file for the two. |
| AC12 (R12) | Done | `presets`: a preset saved with it on restores it; the previous build's JSON (pinned) and a row written straight into `exportPreset` load with it off; the default settings encode exactly as before. Debug script S3: presets HDR and Plain saved and applied. |
| AC13 (R13) | Done | `commandLine`: `photocli develop --set hdr.on=true`, then `export --settings '{"hdr": true}'`: `a.jpg` meets AC2, `hdr.written` 1, `files` names it; the plain JPEG is written SDR. |
| AC14 (R14) | Done | `publishing` (rules): the picture digest with it on equals the digest with it off and the previous build's formula over the pinned JSON; the metadata digest ignores it; `firstRun` turns it off. `publishingStaysSDR`: a photo with HDR on published with it on uploads a file with no gain map and no MPF index; the record's picture digest is the one with it off. Debug script S3: the publish sheet's line appears with the HDR preset and goes with Plain; a new server starts without it; File Settings has no Include HDR (`hdr control absent`); published with the HDR preset, `GM_0001.jpg` uploaded 55,850 bytes, the SDR export's size (its HDR export is 83,158). |
| AC15 (owner, by eye) | Open: the owner's | Steps under **For the owner**. |
| AC16 (R5) | Done, as ruled (RI-E1) | `statesTheOriginalsHeadroom`: stated headroom equals the original's exactly for every kind; at display headroom 1 and at the photo's headroom every kind is within 0.05 (0.0016 to 0.0115); at 1.5 and 2, ISO-map kinds within 0.05 (ISO only 0.0016, both maps 0.0113, Ultra HDR 0.0025 in the first pass); Apple-only kinds 0.052 to 0.068, within the ruled allowance (0.075, "about 0.07"), and always brighter than the loupe, never darker (0.047 to 0.062 stops on average). `appleOnlyMapsAreFittedByAnotherRule` keeps the cause measured. User guide: one sentence. |
| AC17 (R8) | Done | `keepsTheSDRExport`: at 0.9 and 0.5 the HDR file's quantization tables are the SDR export's, byte for byte, and differ between the two qualities (they are also inside the picture compared for AC3). |
| AC18 (owner, by eye) | Open: the owner's | Steps under **For the owner**. |

The PRD's open question on a healed spot: `spotAreaFollowsTheFix` measures the
spot's area alone. A Clone spot copied from the × 4 part is brightened 1.999
stops (its source 1.999, beside it 0.588); a Heal spot there 0.596 (its
surroundings 0.596), as Heal matches the fix to them; read back, the spot's
blocks are within 0.0009 (Clone) and 0.0095 (Heal) of the reference.

### Measurements (this pass, `swift test --filter HDRExportFidelityTests`)

AC4, stops (limit 0.05):

| Source | plain, full, P3 | plain, full, sRGB | edited, full, P3 | edited, 900 px, sharpened, sRGB | plain, 1000 px, sharpened, P3 | plain, full, P3, all metadata |
|---|---|---|---|---|---|---|
| iso | 0.0017 | 0.0136 | 0.0094 | 0.0108 | 0.0111 | 0.0017 |
| appleHEIC | 0.0093 | 0.0025 | 0.0074 | 0.0063 | 0.0085 | 0.0093 |
| appleJPEG | 0.0108 | 0.0028 | 0.0084 | 0.0090 | 0.0114 | 0.0108 |
| both | 0.0112 | 0.0021 | 0.0109 | 0.0090 | 0.0127 | 0.0112 |

(The Ultra HDR sample was measured in the first pass only, 0.0028 to 0.0107: it
isn't in the repository and was not downloaded again.)

AC16, stops:

| Source | Display 1 | Display 1.5 | Display 2 | Display = the photo's headroom |
|---|---|---|---|---|
| iso | 0.0016 | 0.0016 | 0.0016 | 0.0016 |
| appleHEIC | 0.0093 | 0.0516 (brighter by 0.047) | 0.0651 (0.059) | 0.0094 |
| appleJPEG | 0.0102 | 0.0548 (0.049) | 0.0683 (0.062) | 0.0109 |
| both | 0.0115 | 0.0113 | 0.0113 | 0.0113 |

## Debug-script checks

A copy of `build/Gus.app` with the identifier `me.sesser.gus.debugtest.qa286`
(ad hoc signed again), run as `<copy>/Contents/MacOS/Gus --library-root
<scratch>/dslib --debug-script "…"`, never activated. `dslib`: `photobench
import` of five files written by a scratch generator (Core Image, ISO gain
maps): `GM_0001.heic`, `GM_0002.heic`, `GM_0003.jpg` and two plain JPEGs; HDR
turned on for `GM_0001` and `GM_0003` with `photocli develop --set
hdr.on=true`. Every export went to scratch folders (`export set dest=…`).

- **S1** (R1, R7, AC7, AC10, design §3 to §5): `selectall; export window;
  export print`, then `export set hdr=on`, `color=adobe`, `color=prophoto`,
  `format=tiff`, `color=p3`, `format=jpeg`, `hdr=off`, printing after each.
  Fresh: `hdr control enabled checked false`, the description, `notice info '2
  photos have HDR on. This export is SDR.'`. On: `'2 photos will be written in
  HDR, 3 in SDR.'`. Adobe RGB and ProPhoto RGB: `dimmed checked true caption
  'To export HDR, choose sRGB or Display P3.'`, `notice warning '2 photos have
  HDR on. This export is SDR. To export HDR, choose sRGB or Display P3.'`;
  TIFF with ProPhoto: "…choose JPEG and sRGB or Display P3."; TIFF with P3:
  "…choose JPEG.". Snapshots (`export windowshot`): the box checked with its
  caption under Color space; dimmed with the ProPhoto banding line above it and
  the header's warning wrapping to two lines. Pass.
- **S2** (AC2, AC7, AC11): `export run` with the setting on: 5 written, `hdr
  2` (`GM_0001.jpg`, `GM_0003.jpg`; read back with an ISO gain map and their
  originals' headroom); `export hdrfail on`: 3 written, the two listed with
  "…the HDR version could not be made, so no file was written.", the advice
  once, Activity "Exported 3 of 5 photos. 2 could not be written." as a warning
  with those lines; `hdrfail nogainmap`: the same with "…the original has no
  usable gain map…"; TIFF and Adobe RGB runs: 5 written, `hdr 0`. Pass.
- **S3** (AC12, AC14, design §8): presets HDR and Plain saved; with Export's
  remembered setting on, a new server's sheet prints `hdrSettingLine '-'`;
  `publish preset apply HDR`: the line; `publish settings open`: `hdr control
  absent`; `apply Plain`: `-`. Published 5 photos with the HDR preset to the
  fake server (permissions `all`): every upload SDR (sizes above). Pass.

Not checked by script: Tab order and Space with Keyboard Navigation, the
VoiceOver hint and the announcement (VoiceOver isn't attached to scripted
launches), Light appearance.

## Code review, first pass, and security review

Findings from `code-review.md` (C1 to C4), `review.md` (N1) and
`security-review.md` (L1, and its "Not verified" gain map check).

- **C1 (Blocker): fixed, test only.** `onlyPhotosWithHDROnGetAGainMap` and
  `keepsTheSDRExport` no longer compare whole files byte for byte above metadata
  None. They compare what AC1, AC3, AC8 and AC17 define, through two helpers in
  `HDRExportJobTests`: `ExportParts` (the compressed picture from the first
  segment that isn't APPn or a comment through the scan to the end, the ICC
  profile's segments and the JFIF segment byte for byte; the metadata segments
  by marker and size) and `expectSameMetadata` (ImageIO's fields and values,
  only gain-map keys added, `{JFIF}` compared when ImageIO lists it). At None
  the whole files are still compared byte for byte (nothing is reordered there:
  no IPTC records). Nothing a criterion requires was dropped: AC17's tables are
  compared byte for byte as before and are inside the picture too. To make the
  comparison mean something, `makeLibrary` now puts library fields (two
  keywords, creator, copyright, caption, usage terms, title) on both HDR photos
  as well as the plain one, so at every level above None the IPTC block has
  records to reorder. Evidence: see **Determinism** below. `status.md`'s AC1
  line no longer claims byte equality within one run at All; AC3's says what
  the test compares.
- **C2 (Should fix): fixed.** `corruptedIndexIsRefused` uses `SplitMix64(seed:
  286)`, and takes the position and value straight from the generator's words
  (not `random(in:using:)`, whose mapping isn't promised across Swift
  releases), so the same 300 corruptions run every time and a failure names
  its trial, byte and value. Each outcome is asserted (`refusedOrReadable`):
  either `GainMapAttachment.Failure` is thrown, or the result keeps the base's
  bytes around the two inserted segments and ImageIO decodes it; any other
  error fails the test; at least one is refused. The same weakness was in
  `malformedInputsThrow`'s truncation loop (`_ = try?`): it now asserts the
  same per case and that every truncation is refused (the gain map picture
  ends the source, so every truncation cuts it short). The other tests this
  branch added were checked for the same weakness: `HDRExportFidelityTests`
  compares pixels within derived limits, `sameFileWhateverTheDisplay` is at
  metadata None, the rest compare values, not file bytes.
- **C3 (Nit): fixed, by L1's fix.** Nothing is read back from the
  destination now, so a failing write or move reports the system's reason, as
  an SDR export's does; only `GainMapAttachment` failing gives `hdrFailed`.
- **C4 (Nit): fixed.** `PublishChoices.firstRun`'s two paragraphs are one.
- **N1 (nit): fixed.** `ExportTargets.hdrCount`'s comment says the header line
  counts the photos (`HDRExportNotice`), not that exports are SDR.
- **L1 (Low): fixed.** `ExportRenderer.write`, for an HDR export only, encodes
  the JPEG into memory (`CGImageDestinationCreateWithData`, the same
  destination calls, image, XMP and properties as the file path), attaches the
  gain map there and writes the result once to the hidden name with
  `.withoutOverwriting` (an exclusive create, so never through a link planted
  at that name), then moves it into place as before. The destination is never
  read, and the second hidden file is gone. The SDR path is `develop`'s code
  unchanged. AC1 and AC3 still hold: the base encoded to memory is the SDR
  export's bytes (at None the stripped HDR file equals the SDR file byte for
  byte, and above None the picture, profile and JFIF segment do, in
  `onlyPhotosWithHDROnGetAGainMap` and `keepsTheSDRExport`).
- **Security review, "Not verified": now tested.**
  `gainMapPictureHoldsNoMetadata`: a master with GPS, Exif (lens), TIFF (make)
  and IPTC (city) and the library fields, exported in HDR at every metadata
  level: the appended gain map picture has no APP1 or APP13 segment and none
  of those values' text; at No Location and None the primary has no GPS, at
  None no IPTC and no lens. Result: see **Latest results**; no metadata found
  in the gain map picture, so nothing in `GainMapParts` needed to reject it.

### Determinism

Structural argument: what the file tests compare (picture, profile and JFIF
bytes, metadata block sizes, ImageIO dictionaries) doesn't depend on the order
of records inside a block, the one difference two exports of a photo were seen
to have (C1, #302). At None whole files are compared; there the export writes
an APP13 block of 58 bytes with no IPTC records, the same every run (below).
`GainMapAttachmentTests` is seeded or strided, with no shared state.

Runs, as evidence the comparisons are both exercised and stable: the three
suites (`HDRExportJobTests`, `HDRExportRuleTests`, `GainMapAttachmentTests`;
the review's "four" counted the file `HDRExportTests.swift`, which holds
`HDRExportRuleTests`) run alone, each run its own process: **100 of 100
passed** with the code before the L1 change and **60 of 60 passed** after it.
A temporary probe (a print, removed before the commit) counted how many of the
24 export comparisons per run differed byte for byte: 973 of 2,400 and 621 of
1,440, every run having at least 3, none at metadata None. So the old
whole-file assertions would have failed in all 160 runs, and the new ones held
in all 160. The reviewer saw the old test fail 4 of 5; 160 clean runs rule out
a residual failure rate above about 2% (3/160) at roughly 95%, beside the
structural argument. Commands:
`swift test --skip-build --filter "HDRExportJobTests|GainMapAttachmentTests|HDRExportRuleTests"`
in a loop, after `swift build --build-tests`.

## Latest results

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean, no new warnings (after the review fixes) |
| Full suite | `swift test` | 1705 tests in 233 suites passed, 111 s (after the review fixes; 1704 at 79e38cf) |
| Fidelity | `swift test --filter HDRExportFidelityTests` | passed inside the full suite after the review fixes (111 s); 6 tests (41 cases), 55 s alone at 79e38cf |
| New suites, repeated | the three suites alone, 160 processes | 160 of 160 passed (see **Determinism**) |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | `Build complete!` after the review fixes, no warning (also at 79e38cf and 173ea2c). `/Applications/Xcode_26.3.app` is a symlink to `/Applications/Xcode-26.3.0.app`. The first run at the first pass failed: `appleOnlyMapsAreFittedByAnotherRule` was too much for that type checker ("unable to type-check this expression in reasonable time"); its arithmetic moved to `rules(sdr:full:display:headroom:)` in steps (173ea2c). |
| Bundles | `Scripts/build-app.sh all` | both built and signed after the review fixes (`build/Gus.app`, `build/Gus Importer.app`) |
| Previous-build comparison | `develop` at ce5aaa2, `photocli export` | AC1 above |

## For the owner (AC15, AC18)

Build the bundle and run it on a scratch library made from copies of your own
iPhone photos (HEIC and, if you have them, JPEG; ideally one from before iOS 18,
which carries only Apple's gain map). Copy the photos into
`~/gus-qa286/photos` in the Finder first; nothing reads your library.

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/nostalgic-snyder-2098cb
```

```zsh
Scripts/build-app.sh
```

```zsh
mkdir -p ~/gus-qa286/photos ~/gus-qa286/exports
```

```zsh
swift run -c release photobench import --library-root ~/gus-qa286/library --source ~/gus-qa286/photos
```

```zsh
build/Gus.app/Contents/MacOS/Gus --library-root ~/gus-qa286/library
```

In the app:

1. Open a gain-map photo in the loupe, check **HDR** in the Adjust tab, edit it
   (exposure, a crop with Straighten, a spot). Do the same for one or two more;
   leave one gain-map photo with HDR off and include a plain photo.
2. Select them all, **File ▸ Export…**: JPEG, Display P3 (then sRGB), check
   **Include HDR**; the header should say how many will be HDR. Set the folder
   to `~/gus-qa286/exports` and export. Try once with a watermark and a long
   edge with output sharpening.
3. **AC15**: open the exported HDR files in Preview and in Photos on this Mac's
   HDR display, beside the loupe's HDR version of the same photo: they should
   look alike (the export is at full brightness; with the screen dimmed both
   are fitted). Open the same files where HDR isn't shown (a viewer or app
   without HDR, or the files on an SDR screen): they should look like the SDR
   export (export again with Include HDR off to compare).
4. **AC18**: send the HDR files to the phones, browsers and services you care
   about (Messages, mail, a share, Immich through its web upload, not the app's
   Publish, which is SDR): each should show HDR or the SDR picture, never a
   damaged one. Spike #311's path B samples lived in a session scratchpad and
   are not expected to exist any more, so this check is on the build's own
   files. Ruling 14 applies if a viewer shows them only in SDR or damaged where
   it shows macOS's own HDR files in HDR.
5. Optionally: TIFF or Adobe RGB with the box checked (dimmed, the caption,
   SDR files), a preset saved with it on, and **File ▸ Publish…** with that
   preset (the line under Settings; uploads are SDR).

Quit the app when done; `~/gus-qa286` can be deleted.

## Known limits

- Apple-only gain maps: on a display between SDR and the photo's headroom the
  export can show up to about 0.07 stops brighter in mid-tones than the loupe
  (RI-E1, accepted; in the user guide).
- ImageIO reports no `{JFIF}` dictionary for the HDR file though the segment is
  there (AC8, RI-E2, accepted in the PRD).
- At any metadata level but None, two exports of one photo, in one process or
  two, can differ in the order of the IPTC block's records and in that block's
  digest (#302; code review C1). Pictures, profiles and fields and values are
  the same; only metadata None gives byte-identical files.
- Viewers other than macOS's ImageIO and Core Image are untested until AC18.
- The Ultra HDR sample and real iPhone files were not measured in this pass
  (none in the repository; the owner's files are AC15's).
- An HDR export encodes the picture a second time to derive the gain map
  (Core Image's JPEG, of which only the gain map is kept): more time and
  memory per HDR photo, as spike #311 measured for path A (0.17 s against 0.09
  s, about 200 MB more, for 12.5 MP). Not measured again here.

## Requirements issues

### RI-E2 (non-blocking). AC8 and ImageIO's JFIF dictionary: closed

**Closed** (product manager, 2026-11-28, in the PRD's Revisions): AC8 is about
the metadata the file holds; ImageIO leaving out its `{JFIF}` entry is accepted
as long as the SDR export's JFIF segment, where it has one, is in the HDR file
byte for byte. `keepsTheSDRExport` checks exactly that at every metadata level
(see AC8 above). The question as it was raised:

What I hit: read back by ImageIO, the HDR file lists the SDR export's fields
and values except the `{JFIF}` dictionary (JFIF version and density). The file
holds the JFIF segment byte for byte (AC3); ImageIO leaves the dictionary out
for any file it reads as having a gain map (measured: either inserted segment
alone hides it; an unknown APP2 segment doesn't). Its density is the
resolution, which reads back the same (`DPIWidth`, `DPIHeight`).

Options: (a) read AC8 as being about the file's metadata, met (the test checks
the segment is kept and the dictionary's absence, and compares everything
else); (b) treat it as a removal and change the writer: nothing in the file
can be changed to make ImageIO list it, short of dropping the gain map.

Recommendation: (a). Confirm, or say what AC8 should read.

## Design questions

None. Two implementation choices for the designer's review: the caption under
**Include HDR** is hidden from VoiceOver because it is the box's hint (§12), so
it is not read twice; and the header's warning wraps to two lines, so the form
moves down by one line when it appears (seen in the snapshot; §13.2 lists this
for a person to judge).

## README

Nothing: no requirement, build command or repository layout changed.

## Follow-ups (proposed issues)

None new from this pass.
