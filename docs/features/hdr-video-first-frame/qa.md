# HDR video exports start with one brighter frame: QA

Owner: qa-tester. Date: 2026-12-08. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/hdr-video-first-frame` at `9a81f84` (last code change `b89cc65`),
against `develop` at `01bcd39`, on a MacBook Pro `Mac16,8` (M4 Pro), macOS
27.2.1 (26B131), macOS 27.2 SDK.

## Verdict

Passes. The bug shows in the `develop` bundle and is gone in the branch's on
all nine iPhone clips, whole and trimmed; no findings. One by-eye check is open
for the owner (P1).

`swift test` on the branch: 2022 tests in 260 suites passed, 1 known issue
(`RAWDecodeTests`, #346). `swift test --filter HDRVideoTests`: 7 of 7.

## The bug on `develop`, and gone on the branch

**By test** (scratch copy of `01bcd39`, plus the branch's `HDRVideoTests.swift`,
`SyntheticVideo.swift` and the compositor file present but unused): 16 issues
in three tests (`anHDRExportOpensOnTheSamePictureItContinuesWith`, PQ;
`everyReadingOfAnHDRClipIsTheExportsPicture`; `onlyHDRSourcesTakeTheCompositor`).
All pass on the branch. The review's two tests, run on `da0b8e7` (before the C1
and C2 fixes): 7 issues in `smallPostersOfAnHDRClipAreTheFullPosterMadeSmaller`
and `anHDRClipAfterAnEmptyEditExports`.

**By app** (S1 and S3: the same clips exported by each bundle, measured with
ffmpeg, which shares no code with the app). Average luma of exported frames 0
and 1, video range:

| Clip | `develop` f0, f1 | branch f0, f1 |
|---|---|---|
| IMG_0628 (4K24) | 145.2, 121.6 | 121.4, 121.8 |
| IMG_0629 (1080p60) | 156.9, 131.1 | 130.9, 131.4 |
| IMG_0630 (1080p60, rotated) | 156.4, 131.5 | 131.3, 131.6 |
| IMG_0631 (1080p120, rotated) | 156.4, 130.9 | 130.6, 130.9 |
| IMG_0632 (4K30, rotated) | 158.1, 132.6 | 132.5, 132.7 |
| IMG_0633 (4K60) | 93.4, 77.1 | 77.1, 77.2 |
| IMG_0634 (1080p30, rotated) | 113.1, 91.8 | 91.8, 91.9 |
| IMG_0635 (4K23.98) | 132.3, 110.8 | 111.3, 111.0 |
| IMG_E0635 (4K23.98) | 133.6, 111.8 | 112.3, 111.9 |
| IMG_0634 trimmed 0:02 to 0:05 | 114.4, 92.7 | 92.6, 92.7 |

A synthetic PQ clip (ffmpeg `testsrc2`) has the same average either way; its
frame 0 differs from frame 1 by 15.2 levels a pixel on `develop` and 2.8 on the
branch (2.5 between later frames). A strip of the first four frames of
IMG_0634, whole and trimmed, shows the bright first frame on `develop` and none
on the branch (looked at).

On every HDR clip, frames 1 to the last are the picture `develop` exported
(mean luma difference per pixel 0.45 to 2.8 after H.264). Frame counts,
durations, sizes, Rec. 709 tags, AAC sound and capture dates are the same as
`develop`'s.

## Acceptance criteria

The rows are the Bug section of `status.md`.

| AC | How | Evidence | Result |
|---|---|---|---|
| An HDR export's first frame is converted as the rest | Test, Script | `HDRVideoTests.anHDRExportOpensOnTheSamePictureItContinuesWith` (its PQ case is the one that fails without the fix); table above (S1, S3); also MP4, HEVC, 1080p, 720p (S4) | Pass |
| A trimmed export too | Test, Script | same test; `everyReadingOfAnHDRClipIsTheExportsPicture`; trimmed IMG_0634 (S2) | Pass |
| Grid posters and single frames are the export's picture | Test, Script | `everyReadingOfAnHDRClipIsTheExportsPicture`; cached previews of the nine clips against the nearest exported frame: `develop` 8.9 to 11.5 levels off, branch 1.1 to 5.2 (the higher ones on fine foliage) | Pass |
| Cached posters are made again | Test, Script | `AutoToneTests.plainSliderValues` pins pipeline version 15; S2 opened S1's library: `Previews/v14` gone, `v15` made, grid looked at | Pass |
| SDR output unchanged | Test, Script | `HDRVideoTests.onlyHDRSourcesTakeTheCompositor`; two SDR clips: every exported frame identical to `develop`'s (difference 0.000), previews byte-identical | Pass |
| Rotated HDR clips upright | Test, Script | `aRotatedHDRClipExportsUpright`; four rotated iPhone clips in grid, import window and exports (looked at; sizes match `develop`'s) | Pass |
| PQ (HDR10) | Test, Script | PQ cases of both tests; synthetic PQ clip above | Pass |
| Small posters are the picture, upright (C1) | Test, Script | `smallPostersOfAnHDRClipAreTheFullPosterMadeSmaller`; import window thumbnails of all ten HDR clips (S6, looked at). This display is 2x, so S6 does not reach the broken sizes; the test does | Pass |
| An HDR file starting with an empty edit exports (C2) | Test, Script | `anHDRClipAfterAnEmptyEditExports`; a real clip delayed 1 s with ffmpeg exports on both builds, black then picture; `develop` flashed on the frame after the black (113.1, then 91.7), the branch doesn't (91.8, 91.8) (S5) | Pass |
| By eye: an HDR export opens with no flash in QuickTime Player | Person | P1 | Open |

Also checked: Stop during an HDR export leaves nothing in the destination
folder (S4). Export time of IMG_0633 (765 frames, 4K60) is 12.9 s on both
builds. About 60 video exports in these runs, no crash or hang.

## Findings

None.

The export reader's crash and hang under load (`status.md`, "Pre-existing") is
already proposed as its own issue by the engineer and the code review; the
owner picks at sign-off. QA did not see it, and no existing issue was found.

## Scripts

Each run used a copy of the bundle with identifier `me.sesser.gus.debugtest`,
started from the shell (no `open`), with `--library-root` on a scratch library.
`$Q` is `/private/tmp/claude-501/s/426908648982/scratchpad/qa373`;
`$Q/shoot` holds clones of the nine iPhone clips and the PQ clip,
`$Q/shoot-sdr` two SDR clips. The originals are unchanged (compared byte for
byte).

**S1**, `develop` bundle, `--library-root $Q/lib`. Imported 10 and 2, exported
12 and then 1 trimmed.

```
wait 3; addfolder $Q/shoot; waitimport; addfolder $Q/shoot-sdr; waitimport; project all; wait 8; snapshot $Q/grid-develop.png; selectall; export window; export set dest=$Q/out-develop vformat=mov vcodec=h264 vsize=original vquality=high reveal=off; export print; export run; export close; focus IMG_0634; loupe; wait 3; video seek 2; video in; video seek 5; video out; video print; export window; export set dest=$Q/trim-develop; export run; export close; quit
```

**S2**, branch bundle, same library. Made the trimmed export (`Trimmed to 0:03
of 0:07`). Its `selectall` after `grid` was not handled (the script's mistake),
so the full export is S3.

```
wait 8; project all; wait 5; snapshot $Q/grid-branch.png; focus IMG_0634; loupe; wait 3; video reset; video print; grid; selectall; export window; export set dest=$Q/out-branch vformat=mov vcodec=h264 vsize=original vquality=high reveal=off; export print; export run; export close; focus IMG_0634; loupe; wait 3; video seek 2; video in; video seek 5; video out; video print; export window; export set dest=$Q/trim-branch; export run; export close; grid; wait 5; snapshot $Q/grid-branch-trim.png; quit
```

**S3**, branch bundle, same library, two launches. `Exported 12 videos.`, 10
named HDR in the sheet's notice, no failures.

```
wait 3; focus IMG_0634; loupe; wait 3; video reset; quit
wait 3; grid; project all; wait 5; snapshot $Q/grid-branch.png; selectall; export window; export set dest=$Q/out-branch-all vformat=mov vcodec=h264 vsize=original vquality=high reveal=off; export print; export run; export close; quit
```

**S4**, branch bundle, same library. MP4 HEVC 1080p of two 4K clips (1920x1080
and 1080x1920) and H.264 720p Small of a rotated one (720x1280): all frames
present, first four lumas within 0.6 of each other. Stop one second into a 4K
export: `Export stopped after 0 videos.`, folder empty.

```
wait 3; grid; focus IMG_0628; export window; export set dest=$Q/opt-mp4 vformat=mp4 vcodec=hevc vsize=hd1080 vquality=medium reveal=off; export run; export close; focus IMG_0632; export window; export run; export close; focus IMG_0631; export window; export set dest=$Q/opt-small vformat=mov vcodec=h264 vsize=hd720 vquality=small; export run; export close; focus IMG_0633; export window; export set dest=$Q/cancel vsize=original vquality=high; export run nowait; wait 1; print activity; stop; wait 3; print activity; export window; export print; export close; quit
```

**S5**, both bundles (`$b` is `develop` or `branch`). `$Q/gap/GAP.mov` is
`ffmpeg -itsoffset 1 -i IMG_0634.MOV -i IMG_0634.MOV -map 0:v:0 -map 1:a:0 -c copy -tag:v hvc1 GAP.mov`
(HDR, an empty edit of 1.0 s first).

```
wait 3; addfolder $Q/gap; waitimport; project all; wait 4; selectall; export window; export set dest=$Q/out-gap-$b vformat=mov vcodec=h264 vsize=original vquality=high reveal=off; export run; export close; snapshot $Q/grid-gap-$b.png; quit
```

**S6**, branch bundle, `--library-root $Q/lib-import`. Ten HDR videos, each
with its picture.

```
wait 3; import open; wait 2; import source $Q/shoot; wait 8; import grid; import gridshot $Q/import-grid.png; quit
```

**S7**, both bundles under `/usr/bin/time -l`, for time and memory (see Not
filed). `$select` is `focus IMG_0635`, `focus IMG_0628`, `focus IMG_0633` or
`selectall`.

```
wait 3; grid; project all; $select; export window; export set dest=$Q/mem-$b-$run vformat=mov vcodec=h264 vsize=original vquality=high reveal=off; export run; export close; quit
```

Safety: no instance started by QA is still running (the one running, from
`~/gus-video-qa/Gus.app` on `~/gus-video-qa/library`, was there before QA and
was left alone), and the owner's library folder has no file newer than the
start of QA.

## For a person

No design review ran (no UI change), so there are no M-numbers.

**P1. No flash in QuickTime Player.** First quit any copy of the app still open
from the video trim sign-off: it is built without this fix. Then run:

```
W=/private/tmp/claude-501/s/426908648982/scratchpad/bug373-wt
$W/Scripts/build-app.sh && mkdir -p ~/gus-hdr373-qa/clips ~/gus-hdr373-qa/out && cp ~/gus-video-qa/shoot/iphone/*.MOV ~/gus-hdr373-qa/clips/ && open -n $W/build/Gus.app --args --library-root ~/gus-hdr373-qa/library
```

Add any other iPhone HDR clips to `~/gus-hdr373-qa/clips` before the next step.

1. File ▸ Add Folder Without Copying…, choose `~/gus-hdr373-qa/clips`.
2. Select one or two HDR clips, File ▸ Export…, into `~/gus-hdr373-qa/out`.
3. Trim one of them (I and O in the loupe) and export it again.
4. Open the exports in QuickTime Player and step from the first frame with the
   right arrow key. Look for: no brighter first frame, whole or trimmed.

## Not filed

- HDR exports use more memory at the peak than on `develop`: 806 against 496 MB for the 4K60 clip, 1122 against 797 MB for ten clips in a row. It does not grow with clip length (739, 756, 806 MB for 263, 525, 765 frames) and costs no time: the price of converting in half float.
- After frame 0, single pixels on fine colorful detail differ from `develop`'s conversion (IMG_0629, uncompressed: blue differs by more than 10 levels on 2% of pixels, luma by 0.35 on average, no shift in position). It is color sampling at edges, and the owner has judged the conversion by eye; "within 2 levels" in `status.md` holds for means, not for every pixel.
- An HDR clip's poster may be a different frame than before (usually exactly one second in, where `develop` took a nearby one): within the poster rule's one second tolerance.
- An HDR file whose poster time falls in a leading empty edit gets a black thumbnail; `develop` showed the empty placeholder, so nothing is lost, and iPhone clips have no such edit.

## Follow-up

Owner's sign-off: 2026-12-08, commit `daa60c0` (branch `bug/hdr-video-first-frame`).

- **P1 (stepping an HDR export's first frames in QuickTime Player): left open.** The owner was given the check with its command and signed off without reporting a result. It goes on the standing manual-checks issue #82.
- **Follow-up filed:** bug "Video export can crash or hang while the Mac is busy", issue #376 (the one the owner picked at sign-off).
