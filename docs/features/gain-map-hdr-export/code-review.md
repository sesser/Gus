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

### Third pass, after QA

2026-11-28: 2f89680..aca7048. The source and test changes are in af932f5 and
aca7048: the fixture `Sources/PhotoFixtures/HDRTestImages.swift`,
`HDRExportFidelityTests.swift`, `HDRExportJobTests.swift` and
`docs/USER_GUIDE.md`. No product code changed; the other commits touch
`docs/features/` only. Build and tests, macOS 27.2.1: `swift build
--build-tests` was clean. The four HDR export suites ran once: 34 tests passed,
and the 18 geometry exports measured IoU 0.960 to 0.983 with 0 far pixels, the
same as `status.md`. `HDRExportJobTests` with `brighteningFollowsThePicture` and
`turnedSourcesDecodeUpright` ran 30 times, each in its own process: **30 of 30 passed**.
The CI toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/…
--scratch-path .build-xcode26.3`) is up to date at this tree:
`Build complete!`.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Nit | `Tests/PhotoCoreTests/HDRExportJobTests.swift:717` (doc comment `:690-697`, `status.md` AC5 row) | `sameFileWhateverTheLoupeShowed` says the loupe's SDR state is "rendered through" the shared generator. It isn't: `PreviewGenerator.image(source:stack:longEdge:)` returns "the lazy Core Image graph" (`PreviewGenerator.swift:31-35`), and the test throws that graph away. Only the two HDR legs render (`gainMapHDRImage` makes a `CGImage`). | Suppose an SDR render through the shared engine leaves state behind that changes a later export, for example a context cache keyed loosely. The SDR leg can't see it, because nothing went through the context. Yet the test title, and `status.md`'s AC5 row, say this case was covered. Rendering it (`generator.cgImage(source:stack:)`, the 1:1 path, which calls `makeSurfaceImage`) would make the claim true. | Tests assert what they claim |
| C6 | Nit | `Tests/PhotoCoreTests/HDRExportJobTests.swift:793` | `stoppedMidwayLeavesOnlyWholeFiles` checks `(1..<names.count)`, which allows 1 to 5 files. Its comment and `status.md` argue for 1 or 2, and the argument holds: `progress` runs in the group body on the run's own task (`ExportJob.swift:253-259`), so the cancel reaches `startNext`'s `Task.isCancelled` before another photo is added. | Suppose a regression lets one more render start after Stop (say `startNext` checks cancellation after `addTask`). That writes 3 files, and the test still passes. `(1...2).contains(…)` is the bound the structural argument gives, and it holds for every order. | Tests assert what they claim |
| C7 | Nit | `docs/USER_GUIDE.md:1227` | "Those fields are still in the file" follows a list that includes the IPTC date and time created and the digital creation date and time. Those four are in neither file: ImageIO works them out from Exif for the SDR export only. The new test asserts exactly that (`has(dataset:) == false` for `derivedDates` in both blocks). | A reader is told that four values are stored in the HDR file when they are not. Suggested wording: "The place names, headline, credit, source and instructions are still in the file, and the capture date the IPTC dates come from reads as usual." AC8's required sentences (place names, headline, credit, source and instructions may not show; the capture date is unaffected) are present. | Accuracy of the user guide |

Questions:

- For the main session, about CI. `iptcBlockKeptThoughImageIODoesNotReadIt` pins the
  exact `{IPTC}` keys that ImageIO leaves out, as the PRD asks. The values were measured on macOS
  27.2.1 only (the PRD's Known facts: "Not measured: … macOS 26"), and the
  suite runs on any macOS 26 or later (`isAvailable`). CI on macOS 26 is the
  first run there. If macOS 26's ImageIO reads a gain-map JPEG's IIM block, or
  derives the IPTC dates under other conditions, the pin fails on CI. That
  would happen even though AC8's own words ("What ImageIO **may** leave out …
  and nothing more") would be met by a smaller set. Nothing to change before
  the pull request. If CI fails there, it is a Requirements issue for the
  product manager: exact on the version measured and a subset elsewhere, or
  pinned per macOS version, as the RAW goldens are. It is not a reason to
  loosen the pin on 27.

Checked and fine in this pass:

- **Fixtures and #282.** `writePatternedGainMap` is unchanged.
  `writeAppleGainMap`'s new guard (`picture.width == width, picture.height ==
  height`) holds for the default path, because `SyntheticImages.makeImage` draws
  into a `width` × `height` `CGContext`. So every existing caller
  (`writeBothGainMaps`, `writePatternedGainMap(kind: .apple)`, #282's suites)
  gets the same file. The two new writers are used only by #286's tests.
  `rewriteISOGainMap` reads the whole file into memory before it writes the same
  URL again, and copies the ISO auxiliary dictionary as it is.
  `turnedSourcesDecodeUpright` pins that the turned sources decode upright
  (1200 × 1600).
- **Q2, `brighteningFollowsThePicture`.** The test can't pass vacuously. The
  rectangle has to cover more than 2% of every export. It is placed off center,
  so a wrong turn or flip moves it. `blue` comes from the SDR picture and
  `lifted` from the HDR reading divided by the SDR reading, two different paths.
  The Apple branch passes the same unit rectangle to `writeAppleGainMap`, whose
  convention is also top-left, so a mismatch between the conventions would fail
  it. The thresholds (IoU 0.9 against 0.960 to 0.983 measured, `far == 0` at a
  4 px margin) leave room for GPU rounding. The engineer's mutation of
  `GainMap.placed` failed all 12 edited cases while AC4 passed, which is the gap
  QA named.
- **Q3, `neverReadsBackTheDestination`.** Before it relies on the access entry,
  the test checks that the entry works: a probe file written there can't be
  read. The entry is `only_inherit`, so the folder itself can still be listed
  for naming, and the job's move and the test's cleanup need no read. Against
  45ec3ac^ both photos fail as `hdrFailed` (engineer). `/bin/chmod` is started
  with an argument array and no shell.
- **Q4, master protection and Stop.** In `mastersByLinkAndByContent` both legs
  run with HDR on (`writtenInHDR` asserted). The masters are compared byte for
  byte afterwards, and the second leg exercises protection by content (a renamed
  copy). In `stoppedMidwayLeavesOnlyWholeFiles`, Stop cancels the right task:
  `withUnsafeCurrentTask` inside `progress` is the `Task {}` that runs the job,
  not a child (C6 is about the bound only). Each written file parses to the end
  of its gain map and reads as ISO.
- **RI-E3, `IIMBlock`.** Every length and offset is checked before it is used:
  the 8BIM header, the Pascal name padded to an even length, the 4-byte size,
  each record's 5-byte header, and extended lengths refused. Records are compared
  sorted, other resources byte for byte, and the 0x0425 digest by size. That
  matches #302: order is the only difference. The search finds the primary's
  APP13, and the appended gain map picture has none (R8 test). Nil equals nil
  only where neither file has an IPTC block. Where the pin isn't empty, the test
  requires records, and `has(dataset:) == stored` fails on a missing block.
- **RI-E3, `expectSameMetadata`.** The comparison is exact in both directions.
  `unread` must equal the pinned set. A key the HDR file adds fails through
  `added ⊆ gainMapKeys`. Every other `{IPTC}` value is compared through the
  dictionary. The pins are not vacuous: the **dated** pin would fail if the SDR
  export didn't derive the four dates (the engineer saw it fail when two dates
  were pinned for an original without the digitized date), and the **iptc**
  fields are asserted in both blocks by dataset number. The pinned table matches
  AC8 as revised: at All the four dates plus Headline, Credit, Source,
  SpecialInstructions and the five place fields, at All except location the
  place fields go, and at Copyright and None nothing. `keepsTheSDRExport` and
  `onlyPhotosWithHDROnGetAGainMap` keep `unreadIPTC = []` and now also compare
  `IIMBlock`.
- **User guide.** It says what AC8 asks: macOS's readers may not show place
  names, headline, credit, source and instructions from the original's IPTC data,
  and the capture date is unaffected. It names the two readers checked. Contact
  details "read as usual" is from the engineer's **library** measurement
  (`status.md`, RI-E3 table). No committed test sets a contact, but contact
  details travel only in the XMP packet (`ExportMetadata.swift:111`), which the
  HDR file's other library fields show is read.
- **Determinism, by the workflow's rule.** The engineer's structural argument holds:
  each test uses fixed synthetic inputs in a folder of its own. The IPTC
  comparisons don't depend on record order, and record order was shown to vary
  (1 of 3 probe runs reordered the **iptc** block, and earlier 973 of 2,400
  comparisons differed). The one timing-dependent test asserts only what holds
  for every order. Runs: the engineer's 30 of 30 and my 30 of 30. Together, 60 clean runs rule out a failure rate above about 5% (3/60) at roughly 95%. Lower rates rest on the structural argument.
- No tolerance loosened, no golden touched, no product code changed, no new
  dependency.

New findings: three nits (C5 to C7), none blocking. Verdict after the third
pass: ready for QA to run again. Fixing the nits is the engineer's choice; if they are fixed,
they come back here for a fourth pass.

### Fourth pass, C5 to C7 (3096d87..96d5ba3)

Reviewed: one commit, 96d5ba3 (tests, the user guide and `status.md`; no
product code). Build: `swift build --build-tests` clean. Tests: the two changed
tests 30 of 30 runs passed, each in its own process; `HDRExportJobTests` 16 of
16 once.

| # | Result | Commit | Note |
|---|---|---|---|
| C5 | Fixed | 96d5ba3 | The SDR leg calls `generator.cgImage(source:stack:)`, which renders through `engine.makeSurfaceImage` before it returns (`PreviewGenerator.swift:182-186`), so the shared engine's context is used between exports. The size check makes the result used. The AC5 row says what changed. |
| C6 | Fixed | 96d5ba3 | The test expects `(1...2)`. I checked the bound against `ExportJob.run` (`ExportJob.swift:241-262`). The test sets `maxConcurrentRenders: 2`, so two renders start. `progress` runs only in the group's loop, on the run's task, after an outcome counts. It cancels that task. The next `startNext` then fails on `Task.isCancelled` before `addTask`. Only an outcome that counts reaches `progress`, and the test asserts no failures. Skips can't happen into a fresh folder. So nothing starts after the first file, and 1 or 2 files are written in every order. |
| C7 | Fixed | 96d5ba3 | `USER_GUIDE.md:1227-1230` no longer says the four IPTC date fields are in the file. It names the place names, headline, credit, source and instructions as stored, and the capture date as read. That matches `unreadIPTC`, and the AC8 sentences are still there. |

**Determinism of the two changed tests.** `sameFileWhateverTheLoupeShowed`
is structural: fixed synthetic inputs, its own generator and folder, and no
timing. Rendering the SDR leg adds no order dependence.
`stoppedMidwayLeavesOnlyWholeFiles` depends on timing only in whether it writes 1
or 2 files. The structural argument above shows its assertions hold either way.
Runs: the engineer's 30 of 30 and my 30 of 30. Together, 60 clean runs rule out
a failure rate above about 5% at roughly 95%. Lower rates rest on the structural
argument, which I accept. The engineer's further 30 runs all wrote 2, so the
"1 file" branch has not been seen on this Mac. That is a coverage note, not a
flake risk, because both values pass.

No new findings. Verdict: C5 to C7 are closed and nothing is open. Ready for QA.

### Fifth pass, Q7 (286ea5e..e3bbc14)

2026-11-29. Reviewed: e3bbc14, the only commit since the fourth pass that
touches tests (9ac6ff6 is QA's `qa.md` only). `git diff 286ea5e..HEAD --
Sources Scripts Package.swift` is empty: **no product code changed**. Read
against AC8 as revised for Q7 (`gh issue view 286`), `qa.md`'s Q7 and B10, and
`status.md`'s Q7 notes.

Build and tests, macOS 27.2.1. The test file was touched (mtime only) so both
toolchains really recompiled it, not a cached object: `swift build
--build-tests` clean, and the CI toolchain (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/…
swift build --build-tests --scratch-path .build-xcode26.3`) printed
`Compiling PhotoCoreTests HDRExportJobTests.swift` and `Build complete!`. Both
`HDRExportJobTests.dia` files hold no diagnostics, so the SourceKit "unable to
type-check" and "cannot find in scope" messages are stale index noise, not the
compiler's. `HDRExportJobTests` once: 16 of 16 passed. The three tests that call
`expectSameExport` (`onlyPhotosWithHDROnGetAGainMap`, `keepsTheSDRExport`,
`iptcBlockKeptThoughImageIODoesNotReadIt`), each run in its own process:
**30 of 30 passed**.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C8 | Nit | `Tests/PhotoCoreTests/HDRExportJobTests.swift:442-451` (also the test's name and title, `:538-540`) | The RI-E3 doc comment still says a gain-map segment "sends ImageIO down a path that doesn't read the IPTC (IIM) block". The fixture's own comment ten lines later (`:556-561`), `status.md`'s Q7 mutation and QA's B10 say otherwise: without a library field, ImageIO reads all sixteen fields back from the HDR file's block. So ImageIO does read the block. It leaves those fields out only when the export also writes an XMP packet of library fields. | A maintainer who trusts `:442-447` concludes that every gain-map export loses these fields. Then they may "simplify" the fixture by dropping Object Name, or pin the fields for an original with no library field. The test would catch either change (the title `#expect` and the exact pins), so this is documentation only. Suggested wording: "…ImageIO doesn't report the fields of a gain-map JPEG's IIM block when the file also has an XMP packet (measured: a library field such as a title, keyword or creator makes one)…". The user guide already gets this right ("depending on the photo"). | Comments say what the code and measurements show |

Checked and fine in this pass:

- **Against AC8 as revised.** The `{IPTC}` pins match AC8's list exactly:
  the four derived dates (**dated**, All and All except location). For
  **iptc**: RI-E3's nine plus Q7's seven at All, the same without the five
  place fields at All except location, and nothing at Copyright only or None.
  The XMP pins are the tags AC8 names for Q7's seven, the tags ImageIO makes
  from RI-E3's nine, and `iio:hasIIM`. The IIM 4.2 dataset numbers added for
  the seven are right (2:04, 2:10, 2:12, 2:15, 2:20, 2:103, 2:122). For each
  of them the test asserts the record is in both the HDR file's and the SDR
  export's block.
- **It can't pass while something else differs.** `expectSameMetadata`
  compares ImageIO's properties and its XMP view, and both comparisons are
  exact in each direction. Nothing may be added (the XMP view allows nothing,
  the properties only gain-map keys). The missing set must equal the pin, and
  every remaining value must be equal. The pins are not vacuous. `iptcImage.title`
  and `dc:title` in the SDR export's view prove the condition Q7 needs (a
  library field, so an XMP packet). At All and All except location the SDR
  export reads back the original's value of every field left out (lists
  compared sorted, a missing value fails). `status.md` lists the engineer's
  mutations, and each one fails the test where it should: a field or tag
  dropped from a pin, Object Name dropped, wrong values, the marker taken out
  at Copyright only, a same-size byte change in the XMP segment, a renamed tag.
  I read those assertions and agree they fail on those mutations. I did not
  repeat the mutations.
- **`xmpView` / `xmpText`.** Enumerating with nil options gives the top-level
  tags, keyed `prefix:name`, so no key collides. Nested values, structure
  fields and qualifiers (`xml:lang`) all become part of the compared text, so
  a change inside an array or an alt-text item is seen. `unsafeDowncast`
  traps on a wrong type in this debug-built target and never passes silently.
  Ordered arrays (`dc:creator` Seq, alt-text) keep their order. Those values
  come from the export's own XMP packet, and with one creator in the fixtures
  there is nothing to reorder.
- **Determinism (#302).** The structural argument holds. The view is a
  dictionary keyed by tag, compared with `==`. Bag items and structure fields
  are sorted before they are joined. The `Set` iterations (`for key in
  unread`) don't affect any outcome. The export sets no XMP date or instance
  ID (`ExportMetadata.swift` and `ExportRenderer.swift` hold no `Date()`,
  `MetadataDate` or `InstanceID`; the one `UUID` is the hidden file name). The
  tags ImageIO makes from the reorderable IIM records are set aside by the pin
  before values are compared. Runs: the engineer's 30 of 30 and my 30 of 30.
  The earlier measurement found IIM records reordered in about 40% of
  comparisons (973 of 2,400). An order-sensitive tag would therefore fail most
  runs, and 60 clean runs (several such comparisons in each) rule that out far
  past the workflow's 3/p bound. Any lower rate rests on the structural
  argument, which I accept.
- **Xcode 26.3 type checker.** It compiled the file without a diagnostic (see
  above). That includes the long interpolation in `name(_:)` and the
  `iptcFields` literal of `[String: Any]`.
- **User guide (`USER_GUIDE.md:1220-1233`) against AC8's last sentence.** The
  guide says Apple's apps and macOS "may not show or report" the place names,
  headline, credit, source, special instructions, category, supplemental
  categories, urgency, job identifier, caption writer, subject code and genre
  from the original's IPTC fields. It says the capture date is unaffected. It
  adds Spotlight's caption writer and the derived dates, and it keeps C7's
  fix (the worked-out dates are in neither file). "Depending on the photo"
  matches the measurement. It names the two readers that were checked.
- No tolerance loosened, no golden touched, no new dependency, no product code
  changed.

Questions, for the main session to relay:

- **`iio:hasIIM` at Copyright only** (the product manager's ruling is pending;
  not waited on). `unreadXMPWithLibraryFields[.copyright] = [iimMarker]` pins
  the marker as missing at Copyright only for `makeLibrary`'s photos, which
  carry a creator and copyright. The test reads AC8's XMP sentence as having
  no level. The **dated** and **iptc** originals pin nothing there, because
  neither has a creator or copyright, so neither gets an IPTC block at that
  level. If the ruling puts the marker outside AC8 at Copyright only, the fix
  is not in the test: the measured file lacks the marker, so it is a product
  or requirements question. If the ruling accepts it, nothing changes here.
- For the product manager, a wording note only. AC8 opens its third exception
  with "macOS's readers … skip the IPTC (IIM) block of an HDR file". Its own
  Known facts and the measurements say the skip depends on the file also
  carrying library XMP (C8 is the same point in the test's comment). If AC8 is
  revised again for the ruling above, that clause could say so. Nothing in
  the code depends on it.

Coverage note: the claim that an original with no library field reads all
sixteen fields back rests on the engineer's mutation run and QA's B10, both on
macOS 27.2.1. No committed test pins it, and AC8 doesn't ask for one. The
earlier CI note (third pass) applies to the new pins too: they were measured
on 27.2.1 only, and macOS 26 on CI is the first run there.

New findings: one nit (C8), documentation only. Verdict after the fifth pass:
Q7's test and the user guide meet AC8 as revised. Nothing blocks. Ready for
QA's next pass. Fixing C8 is the engineer's choice; if it is fixed, the change
comes back here.

### Sixth pass, C8 (21edae0..a4b0fc3)

Reviewed: one commit, a4b0fc3 (`Tests/PhotoCoreTests/HDRExportJobTests.swift`
and `status.md`). It changes comments only: every changed line in the test file
is a `///` line of `unreadIPTC`'s doc comment, and nothing under `Sources/`,
`Scripts/` or `Package.swift` changed. No code or assertion changed, so I ran no
tests. The engineer reports `swift build --build-tests`, `HDRExportJobTests` (16
passed) and the CI toolchain build clean after the change.

| # | Result | Commit | Note |
|---|---|---|---|
| C8 | Fixed | a4b0fc3 | `HDRExportJobTests.swift:442-455` now says the HDR file holds the IIM block and that ImageIO leaves its fields out when the gain-map JPEG also has an XMP packet of library fields. It also says that without a library field all sixteen read back, and it points to the `iptc` fixture. This matches the fixture's comment (`:556-561`), `status.md`'s Q7 mutation and QA's B10. The parenthetical says both originals have a library field. That holds: `dated.heic` gets the keyword `dog` and `iptc.heic` gets the title, which the test asserts. The test's name is kept, and status.md says why. That's acceptable, because its title says "leaves out exactly the pinned fields". |

One note, not a finding: the measured mutation removed Object Name from the
**iptc** original only. Nobody has measured whether the **dated** original
without its keyword would get its four derived dates back. So the comment's
closing line, "what is left out depends on the XMP packet", is measured for the
sixteen IIM fields and inferred for the dates. The pins would catch any
difference, so nothing needs to change.

No new findings. Verdict: C8 is closed and nothing is open. Ready for QA.

### Seventh pass, ruling 17: the XMP-only form (cfbb2e5..54514a6)

2026-11-29. Reviewed: 55289f4 (the temporary diagnostic, now deleted) and
54514a6 (the fix): `Sources/PhotoCore/Export/GainMapAttachment.swift`, the new
`GainMapXMP.swift`, `GainMapAttachmentTests.swift` (with the new
`GainMapFormTests`), `HDRExportJobTests.swift`, `docs/USER_GUIDE.md` and
`status.md`. Nothing else under `Sources/`, `Scripts/` or `Package.swift`
changed, and no diagnostic file or `DIAG286` line is left. Read against the
PRD as revised for ruling 17 (R2, R8, AC2, AC8, AC19, O1 to O5) and CI run
46304172577's `DIAG286` lines.

Build and tests, macOS 27.2.1: `swift build --build-tests` clean; the CI
toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/…
--scratch-path .build-xcode26.3`) up to date, `Build complete!`. `swift test
--filter "HDRExport|GainMap"`: 68 tests in 9 suites passed (63 s).
`GainMapFormTests|GainMapAttachmentTests` 10 of 10 runs passed, each in its own
process. CI for 54514a6 (run 46308386047) was still in progress when I
looked, so nothing here says how the XMP-only form behaves on macOS 26.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C9 | Nit | `Sources/PhotoCore/Export/GainMapXMP.swift:1-15` (and `:72`, `:270-273`, the `x:xmptk` check `:180-185`) | The doc comment overstates the guarantee. It says anything but AC19's properties fails "so nothing from the photo or the library can reach the export through it", and that the packet is "refused outright if it holds a markup declaration". Two text channels still pass. First, the data of an `xpacket` processing instruction outside the root, which is not checked at all. Second, the `x:xmptk` attribute: any 64 characters. Also, the `<!` refusal is a byte search, so it covers UTF-8 only. A UTF-16 packet with a `<!DOCTYPE … SYSTEM "…">` is accepted. | Scratch probe of the file as committed (a copy compiled alone). Each of these is **accepted** with all 12 properties: `<?xpacket begin="…" id="Pat Doe Probetown"?>…<?xpacket end="w" Shore beach?>`; `x:xmptk="Pat Doe, Probetown"`; a UTF-16 packet with `<!DOCTYPE x:xmpmeta SYSTEM "http://127.0.0.1:18765/x.dtd">`. Nothing was fetched: a local HTTP server on that port logged no request. Entity declarations in UTF-16, the billion-laughs form included, are still refused by the delegate ("XMP declares an entity"), and an external entity reference is refused. So nothing is resolved or read. But if a release's Core Image put text in those places, it would be appended to the export unrefused. Today Core Image writes no `xpacket` wrapper and a fixed toolkit name, and it gets no photo metadata on this path, so nothing leaks now. Suggested fix: refuse a packet that is not UTF-8 (a BOM, or an `encoding` other than UTF-8; XMP in JPEG is UTF-8). Allow only `begin="…" id="W5M0MpCehiHzreSzNTczkc9d"` and `end="w"` or `end="r"` as `xpacket` data, and a short printable-ASCII toolkit name. Add those cases to `refusesEverythingElse`. Or, at least, make the comment say what is and isn't checked. | Comments say what the code does; untrusted input checked as claimed |
| C10 | Nit | `Tests/PhotoCoreTests/GainMapAttachmentTests.swift:215-220` (`macOS26Packet`), `status.md` step 3 and AC19 row ("verbatim") | The packet the tests call "macOS 26.7.2's packet … verbatim" is not verbatim. The diagnostic printed it through `collapsed`, which joins every run of whitespace into one space: 1,005 bytes. The real packet is 1,158 bytes (APP1 length 1189 − 2 − 29 for the identifier). | The tests show that the collapsed text is accepted, not the bytes Core Image writes. On this Mac, ImageIO serializes the same twelve properties as an indented, multi-line packet of 1,156 bytes. `GainMapXMP` accepts that (probe), so indentation is not a problem. The last 2 bytes are unexplained. A trailing NUL, which some writers add, is **refused** ("not well-formed (111)", probe). If that is what the 2 bytes are, every HDR export on macOS 26 fails as `hdrFailed`. CI would show it (`macOSFormIsAccepted`, and every job test through `meetsAC2`), so it can't slip through silently, but nothing run here rules it out. Suggested fix: call the constant "whitespace collapsed". Add ImageIO's indented serialization to `acceptsTheGainMapsOwnDescription`. If CI refuses the real packet, the fix is product code (for example, allow trailing NUL and whitespace after the root), and it comes back here (O2). | Tests assert what they claim |

Questions, for the main session to relay:

- **Product manager (AC19, ISO form).** The product enforces AC19 only in the
  XMP-only form. In the ISO form it carries over whatever else Core Image put in
  the gain map picture, as before ruling 17. "No XMP there" is checked by
  `gainMapPictureHoldsNoMetadata` on the Mac that runs it, not by the export.
  Suppose a later release writes ISO metadata **and** XMP in the gain map
  picture, as iPhone files carry both. Then exports there would break AC19, and
  only a test run on that release would notice. Should the export refuse such a
  source (R11: the photo fails), as O4 does for half an ISO form? The engineer
  proposes enforcing it (`status.md`). That would not change a byte of 27.2.1's
  output, whose gain map picture holds only the ISO segment, a profile and
  coding segments. I see no code reason against it.
- **Owner, through O3 (already in `status.md`'s watch list).** On 26.7.2 ImageIO
  reported a top-level `Headroom` property for Core Image's file. If it does the
  same for the HDR export, `expectSameMetadata` fails with `added ["Headroom"]`.
  That property describes the gain map, which AC8's wording seems to allow. It
  is still a pin change for the owner, not something to adjust in the test
  quietly.

Checked and fine in this pass:

- **Where ISO is written, output is unchanged.** The ISO branch requires the
  same things as before: the first ISO 21496-1 APP2 in the primary at most 256
  bytes, and ISO metadata in the gain map picture. It takes the same bytes
  (index, marker, picture). `attach` appends an empty `versionMarker` only in
  the XMP form, so on 27.2.1 the file is byte for byte what it was. The only
  difference is the text of a refusal when the gain map picture doesn't parse.
  `attachesAndReadsBack`, `keepsTheSDRExport` and `onlyPhotosWithHDROnGetAGainMap`
  pass here.
- **Form detection can't be fooled into half a form.** The XMP-only form needs no
  ISO 21496-1 APP2 in the primary's or the gain map picture's header segments,
  and a gain map picture that holds exactly one XMP APP1 that `GainMapXMP`
  accepts. Any ISO segment on one side only, or a marker over 256 bytes, refuses
  the source (O4's default). An ISO identifier in some other APPn falls to the
  segment whitelist and is refused. `refusesEverythingElse` covers 36 sources,
  each matched to its own reason. Status records that without the change 32 of
  them were refused for the wrong reason, so the reasons are being tested.
- **Gain map picture whitelist (`checkXMPPicture`).** SOFn (not C8), DHT, DAC,
  DQT, DRI, ICC APP2 segments, and one XMP APP1. Everything else, JFIF, Exif,
  IPTC, COM, APP3, extended XMP, a second packet and an MPF index included, is
  refused. As in the first pass, segments after the first scan are not walked
  (spike trap 6). A baseline gain map has one scan, and the job test's text
  search covers the whole picture.
- **`GainMapXMP` robustness.** It reads at most one segment. `XMLParser` runs
  with namespaces processed and external entities off. The delegate refuses
  entity declarations, external references, comments, CDATA and processing
  instructions inside the root. Only four namespace URIs can be declared,
  default prefix included. Unknown attributes are refused (`rdf:ID`,
  `rdf:parseType`, `xml:lang`, unprefixed ones). Values are checked by form:
  numbers are at most 32 characters from `0-9+-.eE` and finite; codes are
  `UInt32`; URNs are ASCII alphanumerics and `:._-`. Each property may appear
  once, a channel list holds at most three items, and Version, GainMapMax and
  AlternateHeadroom are required. Text after the root, a cut-short packet and
  an empty one are refused. The probes above confirmed each of these, plus the
  UTF-16 entity and billion-laughs cases and that no external DTD is fetched.
  The delegate is a local, single-use object kept alive past `parse()`, and the
  two concurrent renders each make their own parser.
- **AC2 in the tests is not weaker.** `meetsAC2` now requires the file's form to
  equal `macOSForm`, headroom above 1, and, in the ISO form, ImageIO's ISO
  reading. On macOS 27 or later `macOSFormIsAccepted` pins `.iso`, so every
  call that used to check `iso && headroom > 1` checks that and the form. A
  refused Core Image file makes `macOSForm` nil, and every HDR file then fails.
  The XMP form's "no ISO 21496-1 data" is what `.xmp` means. Pinning ISO at
  `>= 27`, wider than AC2's "27.2.1", fails loudly on a later release that
  changes, which matches the PRD's "requirements go by what macOS writes".
  `strippedOfGainMap` removes the MPF and any ISO segment, so AC3 and AC8 work
  in both forms.
- **AC19 through the job (`gainMapPictureHoldsNoMetadata`).** The ISO branch is
  unchanged: no APP1 or APP13. The XMP branch requires exactly one APP1, the
  packet, and no other APPn or COM except the profile. It reads the packet's
  properties with ImageIO's parser (independent of the product's) and checks
  them against AC19's twelve. The value text search runs in both forms.
- **Tests not weakened.** No tolerance, pin, gate or skip changed.
  `GainMapFormTests` has no availability gate (only `xmpFormReadsBack`'s
  `#available(macOS 26, *)` around Core Image's HDR read). The two `return`s
  after `Issue.record` record failures. No golden was touched.
- **Determinism.** `GainMapFormTests` builds every input from fixed bytes and
  ImageIO encodes of a flat gray picture, with no timing, randomness or shared
  state. That structural argument holds, and I accept it. My 10 of 10 runs only
  rule out a rate above about 30%, so the argument carries the claim.
- **User guide (O1).** One sentence, as the default asks: on releases where
  macOS writes no ISO 21496-1 gain map (seen on 26.7.2), the file describes it
  in XMP only, and apps outside Apple's may show it in SDR, untested. Nothing
  appears in the sheet, Activity or `photocli`. `status.md` records AC15 and
  AC18 as ISO-only and O5 as untracked.
- **Concurrency, strings, dependencies.** No new main-actor work, no
  `@unchecked Sendable`, no UI string (refusal reasons never reach the UI:
  `ExportRenderer` maps every attach failure to `hdrFailed`), no brand value or
  persisted name, no migration, no pipeline bump, no new package
  (`XMLParser` is Foundation).

**Can the XMP-only form plausibly read back as a gain-map photo?** Yes, but it
is not shown yet. Core Image's own primary on 26.7.2 holds JFIF, Exif, the MPF
index and a profile, and no gain-map XMP. So ImageIO finds the map through the
index and the gain map picture's own XMP (`apdi:AuxiliaryImageType …
aux:hdrgainmap`), and path B keeps both. The diagnostic read Core Image's and
ImageIO's own files of that form back on 26.7.2 with the stated headroom, and
an ImageIO-written one within 0.0016 stops. `xmpFormReadsBack` reads a
hand-built XMP-only file back here, on 27.2.1. Not measured anywhere: the
assembled file on 26.7.2, where the primary also holds the export's XMP and
IPTC. CI run 46308386047 is that measurement (O2: a miss goes to the owner).

New findings: two nits (C9, C10), no blocker. Verdict: code review has nothing
blocking. The branch can go to QA once CI on macOS 26 is green. A red run there
goes to the engineer first and, under O2 and O3, to the owner. Fixing C9 or C10
is the engineer's choice; if either is fixed, the change comes back here.
`/security-review` should run again on this diff: it adds a parser of
untrusted XML.

### Eighth pass, C9, C10, AC19 in the ISO form, ruling 18 (4b38d70..2f7055e)

2026-11-29. Reviewed: 2f7055e, the one commit since the seventh pass:
`ExportRenderer.swift`, `GainMapAttachment.swift`, `GainMapXMP.swift`,
`GainMapAttachmentTests.swift`, `HDRExportJobTests.swift`, `docs/USER_GUIDE.md`
and `status.md` (step 4). Read against the PRD as revised the same day (R8, R11,
AC8 with ruling 18, AC19, O3, O6).

Build and tests, macOS 27.2.1: `swift build --build-tests` clean; the CI
toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/…
--scratch-path .build-xcode26.3`) `Build complete!`. `swift test --filter
"HDRExport|GainMap"`: 70 tests in 9 suites passed (63 s). CI run 46311290885 for
2f7055e (macOS 26) was in progress when I looked, so nothing here says how the
tightened reader or the `Headroom` value check behave there.

| # | Result | Commit | Note |
|---|---|---|---|
| C9 | Fixed | 2f7055e | Each of my three probes is now refused with its own reason, and `refusesEverythingElse` has them (a wrapper `id` other than the standard one, text after `end`, `x:xmptk="Pat Doe, Probetown"`, UTF-16 with and without a byte order mark and a `SYSTEM` document type), plus a declaration naming UTF-7 or UTF-16, bytes that are not UTF-8 and a trailing NUL. The order is sound: UTF-8 validation and the NUL check come before the `<!` search, so the byte search sees what `XMLParser` parses. libxml2 can only switch away from UTF-8 on a byte order mark that is not UTF-8's (invalid UTF-8), on NULs (refused) or on a declaration (only `UTF-8` passes). EBCDIC's `<?xm` is invalid UTF-8, and a test covers it. The doc comment now lists what is checked. One gap in the toolkit check is C12. |
| C10 | Fixed | 2f7055e | The constant is `macOS26CollapsedPacket`, documented as not verbatim, its 1,005 bytes pinned. ImageIO's indented form (`macOS27IndentedPacket`, 1,156 bytes, pinned) is accepted. `acceptsTheGainMapsOwnDescription` also reads whatever this Mac's `CGImageMetadataCreateXMPData` writes for the same twelve properties, so on CI it reads macOS 26's serialization. The 2 unexplained bytes are still unexplained. But CI run 46308386047 (54514a6) accepted the real packet, and status.md's argument holds that 2f7055e's extra checks can't refuse it: the collapsed print has no declaration, no `xpacket`, and the toolkit name `XMP Core 6.0.0`; a whitespace collapse can't hide any of those; and a NUL failed `XMLParser` before. A leading UTF-8 byte order mark is the one invisible prefix the print would keep, and it is allowed. |
| PM ruling (AC19, ISO form) | Done | 2f7055e | `checkPicture` runs in both forms. In the ISO form the gain map picture may hold one ISO 21496-1 APP2, ICC APP2s and SOFn/DHT/DAC/DQT/DRI, and nothing else. Eight new refusals cover it, each for its named reason: XMP with only AC19's twelve, Exif, IPTC, a comment, JFIF, APP3, an index, a second ISO segment. `gainMapPictureBreakingAC19Fails` shows it through the real `ExportJob`: `iso.heic` and `apple.jpg` fail `hdrFailed`, `plain.jpg` is written, and nothing is hidden or left behind. Its control (the same built source without the extra segment) is written, with that exact gain map picture. Content inside the ISO segment is not checked (C11). |
| Ruling 18 (`Headroom`) | Done, narrower than ruled | 2f7055e | See below. |

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C11 | Nit | `Sources/PhotoCore/Export/GainMapAttachment.swift:215-219` (and the doc comment `:18-20`, `:197-203`) | In the ISO form, AC19 is now enforced segment by segment, but the ISO 21496-1 segment in the gain map picture is checked by its identifier only. It has no size bound, unlike the primary's marker (`isoMarkerLimit`, 256), and its content is not checked. The XMP form, by contrast, checks every byte of its description since C9. | By code reading: a gain map picture whose ISO APP2 is `urn:iso:std:iso:ts:21496:-1\0` followed by 60 KB that includes "Pat Doe Probetown" passes `checkPicture(.iso)` and is appended to the export unchanged. Core Image writes 93 bytes today and gets no photo metadata on this path, so nothing leaks now. If a release did write such a segment, the export would carry it where AC19 says the export enforces "no value from the photo's metadata". ISO 21496-1 metadata is a fixed binary layout: a version header, flags, two headrooms, then at most three channels of five rationals, about 150 bytes in all. Suggested fix: refuse an ISO segment in the gain map picture over `isoMarkerLimit` (256 bytes), with a refusal case. Or let the comment say the segment's content is carried unchecked. | Untrusted input checked as claimed (R8, AC19) |
| C12 | Nit | `Sources/PhotoCore/Export/GainMapXMP.swift:179-185` (`isToolkitName`), comment `:23-24` and `:176-178` | The version check compares `Character`s with `("0"..."9").contains`. That is a lexical range over grapheme clusters, so a digit followed by any number of combining marks counts as a digit. The comment says "a version of digits and dots". C9 suggested "printable ASCII". | Scratch probe of the function as committed: `XMP Core 6\u{301}.0.0` is accepted, and so is `XMP Core 1` followed by all 112 combining marks U+0300 to U+036F, then `.0` (236 UTF-8 bytes, `name.count` 12). A character reference (`6&#x301;`) gets the same marks in through `XMLParser`. Combining marks cannot spell a name or a place, so this is not a channel for the photo's text. But the check is wider than its comment says. Suggested fix: `$0.isASCII && $0.isNumber`, or compare unicode scalars, plus a test case. | Comments say what the code does |

**Could the tightened reader refuse what macOS writes?**

- **26.7.2, XMP-only form:** no, by the C10 argument above. The live
  serialization test also feeds macOS 26's own ImageIO output through the reader
  on CI.
- **27.2.1, ISO form:** what Core Image writes in the gain map picture (ISO
  segment, profile, DQT, DRI, SOF0, DHT) is inside the whitelist. Every job,
  fidelity and attachment test passes here through `checkPicture(.iso)`,
  `apple.jpg` (Apple maker data) and the GPS/Exif/IPTC master of
  `gainMapPictureHoldsNoMetadata` included.
- **Not checked:** real iPhone files. No `GAINMAP_SAMPLES` or `ULTRAHDR_SAMPLE`
  path is set here. The gain map picture comes from Core Image's encode of our
  own render, so its segments shouldn't depend on the original. If a real file
  is refused, the photo fails loudly as `hdrFailed` (R11); it is never written
  in SDR or carried wrong.

**Is macOS 27 output unchanged?** Yes, by structure. The ISO branch adds only a
check that throws. `versionMarker`, `index` and `gainMap` are taken from the
same ranges as before, and `attach` is untouched. The engineer's before-and-after
capture of 32 exports agrees.

**Is the `HDRFault.gainMapSource` hook unreachable from shipped paths?** Yes.
`ExportModel.hdrFault` is set only by `DebugExportCommands` (`on` gives
`.hdrFailed`, `nogainmap` gives `.noUsableGainMap`, anything else gives nil).
`photocli export` (`LibraryCommands.swift:387`), the publish paths and
`ExportSettingsEditor` build `ExportRenderer` without a fault, and PhotoBench
builds one with no fault. The case is `public` only because the enum is (PhotoApp
uses it). The attached data still goes through `GainMapAttachment.attach`, so
the test exercises the product's own refusal, not a shortcut.

**Is `Headroom` accepted more widely than ruled?** No, more narrowly.

- `unexpectedAdditions` allows `Headroom` only when `GainMapParts(file).form ==
  .xmp`. That form occurs only where macOS writes no ISO data; on macOS 27 or
  later `macOSFormIsAccepted` pins `.iso`, so it can't arise there. Any other
  added key still fails. An unreadable form (nil) is strict, and so is an SDR
  file, whose `GainMapParts` throws.
- A macOS 26.x that wrote ISO and still reported `Headroom` would fail the test.
  That is narrower than ruling 18's "on macOS 26", and under O3 such a failure
  goes to the owner.
- The key is removed from `read` only after the check, so nothing else is
  hidden. `headroomOnlyInTheXMPForm` covers both branches on fixed dictionaries.

**Could the value check fail on a legitimate value?** The check is a finite
`NSNumber` of at least 1. The only run so far (46308386047) logged the key and
not its value. The diagnostic read the fixtures' headrooms as 2, 2.35352 and 4.
If ImageIO reports `Headroom` linearly, that is at least 2. If it reports it in
stops, that is 1, 1.23 and 2. Either way the job fixtures pass. It could fail
only for an XMP-form source with a headroom under 2 reported in stops, and the
job tests have none. A `CFBoolean` would bridge to `NSNumber`. That could only
let a value through, not refuse one, and ImageIO doesn't report this key that
way. CI run 46311290885 is the first test against a real value. A failure there
is an O3 question for the owner, not a test to loosen.

Checked and fine in this pass:

- **No weakened test.** The rename leaves every earlier refusal and acceptance
  case in place with the same expected reason, and `refusesEverythingElse` grows
  from 36 to 59 cases. `expectSameMetadata` in the ISO form is exactly the old
  `added.isSubset(of: gainMapKeys)`. No tolerance, pin, gate or golden changed,
  and nothing was skipped.
- **`hasPlainDeclaration` and `pseudoAttributes`.** Whitespace before `<?xml`
  makes libxml2 fail the parse, so it is refused. A declaration with no `?>` is
  refused. `<?xml-…` falls to the PI check (refused). `pseudoAttributes` can't
  loop forever, because every pass consumes input or returns.
- **Wrapper state.** "Opening" means before the first element. A begin after
  the XMP, an end before it, or a second of either is refused, and PIs inside
  the root are still refused.
- **Determinism.** The new `GainMapFormTests` cases are fixed bytes and ImageIO
  encodes of a flat gray picture, as before. `gainMapPictureBreakingAC19Fails` is
  the existing job harness with a fixed source, with no timing or shared state.
  That structural argument carries the claim; I made no repeated runs this pass.
- **User guide.** The added sentence matches R8, R11 and AC19 (the photo fails,
  it is never written in SDR).
- **Strings, concurrency, dependencies.** No UI string (refusals map to
  `hdrFailed`), no main-actor work, no `@unchecked Sendable`, no new package. No
  migration, no pipeline bump, no golden touched. `String(validating:as:)` needs
  macOS 15, the app's minimum, and the CI toolchain builds it.

New findings: two nits (C11, C12), no blocker. Verdict: C9 and C10 are fixed, the
product manager's ISO-form ruling and ruling 18 are built as worded (ruling 18
more narrowly), and nothing blocks QA once CI run 46311290885 on macOS 26 is
green. A red run there goes to the engineer, and under O3 a `Headroom` value
issue goes to the owner. Fixing C11 or C12 is the engineer's choice; either fix
comes back here. The separate `/security-review` of this diff should look at
C11 and C12 too: both are about what text an untrusted gain map picture can carry.

### Ninth pass, C11, C12 and security review L2 (84feeea..a0bac7b)

2026-11-29. Reviewed: a0bac7b, the one commit since the eighth pass:
`GainMapXMP.swift` (`nonASCII`, `isToolkitName`, the doc comment),
`GainMapAttachment.swift` (`isoMetadataLimit` in `checkPicture`),
`GainMapAttachmentTests.swift` and `status.md` (step 5). Read against
`security-review.md`'s second review (L2) and my predecessor's C11 and C12.

Build and tests, macOS 27.2.1: `swift build --build-tests` clean. `swift test
--skip-build --filter "HDRExport|GainMap"`: 70 tests in 9 suites passed (63 s).
CI for a0bac7b (macOS 26) was running and I did not wait for it.

| # | Result | Commit | Note |
|---|---|---|---|
| C11 | Fixed | a0bac7b | `checkPicture(.iso)` refuses an ISO 21496-1 segment longer than `isoMetadataLimit` (256 bytes, the whole segment, measured as `isoMarkerLimit` measures the marker). From the layout: a version header (4), flags (1), two headrooms (16) and five rationals per channel (40). With the 28-byte identifier and 4 bytes of marker and length, that is 93 bytes for one channel, which is what 27.2.1 writes and what the test's `isoMetadata` pins, and 173 bytes for three. Both are under the bound. Two refusals have pinned reasons (a 60,109-byte segment holding text, and 257 bytes). One acceptance runs exactly 256 bytes through `attach`, so the bound is inclusive. The doc comment says the content is not read. 26.7.2 writes no ISO data, so the bound can't apply there. |
| C12 | Fixed | a0bac7b | `isToolkitName` compares unicode scalars against ASCII `0` to `9`. My scratch probe of the committed function: `XMP Core 6.0.0` and `XMP Core 10.12` are accepted. Refused: `6\u{301}`, a trailing `\u{301}`, U+0666 and the fullwidth U+FF16. The same probe against 2f7055e accepted both combining-mark forms. The packet rule below also refuses the mark's bytes and `&#x301;` before the parse. |
| L2 (security review) | Fixed, confirmed here | a0bac7b | `GainMapXMP.nonASCII` runs after the UTF-8 and NUL checks and before the declaration and `<!` checks. It refuses any `&#` and any byte above 0x7F, except a UTF-8 byte order mark at offset 0 or right after `<?xpacket begin=` and a quote. I compiled the reader alone (`swiftc -O`, scratch folder) and re-ran the security review's probes. Each U+FEFF-prefixed twin is now refused, and each was accepted (12 properties) by 2f7055e's reader: `GainMapMax` (offset 158), `x:xmptk` (36) and `rdf:about` (145). So is the namespace-well-formed variant, with the BOM-prefixed prefix declared (offset 164). Attempts to use the two allowed BOM places are refused too, though not always by this function. A begin PI after the XMP is refused by the wrapper state, the bytes inside an attribute value fail the parse (111), and inside text they are a PI. Two leading BOMs are refused at offset 3, and a second BOM inside `begin` at offset 20. A `&#x31;` that would have parsed as the digit `1` is refused. A `<` can't stand in a value or in text, so the wrapper exception can't hide a name, which matches the comment. The comment says what the code does. |

**Could ASCII-only refuse what macOS 26.7.2 writes?** No. I checked status.md's
argument against the log itself (`gh run view 46304172577 --log`). The
diagnostic's `collapsed` (55289f4) splits on the four `Character`s space, LF, CR
and tab, so it removes only ASCII bytes. A CR LF pair, a space with a combining
mark, or U+00A0 would have been kept, and an invalid byte would print as U+FFFD.
The five gain-map packet prints (log lines 5434, 5738, 5843, 5929, 6026) are
1,005 bytes each. They have no byte above 0x7F, no `&` at all, no `xpacket`
wrapper and no declaration, and the toolkit name is `XMP Core 6.0.0`. The log
keeps non-ASCII bytes: every GitHub log line starts with an EF BB BF, which also
shows that a BOM in the packet would have survived. The one non-ASCII print is the
416-byte cut-short print of another packet, and its bytes are the "…". The
packet's APP1 length printed beside it is 1,189, so the real packet is 1,158
bytes: those 1,005 ASCII bytes plus ASCII whitespace. The argument holds, and the
live-serialization case in `acceptsTheGainMapsOwnDescription` feeds macOS 26's
own `CGImageMetadataCreateXMPData` output through the reader on CI. The CI run of
a0bac7b is the first to run this reader there. A red run goes back to the
engineer and is not to be loosened.

**Is macOS 27 output unchanged?** Yes, by structure. The commit adds only checks
that refuse. `attach`, the ranges it copies and `patch` are untouched. The 27.2.1
packet (indented, CR LF and tab variants in my probe) and its 93-byte ISO segment
pass, and every job and fidelity test passes here through both new checks.

**No weakened test.** The test diff is 48 added lines and none removed. Every
earlier refusal keeps its pinned reason, `refusesEverythingElse` grows from 59
to 69, and no tolerance, pin, gate or golden changed. The new cases are fixed
bytes with no timing or shared state, so the structural argument carries
determinism and I made no repeated runs.

Checked and fine: `nonASCII`'s indexing (`at >= 17` before the wrapper slice;
a cut-short BOM is refused), its cost (one linear pass over at most 65,504
bytes), and the refusal's offset and hex. No UI string, no concurrency change,
no new package.

New findings: none. Verdict: C11, C12 and L2 are closed, nothing refuses
what 26.7.2 or 27.2.1 writes on the evidence, and nothing blocks QA once CI for
a0bac7b on macOS 26 is green. The working tree has an uncommitted edit to
`security-review.md` that is not mine. Whether L2 is closed in that file is
the security reviewer's call.

### Tenth pass, QA Q9 and Q10 (a0bac7b..1383ba8)

2026-11-29. Reviewed: 1383ba8, the one code commit since the ninth pass (6c252fe
and 9a3cab1 are docs): `GainMapAttachment.swift` (`checkRestartTable`, the new
`JPEGScan`, `checkPicture`, doc comments), `GainMapAttachmentTests.swift`,
`HDRExportJobTests.swift` and `status.md` (step 6). Read against `qa.md`'s Q9 and
Q10. Passes seven to nine missed Q9: they checked every claim on pictures of at
most 1600 x 1200, and the ninth said "nothing refuses what 26.7.2 or 27.2.1
writes on the evidence". That was wrong for any picture of 3,000,000 pixels or
more. So this pass checked behavior at real sizes itself and did not rely on the
engineer's small-file measurements.

Build and tests, macOS 27.2.1 (M4 Pro): `swift build --build-tests` clean. The CI
toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/… --scratch-path
.build-xcode26.3`) printed `Build complete!`. It was already up to date at this
code. `swift test --filter "GainMap|HDRExport"`: 76 tests in 9 suites passed
(64 s). The seven new and changed tests passed 10 of 10 times (4.5 to 4.8 s each).
CI run 46320101992 (1383ba8, macOS 26) was still running at the end of this pass
and I did not wait for it. It is the first measurement of a large picture on
macOS 26: the first time the XMP-only form meets whatever 26.7.2 writes at 12 MP
and 48 MP, and the first 48 MP export on the runner's memory and virtual GPU.

| # | Result | Commit | Note |
|---|---|---|---|
| Q9 (QA) | Fixed, confirmed here | 1383ba8 | See "Core Image's real output" below. Every picture Core Image wrote here from 2000 x 1500 to 150 MP is accepted, its table checked entry by entry, and the gain map picture is carried byte for byte. |
| Q10 (QA) | Fixed, confirmed here | 1383ba8 | Real-size tests through `attach` and through `ExportJob` (12 MP ISO HEIC, 3025 x 4033 Apple-only JPEG, 400 x 8201 both-maps JPEG, 48 MP ISO HEIC; Display P3 at 0.9, sRGB at 0.5). Each export is checked for AC2, AC3 byte for byte and AC19, the table must be present on 27 or later, and the other form is checked on the same real picture. These tests fail with a0bac7b's rule: see below. One gap is C13. |

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C13 | Nit | `Tests/PhotoCoreTests/GainMapAttachmentTests.swift:61-97` (`realSizesAttach`, the `(400, 8201)` case), `HDRExportJobTests.swift:343-366` (`tall.jpg`) | Both tests' titles say "a tall one with over 1,024 restart markers", and status.md calls 400 x 8201 "the modulo case". Nothing asserts that Core Image's real file has more than 1,024 markers, or that its table lists fewer markers than the scan holds. The only checks that assert the modulo layout are the byte-built `restartTableIsAccepted` and `scanWalkIsBounded`, and those tables follow the engineer's model of the layout, not Core Image's bytes. | My probe of Core Image's file at 400 x 8201 on 27.2.1 found 1,025 markers with a count of 1, so the case is covered today. Two changes could stop that while every test still passes: a fixture or the export resizing the tall photo, or Core Image setting restarts every 16 rows. Then the "table that doesn't list every marker" path would no longer run on real Core Image output. Suggested fix: in the `(400, 8201)` case, assert `JPEGScan(…).restartCount > 1024`, and on macOS 27 or later assert that the table's count is less than that. | Tests check what they claim |

**Core Image's real output, measured here.** I wrote a scratch probe:
`GainMapAttachment.swift` and `GainMapXMP.swift` as committed, compiled with
`swiftc -O` beside a driver. It makes Core Image's `.hdrImage` JPEG the way
`ExportRenderer.gainMapSource` does: the Metal context, the extended linear
Rec. 2020 working space, RGBAh, and no quality option, so the export's quality
never reaches this file. It then runs `GainMapParts` on that JPEG. I ran 36
pictures on top of the engineer's 70:

- **Sizes:** 2000 x 1500, 1733 x 1732, 4032 x 3024, 4031 x 3023, 3025 x 4033,
  8064 x 6048, 6048 x 8064, 14142 x 10607 and 10607 x 14142 (150 MP), 12000 x 250
  and 250 x 12000.
- **Around multiples of 1,024 markers:** 400 x 8192, 8193, 8200, 8201, 16384,
  16385, 16393, 24577 and 40000, and 400 x 65000, the tallest a JPEG allows,
  with 8,124 markers.
- **Pixels and headroom:** sRGB and Display P3; noise, flat, and strongly colored
  at headroom 8; headroom 1.5, 3 and 8.

Results:

- **Accepted, and the table is the documented one.** All accepted, in the ISO
  form. Every one of 3,000,000 pixels or more has exactly one APP10 `AROT`
  (1732 x 1732 and 1999 x 1500 have none). The segment is 16 x ceil((14 + 4 x
  markers) / 16) bytes in every case. The count is the markers modulo 1,024 every
  time, through four wraps: 1023→1023, 1024→0, 1025→1, 2047→1023, 2048→0,
  2049→1, 3072→0, 4999→903, 8124→956.
- **One scan, then the end.** In every file the scan ends at the picture's last
  two bytes, and nothing follows.
- **One restart marker per row of 8 x 8 blocks** of a full-size gain map.
- **Every case fits the payload bound.** The bound holds with room: Core Image's
  payload is at most 25 + 4m bytes, and the bound is 30 + 4m.

The JFIF pictures (1 x 1, 3 x 100, 6 x 2, 17 x 1) are RI-E4, refused as at
a0bac7b and not changed by this commit. The ruling on them is separate.

**Hostile input, time and memory.**

- **Time.** `GainMapParts` takes 0.045 s on the 82 MB gain map picture of a
  150 MP noise picture (real photos' maps are far smaller). On a hand-built
  200 MB scan of nothing but `FF Dn` pairs (100 million markers), `JPEGScan`
  takes 0.24 s and keeps 16,384 offsets. On 200 MB of `FF` fill bytes it takes
  0.08 s. A 16,380-entry table is checked in 34 µs.
- **The walk.** It is linear: the fill loop and `at = next + 1` never revisit a
  byte. Every index is checked before it is read. Trimming in batches keeps the
  offsets array below 32,768 entries.
- **Integer arithmetic.** `count` is a 32-bit value compared with `markers`
  before `10 + 4 * count` is formed, and `markers` is at most half the picture's
  size, so nothing overflows `Int`. `count <= last.count` can't be reached past
  the payload bound, but it is a correct guard.
- **Memory.** The walk copies the picture into an array once more (`[UInt8](data)`,
  as `JPEGSegments` already does). That is a transient copy the size of the gain
  map picture: 82 MB at worst here, next to an export that already holds
  gigabytes.

**Can the table or the scan carry text (AC19)?**

- **The table.** The header is fixed. Each entry must equal the offset of a
  marker in the picture's own scan, and every byte after the entries must be
  zero. That leaves two free numbers, the count (0 to the number of markers) and
  the zero padding's length (bounded), about 20 bits in all. That is not text,
  and nothing about the photo.
- **After the coded data.** The walk now refuses anything after the coded data
  but restart markers and a final end of image: Exif, a comment, a second scan,
  bytes after an early EOI. Before this commit that region was carried unread.
- **Inside the coded data.** The entropy-coded data itself can hold any bytes.
  That is the gain map's own pixels, which Core Image encodes from our render,
  as before; AC19 is about metadata segments.
- **Logging.** A refusal now logs (`privacy: .public`) up to 26 bytes of the
  payload, or 8 bytes after a stray marker, as hex. `name(in:)` already logs up
  to 40 characters of an APPn identifier, so this is the existing practice. The
  security review may weigh it.

**Equal to f50607d at large sizes, and SDR unchanged.**

- **By structure.** From f50607d to 1383ba8 the product changes are refusal
  checks that either throw or pass, the XMP-only branch (never taken on 27.2.1,
  where Core Image writes ISO), and the test-only `HDRFault.gainMapSource` hook.
  `attach`, `patch` and the ranges copied are as they were: `versionMarker` is
  the first primary ISO segment, as before, and `index` and `gainMap` come from
  the same ranges. So every accepted source gives f50607d's bytes.
- **Measured.** The engineer's 66 of 66 files are equal to f50607d's, with 30
  large HDR files among them, 150 MP excluded.
- **SDR.** The SDR path never calls `attach` (`ExportRenderer.write`, the `else`
  branch), so SDR output can't change. That agrees with QA's B12.

**Do the new tests fail at a0bac7b?** Yes. I checked in a scratch copy (`git
archive` of 1383ba8). `GainMapAttachment.swift` there had a0bac7b's
`checkPicture`, with no `AROT` case and no scan walk. `JPEGScan` and
`checkRestartTable` were kept but not called, so `scanWalkIsBounded` compiles. I
ran the new and changed tests: 14 tests in 3 suites, 32 issues, which matches
status.md's count.

- `restartTableIsAccepted`: 8 issues, each table refused.
- `refusesEverythingElse`: 14 issues, the 5 scan sources accepted and 9 table
  sources refused for another reason.
- `realSizesAttach`: 3 issues, one per size.
- `realSizesAreWrittenInHDR`, `largePhotoIsWrittenInHDR` and
  `otherFormAtRealSizeThroughTheJob`: `hdrFailed`.
- `scanWalkIsBounded` passed, as expected.

Every refusal pins its reason as a substring, so a mutation that drops one check
makes that case either accepted or refused for another reason. Either way it
fails.

**No weakened test.** The test diff adds 417 lines and removes none.
`refusesEverythingElse` grows from 69 to 84 cases. No pin, tolerance, gate or
golden changed, and nothing is skipped.

**Determinism.** The structural argument holds. The inputs are Core Image's
encode of fixed generator images, fixtures with fixed seeds and byte-built
sources. Acceptance is a function of the bytes, and the job comparisons are
within one run at metadata None, so the #302 record order can't apply. There is
no timing, randomness or shared state. Ten clean runs rule out only a flake
rate above about 1 in 3, so the structural argument carries the claim.

**Checked and fine, otherwise:**

- **Restart markers with fill bytes.** `JPEGScan` measures such a marker at the
  `FF` just before it; Core Image writes none.
- **`FF FF 00`.** It is refused as a stray `FF00`, which is correct.
- **Indices.** The refusal's indices stay within the bytes.
- **Comments.** The doc comments now say what the code does (3,000,000 pixels,
  the modulo, the bounds). status.md's step 4 and step 5 claims ("No byte of
  27.2.1's output changed", "inside the rule") are marked false as worded and
  corrected in step 6.
- **Scope of the change.** No UI string, no concurrency change, no new package,
  no migration, no pipeline bump, no golden.

New findings: one nit (C13). Verdict: Q9 and Q10 are fixed. Nothing I could make
Core Image write on 27.2.1 is refused, from 2000 x 1500 to 150 MP and to the
tallest JPEG, apart from RI-E4's tiny pictures. Large HDR exports are again byte
for byte f50607d's. Nothing blocks QA once CI run 46320101992 on macOS 26 is
green. A red run there is a finding for the engineer, not a test to loosen. If
26.7.2 writes the table in another layout, the refusal names it. Fixing C13 is
the engineer's choice.

### Eleventh pass, RI-E4, C13 and CI run 46320101992 (fa54f05..0930a91)

2026-11-29, claude-opus-5-5. Reviewed: 0930a91, the one commit since the tenth
pass: `GainMapAttachment.swift` (`jfifIdentifier`, `coreImageJFIF`, the APP0
case in `checkPicture`), `GainMapAttachmentTests.swift`, `HDRExportJobTests.swift`
and `status.md` (step 7). Read against the PRD's AC19 and its RI-E4 revision
(`gh issue view 286`). Also read, for the CI failure: `GainMap.read`,
`eligibleSource`, `hasGainMap`, `PreviewGenerator.hasHDREncoding`,
`ExportRenderer.export`, `ExportJob.export` and the run's log.

Build and tests, macOS 27.2.1 (M4 Pro): `swift build --build-tests` clean.
`swift test --filter "GainMap|HDRExport"`: 79 tests in 9 suites passed (64 s),
the three new RI-E4 tests among them. The narrower filter passed 35 tests in 3
suites.
CI run 46323628703 (0930a91) was in progress when this pass ended; I did not
wait for it.

| # | Result | Commit | Note |
|---|---|---|---|
| RI-E4 | Done as ruled, confirmed here | 0930a91 | See "The JFIF rule" below. |
| C13 | Fixed, confirmed here | 0930a91 | `expectTableListsFewerThanTheScan` counts the markers with the tests' own walk (`restartOffsets`), requires more than 1,024, and requires the table's count to be lower. On macOS 27 or later it runs in both places C13 named: `realSizesAttach` at 400 x 8201 and `tall.jpg` in `realSizesAreWrittenInHDR`. That is what I suggested. The titles now say "on macOS 27, checked there", which matches the gate. The count is read at `payload + 6..<10`. That is in bounds, because the picture already passed `checkRestartTable`, which needs at least 10 bytes. |

**The JFIF rule (`GainMapAttachment.swift:253-264`).**

- **The constant matches AC19.** `coreImageJFIF` is `FF E0 00 10`, `JFIF\0`,
  then `01 02 01 00 48 00 48 00 00`: 18 bytes, a length of 16, version 1.02,
  units 1 (dots per inch), 72 x 72, and a 0 x 0 thumbnail. AC19 says "exactly
  version 1.02, 72 x 72 dots per inch, no thumbnail and nothing after those
  fields". Nothing else is allowed.
- **It must be first, and only once.** The case applies only to an APP0
  whose payload starts with `JFIF\0`. `range.lowerBound == 2` means straight
  after the start-of-image marker with no fill bytes. `FF D8 FF FF E0` puts
  the segment at byte 3, and it is refused. A second copy cannot be at byte 2,
  so it is refused too. Any other APP0 (`JFXX`, or a payload shorter than 5
  bytes) still goes to `default` and is refused.
- **Bounds.** The comparison reads `picture[segment.range]`, a range that
  `JPEGSegments` has already checked to lie within the picture. The refusal
  shows at most 24 bytes of that slice. It adds no loop over input, no
  allocation sized by input and no arithmetic on input values.
- **Before this commit.** At fa54f05, `checkPicture` had no `0xE0` case, so
  every APP0 went to `default` and was refused. `coreImageJFIFHeaderIsAccepted`,
  `tinySizesAttach` (on 27, where Core Image writes the header) and
  `tinyExportIsWrittenInHDR` therefore fail without the fix. I showed this by
  reading the code, not by running the old build. status.md reports the same
  result from f50607d's segment rule.
- **What the refusal logs.** It logs at most 24 bytes of the JFIF segment as
  hex. That is less than the 26 bytes of an `AROT` payload already logged, and
  this picture is Core Image's encoding of our own render. It follows the
  practice the security review has already seen.
- **The refusal list.** The 10 new sources each pin their reason: the place,
  the length and the bytes. Mutations I tried by reasoning: drop the position
  check, and the three "after"/"twice" sources are accepted; compare the
  prefix only, and the "byte after", "text after" and "thumbnail" sources are
  accepted. Either way the test fails. No earlier pin was changed. The test
  diff removes 10 lines and weakens no assertion. They are two titles, a doc
  comment and `describe`'s APP0 formatting, which are reworded, three failure
  messages, now `explain`, and the refusal list's end, which is extended.
- **`expectOnlyItsOwnSegments`.** It now allows exactly the header, first,
  through the test's own copy of the 18 bytes, not the product's constant.
  `coreImageJFIFHeaderIsAccepted` checks that the two copies are equal.
- **Determinism.** The inputs are byte-built or are Core Image's encoding of
  fixed generator images. Acceptance is a function of the bytes, and the job
  comparison is within one run at metadata None. There is no timing,
  randomness or shared state, so the structural argument holds for the new
  tests.
- **A note for the product manager, not a finding.** The RI-E4 revision says
  "seen up to 5 x 2". The engineer measured the header at 6 x 2, 17 x 1, 50 x 1
  and 2000 x 1 too (step 7), and the code comment says 6 x 2. The rule does not
  depend on size, so nothing follows from this. The PRD's wording could be
  corrected at the next revision.

**CI run 46320101992: one `noUsableGainMap`, my reading.**

- **Where it comes from.** I agree with step 7. With `hdrFault =
  .gainMapSource(…)`, the only source of `noUsableGainMap` in
  `ExportRenderer.export` (line 125) is `GainMap.read(source)` of the original
  returning nil. That call comes before any render and before the attach
  source is used.
- **Nothing in this branch explains it.**
  - The test's library is new and in its own temporary folder.
  - The suite is `.serialized`, and the export writes elsewhere.
    `ExportNaming` never gives a master's name.
  - `GainMap.read` keeps no cache by URL. Its `CGImageSource` is made with
    `kCGImageSourceShouldCache: false`.
  - The only shared object is the static `ceilingContext`. `CIContext` is
    thread-safe, and `ceiling` returns `headroom` on any failure, never nil.
  - `hasHDREncoding` can only return false on a failure. That keeps the file
    eligible, so it cannot cause the nil.
  - The export job has no step that could swallow an error into this reason.
    `ExportJob.export` maps only `ExportRenderer.Failure.noUsableGainMap`.
  - So I find no concurrency, caching or job cause in the branch.
- **What makes it possible: `GainMap.read` folds read failures into "no gain
  map".** This is in `GainMap.read` (from #282), not in this branch. Its
  `guard` returns nil whenever the file passes `isReadableFile` but any of
  these gives nothing:
  - the image source, its type or its count. A process out of file
    descriptors, for example, gives a source with no type, while `access()`
    still says the file is readable.
  - either `CGImageSourceCopyAuxiliaryDataInfoAtIndex`, which decodes the gain
    map's pixels (HEVC for this HEIC).
  - `CIImage(contentsOf:)` of the map.
  - `CIImage(contentsOf:)` with `.expandToHDR`.

  The `headroom > 1` guard does the same. If the HDR decode's own gain map
  read failed and it fell back to the SDR picture, its `contentHeadroom` would
  be 1, and `read` would return nil. Any transient failure in one of these
  four decodes, on a runner already loaded, is reported as "this photo has no
  usable gain map". Possible causes include an allocation or decoder session
  refused, or descriptor exhaustion. The log shows the failure came after the
  48 MP export, with `HDRExportFidelityTests`' full-size decodes running beside
  it. That fits, but the log cannot show which step failed. So the cause
  remains unknown, and the engineer's diagnostic (`explain`/`readReport`,
  which reads again after the job) is the right next step. It tells a
  transient failure from a permanent one, but not which step failed inside
  the job.
- **Can users hit it?** Probably rarely, and safely. On a Mac under memory or
  descriptor pressure, an HDR export can fail a photo that has a gain map,
  with a misleading reason: "no usable gain map", which suggests turning off
  Include HDR. R11 holds: no SDR file is written in its place, and exporting
  again works. The same nil reaches the loupe through `GainMap.load`
  (`LiveRenderSession`, `LiveRegionRenderer`) and shows that visit in SDR,
  without HDR Failed. That is #282's behavior, also older than this branch.
- **Merge.** It does not block the merge, as long as CI on 0930a91 is green
  (or green on the workflow's one rerun). If it recurs, it becomes a finding,
  and the diagnostic's line goes with it. A follow-up issue is proposed in the
  report: "A gain map that fails to read is reported as 'no gain map'". The
  engineer's 98 clean local runs rule out a local rate above about 3%. That
  is stated correctly in status.md and says nothing about the runner.

**Security.** This delta only narrows acceptance. One fixed 18-byte string is
accepted at one fixed offset, compared on a range that is already
bounds-checked, and everything else is refused as before. There is no new
allocation, loop, arithmetic or path, and the refusal logs at most 24 bytes.
My reading covers it, and I don't think it needs another `/security-review`
pass. The three passes up to 1383ba8 cover the parser around it.

**Scope.** No UI string, no concurrency change, no new package, no migration,
no pipeline bump and no golden.

New findings: none. Verdict: RI-E4 is built as ruled and C13 is fixed. The
CI failure has no cause in this branch, and its likely enabler is in
`GainMap.read` (#282), proposed as a follow-up. Ready for QA's second pass
once CI on 0930a91 is green.
