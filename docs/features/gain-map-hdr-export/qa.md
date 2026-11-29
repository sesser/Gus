# Export gain-map photos in HDR: QA

Owner: qa-tester. Date: 2026-11-29. Step 4 of `docs/WORKFLOW.md`. Issue: #286.
Tested: third pass, `feature/gain-map-hdr-export` at 9904807 (first pass:
5a20e94; second: 286ea5e), on an Apple M4 Pro, macOS 27.2.1 (26B131), SDK
27.2. "develop" below is the merge base of the first pass, c610eca, built in a
scratch copy outside the checkout.

## Verdict

**Passes: 18 of 18 criteria pass and none fails. The owner signed off on
2026-11-29 at f50607d** (step 5), naming no check as left open and reporting no
problem. AC15 and AC18, the owner's by-eye criteria, pass on the owner's word,
given after the sign-off was recorded: asked about the look check (P1) and the
viewer check (P2), he answered "Both done. ✅". He named no viewers or files and
gave no per-step results (**Follow-up**). Q7 is fixed (AC8 revised by the
owner's ruling; the test and the user guide meet it), Q2 to Q5 stay fixed, Q1 is
closed by RI-E3, and Q6 and Q8, neither this branch's, are #316 and #317. Next:
Ship (step 6).

No product code changed since 5a20e94: `git diff 5a20e94..HEAD --
Sources/PhotoCore Sources/PhotoApp Sources/PhotoUI Sources/PhotoCLI Scripts
Package.swift` is empty, and `git diff --stat 286ea5e..HEAD -- Sources Scripts
Package.swift` is empty too. So results that rest only on product code stand,
at the commit they were made: black-box checks B1 to B8 and scripts S1 to S11
at 5a20e94; S12 at 286ea5e. Since 286ea5e only
`Tests/PhotoCoreTests/HDRExportJobTests.swift`, the user guide and the
feature's documents changed.

Third pass, at 9904807: `swift build --build-tests` clean; full `swift test`
once, **1712 tests in 233 suites passed** (114 s; suites that need a sample
file named in the environment are skipped); `HDRExportJobTests` again by
itself, 16 of 16; B11 (below), which reruns B9 and B10 on this build. Not rerun
here: the CI toolchain build (`status.md` and `code-review.md` report it clean
after a4b0fc3, the last commit that touched a test) and
`Scripts/build-app.sh` (last run by QA at 286ea5e, same product code). The
`ULTRAHDR_SAMPLE` run was last made at 5a20e94.

## Acceptance criteria

Test suites are in `Tests/PhotoCoreTests/`: Fidelity =
`HDRExportFidelityTests`, Job = `HDRExportJobTests`, Rules =
`HDRExportRuleTests`. S-numbers are under **Scripts**, B-numbers under
**Black-box checks**. Every test named passed at 9904807.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 | Script | B1: against develop's `photocli`, 9 settings (4 metadata levels, 3 color spaces, JPEG and TIFF), HDR off for 6 photos and on for the 3 without HDR: 79 of 81 files byte for byte equal; the other 2 (a photo with IPTC records, not at None) have the same picture data and profile bytes and the same ImageIO fields and XMP tags (#302). A watermarked preset: 4 of 4 equal. Within one run: Job `onlyPhotosWithHDROnGetAGainMap` | Pass |
| AC2 | Test | Job `onlyPhotosWithHDROnGetAGainMap`, `commandLine`. Also B2 and S3 | Pass |
| AC3 | Test | Job `keepsTheSDRExport`, `onlyPhotosWithHDROnGetAGainMap`. B2: 48 HDR and SDR pairs, picture, profile, JFIF and quantization tables identical, same metadata blocks. B1: the same for 2 HDR files with a watermark. B4: at fit, short edge, percent, odd, 150% and 16 px sizes. B11: 44 more pairs, picture, profile and JFIF the same | Pass |
| AC4 | Test | Fidelity `readsBackAsTheReference`, 5 source kinds by 6 cases (the turned `iso` source decodes upright, `turnedSourcesDecodeUpright`); `spotAreaFollowsTheFix`; `brighteningFollowsThePicture`, 18 exports: IoU 0.960 to 0.983 (limit 0.9), 0 pixels farther than 4 px (numbers from the second pass) | Pass |
| AC5 | Test | Job `sameFileWhateverTheLoupeShowed`, `sameFileWhateverTheDisplay`; Fidelity `blackAndWhiteStaysGray`. S4: loupe taking the screen as SDR, as 4 times headroom, and with Show HDR off give the same file byte for byte. B4 | Pass |
| AC6 | Test | Fidelity `watermarkKeepsItsBrightness`: 0.0022 to 0.0033 stops, while the picture elsewhere differs by 0.65 to 1.48 (first pass) | Pass |
| AC7 | Test | Job `ruledOutWritesSDR` (4 combinations), `commandLine`; Rules `availability`, `commandLineObject`. B3; S1, S3 | Pass |
| AC8 | Test | Job `iptcBlockKeptThoughImageIODoesNotReadIt` (4 levels), `keepsTheSDRExport` (4 levels, 2 qualities), `onlyPhotosWithHDROnGetAGainMap`. B11, from outside: 44 pairs, none outside AC8. User guide read. Condition by condition below | Pass |
| AC9 | Test | Job `mastersAndStop`, `mastersByLinkAndByContent`, `stoppedMidwayLeavesOnlyWholeFiles`, `failedHDRWritesNothing`, `neverReadsBackTheDestination`. B7, S10 | Pass |
| AC10 | Test | Rules `notice`. S1: 2 with HDR and 3 others, both sentences; S4, S5: singular forms, pair, video, virtual copy | Pass |
| AC11 | Test | Job `failedHDRWritesNothing`, `originalWithoutAGainMapFails`; Rules `activityReport`. S3 | Pass |
| AC12 | Test | Rules `presets`. S6, S8: a preset saved by develop's app loads with it off; one saved on restores it, also after a relaunch | Pass |
| AC13 | Test | Job `commandLine`. B2, B8 (`--preset`, an override, `photocli render` SDR) | Pass |
| AC14 | Script | S6, S7: develop's app and this build (defaults, and a preset with HDR on) published the same 5 photos from copies of one library: picture and metadata digests identical in all three. No gain map: Job `publishingStaysSDR`; Rules `publishing`. Sheet: S7 | Pass |
| AC15 | Person | P1. Owner, 2026-11-29, after sign-off: "Both done. ✅"; no per-step results (**Follow-up**) | Pass (owner's report) |
| AC16 | Test | Fidelity `statesTheOriginalsHeadroom`: stated headroom equals the original's for all 5 kinds; ISO kinds within 0.05 at 1.5 and 2; Apple only 0.052 to 0.068, always brighter, within the owner's ruling (RI-E1; numbers from the first pass). `appleOnlyMapsAreFittedByAnotherRule`. B2 | Pass |
| AC17 | Test | Job `keepsTheSDRExport` (0.9 and 0.5, tables equal and differing between qualities). B2 | Pass |
| AC18 | Person | P2. Owner, 2026-11-29, after sign-off: "Both done. ✅"; no viewers or files named (**Follow-up**) | Pass (owner's report) |

Passed by test 14 (AC2 to AC13, AC16, AC17), by script 2 (AC1, AC14), by a
person 2 (AC15, AC18, on the owner's report); open 0, failed 0.

### AC8, condition by condition (third pass, at 9904807, wording of 2026-11-29)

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

All as raised; none is open against this branch. Their state is under
**Follow-up**.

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

## For a person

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
