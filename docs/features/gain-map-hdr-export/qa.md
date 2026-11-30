# Export gain-map photos in HDR: QA

Owner: qa-tester. Date: 2026-11-29. Step 4 of `docs/WORKFLOW.md`. Issue: #286.
Tested: fifth pass, `feature/gain-map-hdr-export` at 4b7c43d (code at 0930a91;
4b7c43d adds a review record only), on an Apple M4 Pro, macOS 27.2.1 (26B131),
SDK 27.2. Earlier passes: 5a20e94, 286ea5e, 9904807, 9a3cab1. "develop" below is
c610eca (`origin/develop`, read with `gh`); f50607d is the commit the owner
signed off. Both were built again for this pass, in scratch copies outside the
checkout.

## Verdict

**Passes. All 19 criteria pass: 17 by tests and scripts run in this pass, and
AC15 and AC18 on the owner's report about f50607d's files, which this build
writes byte for byte on this Mac. No finding is open. Q9 and Q10 are closed.**
CI on 0930a91 (macOS 26.7.2) is green.

**Signed off by the owner on 2026-11-29 at 493bdeb** (product code at 0930a91).
No check was named as left open and no problem was reported. P5 was not reported
on its own, and the comparison output given with the sign-off (6 files the same)
has sample-set file names: it does not show that any of the owner's iPhone
photos was exported (**Follow-up**). The next step is Ship (step 6).

**Is every file this build writes byte for byte what f50607d wrote?** On this
Mac, yes, apart from two things that also differ between two runs of f50607d
itself:

- the order of the IPTC records at metadata All and All except location (#302);
- a few edited photos (grain; crop with Straighten) can render a few levels
  differently from one run to the next, most easily under load (**Render
  variation**, B20). In 678 files exported side by side, 5 differed this way, all
  in one run of the edited set; three reruns of that set had none.

**Does any export f50607d wrote now fail?** None found: no failure in any run
of this pass, and 15,488 pictures written by Core Image from 1 x 1 to 268
megapixels are accepted by both builds with identical output (B16 to B19).

Both statements are about macOS 27.2.1. On macOS 26 f50607d wrote no HDR file
at all, so there is nothing to compare there; CI covers it.

Fourth pass, for the record: did not pass at 9a3cab1 (Q9, every HDR export of
3,000,000 pixels or more failed; Q10). 1383ba8 and 0930a91 followed.

### This pass, at 4b7c43d

| Run | Result |
|---|---|
| `swift build --build-tests` | Succeeded (already built; no warning printed) |
| `swift test` | **1728 tests in 234 suites passed** (117 s). Suites that need a sample named in the environment are skipped |
| `ULTRAHDR_SAMPLE=<public Ultra HDR sample> swift test --filter HDRExportFidelityTests` | **8 tests passed** (116 s). Worst AC4 0.0134 stops (synthetic ISO, sRGB); the sample's own AC4 0.0028 to 0.0107, AC16 0.0025 to 0.0027, AC6 0.0033, AC5 chroma 0.00000 |
| The new large and tiny tests against the unfixed check (B21) | 9 of 10 failed, 54 issues; the tenth calls the new walk directly |
| `Scripts/build-app.sh` | Built and signed (SDK 27.2); the checks ran on a re-identified copy |
| CI, run 46323628703, 0930a91 | **Success**, first attempt, both jobs, macOS 26.7.2: 1728 tests in 234 suites passed (527 s), no signal 11 retry. Worst AC4 there 0.0137, AC16 0.0683 (Apple only, exempt). The `noUsableGainMap` of run 46320101992 (#320) did not recur; it stays unexplained |
| CI toolchain build on this Mac | Not run by QA; CI above is that toolchain |

## Acceptance criteria

Test suites are in `Tests/PhotoCoreTests/`: Fidelity =
`HDRExportFidelityTests`, Job = `HDRExportJobTests`, Rules =
`HDRExportRuleTests`, Attach = `GainMapAttachmentTests`, Forms =
`GainMapFormTests`. Every test named passed at 4b7c43d in the full suite.
B-numbers are under **Black-box checks**, S- and D-numbers under **Scripts**.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 | Script | B18: HDR off, 678 files against develop's (664 equal, 14 in IPTC order only) and against f50607d's (665 and 13); SDR files with HDR on likewise | Pass |
| AC2 | Test, Script | Job `onlyPhotosWithHDROnGetAGainMap`, `realSizesAreWrittenInHDR`, `largePhotoIsWrittenInHDR`, `tinyExportIsWrittenInHDR`; Attach `macOSFormIsAccepted`, `realSizesAttach`, `tinySizesAttach`. B22: all 647 HDR files checked read back with an ISO gain map and headroom above 1, up to 150 megapixels and down to 1 pixel. B18, D4. XMP-only half: CI | Pass |
| AC3 | Test, Script | Job `keepsTheSDRExport`, `realSizesAreWrittenInHDR`. B18: HDR files with the gain map taken out equal the SDR export of the same run; the 2 exceptions are the render variation (B20) | Pass |
| AC4 | Test | Fidelity `readsBackAsTheReference` (24 synthetic cases; 6 more with the real Ultra HDR sample at full size) | Pass |
| AC5 | Test, Script | Job `sameFileWhateverTheLoupeShowed`, `sameFileWhateverTheDisplay`; Fidelity `blackAndWhiteStaysGray` (sample included). D7: SDR display, HDR display and HDR hidden give one SHA-256 | Pass |
| AC6 | Test | Fidelity `watermarkKeepsItsBrightness` (sample included) | Pass |
| AC7 | Test, Script | Job `ruledOutWritesSDR`; Rules `availability`, `commandLineObject`. B18 (TIFF, Adobe RGB, ProPhoto RGB: every file written, none with a gain map), D5, D6 | Pass |
| AC8 | Test, Script | Job `keepsTheSDRExport`, `iptcBlockKeptThoughImageIODoesNotReadIt`, `headroomOnlyInTheXMPForm`. B23: 64 pairs (8 x 6 to 48 megapixels), nothing added or changed in ImageIO's reading, missing only what AC8 lists | Pass |
| AC9 | Test, Script | Job `mastersAndStop`, `mastersByLinkAndByContent`, `stoppedMidwayLeavesOnlyWholeFiles`, `failedHDRWritesNothing`, `neverReadsBackTheDestination`. D6, D9 | Pass |
| AC10 | Test, Script | Rules `notice`; D5, D6 | Pass |
| AC11 | Test, Script | Job `failedHDRWritesNothing`, `originalWithoutAGainMapFails`; Rules `activityReport`. D6 | Pass |
| AC12 | Test, Script | Rules `presets`; D8 (a preset saved with HDR restores it) | Pass |
| AC13 | Test, Script | Job `commandLine`. B18: `photocli export` reports the HDR files, large ones included | Pass |
| AC14 | Test, Script | Job `publishingStaysSDR`; Rules `publishing`. D8: with the HDR preset the sheet says SDR; the 6 publish records' digests equal f50607d's app's. Against develop's: S6 and S7 at 5a20e94, publishing code unchanged since | Pass |
| AC15 | Person | Owner's report of 2026-11-29 ("Both done"), about f50607d's files. Carried: same bytes (B18, D4) | Pass (carried) |
| AC16 | Test | Fidelity `statesTheOriginalsHeadroom`, `appleOnlyMapsAreFittedByAnotherRule` (sample included) | Pass |
| AC17 | Test, Script | Job `keepsTheSDRExport`; B18 at quality 0.3, 0.9 and 1.0: the HDR file's base is the SDR export's | Pass |
| AC18 | Person | As AC15; viewers and files were not named (**Follow-up**) | Pass (carried) |
| AC19 | Test, Script | Job `gainMapPictureHoldsNoMetadata`, `gainMapPictureBreakingAC19Fails`, `tinyExportIsWrittenInHDR`; Forms `refusesEverythingElse`, `acceptsTheGainMapsOwnDescription`, `restartTableIsAccepted`, `coreImageJFIFHeaderIsAccepted`. B22: no seeded metadata value in any of 647 gain map pictures; their segments are only the ISO metadata, a profile, coding segments, `AROT` (large) and the JFIF header (tiny) | Pass |

Passed by test only 3 (AC4, AC6, AC16), by test and script 13, by script only 1
(AC1), carried from the owner's report 2 (AC15, AC18). Failed 0, open 0.

### Render variation (not from this branch)

Three edited photos of the test set (grain; crop, quarter turn and Straighten)
sometimes export a few levels differently: at most 3 of 255 in 835 of 28 million
values, or the gain map's stated maximum 0.0007 stops apart. It happens in
f50607d and in develop's SDR export too (B20), and both builds produce the same
variant files. It is not counted against any criterion. For the product manager,
non-blocking: AC1 and AC3 say "byte for byte", which Core Image's rendering does
not promise from run to run, the way #302 already qualifies AC1. Proposed
follow-up, filing optional: "Exports of one photo can differ by a few levels
from run to run" (bug). Body: seen on macOS 27.2.1 for photos with grain or
Straighten, mostly with several exports running at once, on develop c610eca as
well; measured in `docs/features/gain-map-hdr-export/qa.md`, B20; related to the
one-level variation `DeferredRenderTests` allows (#229).

### AC8, condition by condition (third pass, at 9904807, wording of 2026-11-29)

Kept as measured then, on files of 1600 x 1200 or smaller; ruling 18's
`Headroom` addition came later. See AC8's row and B23 for its result now.

| AC8 says | Checked | Result |
|---|---|---|
| Same fields and values held, per level; only gain-map additions | B11: ExifTool reads identical tags from all 44 pairs but the ISO gain map's own segment name | Holds |
| Same color profile and pixels per inch read back | B11, `keepsTheSDRExport` | Holds |
| Core Image may report no `{JPEG}` dictionary, at any level | B11: the only reading Core Image lacks beyond ImageIO's, at all 4 levels. The coding it describes is the SDR export's (AC3, AC17). No test, none asked for | Holds |
| ImageIO may report no `{JFIF}`; the segment byte for byte | B11, `keepsTheSDRExport` | Holds |
| IPTC block in the file with the SDR export's records and values | B11 (records compared, order ignored), `IIMBlock` in the tests | Holds |
| At All and All except location ImageIO leaves out of `{IPTC}` the listed fields at most (places at All only) | B11: nothing outside the list in 22 pairs. The test pins them exactly; its two originals cover all 20 | Holds |
| At Copyright only and None it leaves out none of these | B11, test | Holds |
| XMP view may lack the tags made from those fields | B11: only those tags and the marker. The test pins them | Holds |
| XMP view may lack `iio:hasIIM`, at any level | B11: seen at All, All except location and Copyright only. Pinned, `unreadXMPWithLibraryFields` at Copyright only | Holds |
| Spotlight may also not list the caption writer among the authors | B11: that, and otherwise only city, state, country, headline, instructions and credit, which are listed fields | Holds |
| The Exif capture date still reads | B11 (same in every pair), test | Holds |
| A test covers these fields, compares ImageIO's XMP view and properties, and pins exactly what is missing | Read at 9904807: `expectSameMetadata` allows nothing added, requires the missing set of each view to equal the pin, and every other value to be equal. That it fails under changes to pins, fixture and file is the engineer's mutations (`status.md`), which the reviewer read against the assertions; QA did not repeat them, as it edits no source | Holds |
| User guide: Apple's apps and macOS may not show or report the twelve; capture date unaffected | `docs/USER_GUIDE.md`, the Export HDR item, read at 9904807: "may not show or report", names all twelve from the original's IPTC fields, says the capture date is unaffected. Its other statements agree with B11 (that contact details still read rests on the engineer's RI-E3 measurement; neither B11 nor the test fixtures set them) | Holds |

Limits of this result, which AC8 and the guide state too or do not ask for:
measured on macOS 27.2.1 only, with synthetic or ExifTool-tagged originals;
IPTC fields that ImageIO did not carry from these originals into the SDR export
were not measured; no metadata viewer (Preview's inspector, Photos, Get Info,
Quick Look, iOS) was looked at, and the PRD requires none.

### Design review's checks (`review.md`)

| Check | Result |
|---|---|
| Q1, singular forms | Pass (S4, S5): "1 photo has HDR on. This export is SDR.", "1 photo will be written in HDR.", "1 photo will be written in SDR. It doesn't have HDR on.", "1 photo will be written in HDR, 2 in SDR." |
| Q2, no line; pair and video | Pass (S4, S5): TIFF with no HDR photo shows no line and the dimmed box with its caption; a pair whose JPEG has HDR on counts in SDR and exports without a gain map; the video is left out |
| Q3, snapshots | Taken and looked at (S2, S7): enabled, dimmed (Adobe RGB, ProPhoto RGB, TIFF), the wrapped warnings, the publish line under Settings, File Settings without Include HDR. Nothing clipped. This also answers the review's note 1 |
| M1 | Normal appearance covered by S2. Increase Contrast left: P3 |
| M2 | P3 |
| M3 | P4 |
| M4 | Closed by S7: the line sits under Settings, goes with a preset that has the setting off, and the File Settings page shows no Include HDR |
| M5 | Closed by S11: the Adjust tab's HDR button carries the new help tag |

## Findings

All as raised. **None is open against this branch** after the fifth pass. The
state of each is under **Follow-up**.

### Q1. AC8: ImageIO does not read all of the SDR export's metadata from the HDR file

Steps (B6): a gain-map HEIC with HDR on whose original has a capture date and
IPTC City, State, Country, country code, Sub-location, Headline, Credit, Source,
Special Instructions and Object Name; export it in HDR and in SDR at metadata
All; read both with `CGImageSourceCopyPropertiesAtIndex`.

Expected (AC8 as then worded): the same fields and values; the one exception the
PRD allowed was `{JFIF}`.

Actual:

| Original and level | `{IPTC}` read from the SDR export but not from the HDR file |
|---|---|
| The fields above, All | City, Province/State, Country name and code, SubLocation, Headline, Credit, Source, SpecialInstructions, DateCreated, TimeCreated (only ObjectName is left), plus 11 XMP tags in `CGImageSourceCopyMetadataAtIndex` |
| The same, All except location | Headline, Credit, Source, SpecialInstructions, DateCreated, TimeCreated |
| A dated photo with no IPTC of its own and one library keyword, All or All except location | DateCreated, TimeCreated |
| Copyright and contact only, None | nothing |
| A dated photo with no IPTC and no library fields | nothing |

ExifTool reads the same IPTC values from both files (only record order differs,
#302): the data is in the HDR file. Ruled RI-E3 (owner: accept and document).

### Q2. No test shows that the brightening follows crop, turns, Straighten, Distortion or resizing

AC4's reference is the renderer's own picture, so a gain map placed with the
wrong geometry would pass it. Behavior right at 5a20e94 (B5).

### Q3. The security fix (L1) has no test

Nothing planted a link at the hidden name or watched the destination.

### Q4. Narrower test gaps

AC9: no test stopped an export while an HDR photo was being rendered or written,
and the HDR master case was only a master's name with Replace. AC5:
`sameFileWhateverTheDisplay` varied no display or View setting.

### Q5. `status.md`, For the owner, was out of date (docs)

It said spike #311's samples were gone, and used a folder before creating it.

### Q6. Not from this branch: some rotated HEICs export cropped, with a black band

A HEIC written by Core Image with EXIF orientation 6 exports landscape, cut off
with a black band, in develop's SDR export too. Filed as #316.

### Q7. AC8: macOS's readers leave out more IPTC fields than AC8 allowed (second pass)

Steps: take a gain-map HEIC and add, as another app would (ExifTool here),
`XMP-photoshop` Category, SupplementalCategories, Urgency,
TransmissionReference (Job Identifier), CaptionWriter and City,
`XMP-iptcCore` SubjectCode and IntellectualGenre, a `dc` creator and keyword,
and an Exif capture date (the command under B10). Import it, turn HDR on,
`photocli export` at metadata All with `hdr` true and false, read both with
ImageIO.

Expected (AC8 as then worded): the HDR reading lacks at most the four derived
dates, Headline, Credit, Source, SpecialInstructions and the place fields, "and
nothing more".

Actual: it also lacked Category, SupplementalCategory, Urgency,
OriginalTransmissionReference, Writer/Editor, SubjectReference and
ObjectAttributeReference, at All and All except location, with their XMP tags;
Core Image's properties lacked the same, and Spotlight did not list the caption
writer among the authors. Nothing was lost from the file. In the cases measured
the fields went missing when the photo also had a library field the export
writes. Raised as a Requirements issue; ruled by the owner on 2026-11-29 ("Yes,
extend it"): AC8 revised, tests and docs only.

### Q8. Not from this branch: IIM-only IPTC of a gain-map JPEG original reaches no export

A gain-map JPEG original whose City, Headline and Category are only in its IPTC
(IIM) block (B10's `rich.jpg`): ImageIO reads no `{IPTC}` from it, so the SDR
export has none of the three, from this branch and from a build of develop at
ce5aaa2 alike. ExifTool reads them from the original. The SDR path is unchanged
(AC1), so it does not count against #286. Filed as #317.

### Q9. HDR export fails for every photo larger than about 3 megapixels (blocker, fourth pass)

Steps: take a gain-map photo of 2000 x 1500 or more (any phone photo), turn HDR
on, **File > Export...** as JPEG in Display P3 or sRGB, Full Size, with Include
HDR on. Or `photocli export --settings '{"hdr": true}'`.

Expected (AC2, R2): one JPEG with the base and a gain map. f50607d writes it.

Actual: no file. Activity: "<name>: the HDR version could not be made, so no
file was written." `photocli`: `hdrFailed`, `written` 0. The log:

```
Attaching a gain map failed: malformedSource("gain map picture holds a segment other than its ISO 21496-1 metadata: APP10 'AROT'")
```

Measured on 27.2.1 (B13, B14, D1): synthetic ISO, Apple-only and both-map
sources at 2048 x 1536 to 5712 x 4284 fail, and the public Ultra HDR sample
(4080 x 3072) fails. A 4032 x 3024 photo exported with a long edge of 1900 or
less is written; of 2000 or more fails. The threshold was measured at 4:3 only.

Cause: Core Image's encoder adds an APP10 segment beginning `AROT` to a large
gain map picture. `GainMapParts.checkPicture` (`GainMapAttachment.swift`)
allows only the description, a color profile and the SOFn, DHT, DAC, DQT and
DRI segments, so it throws. 2f7055e added that check to the ISO form;
`git show 54514a6:...` has none there. Spike #311's `spike.md` lists the
segment in the gain map picture. The XMP-only form has had the same list since
54514a6, so **if macOS 26 writes the segment, large exports have failed there
too**: not measured (CI's pictures are small).

What the segment holds (B15, six large outputs of f50607d): `AROT`, two zero
bytes, a big-endian 32-bit count equal to the number of restart markers in the
picture, then that many little-endian 32-bit offsets, each equal to a marker's
position from the start of the scan, then zeros. Nothing about the photo.

For the engineer (the choice is yours; code review and the security review need
another pass):

- Accept this segment in the gain map picture, in both forms, and carry it
  unchanged. That should give f50607d's bytes back, which keeps AC15 and AC18.
- To keep AC19's refusal of anything that could carry text, it can be checked
  exactly against the picture's restart markers, with the rest required zero.
- Correct `status.md`: "No byte of 27.2.1's output changed" (steps 4 and 5)
  and "What 27.2.1 writes there ... is inside the rule" hold only for small
  pictures; the eighth and ninth code review passes agreed with them.
- As I read AC19 and R8, allowing it needs no new wording: it is no Exif, IPTC,
  XMP or value from the photo. If the engineer disagrees, that is a
  Requirements issue.

### Q10. No test exports a large picture in HDR (fourth pass)

The suites' HDR exports use 64 x 48 (attachment), 160 x 120 to 640 x 480 (job)
and at most 1600 x 1200 (fidelity) pictures, all below the size at which Core
Image adds the segment of Q9. So `swift test` and CI passed with the feature
unusable. Expected: a committed test that exports in HDR a picture well above
the threshold (4032 x 3024, say) through `ExportJob`, fails at a0bac7b and
passes with the fix, and runs on CI, which would also measure macOS 26's XMP
form at that size for the first time. A change to the writer should also be run
once with `ULTRAHDR_SAMPLE`: it would have caught this (B14).

## Black-box checks

B1 to B8, first pass, at 5a20e94 (same product code). All with release
`photocli` builds of this branch and of develop, on scratch libraries made by
`photobench import`. `photobench` makes no gain-map photos, so a scratch program
compiled with `Sources/PhotoFixtures/SyntheticImages.swift` and
`HDRTestImages.swift` wrote them (1600 x 1200): `GM_0001.heic`
(`writePatternedGainMap`, ISO, orientation 6, GPS, Exif and IPTC), `GM_0002.heic`
(`writeAppleGainMap`, orientation 6), `GM_0003.jpg` (`writeBothGainMaps`),
`GM_0004.heic` (ISO, HDR left off), two plain JPEGs with GPS. HDR was turned on
with `photocli develop --set hdr.on=true` (refused for a plain JPEG, as it
should be). Files were compared by a Python script that takes the two inserted
segments and the gain map out and compares the compressed picture, ICC, JFIF and
quantization tables, and by a Swift reader of ImageIO properties, XMP tags,
headroom and pixels.

| | Check | Result |
|---|---|---|
| B1 | `export` with `{"hdr": false}` and `true` against develop's, 9 settings, and a watermark preset (its 2 HDR files also against this build's SDR files) | See AC1 and AC3 |
| B2 | `export` HDR and SDR: sRGB and Display P3, 4 metadata levels, quality 0.9 and 0.5, 240 ppi | 3 files with a gain map each time; stripped of it, 42 of 48 equal the SDR file whole, the other 6 differ only in record order (#302); no APP1 or APP13 in any gain map picture; ISO gain map, headroom 2.7070322, 4.0, 2.679688 as the originals; the gain map is there at None |
| B3 | `{"hdr": true}` with TIFF, Adobe RGB, ProPhoto RGB, TIFF with ProPhoto RGB, TIFF with Display P3 | No gain map, `written` 0, `sdrReason` `format`, `colorSpace`, `colorSpace`, `formatAndColorSpace`, `format`, each message saying what to choose |
| B4 | Fit, short edge, 37%, long edge 801 with strong print sharpening, 150%, 16 px; B and W | All written in HDR, base as the SDR file's; B and W HDR chroma under 0.000001 |
| B5 | Gray pictures with two colored rectangles, the only parts brightened (a HEIC, and a JPEG with orientation 6); unedited, and two sets of crop, quarter turns, Straighten and Distortion; full size and 700 px | In all 12 exports the brightened area overlaps the colored area (0.992 to 1.000), with no mismatched pixel farther than 4 px from an edge |
| B6 | Originals with IPTC fields or only a date, HDR against SDR | Q1 |
| B7 | Master protection and a read-only folder | See AC9 |
| B8 | `--preset` (saved by the app), `--settings '{"hdr": false}'` over it, template names with skip and keep both, `render` | 2 of 3 in HDR; override 0; templated names written, skipped on a second run, numbered with keep both; `render` has no gain map |

B9 and B10, second pass, at 286ea5e: originals in three scratch libraries,
`photocli export` in Display P3, `hdr` true and false.

- Library 1: gain-map JPEGs and HEICs tagged by ExifTool (`rich.jpg` with 38
  IIM fields, `common.jpg`, `iimdate.jpg`, `richx.heic` with XMP) and an
  untagged `plain.heic`.
- Library 2: gain-map photos written by Core Image with an IPTC dictionary, the
  method of the test's fixture: `wide.heic` and `wide.jpg` (37 fields),
  `job.heic` (Category, Urgency, Job Identifier, Writer), `owndate.heic`.
- Library 3: two copies of `plain.heic` tagged by ExifTool, `xonly.heic` (the
  Q7 tags only) and `xlib.heic` (those tags with a creator, a keyword and a
  capture date, by this command):

```zsh
exiftool -overwrite_original -n -XMP-photoshop:Category=ABC -XMP-photoshop:SupplementalCategories=SuppOne -XMP-photoshop:Urgency=5 -XMP-photoshop:TransmissionReference=Job42 -XMP-photoshop:CaptionWriter=ProbeWriter -XMP-iptcCore:SubjectCode=01000000 -XMP-iptcCore:IntellectualGenre=Feature -XMP-photoshop:City=ProbeCity -XMP-dc:Creator=ProbeCreator -XMP-dc:Subject=dog -ExifIFD:DateTimeOriginal="2024:05:01 10:15:30" xlib.heic
```

| | Check | Result |
|---|---|---|
| B9 | 38 HDR and SDR pairs (libraries 1 and 2 at 4 levels, library 3 at All): picture, profile, JFIF, IPTC records (order ignored) and every ExifTool tag | All equal in all 38; the HDR file alone has the MPF index and the `APP2:UniformResourceName` of the ISO gain map |
| B10 | ImageIO properties and XMP view, Core Image properties, and `mdimport -t` on two All pairs | The readings that led to Q7. Superseded by B11 |

B11, third pass, at 9904807: B9 and B10 again with this commit's `photocli`
(debug build) on copies of the three libraries, now all three at all four
levels: 11 photos, **44 pairs**, `photocli export --library-root <copy>
--version N ... --to <folder> --settings '{"colorSpace": "displayP3",
"metadata": "<level>", "hdr": true or false}'`. Every HDR run wrote every file
with a gain map, no failures. A new scratch checker compared ImageIO's
properties, ImageIO's XMP view and Core Image's properties of each pair and
reports anything outside AC8 at that level (anything added or changed, or
missing and not allowed). Judging an All pair as Copyright only, as a control,
it reports violations.

| | Check | Result |
|---|---|---|
| Rule | The checker, 44 pairs | **0 pairs outside AC8** |
| All | What is missing from HDR files, all pairs together | ImageIO: DateCreated, TimeCreated, Headline, Credit, Source, SpecialInstructions, Q7's seven, the five place fields, `{JFIF}`. XMP: the 17 tags made from the latter 16 fields (headline twice), and `iio:hasIIM`. Core Image: as ImageIO, and `{JPEG}`. No original here had a digitized date, so the two digital creation fields rest on the test |
| All except location | The same | As All without the five place fields and their tags |
| Copyright only | The same | ImageIO: `{JFIF}`. XMP: `iio:hasIIM` (`xlib`). Core Image: `{JFIF}`, `{JPEG}` |
| None | The same | `{JFIF}`; Core Image also `{JPEG}`. XMP: nothing |
| ExifTool | `exiftool -j -G1 -a -struct`, file and MPF groups left out, and the picture, profile, JFIF and IPTC records | 44 pairs: nothing differs but the HDR file's `APP2:UniformResourceName` and its MPF index |
| Spotlight | `mdimport -t -o` (test mode, nothing indexed), the 11 All pairs | `wide.heic`, `wide.jpg`: no authors (the caption writer was the only one), city, country, headline, instructions, state, credit. `xlib`: no city, and the caption writer not among the authors (the creator stays). The other 8 lack nothing. Content creation date the same in all 11; otherwise only the file sizes differ |

B12 to B15, fourth pass, at 9a3cab1.

**B12, output matrix.** Release `photocli` of this commit, of f50607d and of
develop, each on its own copy of one scratch library: three 1200 x 900
gain-map photos with HDR on (`GM_0001.heic`, `GM_0002.heic`, `GM_0003.jpg`,
written by Core Image, from an earlier pass's scratch folder), three plain JPEGs, and three large photos with HDR on
(synthetic `apple_4032.heic` and `both_4032.jpg` at 4032 x 3024 from
`PhotoFixtures`, and the public Ultra HDR sample). 16 settings: Full Size and a
long edge of 1600, each in Display P3 at the four metadata levels, sRGB, Adobe
RGB, ProPhoto RGB and TIFF; this commit and f50607d with `hdr` true and false,
develop without the key. A Python script compared bytes (it would have reported
#302's record order separately; no pair needed it) and took each HDR file's
index, marker and gain map out.

| Comparison | Files | Result |
|---|---|---|
| HDR off, this commit against develop | 144 | Equal |
| HDR off, this commit against f50607d | 144 | Equal |
| HDR on, SDR files, against f50607d and against develop | 84 and 84 | Equal |
| HDR on, HDR files written, against f50607d | 45 | Equal |
| Those 45 without their gain map, against the SDR export | 45 | Equal (AC3) |
| Their gain map pictures' segments | 45 | ISO 21496-1, ICC profile, DQT, DRI, SOF0, DHT, SOS only |
| Written by f50607d, **not written** by this commit | **15** | The three large photos at Full Size, Display P3 at 4 levels and sRGB, all `hdrFailed` |

**B13, sizes.** Gain-map photos from `PhotoFixtures`, each exported Full Size
in Display P3, metadata All, `hdr` true:

| Photo | This commit | f50607d |
|---|---|---|
| `iso` 1200 x 900, 1600 x 1200 | HDR | HDR |
| `iso` 2048 x 1536, 2560 x 1920, 3200 x 2400, 4032 x 3024, 5712 x 4284 | **hdrFailed** | HDR |
| `apple` 4032 x 3024, `both` 4032 x 3024 | **hdrFailed** | HDR |
| Ultra HDR sample 4080 x 3072 | **hdrFailed** | HDR |

`iso` 4032 x 3024 with a long edge: 800, 1600, 1700, 1760, 1792, 1800, 1850 and
1900 written; 2000, 2048, 3000 and 4032 fail.

**B14, the real file through the engineer's tests.**
`ULTRAHDR_SAMPLE=<copy of spike #311's 00-source-pixel-ultrahdr.jpg> swift test --filter HDRExportFidelityTests`:
8 tests, 7 issues, each `Caught error: .hdrFailed` on the `ultraHDR` argument:
AC4 four (plain full Display P3, plain full sRGB, edited full, plain full all
metadata; the 900 px and 1000 px cases pass, 0.0107 and 0.0092), AC16 one, AC6
one, AC5 one. All synthetic cases pass.

**B15, the refused segment.** A scratch script read the gain map picture of six
large f50607d outputs (2048 x 1536 to 5712 x 4284 and the Ultra HDR sample):
payload 780 to 2156 bytes; count 191 to 535, equal to the number of restart
markers each time; every table entry equal to its marker's offset from the scan
start; all remaining bytes zero. The 1600 x 1200 output has no such segment.

B16 to B23, fifth pass, at 4b7c43d.

**B16, every size, both builds.** A scratch program compiled with this commit's
`GainMapAttachment.swift` and `GainMapXMP.swift` and, renamed, f50607d's: for
each case Core Image writes the `.hdrImage` JPEG with the export's call and
context options, and both attach it to one ImageIO JPEG.

| Cases | Sizes | Written by Core Image | Accepted by both, equal bytes |
|---|---|---|---|
| Every width and height 1 to 64, Display P3 and sRGB | up to 64 x 64 | 8192 | 8192 (628 with the JFIF header) |
| 1 to 24 square: noise, flat, black, HDR equal to SDR, headroom 1.0001 to 64, and sources carrying 300 dpi, Exif, GPS and IPTC properties | up to 24 x 24 | 2880 | 2880 (570 JFIF) |
| Strips 1 to 17 pixels thin, up to 65,500 long | | 2980 | 2980 (698 JFIF) |
| 1,200 random sizes, contents and headrooms | up to about 6000 x 6000 | 1197 of 1200 | 1197 (250 JFIF, 48 `AROT`) |
| Around 3,000,000 pixels, widths 46 to 65,500 | | 114 | 114 (67 `AROT`) |
| 12, 24, 40, 48, 60, 100, 150, 200 and 268 megapixels, landscape and portrait, odd sizes; 400 and 1000 wide up to 65,500 tall (up to 8,187 restart markers); up to 65,500 wide | up to 16384 x 16384 | 125 | 125 (124 `AROT`) |

15,488 pictures, no case refused by this build, none with different bytes, none
without an ISO gain map when read back. Every JFIF header seen is the same 18
bytes, 72 x 72, the 300 dpi sources included. For 3 random cases (1 or 2 pixels
wide, thousands tall, noise) Core Image returned no file, so neither build had
anything to attach.

**B17, sources.** 18 gain-map photos (`PhotoFixtures` writers, and the public
Ultra HDR sample): ISO HEIC 8 x 6 (it carries no gain map, so it stays SDR),
1200 x 900, 4032 x 3024 and 8064 x 6048; ISO JPEG 320 x 240, 4000 x 3000,
12000 x 300, 12288 x 8192 (100 MP) and 14142 x 10607 (150 MP); Apple-only
2000 x 1500, 3000 x 4000, 3025 x 4033, 4032 x 3024 and 4033 x 3025; both maps
40 x 30, 6000 x 4000 and 400 x 8201. Three of them carry 300 dpi, GPS, creator,
keyword, title, Exif and IPTC values added by ExifTool.

**B18, three builds side by side.** Release `photocli` of this commit, f50607d
and develop, each on its own copy of one scratch library of B17, HDR on;
`hdr` true and false (develop without the key). Settings: Full Size in Display
P3 at the four metadata levels, sRGB at quality 0.3 and 1.0; long edge 1600 and
2048 (strong print sharpening, 600 ppi); short edge 2000; 37% and 75%; fit boxes
of 2400, 1 to 7 and 16 pixels; a watermark at full size, at 2048 sharpened and
in a 3 pixel box; TIFF, Adobe RGB, ProPhoto RGB; and a set with edits (exposure,
highlights, crop, quarter turn, Straighten, Distortion, Black & White, vignette,
grain, clarity, sharpening, noise reduction), run four times. 678 files per
build and run kind, **591 HDR files from this build and 591 from f50607d, the
same ones; no failure in any build.**

| Comparison | Equal | IPTC order only (#302) | Differ |
|---|---|---|---|
| HDR on: this commit against f50607d | 661 | 12 | 5 (render variation) |
| HDR off: this commit against develop | 664 | 14 | 0 |
| HDR off: this commit against f50607d | 665 | 13 | 0 |

The "order only" pairs are all at All or All except location and differ only in
the IPTC segment. AC3: each HDR file with its gain map taken out against the
SDR export of the same run: equal but for IPTC order, except 2 files of the first
edited run (render variation).

**B19, the sizes that failed (Q9).** Covered by B16 to B18 and D4: every photo of
2000 x 1500 or more is written in HDR, the Ultra HDR sample among them.

**B20, render variation.** The 5 differing files of B18 are three photos in the
first edited run. Three reruns of the set: none. With one export at a time, 12 repeats
of the three photos and 15 of the batch of 16 gave one file per photo, the same
from this commit and f50607d, and the first run of a new copy of either binary
did not differ. With 8 or 12 exports running at once, the same three photos came
out in 2 or 3 variants from **each** build (4 in all for one of them), sharing
variant files; develop's SDR export of two of them varied too. Two of
the three variant files of the first Full Size Display P3 run were also produced
by f50607d under load; the third was not seen again from either build.

**B21, Q10: the new tests fail without the fix.** A scratch copy of a0bac7b with
this commit's `GainMapAttachmentTests.swift` and `HDRExportJobTests.swift`, and
this commit's `GainMapAttachment.swift` with a0bac7b's `checkPicture` in place of
the new one (so the tests compile). `swift test --filter` on the 10 new and
changed tests: 9 failed with 54 issues, each naming the refused `AROT` or JFIF
segment or a missing refusal: `realSizesAttach`, `realSizesAreWrittenInHDR`,
`largePhotoIsWrittenInHDR`, `otherFormAtRealSizeThroughTheJob`,
`restartTableIsAccepted`, `tinySizesAttach`, `tinyExportIsWrittenInHDR`,
`coreImageJFIFHeaderIsAccepted`, `refusesEverythingElse`. `scanWalkIsBounded`
passed, as it calls the new functions itself. All pass at 4b7c43d, and on CI.

**B22, what is in the files.** The 647 HDR files this build wrote in B18 and D4
and D9: each reads back in ImageIO with an ISO gain map and a headroom above 1
(lowest 1.12), the gain map picture is complete and ends the file, holds no APP1,
APP13 or comment, and none holds the text seeded into the sources (31 primaries
of those sources hold it, as the control).

**B23, metadata at real size.** ImageIO properties and XMP view of 16 HDR and SDR
pairs at each of the four levels (B18, Full Size): nothing added, no value
changed. Missing from the HDR file only `{JFIF}` (all levels), `iio:hasIIM`
(All, All except location, Copyright only), the four derived dates (All, All
except location) and City with its XMP tag (All).

**Under load (#320).** 1,440 HDR exports with 8 or 12 exporters at once (720 by
this build): no failure, no `noUsableGainMap`. This does not explain #320.

## Scripts

First pass, at 5a20e94.
`<copy>/Contents/MacOS/Gus --library-root $QA/<library> --debug-script "..."`,
where `$QA` is a scratch folder. Libraries: `dslib` is `GM_0001` to `GM_0004`
and one plain JPEG, HDR on for `GM_0001` and `GM_0003`; `pairlib` is `GM_0001`,
a plain JPEG, a DNG and gain-map JPEG pair (HDR on for the JPEG) and a video;
`biglib` is 12 gain-map HEICs of 6000 x 4000, HDR on. The export settings are
remembered between launches, so set them before reading a state.

S1 (`dslib`). AC7, AC10, R1:

```
wait 3; selectall; export window; export print; export set hdr=on; export print; export windowshot $QA/shots/on.png; export set color=adobe; export print; export set color=prophoto; export print; export windowshot $QA/shots/prophoto.png; export set format=tiff; export print; export windowshot $QA/shots/tiff-prophoto.png; export set color=p3; export print; export set format=jpeg; export print; export set hdr=off; export print; export windowshot $QA/shots/off.png; export set color=adobe; export print; export close; quit
```

Fresh: enabled, unchecked, "2 photos have HDR on. This export is SDR." On: "2
photos will be written in HDR, 3 in SDR." Adobe RGB and ProPhoto RGB: dimmed,
checked, "To export HDR, choose sRGB or Display P3.", warning. TIFF: "...choose
JPEG and sRGB or Display P3.", then with Display P3 "...choose JPEG." Off: the
information line, whatever the color space. (This run's snapshots had no pause
and all show the first state; S2's are the ones judged.)

S2 (`dslib`). Snapshots, each looked at:

```
wait 3; selectall; export window; export print; export set dest=$QA/ds-out format=jpeg color=p3 hdr=on; wait 1; publish scroll 330; wait 1; export print; export windowshot $QA/shots/on.png; export set hdr=off; wait 1; export windowshot $QA/shots/off.png; export set hdr=on format=tiff color=p3; wait 1; publish scroll 330; wait 1; export windowshot $QA/shots/tiff.png; export close; quit
```

A second run, for Adobe RGB, ProPhoto RGB and a smaller window:

```
wait 3; selectall; export window; export set dest=$QA/ds-out hdr=on; wait 1; publish scroll 330; wait 1; export windowshot $QA/shots/on.png; export set color=adobe; wait 1; export windowshot $QA/shots/adobe.png; export set color=prophoto format=tiff; wait 1; publish scroll 330; wait 1; export windowshot $QA/shots/tiff-prophoto.png; export set format=jpeg; wait 1; publish scroll 330; wait 1; export windowshot $QA/shots/prophoto.png; export set color=p3 hdr=off; wait 1; export windowshot $QA/shots/off.png; windowsize 900 560; wait 1; export set hdr=on color=prophoto format=tiff; wait 1; publish scroll bottom; wait 1; export windowshot $QA/shots/small.png; export close; quit
```

(`publish scroll` scrolls whichever sheet is up.) Include HDR is last in File Type with its caption, dimmed and checked when
ruled out; the header's warning wraps to two lines.

S3 (`dslib`). AC2, AC7, AC11, after writing "an older export" to
`$QA/ds-out/fail/GM_0001.jpg`:

```
wait 3; selectall; export window; export set dest=$QA/ds-out/hdr format=jpeg color=p3 meta=all hdr=on reveal=off; export print; export run; export window; export set dest=$QA/ds-out/fail; export hdrfail on; export run overwrite; print messages; export window; export set dest=$QA/ds-out/nomap; export hdrfail nogainmap; export run; print messages; export hdrfail off; export window; export set dest=$QA/ds-out/tiff format=tiff; export run; export window; export set dest=$QA/ds-out/adobe format=jpeg color=adobe; export run; print messages; quit
```

5 written, `hdr 2`. Each fault: 3 written, the two listed with its line, the
advice once, a warning row "Exported 3 of 5 photos. 2 could not be written.";
the older file unchanged, no file for the other. TIFF and Adobe RGB: 5, `hdr 0`.

S4 (`dslib`). AC5, singular forms:

```
wait 3; focus GM_0001; loupe; wait 4; hdr display sdr; wait 3; print hdr; export window; export set meta=none hdr=on format=jpeg color=p3 reveal=off dest=$QA/ds-out/d-sdr; export run; hdr display 4; wait 3; print hdr; export window; export set meta=none hdr=on format=jpeg color=p3 reveal=off dest=$QA/ds-out/d-hdr; export run; hdr off; wait 3; print hdr; export window; export set meta=none hdr=on format=jpeg color=p3 reveal=off dest=$QA/ds-out/d-hidden; export run; hdr on; wait 3; print hdr; hdr display system; wait 1; export window; export set hdr=off; export print; export set hdr=on; export print; export close; grid; wait 1; focus PL_0005; loupe; wait 2; export window; export print; export set format=tiff; export print; export set format=jpeg; export set hdr=off; export print; export close; quit
```

The loupe showed "SDR: No HDR Display", "HDR", "SDR: HDR Hidden"; the three
files have one SHA-256.

S5 (`pairlib`). Pair, video, virtual copy:

```
wait 3; pairs grouped; selectall; export window; export set dest=$QA/ds-out/pair format=jpeg color=p3 meta=all hdr=on reveal=off; export print; export set hdr=off; export print; export set hdr=on; export run; focus GM_0001; duplicate; wait 2; print selection; loupe; wait 3; adjust hdr off; wait 2; grid; wait 1; selectall; export window; export set dest=$QA/ds-out/copy; export print; export run; quit
```

3 photos (1 video), "1 photo will be written in HDR, 2 in SDR.", only
`GM_0001.jpg` with a gain map. With the copy, HDR off: "...HDR, 3 in SDR.", the
copy SDR.

S6 (a copy of `dslib` each time). AC14 and AC12, develop's app first, then this
build:

```
wait 3; selectall; export window; export preset save Old; export close; import server fake start; import server fake fault permissions all; wait 1; import server add Home fake; wait 2; selectall; publish sheet; publish stacking off; publish print; publish start; publish wait; import server fake uploads; quit
```

This build ran it without the preset commands. "Published 5 photos." both times;
digests read with
`sqlite3 -readonly <library>/Library/catalog.sqlite "select versionId, pictureDigest, metadataDigest from remotePublication order by versionId"`.

S7 (a copy of `dslib`). R14, AC14:

```
wait 3; import server fake start; import server fake fault permissions all; wait 1; import server add Home fake; wait 2; selectall; export window; export set hdr=on; export preset save HDR; export set hdr=off; export preset save Plain; export preset apply HDR; export print; export close; selectall; publish sheet; publish preset apply Plain; publish print; publish preset apply HDR; publish print; publish scroll bottom; wait 1; export windowshot $QA/shots/publish-hdr-bottom.png; publish scroll 250; wait 1; export windowshot $QA/shots/publish-hdr.png; publish settings open; wait 1; publish scroll 330; wait 1; export windowshot $QA/shots/publish-settings.png; publish settings done; publish print; publish stacking off; publish print; publish start; publish wait; import server fake uploads; quit
```

Then, on a copy of that library, for the top of the settings page:

```
wait 3; import server fake start; import server fake fault permissions all; wait 1; import server add Home2 fake; wait 2; selectall; publish sheet; publish server Home2; publish preset apply HDR; publish print; publish settings open; wait 1; publish scroll top; wait 1; export windowshot $QA/shots/publish-settings-top.png; quit
```

A new server's sheet had no setting line although Export's setting was on; the
HDR preset brought it, Plain removed it; `hdr control absent`, and the snapshot
shows no Include HDR; the same digests as S6.

S8 (the library develop's app saved `Old` in):

```
wait 3; selectall; export window; export set dest=$QA/ds-out/preset format=jpeg color=p3 hdr=on reveal=off; export preset save HDR; export set hdr=off color=srgb; export preset save Plain; export preset apply HDR; export print; export preset apply Old; export print; export set hdr=on; export preset apply HDR; export print; export preset apply Plain; export print; export set hdr=on; export close; quit
```

HDR: checked. Old and Plain: unchecked. A second launch kept the setting.

S9 was folded into S4.

S10 (`biglib`), with the pause 0.4, 0.9 and 1.7 s, each into its own folder:

```
wait 3; selectall; export window; export set dest=$QA/ds-out/stop-1.7 format=jpeg color=p3 hdr=on reveal=off; export run nowait; wait 1.7; stop; wait 4; print messages; quit
```

"Export stopped after 4 photos." (twice) and 8; every file parses with its gain
map whole; no hidden file; originals unchanged.

S11 (`dslib`). M5:

```
wait 3; focus GM_0001; loupe; wait 2; inspector on; tab adjust; wait 3; buttons; quit
```

Button `HDR`, help tag "Show and edit this photo in HDR, using the brightness
information in its file. To export it in HDR, turn on Include HDR when you
export."

S12, second pass, at 286ea5e (six synthetic photos, none with HDR on): the setup
rehearsal.

```
wait 3; selectall; export window; export print; export close; quit
```

`hdr control enabled checked false`, no header line, `hdr 0` photos of 6.

D1 to D3, fourth pass, at 9a3cab1, on a copy of the bundle with identifier
`me.sesser.gus.debugtest286d`, run from the shell. `$D` is a scratch folder.
Libraries: `biglib` is `iso_1600.heic`, `iso_4032.heic`, `both_4032.jpg` and
the Ultra HDR sample as `ZZ_ultra.jpg`, HDR on for all four; `smalllib` is B12's
six small photos, HDR on for `GM_0001` and `GM_0003`. Snapshots looked
at.

D1 (`biglib`). Q9 in the app:

```
wait 3; selectall; export window; export set dest=$D/out/big format=jpeg color=p3 meta=all hdr=on reveal=off; wait 1; publish scroll 330; wait 1; export print; export windowshot $D/shots/big-sheet.png; export run; wait 3; print messages; activity open; wait 1; activity snapshot $D/shots/big-activity.png; activity close; quit
```

Sheet: "4 photos will be written in HDR." Result: "exported 1 ... failed 3 ...
hdr 1", only `iso_1600.jpg` in the folder; the warning "Exported 1 of 4 photos.
3 could not be written.", the three large photos each "the HDR version could not
be made, so no file was written.", then the advice to turn off Include HDR.

D2 (`smalllib`). AC7, AC10:

```
wait 3; selectall; export window; export set hdr=off; export print; export set hdr=on; export print; wait 1; publish scroll 330; wait 1; export windowshot $D/shots/on.png; export set color=adobe; export print; export set color=prophoto; export print; wait 1; export windowshot $D/shots/prophoto.png; export set format=tiff; export print; export set color=p3; export print; export set format=jpeg; export print; export set hdr=off; export print; export close; quit
```

The same states and sentences as S1: enabled with "2 photos will be written in
HDR, 4 in SDR."; dimmed and checked with the reason for Adobe RGB, ProPhoto RGB
and TIFF; "2 photos have HDR on. This export is SDR." when off.

D3 (`smalllib`, after writing "an older export" to `$D/out/fail/GM_0001.jpg`).
AC7, AC9, AC11:

```
wait 3; selectall; export window; export set dest=$D/out/hdr format=jpeg color=p3 meta=all hdr=on reveal=off; export print; export run; export window; export set dest=$D/out/fail; export hdrfail on; export run overwrite; print messages; export window; export set dest=$D/out/nomap; export hdrfail nogainmap; export run; print messages; export hdrfail off; export window; export set dest=$D/out/tiff format=tiff; export run; export window; export set dest=$D/out/adobe format=jpeg color=adobe; export run; print messages; quit
```

6 written, `hdr 2`. Each fault: 4 written, the two listed with their line and
the advice once; the older file unchanged, no file for the other. TIFF and Adobe
RGB: 6, `hdr 0`.

Not rerun: S4 to S11 (the code they exercise is unchanged since f50607d, and
none exports a large photo in HDR except S10, whose Stop behavior the tests
cover).

D4 to D9, fifth pass, at 4b7c43d: copies of this commit's bundle
(`me.sesser.gus.debugtest286e`) and of f50607d's (`...286f`), run from the shell,
never activated. Snapshots looked at. Libraries: `big` is 8 gain-map photos from
B17 (up to 48 MP, the tall one, the Ultra HDR sample), `small` is S1-style six
photos with HDR on for `GM_0001` and `GM_0003`, `stop` is 24 synthetic
6000 x 4000 photos; HDR on in `big` and `stop`.

D4 (`big`, both apps). Q9 in the app, and the app against the signed-off app.
`<mark>` is a PNG:

```
wait 3; selectall; export window; export set dest=$D/out/$T/all format=jpeg color=p3 meta=all hdr=on reveal=off size=full sharpen=off watermark=off quality=0.9; wait 1; publish scroll 330; wait 1; export print; export windowshot $D/shots/$T-big-sheet.png; export run; wait 3; print messages; activity open; wait 1; activity snapshot $D/shots/$T-big-activity.png; activity close; export window; export set dest=$D/out/$T/none color=srgb meta=none; export run; export window; export set dest=$D/out/$T/p3none color=p3; export run; export window; export set dest=$D/out/$T/long3000 size=long:3000 sharpen=standard watermark=<mark>; export run; export window; export set dest=$D/out/$T/tiny size=fit:3x3 sharpen=off watermark=off; export run; export window; export set dest=$D/out/$T/sdr size=full hdr=off; export run; print messages; quit
```

Sheet: "8 photos will be written in HDR." Both apps: 8 written in each step,
`hdr 8` (0 with HDR off), no failure; "Exported 8 photos." Of 48 files, 47 are
byte for byte equal between the two apps and 1 differs in IPTC order. Against
this commit's `photocli`: 47 equal; the Ultra HDR sample in the first step has a
gain map one level apart in 162 values, the same in both apps (render variation).

D5 (`small`). AC7, AC10: D2's script of the fourth pass, with
`export set hdr=off format=jpeg color=p3 size=full` first. The same states and
sentences: enabled, "2 photos will be written in HDR, 4 in SDR."; dimmed and
checked with the reason for Adobe RGB, ProPhoto RGB and TIFF; "2 photos have HDR
on. This export is SDR." when off.

D6 (`small`, "an older export" in `$D/out/fail/GM_0001.jpg`). D3's script
unchanged. 6 written, `hdr 2`. Each fault: 4 written, the two listed with its line
and the advice once, "Exported 4 of 6 photos. 2 could not be written."; the older
file unchanged, no file for the other, no hidden file. TIFF and Adobe RGB: 6,
`hdr 0`.

D7 (`small`). AC5 and M5: S4's script, then `inspector on; tab adjust; wait 3;
buttons`. The loupe showed "SDR: No HDR Display", "HDR", "SDR: HDR Hidden"; the
three files have one SHA-256; the `HDR` button has the new help tag.

D8 (`small`, once per app). AC12, AC14:

```
wait 3; import server fake start; import server fake fault permissions all; wait 1; import server add Home fake; wait 2; selectall; export window; export set hdr=on format=jpeg color=p3; export preset save HDR; export set hdr=off; export preset save Plain; export preset apply HDR; export print; export close; selectall; publish sheet; publish preset apply Plain; publish print; publish preset apply HDR; publish print; publish scroll bottom; wait 1; export windowshot $D/shots/publish-hdr-bottom.png; publish scroll 250; wait 1; export windowshot $D/shots/publish-hdr.png; publish print; publish stacking off; publish print; publish start; publish wait; import server fake uploads; quit
```

The HDR preset brings the box back checked; in the publish sheet it brings
"Include HDR is on in these settings. It applies to Export only; published files
are SDR.", Plain removes it. "Published 6 photos."; the digests in
`remotePublication` are the same from both apps.

D9 (`stop`). AC9:

```
wait 3; selectall; export window; export set dest=$D/out/$T-stop-1 format=jpeg color=p3 meta=none hdr=on reveal=off size=full; export run nowait; wait 0.3; stop; wait 5; print messages; export window; export set dest=$D/out/$T-stop-2; export run nowait; wait 1.2; stop; wait 5; print messages; quit
```

"Export stopped after 4 photos." and "... 12 photos."; 4 and 12 files, each with
its gain map whole, no hidden file, originals unchanged.

## For a person

### Sign-off of 4b7c43d (code at 0930a91)

**Status (2026-11-29, after the sign-off at 493bdeb).**

| Check | State |
|---|---|
| P5 (own large iPhone photos exported in HDR, none failed) | Not reported on its own. Not recorded as done or passed |
| P6 (the same photos from both copies, compared byte for byte) | Comparison output given: 6 `same`, 0 `DIFFERENT`. The names are sample-set names, so P6 on the owner's own photos is not shown |
| P3, P4 (optional) | Never reported |

None was named as left open (**Follow-up**). The list below is kept as it was
given before the sign-off.

**What is new since f50607d, the commit you signed off.**

1. macOS 26 (ruling 17): where Core Image writes no ISO 21496-1 gain map, the
   export now writes the file with Apple's XMP description of it. f50607d wrote no
   HDR file there. Nothing changes on this Mac.
2. The export now checks what is inside the gain map picture before attaching it
   (AC19), and fails the photo if it holds anything unexpected. It accepts the two
   extra things Core Image writes here: a table in pictures of 3 megapixels or
   more, and a small header in pictures a few pixels across. In between, builds of
   this branch failed every large HDR export (Q9); f50607d did not, and this
   build does not.
3. Ruling 18 (tests and wording), more tests, and the user guide: a short
   paragraph on releases without ISO 21496-1 and on what the gain map may carry,
   and the new failure reason.

No window, menu or wording in the app changed (`Sources/PhotoApp`, `PhotoUI`,
the catalog and the build scripts are untouched), and on this Mac the files are
f50607d's (**Verdict**).

**Which of your earlier by-eye results still stand.**

| Check | State | Why |
|---|---|---|
| AC15 (P1, the look) and AC18 (P2, viewers) | Stand | Your "Both done" was about files with an ISO gain map written as f50607d writes them, and this build writes the same bytes here (B18, D4). As recorded then: no viewers or files were named, and AC18's check on the build's own files is not separately recorded |
| P3, P4 (optional: Increase Contrast and keyboard in the sheet) | Never reported; still optional | The sheet's code is unchanged |
| macOS 26 | Never part of your sign-off | CI only; nothing is asked of you |

**What only you can usefully check now.** No agent has put your own iPhone photos
through the export. Two checks, neither needs a judgment by eye. P5 is the one
that matters; both may be left open by name.

Setup. The third command should print nothing (the app's code is the code tested
here).

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/nostalgic-snyder-2098cb
```

```zsh
mkdir -p ~/gus-qa286/photos ~/gus-qa286/exports-new ~/gus-qa286/exports-old
```

```zsh
git diff --stat 0930a91 -- Sources Scripts Package.swift
```

```zsh
Scripts/build-app.sh
```

```zsh
ditto build/Gus.app ~/gus-qa286/Gus-fixed.app
```

```zsh
plutil -replace CFBundleIdentifier -string me.sesser.gus.ownerqa286 ~/gus-qa286/Gus-fixed.app/Contents/Info.plist
```

```zsh
codesign --force --deep --sign - ~/gus-qa286/Gus-fixed.app
```

Copy your largest iPhone photos (24 or 48 megapixels, one of them upright) into
`~/gus-qa286/photos` in the Finder, if they are not there yet. Then:

```zsh
swift run -c release photobench import --library-root ~/gus-qa286/library --source ~/gus-qa286/photos
```

```zsh
~/gus-qa286/Gus-fixed.app/Contents/MacOS/Gus --library-root ~/gus-qa286/library
```

Start a copy only with such a command; opened any other way it gets no scratch
library.

1. **P5 (AC2, Q9; no M-number).** Turn **HDR** on for the photos (the HDR box in
   the Adjust tab, one photo at a time). Select them, **File > Export...**, into
   `~/gus-qa286/exports-new`: JPEG, Display P3, Full Size, metadata **None**,
   **Include HDR** on. Look for: the sheet counts them as written in HDR, and
   Activity says all were exported, none failed. Quit the app.
2. **P6 (carries AC15 and AC18 to your own files; no M-number).** Open the copy
   you signed off, which is still at `~/gus-qa286/Gus.app`, with the command
   below. Export the same photos with the same settings into
   `~/gus-qa286/exports-old`. Quit, then run the comparison.

```zsh
~/gus-qa286/Gus.app/Contents/MacOS/Gus --library-root ~/gus-qa286/library
```

```zsh
for f in ~/gus-qa286/exports-new/*.jpg; do cmp -s "$f" ~/gus-qa286/exports-old/"${f:t}" && print "same ${f:t}" || print "DIFFERENT ${f:t}"; done
```

   Every line should say `same`. If one says `DIFFERENT`, export that photo once
   more from each copy into two new empty folders (renders can vary by a few
   levels between runs); if they still differ, report it with the photo's size
   and edits, and look at both files on the HDR display. Use metadata None: at All
   the record order alone can differ (#302).

If both folders were used before, start with empty ones, or the files get
numbered names. No macOS 26 and no VoiceOver check is asked.

### Earlier lists, as record

P5 as written in the fourth pass is replaced by the list above. The `Setup` and P1
to P4 text below is the third pass's, kept as the record of what the owner was
given.

### As given before the sign-off at f50607d

**Status (2026-11-29, after the sign-off at f50607d).** P1 and P2: **done**, as
the owner reported after the sign-off ("Both done. ✅"), with no viewers, files
or per-step results given. P3 and P4 (optional): not reported, and not named as
left open. Nothing on this list is named as open (**Follow-up**). The list below
is kept as it was given before the sign-off.

For sign-off, most important first. P1 and P2 are AC15 and AC18 and the only
evidence for what a viewer shows: no agent looked at a file in any viewer. P3
and P4 are small and can be left open by name. No metadata check is asked of
you.

Setup. The samples are in a temporary folder that does not survive a restart
(27 files, there on 2026-11-29), so run the second command soon if you have not.

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/nostalgic-snyder-2098cb
```

```zsh
ditto /private/tmp/claude-501/-Users-randy-Projects-Gus--claude-worktrees-nostalgic-snyder-2098cb/984927b2-c830-4c85-a7e0-a3550f6168f2/scratchpad/samples ~/gus-qa286/samples
```

This should print nothing: the app's code is the one tested here.

```zsh
git diff --stat 286ea5e -- Sources Scripts Package.swift
```

```zsh
mkdir -p ~/gus-qa286/photos ~/gus-qa286/exports
```

Now copy a few of your own iPhone photos into `~/gus-qa286/photos` in the
Finder: at least one taken upright (portrait), and one from before iOS 18 if you
have one. Then:

```zsh
Scripts/build-app.sh
```

```zsh
ditto build/Gus.app ~/gus-qa286/Gus.app
```

```zsh
plutil -replace CFBundleIdentifier -string me.sesser.gus.ownerqa286 ~/gus-qa286/Gus.app/Contents/Info.plist
```

```zsh
codesign --force --deep --sign - ~/gus-qa286/Gus.app
```

```zsh
swift run -c release photobench import --library-root ~/gus-qa286/library --source ~/gus-qa286/photos
```

```zsh
~/gus-qa286/Gus.app/Contents/MacOS/Gus --library-root ~/gus-qa286/library
```

Click the window to bring it forward. Always start the copy with that last
command; opening it any other way gives it no scratch library. The copy has its
own preferences, so your app's settings are not changed.

- **P1 (AC15).** Turn **HDR** on for your photos; edit one (exposure, a crop
  with Straighten, a spot). **File ▸ Export…**, JPEG, Display P3, **Include
  HDR**, into `~/gus-qa286/exports` (the sheet starts at another folder); once
  more with a watermark, a long edge and output sharpening. On the HDR display,
  open the files in Preview or Photos beside the loupe. Look for: they look
  alike; the brightening sits on the same picture content; the watermark is not
  brightened; the upright photo is whole, with no black band (#316). Export
  again with Include HDR off: on a viewer or screen without HDR the two look the
  same. A pre-iOS 18 photo may show slightly brighter than the loupe on a
  dimmed display (accepted, RI-E1).
- **P2 (AC18, ruling 14).** In `~/gus-qa286/samples`, compare
  `pixel-plain-full-p3-hdr.jpg` with `pixel-plain-full-p3-hdr-mux.jpg`, and
  `pixel-meta-displayP3-all-q90-hdr.jpg` with
  `pixel-meta-displayP3-all-q90-hdr-mux.jpg`, in every viewer you care about
  (Preview, Photos, phone, browser, any service you send photos to); then your
  own files from P1 the same way (the samples were made by the spike, not this
  build). Each should show HDR or the SDR picture, never a damaged one or a
  refusal. The `-mux` files are written the way the app writes (path B): if a
  viewer shows a `-hdr.jpg` in HDR but its `-mux.jpg` only in SDR or damaged,
  the switch to path A applies. One measured difference to watch for: after
  reading their properties, macOS reports the `-mux.jpg` files and the app's HDR
  files as HEIC, the `-hdr.jpg` ones as JPEG, so note any app or service that
  treats one as a HEIC.
- **P3 (M1, M2).** With System Settings ▸ Accessibility ▸ Display ▸ Increase
  Contrast on, the Export sheet's box, caption, dimmed state and header lines
  read well and nothing is clipped. With HDR photos selected and Include HDR on,
  click **TIFF** then **JPEG**, choose **ProPhoto RGB** then **Display P3**: the
  small shift of the form is acceptable and the control stays easy to find. With
  no HDR photo selected, ticking the box shifts it unobtrusively.
- **P4 (M3).** With Keyboard Navigation on, Tab goes Color space, Include HDR,
  Size; Space toggles it; dimmed, it is skipped; Return exports and Esc cancels
  with focus on it.

Quit the app when done; `~/gus-qa286` can be deleted.

## Follow-up

### Second pass, 286ea5e (2026-11-28)

| Finding | State then | Evidence |
|---|---|---|
| Q1 | Closed by ruling RI-E3 (AC8 revised) for the fields it reported | `iptcBlockKeptThoughImageIODoesNotReadIt` passed at all 4 levels; B10 agreed for those fields |
| Q2 | Fixed | `brighteningFollowsThePicture`: 18 exports, IoU 0.960 to 0.983, 0 far pixels. It reads only the exported file, so a misplaced map fails it. That it fails with the geometry left out is the engineer's mutation (`status.md`), not rerun by QA |
| Q3 | Fixed | `neverReadsBackTheDestination` passed. Run by QA in a scratch copy of 45ec3ac^ (before the fix) with the newer tests and fixtures: it **failed**, both photos `hdrFailed` |
| Q4 | Fixed | `stoppedMidwayLeavesOnlyWholeFiles`, `mastersByLinkAndByContent`, `sameFileWhateverTheLoupeShowed` read and passed. Repeat runs (30 and 30) are the engineer's and reviewer's, not rerun |
| Q5 | Fixed | `status.md`, For the owner, points here; the samples exist (27 files) and the setup creates folders before use |
| Q6 | Filed as #316; not this branch's | The affected fixtures were replaced; `turnedSourcesDecodeUpright` passed |
| Q7 | Raised | B10 |
| Q8 | Raised; not this branch's | B10 and a develop build |

Code review's third and fourth passes: C5 to C7 closed.

Safety, second pass: no activated launch; one run of a copy of the bundle, with
its own identifier, from the shell, with `--debug-script` and a scratch
`--library-root` (S12; it exported nothing); every `photocli` run that opened a
library named a scratch one; nothing uploaded; afterwards no instance running
and neither the owner's library folder nor `~/Pictures/Exports` held a file
newer than the start of the pass.

### Third pass, 9904807 (2026-11-29)

| Finding | State | Evidence |
|---|---|---|
| Q1 to Q5 | As above; their tests pass at 9904807 | Full suite |
| Q6 | #316, open | Not this branch's |
| Q7 | **Fixed** (owner's ruling, AC8 revised twice, the second time for `iio:hasIIM` at any level; e3bbc14) | AC8 condition by condition; B11 |
| Q8 | Filed as #317; not this branch's | |

Code review's fifth pass raised C8 (a test comment); fixed in a4b0fc3 and
confirmed in the sixth. Nothing open there.

**Watch on CI** (macOS 26, Xcode 26.3, the first run of these suites off macOS
27.2.1; both suites run on macOS 26 or later):

- The metadata pins are exact, for ImageIO's properties and now its XMP view:
  `iptcBlockKeptThoughImageIODoesNotReadIt` pins what is left out, and
  `keepsTheSDRExport` and `onlyPhotosWithHDROnGetAGainMap` require that no
  property is left out and that exactly `iio:hasIIM` is missing from the XMP
  view at every level but None. If macOS 26 reads the IPTC block, keeps the
  marker or derives the dates differently, they fail although AC8's "may leave
  out" would be met. That is a Requirements issue (pin per macOS version, or
  exact on 27 and a subset elsewhere), never a reason to loosen the pin on 27.
- The `{JFIF}` allowance and `turnedSourcesDecodeUpright` rest on ImageIO and
  Core Image behavior seen on 27.2.1 only.
- The AC4, AC6, AC16 and geometry limits were measured on an M4 Pro only. The
  closest is AC16's Apple-only fit, 0.068 against 0.075. A failure on the
  runner's virtual GPU is a finding, not a reason to raise a limit.
- `neverReadsBackTheDestination` needs the runner's temporary volume to honor an
  access control entry; it checks that first. `stoppedMidwayLeavesOnlyWholeFiles`
  passes with 1 or 2 files; only 2 has been seen.
- The known signal 11 crash (#77) is retried once by the workflow.

Safety, third pass: the app was not launched. `photocli` ran from the shell, on
copies of the scratch libraries, each run that opened one naming it with
`--library-root`; `mdimport` in test mode only; nothing uploaded. Afterwards no
instance was running and neither the owner's library folder nor
`~/Pictures/Exports` held a file newer than the start of the pass. The samples
folder was only read.

### Owner's sign-off, 2026-11-29, f50607d

Relayed by the main session. **The owner signed off** (step 5). This entry is
what was known when the sign-off was recorded; what it says about P1, P2, AC15
and AC18 is brought up to date by the next section.

- **What was asked.** The owner was given the **For a person** list (AC15 and
  AC18 by eye; P1 and P2 marked needed, P3 and P4 optional) with the command to
  run the copy of the app in `~/gus-qa286`, and asked to sign off, naming any
  checks left open, or to say what problems were found.
- **Answer, in full:** "Sign off".
- **Commit signed off:** f50607d. Product code is unchanged since 286ea5e
  (`git diff --stat 286ea5e..f50607d -- Sources Scripts Package.swift` is
  empty, run for this record). From 9904807, the third pass's commit, to
  f50607d only this file changed.
- **Checks:** P1 to P4 were not reported one by one, and the owner did not say
  which viewers were tried. No check is recorded here as performed or passed.
  AC15 (P1) and AC18 (P2) have no result of their own beyond this sign-off.
  The PRD's AC18 says that a check not done is named as an open check; the
  answer does not say whether it was done.
- **Checks left open:** none named.
- **Problems:** none reported.
- **Ruling 14 (path B)** was conditional on the viewer check, AC18. The
  sign-off raised nothing against path B, and no viewer result that calls for
  the switch to path A was reported. The branch's writer stays as built.

Not covered by this sign-off, and unchanged by it: CI has not run on this
branch (**Watch on CI**), and #316 and #317 stay open as issues of their own.

### Owner's answer on P1 and P2, 2026-11-29, after the sign-off record

Relayed by the main session, after the entry above was recorded (bbcb49f).

- **What was asked.** Whether the owner did the look check (exports in Preview or
  Photos against the app, AC15 / P1) and the viewer check (the `-mux` sample
  files in his viewers, AC18 / P2). The choices given were "Both done, fine"
  (naming the viewers tried, if remembered), "Not done" (recorded as open
  checks) and "Partly".
- **Answer, in full:** "Both done. ✅"
- **Recorded:** P1 done and AC15 Pass; P2 done and AC18 Pass. Both rest on this
  answer alone: no agent saw the owner's checks or looked at a file in any
  viewer.
- **Not given:**
  - No viewer, device or service was named. The question asked for them if
    remembered; AC18's text speaks of the viewers the owner cares about and
    which ones those were is not recorded.
  - No files were named. AC18 asks for the check to be confirmed on the build's
    own files at sign-off, in addition to the samples if they still exist; the
    question named the `-mux` samples, and the answer does not mention the
    build's own files. It was also given after the sign-off, and does not say
    when the checks were done or with which build.
  - No per-step results: nothing separately on the likeness to the loupe, the
    place of the brightening, the watermark, the upright photo, the viewer
    without HDR (AC15's second half), or the `-hdr.jpg` files beside the
    `-mux.jpg` ones, or any app that treats one as a HEIC.
- **P3 and P4** (optional) were not asked about again: not reported, and not
  named as left open.
- **Checks left open:** none named.
- **Problems:** none reported.
- **Ruling 14 (path B):** no problem was reported, so nothing calls for the
  switch to path A. The branch's writer stays as built.
- **The sign-off** is the one above, at f50607d; this answer adds no new one.
  Product code is still unchanged since 286ea5e
  (`git diff --stat 286ea5e..bbcb49f -- Sources Scripts Package.swift` is empty,
  run for this record).

For Ship: the PRD's AC18 still reads "not yet reported".

### Fourth pass, 9a3cab1 (2026-11-29), after the macOS 26 fixes

| Finding | State | Evidence |
|---|---|---|
| Q1 to Q5, Q7 | As above; their tests pass at 9a3cab1 | Full suite (on small pictures; see Q10) |
| Q6, Q8 | #316 and #317, not this branch's | Not rechecked |
| Q9 | **Raised, blocker** | B12 to B15, D1 |
| Q10 | **Raised** | The suites' picture sizes; CI green with Q9 present |

- Product code since f50607d: `ExportRenderer.swift` (a test hook),
  `GainMapAttachment.swift` and the new `GainMapXMP.swift`.
- Code review passes seven to nine and the second security review left nothing
  open; none exported a large picture.
- The third pass's "Watch on CI" is answered for small pictures: rulings 17 and
  18, and run 46313581891 green. macOS 26 with a large picture is unmeasured.
- The PRD still says Ship is to be run again; it waits on this.
- The owner's sign-off at f50607d stays on record below. No sign-off covers
  9a3cab1.

Safety, fourth pass: no activated launch (`open` never run); three runs of a
re-identified copy of the bundle from the shell, each with `--debug-script` and
a scratch `--library-root`; every `photocli` and `photobench` run that opened a
library named a scratch one; nothing uploaded; no golden updated; the sample
file was copied from the scratch samples folder and only read. Afterwards no
instance was running, and neither the owner's library folder nor
`~/Pictures/Exports` held a file newer than the start of the pass;
`~/gus-qa286` was not opened or changed (nothing in it newer than the start).

### Fifth pass, 4b7c43d (2026-11-29), after Q9, Q10 and RI-E4

| Finding | State | Evidence |
|---|---|---|
| Q1 to Q5, Q7 | As above; their tests pass at 4b7c43d | Full suite |
| Q6, Q8 | #316 and #317, not this branch's | Not rechecked |
| Q9 | **Fixed** (1383ba8; tiny sizes, RI-E4, 0930a91) | B16 to B19, B22, D4 |
| Q10 | **Fixed** | B21; the large tests also ran and passed on macOS 26.7.2 (CI) |

- Code review's tenth and eleventh passes and the third security review leave
  nothing open (C13 fixed in 0930a91).
- On macOS 26.7.2 the real-size and tiny tests pass; they require the table and
  the header on macOS 27 or later only, so whether 26 writes either is not shown.
- #320 (`noUsableGainMap` once on CI) stays open: not reproduced here or on run
  46323628703.
- The PRD says Ship is to be run again before merge.
- The owner's sign-off at f50607d stays on record above. No sign-off covers
  0930a91 yet.

Safety, fifth pass: no activated launch (`open` never run); the app ran only as
re-identified copies from the shell, each with `--debug-script` and a scratch
`--library-root`; every `photocli` and `photobench` run that opens a library named
a scratch one (`photocli adjustments` and `help` open none); nothing uploaded
beyond the in-process fake server; no golden updated. In `~/gus-qa286` file names
were listed and the identifier and strings of `Gus.app` read, to confirm it is
f50607d's code; no photo there was opened and nothing was changed (nothing newer
than the start). The Ultra HDR sample was copied from an agent's scratch folder.
CI was looked at once at the start (still running) and read once at the end.
Afterwards no instance was running, and neither the owner's library folder,
`~/Pictures/Exports` nor the app's own preferences had changed since the
start of the pass.

### Owner's sign-off, 2026-11-29, 493bdeb

Relayed by the main session. **The owner signed off** (step 5).

- **What was asked.** The owner was given the checks under **For a person**,
  **Sign-off of 4b7c43d**, with their commands: (1) P5, own large iPhone photos
  exported in HDR, none listed as failed; (2) P6, the same photos exported from
  the copy signed off earlier, and a byte comparison. The question was to sign
  off, naming any check left open, or to say what problems were found.
- **Answer, in full:** "Sign off", followed by this pasted terminal output:

```
for f in ~/gus-qa286/exports-new/*.jpg; do cmp -s "$f" ~/gus-qa286/exports-old/"${f:t}" && print "same ${f:t}" || print "DIFFERENT ${f:t}"; done
same pixel-marked-2048-p3-hdr.jpg
same pixel-marked-2048-p3-sdr.jpg
same pixel-plain-2048-adobe-hdr.jpg
same pixel-plain-2048-prophoto-hdr.jpg
same pixel-plain-full-p3-hdr-halfmap.jpg
same pixel-plain-full-p3-hdr-mux.jpg
```

- **Commit signed off:** 493bdeb. Product code is at 0930a91:
  `git diff --stat 0930a91..493bdeb -- Sources Scripts Package.swift` is empty,
  and so is the same for `Tests` (run for this record). Between the two only
  `code-review.md` and this file changed.
- **What the output shows.** Six `.jpg` files in `~/gus-qa286/exports-new` each
  have a file of the same name and the same bytes in `~/gus-qa286/exports-old`.
  None is reported `DIFFERENT`.
- **The file names.** All six are names of files in the sample set that spike
  #311 made on 2026-11-28, before this build, from a public Pixel Ultra HDR
  sample, not from the owner's photos. Checked against that set's `README.txt`
  and file listing in the session's scratch `samples` folder (the one the third
  pass's setup told the owner to copy to `~/gus-qa286/samples`). Of the six,
  `pixel-plain-full-p3-hdr-mux.jpg` is also named in this file, in the earlier
  P2. They are not names one would expect of the owner's iPhone photos.
- **What the output does not show.** That any iPhone photo, or any large iPhone
  photo, was exported; that the six files were written by either copy of the
  app, or how they came to be in the two folders; which copy, settings or HDR
  choices were used; whether any export failed; or what else the folders hold
  beyond the `.jpg` files of `exports-new`. `~/gus-qa286` was not opened or
  listed for this record.
- **P5:** not reported on its own. It is not recorded as performed or passed.
- **P6:** the comparison was run and its output given. On the files named it
  found no difference. It is not evidence about the owner's own photos, so it
  adds nothing there to AC15 or AC18.
- **P3 and P4** (optional): not reported.
- **Checks left open:** none named.
- **Problems:** none reported.
- **Acceptance criteria:** unchanged. AC15 and AC18 stay Pass (carried) on the
  owner's "Both done" about f50607d and the equal bytes this pass measured (B18,
  D4), not on this output.

The sign-off at f50607d and the answer on P1 and P2 stay on record above. #316,
#317 and #320 are issues of their own, and the PRD still says Ship is to be run
again before merge.

Safety, this record: nothing was built, launched or committed; only this file
was changed.
