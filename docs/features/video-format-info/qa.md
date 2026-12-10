# Video format on the Info tab and a size mark in the grid: QA

Owner: qa-tester. Date: 2026-12-10. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/video-format-info` at `354a6ab`, on a Mac16,8 (M4 Pro),
macOS 27.2.1 (26B131), Xcode SDK 27.2.

## Verdict

**Passes.** No findings. Every criterion is verified by a test or a scripted
run, except the "stays responsive" half of AC11, which needs a person.

Full `swift test`: 2119 tests in 270 suites passed, 1 known issue
(pre-existing, #346). `swift test --filter 'VideoFormat|Localization|Branding'`:
33 tests in 4 suites passed. `Scripts/build-app.sh` builds.

Safety: no instance was left running, the disk images were detached, and no
file in the owner's library folder is newer than the start of this pass.

## Acceptance criteria

Tests are in `Tests/PhotoCoreTests/VideoFormatTests.swift`: "text" is
`VideoFormatTextTests`, "file" is `VideoFormatFileTests`. Runs A to I are
under **Scripts**.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 | Test, Script | text `wholeLines`; file `fourKWithAC3`. Run A and Info tab: a 3840×2160 60 fps H.264 clip with a real encoded AC-3 track shows `4K/60p H.264/AC-3` | Pass |
| AC2 | Test, Script | text `wholeLines`; file `hdWithAAC`. Run A: `1080/120p HEVC/AAC` | Pass |
| AC3 | Test, Script | text `hdrKinds`; file `hdrKinds`. Run A and Info tab: HDR `HLG`, `HDR10`, and `Dolby Vision` for a profile 8.4 clip (Dolby Vision on an HLG base, as an iPhone writes it); no HDR row on SDR clips. A real camera's files are P3 | Pass |
| AC4 | Test, Script | file `catalogedVideo`. `git diff 5b4eeae..354a6ab` is empty for `PhotoCore/Catalog`, `Import` and `Metadata`, so the schema and what import stores are as before, and every scripted read came from the file on first selection | Pass |
| AC5 | Test, Script | text `rowStates`; file `missingFile`. Run I, in the real Info tab: offline videos have no Format row and no error, the other rows are there; the disk image is attached while the app runs, the video is selected again, and `4K/30p H.264/AAC` appears | Pass |
| AC6 | Test, Script | text `resolutions`; file `portrait`. Run A: 2160×3840 shows `4K/30p HEVC/AAC`; 1440×1080 shows `1440×1080/29.97p …` | Pass |
| AC7 | Test, Script | text `rates`; file `frameRates` (29.97, a variable rate averaging 29.6, 240). Run A: `29.97p`, `240p`; a real iPhone clip averaging 23.99 shows `24p` | Pass |
| AC8 | Test | text `missingParts`, `codecNames`, `codeText`; file `unfamiliarAudio` | Pass |
| AC9 | Test, Script | text and file `audioTracks`. Run A: `640×480/25p H.264, no audio`; `1440×1080/29.97p H.264/AAC, +1 audio track` | Pass |
| AC10 | Test, Script | file `catalogedVideo`. Runs B: a clip trimmed, given a look and with its original sound off shows the same `4K/30p H.264/AAC` before and after | Pass |
| AC11 | Test, Script, Person | text `rowStates`; file `cancelledRead`. Run I: just after six quick right arrows the section still described the earlier clip with an empty Format value, and afterwards the selected clip's own line; a photo's Info tab has no new rows. How it feels, and a slow drive, are P2 and P4 | Open (responsiveness only) |
| AC12 | Test, Script | text `sizeClasses` (every size in the AC), `noMark`. Run A: 4K, HD and SD cells as expected, portrait 4K included; the JPEGs have no mark | Pass |
| AC13 | Test, Script | text `noMark`. Run E: with one video's stored size set to 0 and another's to NULL, neither cell has a mark or says a size, and the rest of each cell is as usual | Pass |
| AC14 | Test, Script | file `catalogedVideo`. Run C: with the disk image detached, the 4K and HD marks show. Schema unchanged (AC4) | Pass |
| AC15 | Test, Script | text `editedVideoKeepsItsMark` (the size only; the layout is in PhotoApp, which has no tests). Run C: one offline 4K cell that is trimmed, has a look, 4 stars, Pick and a red label shows 4K, `▶ 0:03` with the edited mark, stars, flag, label dot and offline mark, none covering another, at 207, 110 and 80 pt (fewer rows at the small sizes, by design §6.4). Its duplicate also shows the copy mark | Pass |
| AC16 | Script | Runs A and C: `accessibility AXImage` gives `11_offline_4K, video, 4K, 0:03, Trimmed, look applied, audio changed`; HD and SD likewise; photos say no size | Pass |

Design manual checks that a script settled:

- **M2** (narrow inspector): at 280 pt, as narrow as the divider goes,
  `1440×1080/29.97p H.264/AAC, +1 audio track` wraps to a second line, nothing
  cut off, Captured below it.
- **M4** (offline, then reconnected): Run I, above. Only the "no flash while
  arrowing" part is left, in P2.
- **M7** in part: with file names hidden the marks stay in the same corner; a
  rejected video's picture dims and its mark doesn't; a selected cell's mark is
  unchanged; the mark reads over white and bright pictures (dark appearance).
- Right to left (design §6.3): mark at the bottom right at 207 pt, at the left
  at 80 pt beside the flag.

## Findings

None.

## Scripts

`$W` is a scratch folder. `$W/GusQA.app` is the built bundle with identifier
`me.sesser.gus.debugtest381qa`, re-signed ad hoc. Every launch was
`<app>/Contents/MacOS/Gus --library-root $W/lib --debug-script "…"`, from a
shell, never activated.

`snapshot` leaves the glass inspector blank, so the Info tab was pictured with
`$W/GusOld.app`: the same bundle with the plain `swift build` executable, which
records SDK 15.0 and so runs in the earlier design, where the inspector draws.
The SwiftUI code is the same. The glass look itself is P1.

The library: 11 generated videos (ffmpeg; the Dolby Vision one with
AVAssetWriter), a copy of a real iPhone clip (`IMG_0628`) and 2 JPEGs,
imported with `photobench import`. `11_offline_4K` and `12_offline_1080` are on
a disk image.

**Run A** (image attached):

```
wait 3; focus 01_4K60_H264_AC3; video format; focus 02_1080p120_HEVC_AAC; video format; focus 03_SD_no_audio; video format; focus 04_1440x1080_two_audio; video format; focus 05_HDR_HLG; video format; focus 06_HDR10_4K; video format; focus 07_HDR_DolbyVision; video format; focus 08_720p240_slowmo; video format; focus 09_portrait_4K; video format; focus 10_4K_trim_me; video format; focus IMG_0628; video format; focus IMG_00001; video format; focus 11_offline_4K; video format; focus 12_offline_1080; video format; focus 01_4K60_H264_AC3; accessibility AXImage; snapshot $W/a-grid.png; quit
```

| Item | Format row | HDR row | Mark |
|---|---|---|---|
| 01_4K60_H264_AC3 | `4K/60p H.264/AC-3` | | 4K |
| 02_1080p120_HEVC_AAC | `1080/120p HEVC/AAC` | | HD |
| 03_SD_no_audio | `640×480/25p H.264, no audio` | | SD |
| 04_1440x1080_two_audio | `1440×1080/29.97p H.264/AAC, +1 audio track` | | HD |
| 05_HDR_HLG | `1080/30p HEVC/AAC` | HLG | HD |
| 06_HDR10_4K | `4K/24p HEVC/E-AC-3` | HDR10 | 4K |
| 07_HDR_DolbyVision | `1080/30p HEVC, no audio` | Dolby Vision | HD |
| 08_720p240_slowmo | `720/240p H.264/AAC` | | HD |
| 09_portrait_4K | `4K/30p HEVC/AAC` | | 4K |
| 10_4K_trim_me | `4K/30p H.264/AAC` | | 4K |
| IMG_0628 | `1080/24p H.264/AAC` | | HD |
| 11_offline_4K | `4K/30p H.264/AAC` | | 4K |
| 12_offline_1080 | `1080/30p H.264, no audio` | | HD |
| IMG_00001 | hidden | | none |

Every mark was 22 × 18 pt at the image's bottom left.

**Runs B** (image attached), then `hdiutil detach`:

```
wait 3; focus 11_offline_4K; loupe; wait 3; video seek 1; video in; video seek 4; video out; video lut Sepia; video print; grid; wait 1; focus 11_offline_4K; key 4; wait 0.5; focus 11_offline_4K; key p; wait 0.5; focus 11_offline_4K; key 6; wait 1; focus 11_offline_4K; duplicate; wait 2; video items; video format; quit
wait 3; focus 11_offline_4K; video format; loupe; wait 3; video audio original off; wait 1; grid; wait 1; focus 11_offline_4K; video format; quit
```

Showed: trimmed to 0:03 of 0:06 with the look; the Format line the same before
and after the sound was turned off. (`key 6` does nothing; labels are `opt+1`
to `opt+7`, added in run C.)

**Run C** (image detached):

```
wait 4; focus 11_offline_4K; key opt+1; wait 0.5; focus 13; key opt+4; wait 0.5; focus 12; wait 1; video format; accessibility AXImage; snapshot $W/c-offline.png; size 110; wait 1.5; video format; snapshot $W/c-110.png; size 80; wait 1.5; video format; snapshot $W/c-80.png; size 207; wait 1; menupress Hide File Names; wait 1.5; video format; snapshot $W/c-207.png; menupress Show File Names; quit
```

Showed: `online false rows hidden`; the cells described under AC15; accessibility
value `4 stars, Picked, Red label, Offline`. Snapshots looked at. (The menu item
is disabled without a key window, so `c-207.png` has file names shown; run D
hides them another way.)

**Run D** (file names hidden with `defaults write me.sesser.gus.debugtest381qa
browser.showFileInfo -bool NO`, restored afterwards):

```
wait 4; size 150; wait 1; focus 02_1080p120_HEVC_AAC; key x; wait 0.5; focus 03_SD_no_audio; wait 1.5; video format; snapshot $W/d-nonames.png; quit
```

**Run E** (a copy of the library, `$W/lib13`, after
`UPDATE image SET pixelWidth=0, pixelHeight=0` on `01_…` and `=NULL` on `02_…`):

```
wait 4; size 207; wait 1; focus 01_4K60_H264_AC3; wait 1.5; video format; accessibility AXImage; snapshot $W/e-nosize.png; quit
```

Showed: no mark on either; VoiceOver labels `01_4K60_H264_AC3, video, 0:04`.

**Run F**, with `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES`:

```
wait 4; size 207; wait 1.5; video format; snapshot $W/f-rtl.png; size 80; wait 1.5; video format; snapshot $W/f-rtl80.png; quit
```

Showed: marks at x 175 in a 207 pt cell; at x 10 in an 84 pt cell.

**Run I** (`GusOld.app`; image detached at launch, attached from the shell with
`hdiutil attach -nobrowse` after the `info-off-arrow` snapshot, during
`wait 12`):

```
wait 4; inspector on; tab info; wait 1; focus 01_4K60_H264_AC3; wait 1.5; snapshot $W/info-01.png; focus 02_1080p120_HEVC_AAC; wait 1.5; snapshot $W/info-02.png; focus 03_SD_no_audio; wait 1.5; snapshot $W/info-03.png; focus 05_HDR_HLG; wait 1.5; snapshot $W/info-05.png; focus 06_HDR10_4K; wait 1.5; snapshot $W/info-06.png; focus 08_720p240_slowmo; wait 1.5; snapshot $W/info-08.png; focus 09_portrait_4K; wait 1.5; snapshot $W/info-09.png; focus IMG_0628; wait 1.5; snapshot $W/info-628.png; focus IMG_00002; wait 1.5; snapshot $W/info-photo.png; focus 01_4K60_H264_AC3; wait 1.5; key right right right right right right; snapshot $W/info-arrow-now.png; video format; wait 2; snapshot $W/info-arrow-later.png; focus 11_offline_4K; wait 1.5; video format; snapshot $W/info-off11.png; key right right; wait 0.02; snapshot $W/info-off-arrow.png; focus 11_offline_4K; wait 12; focus 03_SD_no_audio; wait 1.5; focus 11_offline_4K; wait 2; video format; snapshot $W/info-reconnected.png; quit
```

Showed, in the pictured Info tab: Format directly under Size and HDR under it,
with the values in Run A's table (04 and 07 pictured in a run of their own,
`… focus <name>; wait 3; snapshot …`); the photo as before; the arrow and offline
behavior under AC11 and AC5.

Narrow inspector (`GusOld.app`):

```
wait 4; inspector off; wait 0.5; inspector on; tab info; wait 1; focus 04_1440x1080_two_audio; wait 1.5; panes; panes 1 0 840; wait 1; snapshot $W/narrow.png; quit
```

## For a person

Setup: the sign-off folder `~/gus-info-qa` has a library (13 videos, 2 photos;
`10_4K_trim_me` is trimmed, `11_offline_4K` is trimmed, rated and offline) and a
disk image, `card.dmg`, holding the two offline videos. In zsh:

```
cd /private/tmp/claude-501/s/426908648982/scratchpad/info-wt && Scripts/build-app.sh && rm -rf ~/gus-info-qa/Gus.app && cp -R build/Gus.app ~/gus-info-qa/Gus.app && plutil -replace CFBundleIdentifier -string me.sesser.gus.qa381 ~/gus-info-qa/Gus.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-info-qa/Gus.app && open -n ~/gus-info-qa/Gus.app --args --library-root ~/gus-info-qa/library
```

- **P1. Does it look right?** (M1, M7, M8) In the grid, each video has a small
  4K, HD or SD in its bottom-left corner that you can read at a glance, and the
  photos have none. Open the Info tab and click through the videos: **Format**
  sits under Size, **HDR** under that on files 05, 06 and 07, and you can select
  the text with the mouse. A photo looks as it always did.
- **P2. Arrowing.** (M3, M4; AC11) With the Info tab open, hold the right arrow
  through the videos, including the two with the offline mark. Nothing should
  flicker or jump in a way that bothers you (an HDR row coming and going is
  expected; the offline two have no Format row at all), and when you stop, the
  line matches the clip.
- **P3. Your own iPhone clips.** (M6; AC3, AC7) Drag a copy of an HDR clip and a
  slow-motion clip onto the window. The HDR one should say **Dolby Vision**; the
  slow-motion one should show the rate you expect, such as `120p` or `240p` (or
  `30p` if the phone already slowed it).
- **P4. Optional: a slow drive.** (M5; AC11) If you have videos on a network
  share, add that folder and arrow through them. The app should stay responsive.

Optional, already checked by script: to see an offline video come back, run
`hdiutil attach ~/gus-info-qa/card.dmg`, click another video and then
`11_offline_4K` again. The Format row appears. Detach with
`hdiutil detach /Volumes/GusInfoCard`.

## Not filed

- The Size row reads `0 MP · 640 × 480` for an SD video. The row is unchanged by
  this branch (design §2) and the pixels beside it are right.
- Once, on the first launch of `GusOld.app`, the Info section still showed the
  first photo 2.5 s after a video was focused. Three reruns of the same script
  and all later runs were right. It is the existing details reload, not the new
  rows (which stayed hidden, as they should for a photo's section).
- Light appearance was not pictured: `-NSRequiresAquaSystemAppearance YES` did
  not change the snapshot. The mark has its own dark backing in every
  appearance, and P1 covers whichever the owner uses.
- The interlaced case (no `p`) is tested from a built format description only;
  no file in the library's formats was available.

## Follow-up

(Reruns after fixes and the owner's sign-off.)

**Owner's sign-off, 2026-12-10**, on `b5ee8f4` (the code tested above at
`354a6ab`; the commit since adds only this file). After being given P1 to P4
(P4 optional) and the build command for `~/gus-info-qa`, the owner replied:
"Sign off".

No results were reported check by check, so none of P1 to P4 is recorded as
seen or passed, and the responsiveness half of AC11 has no result of its own.
The owner named no check as left open. No follow-up issues were proposed.
