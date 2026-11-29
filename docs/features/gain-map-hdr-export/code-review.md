# Export gain-map photos in HDR: code review

Owner: code-reviewer. Date: 2026-11-28. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/gain-map-hdr-export`, c610eca..d897f20 (merge base with
`develop` c610eca; the merge 5563f3b brought in only spike #311's `spike.md` and
was skipped). Build and tests, macOS 27.2.1: `swift build --build-tests` clean.
Full `swift test` twice: the first run failed with 1 issue (the output was cut
before the name), the second passed (1704 tests in 233 suites, 108 s). The four
new suites (`HDRExportJobTests`, `HDRExportRuleTests`, `HDRExportTests`,
`GainMapAttachmentTests`) run alone 5 times: **4 of 5 failed**, each time
`onlyPhotosWithHDROnGetAGainMap` at `HDRExportJobTests.swift:152`
(`plain.jpg, .all`). `HDRExportFidelityTests` passed in both full runs.

## Verdict

Not ready: C1 is a test that fails most runs, so the branch is not green and CI
would go red. The product code itself is right as far as I can find: the
writer, the job, `photocli` and publishing do what the PRD and design say, the
SDR path is unchanged, and the new JPEG and MPF parser checks every length and
offset before use. Fix C1 (test only) and C2. Then it can go to QA.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Blocker | `Tests/PhotoCoreTests/HDRExportJobTests.swift:132-153` (also `:148`, `:184`) | `onlyPhotosWithHDROnGetAGainMap` expects two exports of `plain.jpg` at metadata **All** (one run with Include HDR on, one off) to be the same file byte for byte. They aren't, even within one process: the export's IPTC block (APP13) writes its records in an order that changes from export to export. This is #302's cause, and it shows inside one launch too, not only between launches. status.md's AC1 line ("Within one run: … metadata None and All") states a determinism the code doesn't have. | Reproduced: the four suites run alone failed 4 of 5 times at line 152 (`plain.jpg, .all`), and the first of my two full runs failed once. In a throwaway copy, six SDR exports of `plain.jpg` at All in one process gave three files that differ from the first, all 13,317 bytes. The only bytes that differ are bytes 3081 to 3141: the IPTC records Creator (2:80), Copyright (2:116) and Keywords (2:25) in another order, and the 16-byte `8BIM 0x0425` digest of that block. Picture, profile, Exif and XMP were the same. Lines 148 and 184 (`strippedOfGainMap(…) == twin` at All) have the same weakness. They pass now only because `iso.heic` and `apple.jpg` get no library fields, so their IPTC has nothing to reorder. Fix the test, not the export: compare as AC1 and AC3 define it (picture data from SOS to EOI, DQT, DHT, SOF and ICC byte for byte, and metadata by ImageIO fields and values, as `keepsTheSDRExport` already does for AC8), or byte for byte only at None. | Tests are deterministic (`CLAUDE.md`); determinism claims need evidence (`docs/WORKFLOW.md`) |
| C2 | Should fix | `Tests/PhotoCoreTests/GainMapAttachmentTests.swift:80` | `corruptedIndexIsRefused` corrupts 300 random bytes using `SystemRandomNumberGenerator`. It checks nothing except that the process survives (`_ = try?`), though its title says the corruptions "are refused". | If a run hits an out-of-bounds read, the whole test process crashes, with a different byte and value each time. That failure can't be reproduced or bisected, and a passing run doesn't say which inputs it tried. `PhotoFixtures.SplitMix64(seed:)`, already imported, gives the same inputs every run. Asserting the outcome (it throws, or it gives a file ImageIO reads) would make the title true. | Tests are deterministic |
| C3 | Nit | `Sources/PhotoCore/Export/ExportRenderer.swift:231-237` | The `do`/`catch` that turns a failed attach into `hdrFailed` also wraps `Data(contentsOf: written)`, the read of the file that was just finalized. | Suppose a share or card drops between `CGImageDestinationFinalize` and that read. Activity then says "‹name›: the HDR version could not be made, so no file was written." and advises turning off Include HDR, which wouldn't help. An SDR export that fails at the same point reports the system's reason (`writeFailed`). Reading the data outside the `do`, so its error passes through as a write error, keeps the two cases apart. | Say the real reason for an error |
| C4 | Nit | `Sources/PhotoCore/Remote/PublishSettings.swift:41-45` | `firstRun`'s doc comment now has two paragraphs that both start "A server never published to". The first still says it takes "Export's current settings", which is no longer quite true. | Nothing at run time. A reader sees two descriptions, one stale. Merge them. | |

## Questions

None for the designer or product manager. RI-E2 (ImageIO's missing `{JFIF}`
dictionary) is ruled in the PRD's Revisions, and the test checks the segment is
kept. For the main session: #302 says record order differs "between two
launches". C1 shows it also differs between two exports in one launch, here in
the IPTC block. Worth a comment on #302. It changes nothing in this branch's
product code.

## Checked and fine

- `GainMapAttachment` / `GainMapParts` / `JPEGSegments` check every segment
  length, IFD entry, entry offset and the gain map's offset and size against
  the data before using them: `offset(_:_:within:)` with an overflow check,
  `entries + 32`, `start + size`, and `size >= 4` before the SOI/EOI test. Scan
  data is never walked. `Data` slices are indexed through `startIndex` (the
  base) or re-based (`Data(source)`). The index's primary size is `base + index
  + marker`, and the gain map's offset counts from the inserted segment's TIFF
  header (`insertAt + 8`); the read-back tests confirm both. An MPF index that
  is already there is refused.
- Core Image writes a gain map even when the HDR picture equals the base. A
  scratch probe on macOS 27.2 gave an ISO map and an MPF index both for
  `.hdrImage` equal to the base and for ×1.001. So a photo whose crop holds no
  brightening doesn't fail as "could not be made".
- `ExportRenderer.pictures`: the base graph is the one the SDR export renders,
  with or without a gain map (`placing` only adds `placedGainMap` beside it).
  The gain map goes through `GainMap.placed` (Distortion, spots, turns,
  Straighten and crop, the loupe's own `gainMapGeometry`), then the same resize
  as the base, then `fullHDR` after output sharpening. The watermark is
  composited over both. The SDR path (`rendering`, and `placedWatermark`
  returning nil for an empty rect) is the old `watermarked` step unchanged.
- The synthetic ISO source has headroom 2.71 and ceiling 4.00 (spike #311), so
  AC4 already covers a gain map that goes brighter than its stated headroom.
- R11: a nil from `GainMap.read` gives `noUsableGainMap`, a Core Image or
  attach failure gives `hdrFailed`, and an unreadable original gives
  `unreadable` (79e38cf). No path writes SDR for a photo the export should
  write in HDR. `writesHDR` is decided once per run from `HDRExportRule`, then
  per photo from `EditStack.hdrChoice`, the value `version.hdr` mirrors for the
  sheet's count.
- R9: both hidden names sit next to the target and are removed on every path
  (two `defer`s; the second only for the attached file). Only a complete file
  is moved or replaced into place, through the existing `ExportNaming` plan, so
  master protection is unchanged.
- R12, R14, AC12, AC14: the hand-written `encode(to:)` writes every stored
  property in the synthesized order, `watermark` with `encodeIfPresent`, and
  `hdr` only when it is on. With `.sortedKeys` the default settings encode to
  the pinned previous JSON. `pictureDigest` sets `hdr` false, the metadata
  digest reads nothing from the settings but `metadata`, the upload passes
  `hdr: false`, and `firstRun` turns the setting off.
- R1, R7, R10: `HDRExportRule` and `HDRExportNotice` match design §4 and §5.1
  row for row, including "before macOS 26" (the Off rows) and "on, unavailable,
  n = 0" (no line). The form, the header and the debug script all read the
  same functions (`HDRText.includeHDRControl`, `HDRText.exportNotice`).
- Concurrency: no new main-actor work. `ExportRenderer` is still a `Sendable`
  value (`hdrFault` is a value). `GainMap`'s `@unchecked Sendable` and its
  shared `ceilingContext` are #282's and unchanged. The job still renders two
  photos at once. An HDR photo renders its base twice (once for the file, once
  inside Core Image's gain-map JPEG); status.md records that cost as known.
- `photocli export`: the `hdr` object, the failure reasons (`hdrFailed` and
  `noUsableGainMap` through `String(describing:)`) and the help text.
- `ExportMetadata` builds its XMP from the library's fields and copies no XMP
  from the source, so no Ultra HDR `hdrgm` or Apple gain map XMP from the
  original can contradict the attached ISO map.
- Strings: every new UI string has a catalog entry, and "Exports are SDR" is
  gone from the code and the user guide. No brand value, no persisted name with
  the product name, no new dependency, no migration, and no golden touched. No
  pipeline version bump is needed: no existing stack renders differently.
- Tolerances: AC16's 0.075 allowance for Apple-only maps is the owner's RI-E1
  ruling ("about 0.07"), not a loosened tolerance. Every other limit is the
  PRD's 0.05, and the largest AC4 value measured is 0.0136.
- Determinism of the other byte-for-byte tests: `sameFileWhateverTheDisplay`
  is at metadata None, so no IPTC block is written. `keepsTheSDRExport` and the
  HDR-photo branch of `onlyPhotosWithHDROnGetAGainMap` compare files whose IPTC
  has nothing to reorder today. They passed in all 7 of my runs, but that holds
  only as long as the fixture stays as it is (see C1).
- The develop merge 5563f3b touched only `docs/`.

## Follow-up

Second pass, 2026-11-28: 273e80c..2f89680 (45ec3ac, 8c049a4, 1e04ace, a5ace81,
2f89680). Build and tests, macOS 27.2.1: `swift build --build-tests` clean; full
`swift test` once, 1705 tests in 233 suites passed (115 s); the three suites
(`HDRExportJobTests`, `GainMapAttachmentTests`, `HDRExportRuleTests`) alone, each
run its own process, **60 of 60 passed**; the CI toolchain build
(`DEVELOPER_DIR=/Applications/Xcode_26.3.app/… --scratch-path .build-xcode26.3`)
is up to date at this tree, `Build complete!`.

| # | State | Commit | Note |
|---|---|---|---|
| C1 | Fixed | 8c049a4 | The two tests now compare as AC1, AC3, AC8 and AC17 define it: whole files byte for byte only at metadata None (no IPTC records there); above None the compressed picture (first non-APPn, non-COM segment to the end), ICC and JFIF segments byte for byte, the metadata blocks by marker and size, and ImageIO's fields and values as dictionaries (`ExportParts`, `expectSameMetadata`). All three photos with library fields now carry six IPTC records, and the test asserts the twin's keywords and copyright are there, so the comparison runs against a block that can reorder rather than passing on an empty one. Nothing a criterion requires was dropped: AC17's tables are still compared byte for byte, and the AC8 JFIF check now asserts the segment is present in the SDR export, so it never compares two absences. status.md's AC1 and AC3 lines no longer claim byte equality at All within a run. **Determinism**: accepted, by both kinds of evidence `docs/WORKFLOW.md` names. Structural: what is compared (picture, profile and JFIF bytes, block sizes, dictionaries) does not depend on record order inside a block, the one difference seen (C1, #302); reordering records keeps a block's size. Runs: the engineer's 160 of 160 (100 before L1's change, 60 after) with a probe showing the old whole-file assertion would have failed in every one of them, and my 60 of 60; 220 clean runs bound any residual rate below about 1.4% at roughly 95%, against the old test's 4 of 5. |
| C2 | Fixed | 8c049a4 | `SplitMix64(seed: 286)`, position and value taken from the generator's raw words, so the same 300 cases run every time and a failure names trial, byte and value. Each outcome is asserted (`refusedOrReadable`: `GainMapAttachment.Failure`, or a result that keeps the base's bytes around the inserted segments and decodes through ImageIO; any other error fails), and at least one case is refused. The same `_ = try?` in `malformedInputsThrow`'s truncation loop was fixed the same way (every truncation refused). Index arithmetic in the helper is sound: `attach` returns a fresh `Data` from 0, and `inputs()` gives 0-based data. |
| C3 | Fixed | 45ec3ac | Settled by L1's fix: nothing is read back. The only `do`/`catch` that maps to `hdrFailed` now wraps `GainMapAttachment.attach` alone; `combined.write` and the move throw the system's error, which `ExportJob` reports as `writeFailed(localizedDescription)`, as for an SDR export. |
| C4 | Fixed | 1e04ace | `firstRun`'s comment is one paragraph and says Include HDR is off. |
| L1 (security review) | Fixed | 45ec3ac | For an HDR export `ExportRenderer.write` encodes with `CGImageDestinationCreateWithData` into an `NSMutableData` (the same `AddImageAndMetadata` call, image, XMP and properties as the file path, through one local `encode`), attaches in memory, and writes once to the hidden `.<name>.<UUID>.partial` with `.withoutOverwriting` (O_EXCL, which refuses an existing entry, a planted link included). The destination folder is never read, and the second hidden file is gone; the one `defer` removes the hidden name on every path (it removes a link, never its target). The SDR path is `develop`'s write unchanged apart from the shared `encode` helper. Memory is the same order as before (encoded data plus the combined file, where it was the re-read plus the combined file). AC1 and AC3 still hold with the in-memory base: `keepsTheSDRExport` and `onlyPhotosWithHDROnGetAGainMap` compare it against the URL-written SDR export, byte for byte at None. The remaining window (a link renamed over the hidden file between the write and the move, which the move then renames into place without following) is the SDR path's and `develop`'s, and reads nothing. |
| Security review "Not verified" | Tested | 8c049a4 | `gainMapPictureHoldsNoMetadata`: a master with GPS, Exif lens, TIFF make, IPTC city and library fields, exported in HDR at all four levels; the appended gain map picture has no APP1 or APP13 segment and none of those values' text, and the primary follows the level (no GPS at No Location and None, no IPTC or lens at None). The test first checks the master really holds GPS and Exif, so it can't pass vacuously. The fixture's new `metadata` parameter is refused for Apple maps by a `precondition`, which is fine in a fixture. |

New findings: none. The diff since the first pass changes one product function
(`ExportRenderer.write`) and three doc comments; the rest is tests and docs.

Verdict after the second pass: ready for QA. No open findings.
