# Video looks: QA

Owner: qa-tester. Date: 2026-12-09. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/video-looks` at `99c3c04` (last source change `995a625`; the
two commits after it touch only `docs/`), on an M4 Pro Mac, macOS 27.2.1, SDK
27.2, Swift 6.4.2; CI toolchain Xcode 26.3. Re-checked at `1c33b39` (the
browser's double-click and pick, `bdb0985` and `5d3c8b4`): see Follow-up.
Issue #369 (Complexity: Hard). Requirements: PRD #100, R7 to R11, R15, and
R13 and R14 for looks; criteria AC6, AC7, AC13, AC14, AC15. Design:
`../video-editing-export/design.md` §10, §17.10 to §17.11, and the rulings in
`design-review.md`.

## Verdict

Passes. Every acceptance criterion this slice owns holds, by test and by a
scripted run of the bundled app, and the key tests fail when the behavior
they guard is broken (six mutations, each caught). The one finding (Q1, a
misleading Activity line when the only target video can't be changed) is
fixed in `f40e625` and closed (see Follow-up). No finding is open. What is
left needs eyes on screen: P1 to P11 (P10 and P11 from the re-check of the
browser fix, which passes).

## Builds and test runs

| Command | Result |
|---|---|
| `swift build --build-tests` | Build complete, exit 0 |
| `swift test` (full) | 2062 tests in 265 suites passed, 118.6 s, 1 known issue (`RAWDecodeTests`, #346, not this branch) |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, exit 0. It was already up to date: nothing in `Sources/`, `Tests/`, `Scripts/` or `Package.swift` changed after `995a625`, which `status.md` records as built with this toolchain (`git diff --stat 995a625 HEAD` on those paths is empty) |
| `Scripts/build-app.sh all` | Both bundles built and signed; library Help Book 55 topics, importer's 3; `vtool -show-build`: minos 15.0, sdk 27.2 |
| `swift test --skip-build --filter Video` (every video suite and the gate's: 89 tests in 15 suites), 20 times | 20 of 20 passed, 6.8 to 7.2 s each (see Determinism) |
| Signatures, `05c237f..HEAD` | All 13 commits `G` |

**Mutations.** I applied each mutation to a scratch copy of `HEAD` (`git
archive`, outside the checkout), rebuilt it and ran the three look suites
(`VideoLookTests|VideoLookRenderingTests|VideoLoupeLookTests`, 34 tests).
Baseline: 34 of 34 passed.

| Mutation (what it breaks) | Tests that failed |
|---|---|
| `VideoLook.replacing` keeps the old look's Exposure when the new look sets none (merging, against R10) | `aLookReplacesTheWholeLook` |
| `VideoExporter` ignores the look (exports the look-less picture) | `theExportMatchesTheLoupe`, `anHDRClipWithALookExportsAsTheLoupeShowsIt`, `aTrimmedClipPlaysItsLookAsItExports` (both cases), `aLookReachesTheFramesOfAnEmptyEdit` (both cases) |
| `PreviewService.videoPoster` ignores the look (R14) | `thePosterShowsTheLook` |
| `BatchEdit.select(.include)` drops offline videos (R11 ruling) | `videosAreKeptApartOnlyWhenTheCommandTakesThem` |
| Show Original's picture is the source as decoded (HDR stays HDR; §10.4 asks for the SDR export) | `aClipWithoutALookPlaysAsDecoded` |
| `VideoLook.replacing` writes over a stack this build can't read | `aStackThisBuildCannotReadKeepsItsLook`, `aBatchLeavesUnreadableVideosAlone` |

The HDR tests' failures on the unfixed compositor are recorded in
`status.md`; I did not repeat them.

**Determinism.** Code review C1 (video suites failing about 1 run in 10 side
by side) was fixed by the `.videoWork` gate and shown with 70 clean runs in
`status.md` and 30 in `code-review.md`. My 20 more clean runs of the whole
video set (89 tests), plus the full run, bring it to 120 clean runs of sets
that include the four suites that failed. That rules out a 1-in-10 flake
rate with wide margin and bounds the rate below about 1 in 40 (95 %), no
lower.

## Acceptance criteria

| AC / requirement | How | Evidence | Result |
|---|---|---|---|
| AC6 (R8, R9): a preset with Exposure, a LUT, grain and sharpening changes the picture by the first two and names grain and sharpening | Test, Script | `VideoLookTests.aPresetGivesOnlyItsColorAndToneParts`, `everyPartIsAppliedOrNamed`, `whiteBalanceIsTheRelativeKind`, `groupsThePresetDoesNotSetAreLeftOut`; `VideoLoupeLookTests.aPresetSaysWhatItLeftOut`. Run B: Activity "Videos skipped: Sharpening, Grain."; the catalog shows each video's stack holding only `videoLook`, Exposure and the Warm table, the photos all four parts. Run E: loupe frame against the look-less export, mean difference 35 levels | Pass |
| AC6 (R9): a preset of grain alone changes nothing and says so, no undo step | Test, Script | `aPresetWithNothingForVideoGivesNoLook`, `aNoteLastsUntilTheLookChanges`. Run D (loupe): GrainOnly gives the caption and announcement "“GrainOnly” has nothing that applies to video.", Activity the same, the undo menu unchanged (no step). Run B (grid, with photos): the videos' hashes unchanged | Pass |
| AC7 (R7, R13, R22), built-in half: a frame of the export matches the same moment in the loupe, SDR and any clip with a look | Test, Script | `VideoLookRenderingTests.theExportMatchesTheLoupe`, `anHDRClipWithALookExportsAsTheLoupeShowsIt`, `aTrimmedClipPlaysItsLookAsItExports(hdr:)`, `aLookReachesTheFramesOfAnEmptyEdit(hdr:)`, `aLookKeepsFrameTimesAndOrientation` (each fails when the export drops the look). Run E: the app's own loupe frame (`video frame`, through the player item's composition) against the app's own export at the same time: SDR mean 0.82 levels, flat areas within 2; trimmed clip (source 2.0 s, export 1.0 s) mean 1.2; HLG mean 1.45 (against 8.8 for the look-less export). See Scripts | Pass |
| AC7, ffmpeg half (built-in and ffmpeg exports match) | n/a | Slice 4 (#371) | Not this slice |
| AC13 (R11): a preset on a selection of videos and photos changes all in one undo step; an offline video gets the look, and its thumbnail shows it once the volume is back | Test, Script | `VideoLookTests.aPresetReachesPhotosAndVideosAsOneChange`, `videosAreKeptApartOnlyWhenTheCommandTakesThem`. Run B: seven items (2 photos, 1 HLG, 2 SDR, 1 offline, 1 unreadable), one Apply Preset Mix; one Undo restores all six changed items (hashes back to the stored ones), one Redo reapplies them; the offline video's stack holds the look. Run C: the offline video's thumbnail is blank with the offline badge, then drawn once its disk image is attached mid-run | Pass |
| AC13, a duplicated video holds a different trim | n/a | Slice 1 (#368) | Not this slice |
| AC14 (R14): the grid shows the edited duration and a thumbnail with the look; an edited video can be recognized | Test, Script | `thePosterShowsTheLook` (fails when posters ignore the look), `aSmallPosterShowsTheLookOfTheFullOne(hdr:)`, `VideoLookTests.theItemKnowsItsLook`, `VideoLoupeLookTests.theGridNamesWhatIsEdited`. Runs B, E: tooltip and VoiceOver words "Look applied", "Trimmed, look applied", the unreadable video "Edited"; the trimmed video's badge 0:03 with its look. Run C: thumbnails drawn | Pass |
| AC15 (R10): preset B over preset A leaves nothing of A; a LUT then leaves only the LUT | Test, Script | `aLookReplacesTheWholeLook` (fails when a new look merges). Run D: Mix, then SatOnly ("Preset: SatOnly"), then the Cool table ("LUT: Cool"), each one undo step; two Undos give Mix back. Run B: a video's stack after Mix holds only Mix's video parts | Pass |
| R7: a LUT at full strength, or the preset's strength; looks as on a photo | Test | `aTableAppliesAtFullStrength`, `everyPartIsAppliedOrNamed` (preset strength 60 kept). "As on a photo": the frame goes through the photo pipeline's own `AdjustmentRenderer.render` in the photo working space (`VideoLookRenderer`); no test compares the two directly (see Not filed) | Pass |
| R10: no sliders; a look can be removed | Script, Test | Runs F, G: the Look section has only Choose Look-Up Table…, Remove Look, Show Original and the heading's reset; no slider. Loupe Remove Look (run F) and grid Adjust ▸ Video ▸ Remove Look on four videos (run B) are each one undo step; the trim stays (catalog after run B: MVI_00004's trim-only hash comes back). `VideoLoupeLookTests.removingALookKeepsTheTrimAndLeavesOthersAlone` | Pass |
| R11, offline videos | Script, Test | See AC13. Every catalog History row is there for the offline video (`Apply Preset Mix`, its Undo and Redo, `Remove Look`, its Undo) | Pass |
| R13: the loupe plays the trimmed range with the look; no frame before the look is known; a clip with no look plays as decoded (HDR stays HDR) | Test, Script | `aTrimmedClipPlaysItsLookAsItExports`, `aClipWithALookWaitsForItsRead`, `aClipWithoutALookPlaysAsDecoded`. Run F: right after opening a video with a look, no player item (`shown -`), then the look's composition; after Remove Look the item has no composition (`composition none shown source`). Run E: the trimmed clip's player is 3.2 s long and its frame matches the export | Pass |
| R13, live look change while playing | Script, Person | Run F: playing from 1 s, the Warm table applied: still playing at 2.75 s; Undo: still playing at 4.66 s, back to Mix. Smoothness on screen is P2 | Pass (scripted); P2 open |
| R13, 4K playback with a heavy look | Person | P1 (measured by the engineer: about 30 fps for a look with everything, status.md) | Open |
| R15: Show Original compares the original with the look | Test, Script, Person | `thePictureFollowsTheLookAndShowOriginal`, `showOriginalNeedsALookAndEndsWhenItChanges`, `leavingTheVideoEndsShowOriginalAndTheNote`, `startingTrimModeEndsShowOriginal`, `theOriginalOfAnHDRClipIsItsSDRExport`. Run D: the button reads Show Adjustments, caption "Original", VoiceOver value "showing original", the loupe's menu and actions offer Show Adjustments; SDR Show Original's frame is identical to the source frame (difference 0) and matches the look-less export (mean 0.18). Run E (HLG): Show Original keeps the compositor (SDR) and matches the look-less SDR export (mean 1.3). Run G: Trim… ends Show Original and trim mode shows the look; it is dimmed while trimming. Run D: it works in review. `\`, ⌘T and the toolbar item need a key window: P5, P6, P9 | Pass (scripted); P5, P6, P9 open |
| HDR clip with a look (§10.2) | Script, Person | Run E: HLG clip, Look section `hdr true hdrCaption true`, player composition `PhotoCore.VideoFrameCompositor`, no color transfer (the app converts). The dimming on an HDR screen is P4 | Pass (scripted); P4 open |
| A stack this build can't read is left untouched | Test, Script | `aStackThisBuildCannotReadKeepsItsLook`, `aBatchLeavesUnreadableVideosAlone`, `storedLooksThatDoNotReadAreRefused`. Runs B and F: a video whose stack holds a later build's `videoAudio` operation; Apply Preset (grid and loupe), grid Remove Look, the browser's Apply and loupe Remove Look; its stored stack is byte-identical before and after (`shasum` 465fa5f7…), Activity "1 video was left unchanged: its edits can't be changed in this version.", grid words "Edited", the Look section replaced by the unreadable message. See Q1 | Pass |
| Presets section for a video (design review I2, N6, N7) | Script, Person | Run G: Thumbnails stored, the video shows the list (stored choice kept, a photo shows tiles again), the switch's segments both say "Presets are listed by name for videos.", Save… dimmed with "Videos can't be saved as presets.", Mix marked "Applied to this video", its tooltip lists only "Tone, Look-Up Table". The tooltip on a dimmed segment showing on hover is P8 | Pass (scripted); P8 open |
| Context menus (design review I4) | Script, Person | Run D (loupe): Apply Preset ▸ (four presets), Trim…, Show Original / Show Adjustments, Remove Look. Run G (grid): Apply Preset ▸ on a video. Seeing them on a real right-click is P7 | Pass (scripted); P7 open |
| History names (user guide) | Script | Run F, History open: "Apply Preset Mix", "Look-Up Table", "Remove Look", with their Undo and Redo rows | Pass |
| Look-up table browser for a video (§10.2) | Script | Run F snapshot: each table previewed on the video's frame without its look, bottom-left **Remove Look**, Apply dimmed until a table is chosen | Pass |

Counts: the 5 criteria of this slice (AC6, AC7's built-in half, AC13, AC14,
AC15) pass, each by test and by script; 0 by test alone; 0 failed. AC7's
ffmpeg half and AC13's Duplicate half belong to other slices. The other rows
(R7, R10, R11, R13, R15, HDR, unreadable stacks, Presets, menus, History, the
browser) pass by test or script where a script can see them; 9 checks stay
open for a person (P1 to P9).

## Findings

**Q1 (minor, Fixed in `f40e625`). A preset that reaches no video still says what videos skipped.**
Steps: a video whose stored stack holds an operation this build can't read
(here a later build's `videoAudio`) in the loupe; Adjust ▸ Apply Preset ▸ a
preset with Exposure, a LUT, Sharpening and Grain (run F). The grid takes the
same path (`applyingAdjustmentPreset`), so a grid selection of only such videos
should do the same; I ran only the loupe case. Expected: Activity says only "1 video was left
unchanged: its edits can't be changed in this version." Actual: it also says
"Videos skipped: Sharpening, Grain.", which reads as though the video took the
rest. Nothing is written (the stack is byte-identical). `reportVideoNote` runs
in `changeAdjustments`'s `then` (`PresetActions.swift:68-71`) whatever was
written. A fix is a few lines: report the note only when `written` contains
one of the preset's video ids (the `then` closure is already given
`written`). It is code this branch added and small, so it is the engineer's
to fix or the owner's to accept; it doesn't block sign-off.

No missing test for an acceptance criterion: every one has a test, and the
six mutations above show that the key ones fail without the behavior.

## Scripts

Setup (scratch only):

```
S=/private/tmp/claude-501/s/426908648982/scratchpad/qa369
swift run -c release photobench generate --output $S/media --jpeg 2 --dng 0 --heic 0 --videos 4 --video-seconds 6
ffmpeg -f lavfi -i "testsrc2=size=1280x720:rate=30" -t 4 -c:v libx265 \
  -x265-params "colorprim=bt2020:transfer=arib-std-b67:colormatrix=bt2020nc" \
  -pix_fmt yuv420p10le -color_primaries bt2020 -color_trc arib-std-b67 -colorspace bt2020nc \
  -tag:v hvc1 $S/media/Shoot-001/HLG_00005.mov
hdiutil create -size 60m -fs APFS -volname QAOffline369 $S/offline.dmg
hdiutil attach $S/offline.dmg -mountpoint $S/vol -nobrowse
mkdir $S/vol/Card; mv $S/media/Shoot-001/MVI_00006.MOV $S/vol/Card/OFF_00006.MOV
photobench import --library-root $S/lib --source $S/media/Shoot-001
photobench import --library-root $S/lib --source $S/vol/Card
cp -R build/Gus.app $S/app/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest369qa $S/app/Gus.app/Contents/Info.plist
codesign --force --deep --sign - $S/app/Gus.app
```

Every launch: `$S/app/Gus.app/Contents/MacOS/Gus --library-root $S/lib
--debug-script "…"` from a shell, never activated (no `open`). After run A
the stack of MVI_00005 (version 6) was given a second operation a later build
would write, `{"kind":"videoAudio","kindVersion":1,"parameters":{"volume":0.5}}`,
after its trim, with its render hash recomputed the way `EditStack.renderHash`
does (sorted-key JSON of kind, kindVersion and parameters, SHA-256; the method
reproduced the stored trim-only hash first). Then the disk image was detached.
Frames were compared with a scratch Swift script that reads a PNG and the
movie's frame at a time through `AVAssetImageGenerator` (zero tolerance), draws
both into 8-bit Rec. 709 and prints the largest, 99.9th percentile and mean
channel difference and five samples.

**Run A, presets and trims.**
```
wait 2; sort fileName; luts; focus IMG_00001; loupe; wait 2; adjust exposure 1; lut Warm; adjust grain 40;
adjust amount 60; wait 1; preset save Mix; wait 1; adjust reset all; adjust grain 40; wait 1; preset save GrainOnly;
wait 1; adjust reset all; adjust saturation -40; wait 1; preset save SatOnly; wait 1; adjust reset all;
adjust exposure 0.5; adjust clarity 80; adjust dehaze 50; adjust shadows 60; adjust highlights -60; wait 1;
preset save Heavy; wait 1; adjust reset all; wait 1; preset; focus MVI_00004; wait 3; video print; video seek 1;
video in; video seek 4; video out; video print; focus MVI_00005; wait 3; video seek 1; video in; video print; quit
```
Presets "GrainOnly [Grain], Heavy [Tone, Presence], Mix [Tone, Sharpening,
Look-Up Table, Grain], SatOnly [Presence]"; MVI_00004 trimmed 1.00 to 4.20 s,
MVI_00005 from 1.00 s.

**Run B, the grid (offline volume detached).**
```
wait 3; sort fileName; video items; selectall; print selection; preset apply Mix; wait 2; print messages; video items;
print undo; undo; wait 2; video items; print undo; redo; wait 2; video items; preset apply GrainOnly; wait 2;
print messages; video items; print undo; video removelook; wait 2; video items; print undo; undo; wait 2;
video items; quit
```
Selection 7. After Mix: Activity "1 video was left unchanged: its edits can't
be changed in this version." and "Videos skipped: Sharpening, Grain."; the
HLG, MVI_00003 and OFF_00006 "Look applied", MVI_00004 "Trimmed, look
applied", MVI_00005 "Edited", unchanged. Undo "Apply Preset Mix": every hash
back; Redo: every hash forward again. GrainOnly: "“GrainOnly” has nothing that
applies to video.", no video hash moved (the photos' step is theirs). Remove
Look: one step "Remove Look" clears the four looks, MVI_00004 back to its
trim-only hash, MVI_00005 untouched; Undo puts all four back. Catalog after:
the stacks listed under AC6, MVI_00005's stack byte-identical.

**Run C, the offline thumbnail.** Launched with the disk image detached;
attached 12 s into the run.
```
wait 4; sort fileName; size 220; wait 3; snapshot $S/out/grid-offline.png; print items; wait 18;
snapshot $S/out/grid-online.png; print items; quit
```
Before: OFF_00006 blank with the offline badge. After: its thumbnail drawn.
(MVI_00005's tile was gray in this run because my first injection left a
wrong render hash, which the preview service refuses by design; corrected
before run D.)

**Run D, an SDR video in the loupe.**
```
wait 3; sort fileName; focus MVI_00003; loupe; wait 4; video look; video print; buttons; video seek 2;
video frame $S/out/d-look.png; video original; video look; video print; video frame $S/out/d-orig.png;
contextmenu video; video original; video look; print undo; preset apply GrainOnly; wait 1; video look;
print undo; print messages; preset apply SatOnly; wait 1; video look; video lut Cool; video look; print undo;
undo; wait 1; video look; undo; wait 1; video look; print undo; history; review on; video original; video look;
review off; video look; quit
```
"Preset: Mix", composition `AVCoreImageFilterCustomVideoCompositor` with
Rec. 709 transfer; Show Original: `AVFoundation` composition (the look-less
export's), button "Show Adjustments", caption "Original", value "4 of 7,
showing original"; the loupe menu as listed under Context menus; GrainOnly
leaves the undo menu as it was; SatOnly, then "LUT: Cool", Undo twice back to
Mix; in review Show Original turns on (`picture original`). The `history`
print here, with the panel closed, showed rows from before this launch only;
the catalog had every row, and run F's open panel shows them all.

**Run E, exports and frames.**
```
wait 3; sort fileName; focus MVI_00003; print selection; export window;
export set vformat=mov vcodec=h264 vsize=original vquality=high names=original dest=$S/out/e-sdr; export print;
export run; video removelook; wait 1; video items; export window; export set dest=$S/out/e-sdr-plain; export run;
undo; wait 1; focus MVI_00004; export window; export set dest=$S/out/e-trim; export run; focus HLG_00005;
export window; export set dest=$S/out/e-hlg; export run; video removelook; wait 1; export window;
export set dest=$S/out/e-hlg-plain; export run; undo; wait 1; video items; focus MVI_00004; loupe; wait 4;
video print; video seek 2; video print; video look; video frame $S/out/e-trim-loupe.png; focus HLG_00005; wait 4;
video look; video print; buttons; video seek 2; video frame $S/out/e-hlg-look.png; video original; video look;
video frame $S/out/e-hlg-orig.png; video original; history open; history wait; quit
```
Five exports, each "Exported 1 video.". Comparisons (max / 99.9th percentile /
mean, 8-bit levels):

| Loupe frame | Against | Result | Look-less reference |
|---|---|---|---|
| MVI_00003 with Mix, 2.0 s | its export, 2.0 s | 61 / 20 / 0.82; flat samples within 2 | look-less export: mean 35 |
| MVI_00003 Show Original, 2.0 s | source as decoded, 2.0 s | 0 / 0 / 0.000 | look-less export: mean 0.18 (re-encode floor: 32 / 11) |
| MVI_00004 trimmed with Mix, source 2.0 s | trimmed export, 1.0 s | 55 / 23 / 1.2 | untrimmed source at 2.0 s, no look: mean 35 |
| HLG with Mix, 2.0 s | its export, 2.0 s | 198 / 83 / 1.45 | look-less SDR export: mean 8.8 |
| HLG Show Original, 2.0 s | look-less SDR export, 2.0 s | 180 / 61 / 1.3 | export with look: mean 9.6 |

The largest differences sit on the sharp, saturated edges of the synthetic
and `testsrc2` pictures (H.264 and 4:2:0 chroma); the look-less re-encode
shows the same floor. The suites' tests check flat areas with derived
tolerances (3 SDR, 4 HDR). HLG: Look section "hdr true hdrCaption true",
composition `PhotoCore.VideoFrameCompositor transfer none`, Show Original
keeps the compositor.

**Run F, the Look section, a change while playing, trim, the browser, an
unreadable video.**
```
wait 3; sort fileName; inspector on; tab adjust; focus MVI_00003; loupe; video look; wait 4; video look; buttons;
print presetsbar; preset view print; video seek 1; video play; video lut Warm; video print; video look; undo;
wait 1; video print; video look; video play; video original; video trim; video look; video press Cancel;
video look; video removelook; wait 1; video look; print undo; undo; wait 1; video look; lutwindow open; wait 3;
lutwindow snapshot $S/out/f-browser.png; lutwindow close; wait 1; history open; wait 2; history;
focus MVI_00005; wait 4; video print; video look; buttons; preset apply Mix; wait 2; print messages; print undo;
video lut Cool; video removelook; wait 1; video look; quit
```
Right after opening, no item (`composition none shown -`), then the look.
Buttons: Presets, Look (heading reset "Remove Look"), Choose Look-Up Table…
("Choose a look-up table as this video's look"), Remove Look ("Play and export
the video without a look"), Show Original ("Compare with the original (\)"),
then Trim. Playing: the Warm table at 2.75 s and its Undo at 4.66 s, still
playing each time. Remove Look in the loupe: "No Look", no composition; Undo
gives Mix back. History, open: 15 rows from "Apply Preset Mix" to "Undo
Remove Look", "Look-Up Table" among them. MVI_00005: `state
unreadable(newerVersion(2))`, no Look or Trim section, actions without Trim
or Remove Look; Apply Preset Mix: the two Activity rows of Q1, undo menu
"Apply Preset Mix"; the table and Remove Look do nothing; stack byte-identical
after.

**Run G, the Presets section for a video, Show Original into Trim, the grid
menu.** Before it, `defaults write me.sesser.gus.debugtest369qa
adjust.section.presets -bool true` (the test copy's own domain; deleted
afterwards).
```
wait 3; sort fileName; inspector on; tab adjust; focus IMG_00001; loupe; wait 3; preset view thumbnails;
focus MVI_00003; wait 4; preset view print; print presetsbar; buttons; video original; video look; video trim;
video look; video press Cancel; video look; focus IMG_00002; wait 3; preset view print; grid; wait 2;
focus MVI_00003; contextmenu cell 3; quit
```
Video: list shown (4 rows), stored Thumbnails; both segments' help "Presets
are listed by name for videos."; Save… disabled, "Videos can't be saved as
presets."; Mix "Applied to this video", tooltip "Tone, Look-Up Table";
GrainOnly "No settings". Show Original on, then Trim…: trim mode on, picture
look, Show Original dimmed; Cancel: Show Original enabled again. The photo:
tiles again. Grid menu on the video: Apply Preset ▸ GrainOnly, Heavy, Mix,
SatOnly.

After every run: no instance left running, and nothing under the owner's
`~/Library/Application Support/Gus/Library` or in `me.sesser.gus.plist` newer
than the start of the session.

## For a person

The owner's sign-off list, in the bundled app on a scratch library (or a copy
of real clips). Keys and menus need the window to be key, which a scripted
launch here does not have.

- **P1.** 4K playback with a heavy look: a 4K clip, Apply Preset with Clarity
  or Dehaze (and Shadows/Highlights). Play it: frames may drop, the look never
  does; pause: the frame is sharp and has the look. (status.md manual check 1)
- **P2.** Change the look while the video plays: click a preset row, Apply a
  table in the browser, then ⌘Z. The picture changes in place, with no jump in
  time and no stop (scripted: time and play state kept, run F). (status.md 2)
- **P3.** The Look section's layout between Presets and Trim: the name, the
  HDR caption and a "Videos skipped" caption together, Choose Look-Up Table…
  on its own row, Remove Look and Show Original / Show Adjustments on one row,
  at the narrowest and widest inspector, with a long preset name (two lines,
  middle truncation). (M1)
- **P4.** An HLG iPhone clip on the Mac's built-in display (not the Dell, whose
  HDR is off): with no look it plays in HDR; apply a look and the picture dims
  to SDR, and the caption "Shown and exported in SDR while it has a look."
  shows. Show Original: SDR without the look. (status.md 4)
- **P5.** `\` on a video with a look, loupe focused: the Original badge and
  Show Adjustments; ⌘T then: trim handles show the look and the badge is gone;
  `\` does nothing while trimming. (M2, M10)
- **P6.** View ▸ Customize Toolbar…, add the Original item, open a video with
  a look: the item is enabled and toggles Show Original. (M4)
- **P7.** Right-click a video in the grid (Apply Preset ▸) and in the loupe
  (Apply Preset ▸, Show Original, Remove Look): the items show and act. (M5)
- **P8.** With Thumbnails chosen in Presets, focus a video: the view switch is
  dimmed on List and hovering either segment shows "Presets are listed by name
  for videos."; Save… shows "Videos can't be saved as presets."; a photo brings
  Thumbnails back. (M3, M9)
- **P9.** Review (F) on a video with a look: `\`, View ▸ Show Original and the
  toolbar Original item toggle it (scripted: the menu action works in review,
  run D). (M10)
- **P10.** (re-check, design §17.13) Open the look-up table browser, pick a
  table and Apply (or Cancel, or Escape), then open it again, on the same or
  another item: no tile is highlighted and Apply is dimmed until you click
  one; Return does nothing then.
- **P11.** (re-check, the owner's finding) In the browser, click one table,
  then double-click another: the double-clicked one is applied at once and
  highlighted, and Apply leaves it as the look; ⌘Z then takes it off. On a
  video and on a photo.

Not on the owner's list: M6 (Reduce Transparency and Increase Contrast) and
M7 (Full Keyboard Access in the Look section) stay open as optional checks;
M8 (VoiceOver) is not asked of the owner (standing ruling), and the strings it
would read were checked by script (runs B, D, E).

## Not filed

- When every targeted item's stack is unreadable, `changeAdjustments` still
  registers an undo step that writes nothing (it registers before the write,
  by design, #243 C4); photos behave the same, so it is not this branch's.
- No test compares a LUT on a video frame with the same LUT on a photo (R7,
  "looks as on a photo"); both go through `AdjustmentRenderer.render` in the
  same working space, and the two sources differ in transfer function anyway.
- The grid's context menu has Apply Preset but no Remove Look for videos, as
  designed (Adjust ▸ Video ▸ Remove Look and the loupe's menu have it).
- The debug script's `history` prints the closed panel's last loaded rows; with
  the panel open (`history open`) they are current. A tooling quirk only.
- A preset on only a video that can't be changed still adds "Apply Preset …"
  to Undo, and undoing it changes nothing: the step is registered before the
  write (`registerEditStacksUndo`), as for an unreadable photo on `develop`.
  Harmless.

## Follow-up

### Re-check: Q1 (2026-12-09, `98add91`, fix `f40e625`)

**Q1: Fixed. Closed.** `Scripts/build-app.sh` built the bundle (sdk 27.2);
full `swift test` once: 2071 tests in 266 suites passed, 129.0 s, 1 known
issue (#346). Scripted runs of the bundle, each on a fresh copy of the scratch
library (MVI_00004's look removed first, leaving its trim; MVI_00005 is the
video with a later build's operation). Stored rows (stack, hash, modified
date) and the History count were compared before and after each run.

| Case | Run | Activity | Stored | Result |
|---|---|---|---|---|
| Mix on the unreadable video alone, loupe | `1loupe` | only "1 video was left unchanged: its edits can't be changed in this version." (announced too; no note in the loupe) | no row changed, no History row; MVI_00005's stack 465fa5f7… | Pass |
| The same, grid | `1grid` | the same line only | the same | Pass |
| Mix on MVI_00004 and MVI_00005, grid | `2apply`, `2undo` | that line and "Videos skipped: Sharpening, Grain." | only MVI_00004 written (trim kept, look added), one History row; MVI_00005 byte-identical. One Undo of "Apply Preset Mix" takes the look off, Redo puts it back; no second preset step | Pass |
| GrainOnly on MVI_00003 (readable, has a look), grid and loupe | `3grid`, `3loupe` | "“GrainOnly” has nothing that applies to video." (loupe: in the Look section and announced too) | no row changed, no History row; no "Apply Preset GrainOnly" undo step | Pass |

```
1loupe: wait 3; sort fileName; wait 2; inspector on; tab adjust; focus MVI_00005; wait 1; print selection; loupe; wait 5; video print; print undo; preset apply Mix; wait 2; print messages; print undo; video look; quit
1grid:  wait 3; sort fileName; wait 2; focus MVI_00005; wait 1; print selection; print undo; preset apply Mix; wait 2; print messages; print undo; video items; quit
2apply: wait 3; sort fileName; wait 2; focus MVI_00004; wait 1; key shift+right; wait 1; print selection; print undo; preset apply Mix; wait 2; print messages; print undo; video items; quit
2undo:  as 2apply, then: undo; wait 2; print undo; video items; redo; wait 2; print undo; video items; undo; wait 2; print undo; quit
3grid:  wait 3; sort fileName; wait 2; focus MVI_00003; wait 1; print selection; print undo; preset apply GrainOnly; wait 2; print messages; print undo; video items; quit
3loupe: wait 3; sort fileName; wait 2; inspector on; tab adjust; focus MVI_00003; loupe; wait 6; video look; print undo; preset apply GrainOnly; wait 2; print messages; print undo; video look; quit
```

(`print undo` showing an empty name, `''`, is the debug script's own undo
group around `key` and `preset`.)

Safety: bundle copy `me.sesser.gus.debugtest369qa3`, run from a shell with
`--library-root`, never activated, its preferences deleted after; no instance
of it left running; nothing under the owner's library or in
`me.sesser.gus.plist` newer than the start of this re-check. The owner's
sign-off copy was running and was not touched. It was built before `f40e625`;
P1 to P11 stand as written.

### Re-check: the browser's double-click and pick (2026-12-09, `1c33b39`)

What changed: `bdb0985` (the owner's finding: a double-click in the look-up
table browser applied a table without choosing it, so Apply then applied the
table clicked before; now it chooses it too, photos and videos) and `5d3c8b4`
(design §17.13: the pick clears when the sheet closes by any route; code
review C5: the pick follows library reloads). Read against `status.md`
("Owner's finding") and design §17.13.

**Result: passes.** The fix does what the owner asked and §17.13 says, for a
video and a photo. No new finding. Q1 stays open, pending the owner.

| Check | How | Result |
|---|---|---|
| Double-click table B after picking A, then Apply: B | Script (run H video, run I photo): `select QA Warm`, then a posted double-click on QA Mono's tile (through the tile's own gesture), then a posted click on Apply | Pass: the double-click applies QA Mono at once and highlights it (`selection 'QA Mono'`); Apply leaves QA Mono (video "LUT: QA Mono"; photo stack `lookTable` QA Mono) |
| A pick survives Manage and a color space change there | Script: `select QA Warm`, `manage`, `colorspace proPhoto` (photo: `adobeRGB`), `back`, `print`, then Apply | Pass: still QA Warm, now proPhoto (adobeRGB), Apply enabled; the stored stack's table carries `colorSpace proPhoto` (photo: `adobeRGB`), so Apply used the table as reloaded (C5) |
| A pick survives Import | Script: `importmenu` on a folder with a third table, `importrun` (the page returns to the tables, the library reloads), `print` | Pass: still QA Warm (proPhoto), Apply enabled; Apply then applies it |
| Cancel or Apply, then reopen: nothing picked, Apply dimmed | Script: after Apply (posted click and the model path), after a posted click on Cancel, after closing the sheet (photo) | Pass every time: `selection '' apply dimmed`; Cancel left the look as it was |
| A single click then Apply | Script: `select QA Mono` (the tile's own `click`, as `status.md` explains), then a posted click on Apply, with QA Warm as the look | Pass: "LUT: QA Mono". A posted single click on a tile was lost in both runs, while someone used the Mac, as `status.md` reports; the double-click and buttons registered |
| Remove from a video and a photo | Script: posted click on **Remove Look** (video) and **Remove from Photo** | Pass: video "No Look", no composition; photo stack without its `lookTable`, the rest kept |
| `LookTableBrowserTests` (`applyAppliesTheTableDoubleClickedLast`, `closingTheSheetLeavesNothingChosen`, `aReloadRefreshesTheChoiceOrDropsIt`, `aBuiltInChoiceSurvivesAReload`, `aRemovedTableIsNoLongerChosen`, `aLightroomExportedTableReadsAsWritten`) | Test | Pass (in the runs below). The engineer showed the reset and refresh tests fail with those methods made empty; the tile's wiring to `doubleClick` is what the scripted double-click goes through |

Tests and builds at `1c33b39`:

| Command | Result |
|---|---|
| `Scripts/build-app.sh all` | Both bundles built; Help Books 55 and 3 topics; sdk 27.2 |
| `swift build --build-tests` | Build complete, exit 0 |
| `swift test` (full) | 2069 tests in 266 suites passed, 127.0 s, 1 known issue (`RAWDecodeTests`, #346) |
| `swift test --skip-build --filter "Video\|LookTableBrowser"` (every video suite, the gate's and the browser's: 96 tests in 16 suites), 5 times | 5 of 5 passed, 7.3 to 7.6 s each |

Not observable by script: Undo after a posted click. The script opens an
undo group only around its own commands, so the double-click's and Remove's
steps posted as events had none (`print undo` stayed empty). The writes
themselves are in the catalog's History ("Look-Up Table", "Remove Look").
⌘Z after a double-click is in P11.

Safety: a new bundle copy (`me.sesser.gus.debugtest369qa2`) on a copy of the
scratch library, every launch from a shell with `--library-root`, never
activated; its preferences deleted after. Nothing under the owner's library
or in `me.sesser.gus.plist` is newer than the start of this re-check. The
owner's own sign-off copy (`~/gus-looks-qa/Gus.app` on
`~/gus-hdr373-qa/library`) was running throughout and was not touched.

Run H (video, MVI_00003 with the Mix look; library with QA Mono and QA Warm
imported in a run before it as collection QA):
```
wait 3; sort fileName; focus MVI_00003; loupe; wait 4; video look; lutwindow open; wait 2; lutwindow collection QA;
wait 2; lutwindow print; lutwindow select QA Warm; lutwindow print; lutwindow doubleclick 98 145; lutwindow print;
video look; lutwindow click 710 534; wait 1; lutwindow print; video look; print undo; lutwindow open; wait 2;
lutwindow print; lutwindow select QA Warm; lutwindow manage; lutwindow colorspace proPhoto; lutwindow back;
lutwindow print; lutwindow importmenu $R/luts2; lutwindow page; lutwindow importrun; lutwindow page; lutwindow print;
luts; lutwindow apply; video look; lutwindow open; wait 2; lutwindow print; lutwindow select QA Mono; lutwindow print;
lutwindow click 636 534; wait 1; lutwindow print; video look; lutwindow open; wait 2; lutwindow print;
lutwindow collection QA; wait 1; lutwindow click 98 145; lutwindow print; lutwindow click 710 534; wait 1; video look;
lutwindow open; wait 2; lutwindow collection QA; lutwindow select QA Warm; lutwindow click 710 534; wait 1;
video look; lutwindow open; wait 2; lutwindow click 72 534; wait 1; lutwindow print; video look; print undo; undo;
wait 1; video look; quit
```
Run I (video click then Apply; photo IMG_00002):
```
wait 3; sort fileName; focus MVI_00003; loupe; wait 4; video lut QA Warm; video look; lutwindow open; wait 2;
lutwindow collection QA; wait 1; lutwindow print; lutwindow click 98 145; lutwindow print; lutwindow select QA Mono;
lutwindow print; lutwindow click 710 534; wait 1; lutwindow print; video look; focus IMG_00002; wait 4;
print adjustments; lutwindow open; wait 2; lutwindow collection QA; wait 1; lutwindow print; lutwindow select QA Warm;
lutwindow doubleclick 98 145; lutwindow print; print adjustments; lutwindow click 710 534; wait 1; lutwindow print;
print adjustments; lutwindow open; wait 2; lutwindow print; lutwindow select QA Warm; lutwindow manage;
lutwindow colorspace adobeRGB; lutwindow back; lutwindow print; lutwindow click 710 534; wait 1; print adjustments;
lutwindow open; wait 2; lutwindow print; lutwindow select QA Mono; lutwindow close; lutwindow open; wait 2;
lutwindow print; lutwindow click 91 534; wait 1; print adjustments; lutwindow close; quit
```
Sheet points used: QA Mono's tile 98,145; Apply 710,534; Cancel 636,534;
Remove Look 72,534; Remove from Photo 91,534 (from `lutwindow snapshot`).

### Owner's sign-off (2026-12-09)

Asked "Do you sign off #369, or did you find a problem in your checks?", the
owner replied "Sign off".

- Commit signed off: `acab030`.
- Date: 2026-12-09.
- Checks left open: the owner named none.
- P1 to P11: the owner reported no results for individual checks, so none is
  recorded here as passed by the owner.
- The owner's sign-off copy (`~/gus-looks-qa/Gus.app`) was built before the Q1
  fix `f40e625`; P1 to P11 don't depend on that fix.

## Summary for the issue

Model: claude-sonnet-5-5 (Q1 re-check; earlier passes claude-opus-5-5) · tier: hard
QA passes: AC6, AC7 (built-in half), AC13, AC14 and AC15 hold by test and by scripted runs of the bundle (mixed grid selection with an offline and an unreadable video, one-step Undo/Redo, HDR clip, trimmed clip, loupe frame against the exported file, Show Original including R15, review and trim).
Six mutations of the key behaviors were each caught by the look suites; 20 more clean runs of the video suites; full `swift test` 2062 passed (1 known issue #346); Xcode 26.3 build and both bundles clean.
Q1 ("Videos skipped: …" said for a video the preset never reached) is fixed in `f40e625` and closed: re-checked by script at `98add91` in loupe and grid; full `swift test` 2071 passed (1 known issue #346). No finding open.
Open for the owner: P1 to P9 (4K heavy-look playback, look change while playing, Look section layout, HDR dimming on the built-in display, `\` and ⌘T, the toolbar Original item, context menus, the dimmed Presets switch tooltip, Show Original in review).
Re-check at `1c33b39` (browser double-click and pick, §17.13, C5) passes for a video and a photo; full `swift test` 2069 passed, video and browser suites 5 of 5, bundles built. Added for the owner: P10 (reopening the browser starts with Apply dimmed) and P11 (a double-click selects what it applies; ⌘Z undoes it).
Details: docs/features/video-looks/qa.md
