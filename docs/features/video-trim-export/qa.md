Issue: #368 · Complexity: Hard

# Video trim and export: QA

Owner: qa-tester. Date: 2026-12-08. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/video-trim-export` at `fceb969` (last source change `56841d9`),
on an Apple M4 Pro, macOS 27.2.1 (26B131), macOS 27.2 SDK, Swift 6.4.2.

## Verdict

The behavior passes: no criterion of this slice failed, and only AC11's look
beside the originals waits for a person. One finding for the engineer, a test
gap (Q1): no test would fail if an exported clip's sound were out of step.

`swift test`: 2014 tests in 259 suites passed (1 known issue, #346, from before
this branch). `swift test --filter "VideoExportTests|VideoExportJobTests|VideoTrimTests|VideoEditStateTests|VirtualCopiesTests"`:
67 tests passed. `Scripts/build-app.sh` built the bundle. The CI toolchain build
is taken from `status.md`, not rerun.

After the runs: no app instance running, and no file in the owner's library
folder newer than the start of QA. No activated launch was made.

## Acceptance criteria

Criteria of slice `video-trim-export` only (PRD, issue #100).

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 (master unchanged, nothing beside it; trim and export) | Test, Script | `VideoExportJobTests.replacingInTheMastersFolderWritesANumberedName`; s3 and s10: SHA-256, modification time and size of the clips unchanged after trimmed exports; nothing added beside them by trimming or by exporting elsewhere (s10 aims the export at the folder itself; ratings and keywords write the usual XMP sidecar) | Pass (audio and looks are later slices) |
| AC2 (points after relaunch, Undo, reset; Reset All leaves videos) | Test, Script | `VideoTrimTests.theCatalogReadsAVideosTrimWithItsItem`, `aTrimRoundTripsThroughTheStoredStack`, `adjustmentsKeepTheTrimUntouched`, `BatchEditTests.videosAreSkipped`; s1 sets and undoes, s2 (a second launch) finds the trim and History, resets all on a selection of everything (photo reset, trim kept, "6 videos were left unchanged."), Reset Trim and Undo | Pass |
| AC3 (3.0 to 7.0 s gives 4.0 s from the in-point frame, sound in sync, VFR too) | Test, Script | `VideoExportTests.aTrimIsExactToTheFrame`, `variableFrameRatesAreKept`; `VideoTrimTests.variableFrameRatesKeepTheirOwnBoundaries`, `avKitHandlesSnapToWholeFrames`; s1/s3: 4.000 s, 120 frames, first frame is source frame 90, picture flashes and beeps both at 0.5 and 3.5 s; VFR clip: all 77 frame times equal the source's, flashes and beeps in step; s15 (23.976 fps, PCM stereo) in step | Pass. Test gap Q1; a real phone clip is in P6 |
| AC8 (one of three offline; Stop; Replace into the master's folder; one export at a time) | Test, Script | `VideoExportJobTests.anOfflineVideoIsNamedAndTheRestAreWritten`, `replacingInTheMastersFolderWritesANumberedName`, `exportIsOfferedForVideosButNotWhileOneRuns`; `VideoExportTests.stoppingLeavesNothing`; s9 (a clip on a detached disk image: "Exported 2 of 3 videos. 1 could not be written.", `three.mov: the volume “QA368OFF” is not connected.`), s10 (`one-2.mov`, original kept), s6/s7 (Export off while one runs; Stop leaves only whole files, no hidden ones) | Pass |
| AC10 (2160p at 1080p; vertical; 720p at 4K) | Test, Script | `VideoExportTests.sizesFollowTheShortSide`, `aRotatedSourceExportsUpright`; s3: 3840x2160 gives 1920x1080, the rotated one 1080x1920; s8: 720p at 4K stays 1280x720 | Pass |
| AC11 (real iPhone HDR clips export as SDR and look right) | Person | P6. Automated part passes: `VideoExportTests.hdrSourcesExportAsStandardDynamicRange`, `VideoExportJobTests.hdrClipsAreFoundFromTheirFiles`; s3: a synthetic HLG 10-bit clip comes out H.264, 8-bit 4:2:0, tagged bt709 for primaries, transfer and matrix | Open |
| AC12 (MOV first, then the last choice; no coordinates at "no location"; "all" keeps date and location; MP4's gaps said) | Test, Script | `VideoExportTests.theFirstExportIsMOVAndTheLastChoiceIsKept`, `metadataFollowsTheFourLevels`, `onlyMP4AtTheFullerLevelsLosesMetadata`; s3 (no remembered choice: MOV), s4 then s5 (a new launch starts on MP4), s4/s5 read with ExifTool at all four levels in both types; s14 (date only in the movie header is kept); the guide's Export section says MP4's gaps. The sheet's MP4 caption is below the scripted snapshot's fold | Pass; the caption on screen is in P4 |
| AC13, duplicate part (a duplicated video holds a different trim) | Test, Script | `VideoExportJobTests.aDuplicatedVideoCanHoldADifferentTrim`, `VirtualCopiesTests.videosAreDuplicated`; s8: the copy takes 1 to 5 s, then holds 0 to 2.03 s while the original still exports 4.0 s | Pass |
| AC14, duration part (the grid shows the edited duration) | Test, Script | `VideoTrimTests.theItemShowsTheTrimmedLength`; s1 grid snapshot: `▶ 0:04` with the edited mark | Pass |

### Requirements and design points beside the criteria

| What | How | Evidence | Result |
|---|---|---|---|
| R2: set with the pointer | Script, Person | s8: AVKit's handles at 1 and 5 s, then its Trim button, save 1.0 to 5.0 s; Cancel changes nothing. A real drag is P1 | Pass; drag open |
| R2, design §5: I and O while playing keep playing; one undo step | Script, Person | s12 (the menu items' action). The keys themselves are P2 | Pass; keys open |
| R13: only the trimmed range plays; end restarts at the in point; the whole clip is reachable | Script | s1, s8 (player lasts the trim; trim mode holds all 6.000 s), s13 | Pass; AVKit's own play button is P3 |
| R14: poster from inside the range | Test | `VideoTrimTests.thePosterComesFromInsideTheTrim` | Pass |
| R16: unedited videos export; mixed selection | Script | s3: "Export 8 Items", "2 photos, 6 videos", "Exported 8 items." | Pass |
| R23: says so before exporting an HDR source | Script | s3 snapshot: "1 video is HDR. It is exported in standard dynamic range (SDR)." | Pass |
| R24: background progress; quit asks | Script | s3 (progress moves within an item), s7 ("Quit While Exporting?", Keep Exporting is the default and the export goes on) | Pass |
| R25: ratings and labels never written | Test, Script | `metadataFollowsTheFourLevels`; s16: a 5-star, Red-labeled video exports neither | Pass |
| Design §2: offline video; grid Adjust tab | Script | s10 (no player, Trim and points off, History says offline), s11 ("Open in Loupe") | Pass |
| Design §4: trim mode dims commands | Script | s8: Trim, points, Reset, Export, Duplicate, Publish off; announces "Trimming". Keys are P1 | Pass for state |
| Design §17.6: context menu hides what can't act | Script | s11: Trim… alone untrimmed; Trim… and Reset Trim once trimmed | Pass |

## Findings

**Q1: no test fails when exported sound is out of step (AC3, R21).**
`VideoExportTests.aTrimIsExactToTheFrame` writes a constant 440 Hz tone and
asserts only the audio track's length, so sound taken from the wrong place in
the source, or shifted against the picture, still passes.
`variableFrameRatesAreKept` writes no sound at all, and AC3 names a variable
frame rate phone clip.
Expected: a test with a sound at a known source time (a burst, say) that finds
it at that time minus the in point in the exported file, for a constant and a
variable frame rate. Actual: duration only. The shipped behavior is correct
(s3, s15 measure it), so this is a test change, not a fix.

## Scripts

`$S` is a scratch folder. The app is a copy of `build/Gus.app` with the
identifier `me.sesser.gus.debugtest`, signed ad hoc. Every launch was:

```sh
$S/copy/Gus.app/Contents/MacOS/Gus --library-root $S/lib --debug-script "<script>"
```

s9 and s10 used `$S/lib2`.

**Fixtures.** A `photobench generate --jpeg 2 --videos 1 --video-seconds 6`
shoot, plus ffmpeg clips, imported with `photobench import`: `A_uhd` (3840x2160,
30 fps, 10 s, white picture and 1 kHz beep at 3.5 and 6.5 s), `B_vertical` (the
same, rotated 90 degrees), `C_720` (6 s), `D_vfr` (variable frame rate, same
flashes and beeps), `E_hlg` (HEVC 10-bit HLG), `F_meta` and `G_place`
(QuickTime date, make, model, software; `G_place` also a location, written by
ExifTool), `H_header.mp4` (date in the movie header only), `I_pcm` (23.976 fps,
PCM stereo). `lib2`: `one.mov` and `two.mov` on disk, `three.mov` on a disk
image, detached after import. Flashes and beeps were measured with ffprobe's
`signalstats` and the decoded PCM; metadata with ExifTool.

**s1** (I, O, Undo, Redo, grid)

```
wait 2; print items; focus A_uhd; loupe; wait 2; video print; video seek 3.0; video in; video seek 6.97; video out; video print; history wait; wait 1; snapshot $S/shots/s1-loupe.png; undo; video print; redo; video print; grid; wait 2; snapshot $S/shots/s1-grid.png; quit
```

Trim 3.00 to 7.00 s, player 4.000 s at source 6.970; Undo gives 3.00 to 10.00,
Redo 3.00 to 7.00. Badge `▶ 0:04`, edited, caption "Trimmed to 0:04 of 0:10",
VoiceOver "Trimmed to 4 of 10 seconds", actions include Trim, Set In Point, Set
Out Point, Reset Trim. Snapshots seen: caption badge in the loupe (the player is
black in a snapshot); grid badge with the mark.

**s2** (relaunch, Reset All, Reset Trim)

```
wait 2; focus A_uhd; loupe; wait 2; video print; history; grid; wait 1; focus IMG_00001; loupe; wait 2; adjust exposure 1; wait 1; print stacks; grid; wait 1; selectall; wait 1; print stacks; contextmenu cell 0; contextmenu cell 0 Reset All Adjustments; wait 2; alert; print stacks; print messages; focus A_uhd; wait 1; loupe; wait 2; video print; video reset; video print; undo; video print; quit
```

The trim and four History rows are there after relaunch. After Reset All the
photo's stack is empty and `A_uhd` keeps `[videoTrim]`; message "6 videos were
left unchanged." Reset Trim gives 10.000 s; Undo gives the trim back.

**s3** (VFR trim; mixed export, no remembered video choice)

```
wait 2; focus D_vfr; loupe; wait 2; video seek 3.0; video in; video seek 6.95; video out; video print; grid; wait 1; selectall; export window; wait 3; export set dest=$S/out1 reveal=off; export print; export windowshot $S/shots/s3-sheet-mixed.png; export run; print activity; print messages; quit
```

"Export 8 Items", video `{"codec":"h264","format":"mov","quality":"high","size":"hd1080"}`,
HDR line, "item 1 of 8" to "item 8 of 8", "Exported 8 items." Outputs: H.264
High, yuv420p, bt709; `A_uhd` 1920x1080 4.000 s, `B_vertical` 1080x1920,
`C_720` 1280x720, `D_vfr` 3.967 s and 77 frames. Masters unchanged. The snapshot
shows the previous run's folder in the Destination row (taken before the sheet
redrew); the export went to `out1`.

**s4** (four metadata levels, both types; one script, built by this loop)

```sh
script="wait 2; focus G_place; key 5; key 6; addkeywords beach, dog; metadata title Morning; metadata creator RS; metadata copyright RS2024; wait 2; print metadata"
for f in mov mp4; do for l in all nolocation copyright none; do script="$script; export window; wait 2; export set vformat=$f vsize=original meta=$l dest=$S/out2/$f-$l reveal=off; wait 1; export print; export windowshot $S/shots/s4-$f-$l.png; export run"; done; done
script="$script; quit"
```

(`metadata copyright` is not a field name, so s5 sets `rights`; `key 6` sets no
label, so s16 does.)

| Level | MOV | MP4 |
|---|---|---|
| all | date, make, model, software, location, title, keywords, creator | date, software, location, title, creator |
| no location | the same without location | the same without location |
| copyright | creator | creator |
| none | nothing | nothing |

No rating or label in any. Every movie header holds the export time (documented
for MP4; see `status.md`).

**s5** (copyright field; remembered format)

```
wait 2; windowsize 1400 1700; focus G_place; metadata rights RS2024; wait 1; print metadata; export window; wait 2; export print; export set dest=$S/out2/rights-mov meta=copyright vformat=mov; export run; export window; wait 2; export set dest=$S/out2/rights-mp4 meta=all vformat=mp4; wait 1; export windowshot $S/shots/s5-mp4-all.png; export run; quit
```

The new launch starts on MP4 (s4's last choice). Copyright level: creator and
copyright only. Snapshot: Format MP4; the Metadata section is below the fold.

**s6** (one export at a time, Stop)

```
wait 2; selectall; export window; wait 2; export set dest=$S/out3 vformat=mov vsize=original meta=all reveal=off; export run nowait; print menustate; menupress Quit Gus; wait 1; alert; alert press Keep Exporting; print activity; export run twice; export window; wait 1; print activity; stop; wait 3; print activity; print messages; quit
```

`stop export export false`; "export requests started 0 of 2"; "Export stopped
after 5 items."; five whole files, nothing hidden. (The export sheet was still
open, so `alert` saw it and not the quit alert; s7 closes it first.)

**s7** (quit while a video exports)

```
wait 2; selectall; export window; wait 2; export set dest=$S/out3 vformat=mov vsize=original meta=all reveal=off; export run nowait; export close; wait 1; print activity; menupress Quit Gus; wait 1; alert; alert press Keep Exporting; wait 1; print activity; stop; wait 3; print messages; quit
```

"Quit While Exporting?", "The rest is not exported.", buttons Keep Exporting
(default) and Stop and Quit; the job goes on, then Stop: "Export stopped after 6
items.", six whole files.

**s8** (trim mode, Trim, Cancel, Duplicate, 720p at 4K)

```
wait 2; focus C_720; video trim; video print; video handles 1 5; video press Trim; video print; inspector on; tab adjust; wait 1; buttons; video trim; video handles 2 4; video press Cancel; video print; grid; wait 1; focus C_720; duplicate; print copies; loupe; wait 2; video print; video reset; video seek 2.0; video out; video print; grid; wait 1; focus C_720; export window; wait 2; export set dest=$S/out4/k vformat=mov vsize=uhd2160 vcodec=hevc meta=all reveal=off; export print; export run; quit
```

Trim mode on from the grid, first responder AVKit's view; Trim saves 1.00 to
5.00 s, Cancel keeps it. Inspector buttons "Reset Trim", "Trim…", "Reset".
`C_720 copy` takes the trim, then holds its own. Export: HEVC 1280x720, 4.000 s.

**s9** (offline) and **s10** (offline loupe; Replace into the master's folder)

```
wait 3; print items; selectall; export window; wait 2; export set dest=$S/out5 vformat=mov vsize=hd720 meta=all reveal=off; export print; export run; print messages; quit
```

```
wait 3; focus three; loupe; wait 2; video print; grid; wait 1; focus one; loupe; wait 2; video seek 1.0; video in; video print; grid; wait 1; focus one; export window; wait 2; export set dest=$S/fx/Local vformat=mov vcodec=h264 vsize=original meta=all reveal=off; export run overwrite; print messages; quit
```

s9 as in the AC8 row. s10: "It is an original in the library. Originals are
never replaced, so the new file is written under a numbered name."; `one-2.mov`
written, `one.mov` and `two.mov` unchanged.

**s11** (grid Adjust tab, menus, context menu)

```
wait 2; focus E_hlg; inspector on; tab adjust; wait 1; buttons; loupe; wait 2; menuitems Trim; menuitems Point; contextmenu video; video seek 1.0; video in; contextmenu video; video seek 4.0; video play; video print; history; undo; video print; quit
```

"Open in Loupe"; Adjust ▸ Video ▸ Trim… ⌘T, Reset Trim, Set In Point I, Set Out
Point O (dimmed, as a process with no key window shows them). The `undo` here
reverses the empty group `contextmenu` opens, so it changes nothing (script
artifact; s12 undoes an I).

**s12** (I while playing) and **s13** (play at the end)

```
wait 2; focus A_uhd; loupe; wait 2; video print; video seek 6.97; playpause; video print; wait 5; video print; playpause; video seek 3.0; video play; video in; video print; undo; video print; quit
```

```
wait 2; focus A_uhd; loupe; wait 2; video seek 6.97; playpause; wait 2; video print; playpause; video print; quit
```

s12: playing stays true through I and its Undo. s13: stopped at 4.000, Play
starts again from the in point (source 3.708 and playing).

**s14** (date in the movie header only) and **s15** (PCM sound, 23.976 fps)

```
wait 2; focus H_header; export window; wait 2; export set dest=$S/out6/mov vformat=mov vcodec=h264 vsize=original meta=all reveal=off; export run; export window; wait 2; export set dest=$S/out6/mp4 vformat=mp4 meta=all; export run; quit
```

```
wait 2; focus I_pcm; loupe; wait 2; video seek 2.0; video in; grid; wait 1; focus I_pcm; export window; wait 2; export set dest=$S/out7 vformat=mov vsize=original meta=all reveal=off; export run; quit
```

s14: both types carry the 2024 date. s15: flash at 0.542 s, beep at 0.540 s in
the output (source 2.5 s, in point 1.96 s); AAC stereo.

**s16** (rating and label)

```
wait 2; focus G_place; key opt+1; wait 1; print items; export window; wait 2; export set dest=$S/out8/mov vformat=mov vsize=original meta=all reveal=off; export run; export window; wait 2; export set dest=$S/out8/mp4 vformat=mp4 meta=all; export run; quit
```

The video's sidecar says rating 5, label Red; neither export holds a rating, a
label or XMP.

## For a person

In order. P1 to P4 use the synthetic clips; P5 and P6 need your iPhone clips.

**Setup.** First block, once:

```sh
cd /Users/randy/Projects/Gus
Scripts/build-app.sh
mkdir -p ~/gus-video-qa/shoot/iphone ~/gus-video-qa/out
swift run -c release photobench generate --output ~/gus-video-qa/shoot --jpeg 4 --dng 0 --heic 0 --videos 2 --video-seconds 10
ffmpeg -loglevel error -y -f lavfi -i testsrc2=size=1920x1080:rate=30:duration=20 -f lavfi -i sine=frequency=440:beep_factor=4:duration=20 -c:v libx264 -pix_fmt yuv420p -c:a aac ~/gus-video-qa/shoot/SOUND.mov
```

Then copy your own clips into `~/gus-video-qa/shoot/iphone`: one HDR clip each
of daylight, indoor and night at the phone's default settings (one of them held
vertically), and one Cinematic mode clip. Use Image Capture over a cable, or
AirDrop with **Options ▸ All Photos Data** on, so they arrive unconverted. Then:

```sh
cd /Users/randy/Projects/Gus
swift run -c release photobench import --library-root ~/gus-video-qa/library --source ~/gus-video-qa/shoot
rm -rf ~/gus-video-qa/Gus.app
ditto build/Gus.app ~/gus-video-qa/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.qa368 ~/gus-video-qa/Gus.app/Contents/Info.plist
codesign --force --deep --sign - ~/gus-video-qa/Gus.app
open -n ~/gus-video-qa/Gus.app --args --library-root ~/gus-video-qa/library
```

Always open the app with that last line; without `--library-root` it opens your
real library. Clips added later go in with the `photobench import` line (app
quit) or **File ▸ Add Folder Without Copying…**. After a rebuild, repeat from
`rm -rf` down.

- **P1 (M1).** Open `SOUND` in the loupe and press ⌘T. Drag both handles. Space
  plays and pauses; Return is Trim once a handle has moved. ⌘T again: 1 to 5, P,
  X, ⌫ and ⌘D do nothing (no rating, flag or copy appears), and Escape cancels.
- **P2 (M2).** In the same clip press I, then O, paused and then playing. The
  point lands on the frame you saw (the pattern shows a timecode); holding the
  key does not repeat; the reload has no black flash or sound gap you mind. ⌘Z
  takes back one press.
- **P3 (M3).** Let the trimmed clip play to its end, then click the player's own
  play button: it starts again from the in point.
- **P4 (M6).** Look, in light and dark and once with Increase Contrast: the grid
  badge's mark, the Adjust tab's Trim section, the "Trimmed to…" caption in a
  narrow window, and ⇧⌘E with photos only, videos only and both. With videos,
  set Format to MP4 and scroll to Metadata: "MP4 files keep no keywords or
  camera model, and some apps may date them by the export."
- **P5 (M4).** On an HDR display, trim an iPhone HDR clip: it still plays in
  HDR.
- **P6 (M5, AC11, AC3).** Trim at least one iPhone clip, then export all four to
  `~/gus-video-qa/out` (MOV, H.264, 1080p, High). The sheet says how many are
  HDR. Play each beside its original in QuickTime Player: not washed out, dull
  or blown, no color cast, vertical stays upright, sound in step with the
  picture, and the trimmed one starts on the frame you chose. For the Cinematic
  clip, also trim it: the loupe and the export show the picture, not a depth map
  or black (code review's Not filed note).
- **P7 (M7, optional).** Export an older clip as MOV, add it to Photos by hand,
  check it is dated by the capture, then delete it there.

## Not filed

- A clip written by ffmpeg with `-movflags use_metadata_tags` exports with no
  date, location or camera: AVFoundation does not report its keys as QuickTime
  metadata. Apple-style keys and a header-only date carry over (s4, s14).
- In the debug script, `contextmenu` opens an empty undo group, so a following
  `undo` does nothing: tooling from before this branch, test runs only.

## Follow-up

**Q1: Fixed** (`462c1ed`, tests and a test fixture only).
`VideoExportTests.soundStaysInStepWithThePicture` looks for bursts of sound at
their source time minus the in point, with the source's frame on screen there,
at a constant (MOV and MP4) and a variable frame rate. Rerun on 2026-12-08 at
`096447e`: `swift test --filter VideoExportTests`, 12 tests passed, this one
among them. That it fails when the sound is shifted one frame is from
`code-review.md`'s fourth pass, not rerun here. AC3's test gap is closed.

**Owner's sign-off: 2026-12-08.** "In that case, I sign off. First step is good."

- Commit signed off: branch `feature/video-trim-export` at `096447e`. The app
  copy the owner tested was built from source commit `56841d9`; after it,
  `462c1ed` changed only tests, a test fixture (`SyntheticVideo`, which the app
  does not call) and `status.md`, and the other commits only documents.
- Tested with the owner's own iPhone 17 Pro HLG clips, a low light one and a
  Cinematic original included.
- AC11: Pass, on the sign-off. P1 to P4 and P6 are not left open; no
  item-by-item results were reported.
- **Left open: P5 (M4), HDR playback of a trimmed clip.** It cannot be judged
  on the owner's monitor, a Dell U2723QE: in its HDR mode every HDR video was
  badly overexposed on screen, though not in screenshots. Turning HDR off in
  System Settings fixed it, and the owner runs with HDR off.
- P7 was optional and was not reported.

**AC12, MP4 after the macOS 26 CI fix: Pass on macOS 27.2; open on macOS 26**
(2026-12-08, `ee73256`, a source change made after the sign-off).

- `swift test --filter VideoExportTests` on macOS 27.2.1 (26B131): 12 tests
  passed. For MP4, `metadataFollowsTheFourLevels` now reads the 3GPP and ISO
  user data and `AVURLAsset.creationDate` (what `VideoMetadataReader` dates an
  import by), and the iTunes list when the file has one. That it fails without
  the fix is from `status.md` and `code-review.md`'s fifth pass, not rerun here.
- The user guide's Export wording matches the code and the test, and still says
  MP4's gaps as AC12 asks. The sheet's caption is unchanged and still true. The
  guide leaves software out of MP4's list: macOS 27 keeps it, macOS 26 does not.
- No app launch: s4's MP4 results above are from before the fix.
- **Only the macOS 26 CI run can confirm the behavior there**: that the MP4
  gets `udta/date` and that it is read as the creation date. `ee73256` was not
  pushed at this check. If `creationDate` fails there, the guide's "apps that
  read only the file's own header" and `SCOPE.md`'s "this app dates a
  re-imported MP4 by its capture time" need rewording.
