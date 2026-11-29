# Export gain-map photos in HDR: QA

Owner: qa-tester. Date: 2026-11-28. Step 4 of `docs/WORKFLOW.md`. Issue: #286.
Tested: `feature/gain-map-hdr-export` at 5a20e94, on an Apple M4 Pro, macOS
27.2.1 (26B131), SDK 27.2. "develop" below is the merge base c610eca, built in
a scratch copy outside the checkout.

## Verdict

**Not passing yet: 15 of 18 criteria pass, AC8 fails as worded (Q1), and AC15
and AC18 are the owner's, by eye.** Q1 needs the product manager's ruling: the
metadata is in the HDR file, but macOS's reader (ImageIO) does not read all of
it back. Nothing else failed.

Test runs: `swift build --build-tests` clean; full `swift test` once, 1705
tests in 233 suites passed (110 s); `ULTRAHDR_SAMPLE=<spike's public Pixel
file> swift test --filter "HDRExport|GainMapAttachment"`, 27 tests in 4 suites
passed (112 s), so AC4, AC6 and AC16 were measured on the Ultra HDR sample at
this commit too. The Xcode 26.3 build was not rerun here (`status.md` and
`code-review.md` report it).

Safety: only copies of the bundles with identifiers of their own ran, all from
the shell with `--debug-script` and a scratch `--library-root`; no activated
launch; publishing went to the fake server on 127.0.0.1 only. Every `photocli`
run that opens a library named a scratch one (`help` and `adjustments` open
none and were run without the option). Afterwards no
instance was running, and neither the owner's library folder nor
`~/Pictures/Exports` held a file newer than the start of the run.

## Acceptance criteria

Test suites are in `Tests/PhotoCoreTests/`: Fidelity =
`HDRExportFidelityTests`, Job = `HDRExportJobTests`, Rules =
`HDRExportRuleTests`. S-numbers are under **Scripts**, B-numbers under
**Black-box checks**.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 | Script | B1: against develop's `photocli`, 9 settings (4 metadata levels, 3 color spaces, JPEG and TIFF), HDR off for 6 photos and on for the 3 without HDR: 79 of 81 files byte for byte equal; the other 2 (a photo with IPTC records, not at None) have the same picture data and profile bytes and the same ImageIO fields and XMP tags (#302). A watermarked preset: 4 of 4 equal. Within one run: Job `onlyPhotosWithHDROnGetAGainMap` | Pass |
| AC2 | Test | Job `onlyPhotosWithHDROnGetAGainMap`, `commandLine`. Also B2 and S3 | Pass |
| AC3 | Test | Job `keepsTheSDRExport`, `onlyPhotosWithHDROnGetAGainMap`. B2: 48 HDR and SDR pairs, picture, profile, JFIF and quantization tables identical, same metadata blocks. B1: the same for 2 HDR files with a watermark. B4: at fit, short edge, percent, odd, 150% and 16 px sizes | Pass |
| AC4 | Test | Fidelity `readsBackAsTheReference`, 5 source kinds by 6 cases: 0.0017 to 0.0136 (limit 0.05); the synthetic ISO source can go brighter than its stated headroom (2.35, ceiling 4.00). `spotAreaFollowsTheFix`. Geometry checked from outside, B5 (see Q2) | Pass |
| AC5 | Script | S4: exports with the loupe taking the screen as SDR, as 4 times headroom, and with Show HDR off are the same file byte for byte. B and W: Fidelity `blackAndWhiteStaysGray` (chroma 0.00000, 5 kinds), B4. Job `sameFileWhateverTheDisplay` varies neither (see Q4) | Pass |
| AC6 | Test | Fidelity `watermarkKeepsItsBrightness`: 0.0022 to 0.0033 stops, while the picture elsewhere differs by 0.65 to 1.48 | Pass |
| AC7 | Test | Job `ruledOutWritesSDR` (4 combinations), `commandLine`; Rules `availability`, `commandLineObject`. B3 (5 combinations: no gain map, `hdr.written` 0, reason and message); S1, S3 (sheet captions and warning, `hdr 0`) | Pass |
| AC8 | Script | B2, B6. Profile, pixels per inch and the JFIF segment hold, and the file's own metadata blocks hold the same values. But for an original with a capture date or IPTC-only fields, ImageIO reads fewer metadata fields from the HDR file than from the SDR export, at All and All except location. Job `keepsTheSDRExport` passes because its photos have neither | **Fail** (Q1) |
| AC9 | Test | Job `mastersAndStop`, `failedHDRWritesNothing`. B7: HDR exports with Replace into the masters' folder, a link to it and a folder holding a renamed copy of a master: masters and the copy unchanged; read-only folder: write error, empty. S10: Stop midway left 4, 4 and 8 complete files, none hidden (see Q4) | Pass |
| AC10 | Test | Rules `notice`. S1: 2 with HDR and 3 others, both sentences; S4, S5: singular forms, pair, video, virtual copy | Pass |
| AC11 | Test | Job `failedHDRWritesNothing`, `originalWithoutAGainMapFails`; Rules `activityReport`. S3 | Pass |
| AC12 | Test | Rules `presets`. S6, S8: a preset saved by develop's app loads with it off; one saved on restores it, also after a relaunch | Pass |
| AC13 | Test | Job `commandLine`. B2, B8 (`--preset`, an override, `photocli render` SDR) | Pass |
| AC14 | Script | S6, S7: develop's app and this build (defaults, and a preset with HDR on) published the same 5 photos from copies of one library: picture and metadata digests identical in all three. No gain map: Job `publishingStaysSDR`; Rules `publishing`. Sheet: S7 | Pass |
| AC15 | Person | P1 | Open |
| AC16 | Test | Fidelity `statesTheOriginalsHeadroom`: stated headroom equals the original's for all 5 kinds; ISO kinds 0.0016 to 0.0113 at 1.5 and 2; Apple only 0.052 to 0.068, always brighter, within the owner's ruling (RI-E1). `appleOnlyMapsAreFittedByAnotherRule`. B2: headroom of `photocli`'s files equals the originals' | Pass |
| AC17 | Test | Job `keepsTheSDRExport` (0.9 and 0.5, tables equal and differing between qualities). B2 | Pass |
| AC18 | Person | P2. Not done; stays an open check | Open |

By test 12, by script 3 (AC1, AC5, AC14), open for a person 2, failed 1.

### AC8's `{JFIF}` condition (asked by the product manager)

Confirmed. `keepsTheSDRExport` runs all four metadata levels
(`ExportSettings.Metadata.allCases`). At each it asserts that the SDR export has
a JFIF segment and that the HDR file's is the same byte for byte, and it drops
`{JFIF}` from the expected ImageIO fields only when the HDR file reports none.
B2 agrees from outside at all four levels in sRGB and Display P3: the 18-byte
segment is identical, and ImageIO reports no `{JFIF}` for any HDR file. The
condition holds; what Q1 reports is outside it.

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

For the engineer (Q1 also for the product manager).

### Q1. AC8: ImageIO does not read all of the SDR export's metadata from the HDR file

Steps (B6): a gain-map HEIC with HDR on whose original has a capture date and
IPTC City, State, Country, country code, Sub-location, Headline, Credit, Source,
Special Instructions and Object Name; export it in HDR and in SDR at metadata
All; read both with `CGImageSourceCopyPropertiesAtIndex`.

Expected (AC8): the same fields and values; the one exception the PRD allows is
`{JFIF}`.

Actual:

| Original and level | `{IPTC}` read from the SDR export but not from the HDR file |
|---|---|
| The fields above, All | City, Province/State, Country name and code, SubLocation, Headline, Credit, Source, SpecialInstructions, DateCreated, TimeCreated (only ObjectName is left), plus 11 XMP tags in `CGImageSourceCopyMetadataAtIndex` |
| The same, All except location | Headline, Credit, Source, SpecialInstructions, DateCreated, TimeCreated |
| A dated photo with no IPTC of its own and one library keyword, All or All except location | DateCreated, TimeCreated |
| Copyright and contact only, None | nothing |
| A dated photo with no IPTC and no library fields | nothing |

ExifTool reads the same IPTC values from both files (only record order differs,
#302): the data is in the HDR file. DateCreated and TimeCreated are not stored
in the IPTC block of either file; ImageIO derives them for the SDR export only.
Inserting either of the two added segments alone into the SDR export is enough
to cause it, the same trigger as the `{JFIF}` case; after reading properties
ImageIO also reports such a file's type as `public.heic` (see P2). Readers that
use ImageIO are likely to show no City, Headline or Credit for the HDR file.
The commonest case is the third row: a camera photo with any keyword or caption.

Test gap: `keepsTheSDRExport`'s HDR sources have no capture date and no IPTC of
their own, so it cannot see this; with a dated source its dictionary comparison
should fail (not run: QA writes no tests). It also compares the XMP packet by
size only. `status.md`'s Known limits and the user guide name neither.

**Requirements issue** (product manager): either extend RI-E2 ("AC8 is about the
metadata the file holds") to the fields ImageIO derives or reads from the IPTC
block, and say so in the PRD and the user guide; or require them to read back,
which means a change to what the HDR file holds.

### Q2. No test shows that the brightening follows crop, turns, Straighten, Distortion or resizing

AC4's reference is `ExportRenderer.pictures(...).hdr`, the renderer's own
picture. A gain map placed with the wrong geometry would be wrong in the file
and in the reference alike, and AC4 would still pass. Only the spot is checked
independently (`spotAreaFollowsTheFix`). AC16 compares with the loupe only for
unedited photos. The behavior is right today: B5. A test would compare an edited
export with an expectation that does not come from `pictures()`.

### Q3. The security fix (L1) has no test

Nothing in the new suites plants a link at the hidden name or watches the
destination, so a return to reading the written file back would pass every test.
Verified by reading only (`code-review.md`, second pass).

### Q4. Narrower test gaps (behavior verified by hand here)

- AC9: no test stops an export while an HDR photo is being rendered or written
  (`mastersAndStop` cancels before the start): S10. The master protection suites
  run with Include HDR off; the one HDR case is a master's name with Replace: B7.
- AC5: `sameFileWhateverTheDisplay` runs two identical exports; it takes no
  display or View setting to vary (the export has no such input): S4.

### Q5. `status.md`, For the owner, is out of date (docs)

Spike #311's samples are said to be gone. They exist (27 files with the
source and `README.txt`, path B files included), in this session's temporary
folder; AC18 asks for them if they exist. The prose also asks to copy photos
into a folder before the command that creates it. P1 and P2 below replace those
steps.

### Q6. Not from this branch: some rotated HEICs export cropped, with a black band

A HEIC written by Core Image's `heifRepresentation` with EXIF orientation 6
exports landscape, the upright picture cut off at the top and a black band on
the right, in develop's SDR export exactly as here.
`CIImage(contentsOf:options: [.applyOrientationProperty: true])` returns the
unturned extent for it; ImageIO's thumbnail with transform is right. A rotated
JPEG and a rotated HEIC written by ImageIO come out right. Real iPhone files
were not tested (P1 includes a portrait photo). The branch's synthetic HEIC
fixtures with orientation 6 are such files, so those cases compare two cropped
pictures. Proposed follow-up issue (bug): "Some rotated HEICs render cropped
with a black band", body as above.

## Black-box checks

All with release `photocli` builds of this branch and of develop, on scratch
libraries made by `photobench import`. `photobench` makes no gain-map photos, so
a scratch program compiled with `Sources/PhotoFixtures/SyntheticImages.swift`
and `HDRTestImages.swift` wrote them (1600 x 1200): `GM_0001.heic`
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

## Scripts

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

## For a person

P1 and P2 matter most: they are the only evidence for what a viewer shows. P3
and P4 are small and can be left open by name.

Setup. Run the first command soon: the samples are in a temporary folder that
does not survive a restart.

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/nostalgic-snyder-2098cb
```

```zsh
ditto /private/tmp/claude-501/-Users-randy-Projects-Gus--claude-worktrees-nostalgic-snyder-2098cb/984927b2-c830-4c85-a7e0-a3550f6168f2/scratchpad/samples ~/gus-qa286/samples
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

Click the window to bring it forward. The copy has its own preferences, so your
app's settings are not changed. These commands were run on a scratch folder with
synthetic photos (the last one with a script that quits).

- **P1 (AC15).** Turn **HDR** on for your photos; edit one (exposure, a crop
  with Straighten, a spot). **File ▸ Export…**, JPEG, Display P3, **Include
  HDR**, into `~/gus-qa286/exports`; once more with a watermark, a long edge and
  output sharpening. Open the files in Preview and in Photos on the HDR display
  beside the loupe: they look alike, the brightening sits on the same picture
  content, the watermark is not brightened, and the upright photo is whole, with
  no black band (Q6). Export again with Include HDR off: on a viewer or screen
  without HDR the two look the same. A pre-iOS 18 photo may show slightly
  brighter mid-tones than the loupe on a dimmed display (accepted, RI-E1).
- **P2 (AC18, ruling 14).** In `~/gus-qa286/samples`, compare each macOS-written
  file with its by-hand twin: `pixel-plain-full-p3-hdr.jpg` with
  `pixel-plain-full-p3-hdr-mux.jpg`, and
  `pixel-meta-displayP3-all-q90-hdr.jpg` with the same name ending
  `-hdr-mux.jpg`. Open them in every viewer you care about (Preview, Photos,
  phone, browser, any service you send photos to), then the build's own files
  from P1 the same way. Each shows HDR or the SDR picture, never a damaged one
  or a refusal. If a viewer shows a `-hdr.jpg` in HDR but its `-mux.jpg` only in
  SDR or damaged, the switch to path A applies. One measured difference to watch
  for: after reading properties, macOS reports the `-mux.jpg` files (and
  Google's own Ultra HDR original) as HEIC, the `-hdr.jpg` ones as JPEG, so note
  any app or service that treats one as a HEIC. The samples were made by the
  spike, not this build, so the build's files must be checked as well.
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

None yet.
