Issue: #368 · Complexity: Hard

# Video trim and export: status

Owner: swift-macos-engineer. Branch `feature/video-trim-export`.
Spec: the PRD (issue #100 body; this slice's requirements R1, R2, R12, R13 and
R14 for trim, R16, R17, R20, R21, R23 to R25; criteria AC1 to AC3, AC8, AC10 to
AC12, the duplicate part of AC13 and the duration part of AC14) and
[`../video-editing-export/design.md`](../video-editing-export/design.md) §1 to §9,
§13 to §15. Owner rulings of 2026-12-08 applied: photo-first; an HDR clip with
no look plays in HDR and exports SDR; one export at a time; Reset All
Adjustments leaves video edits alone.

**State: Done** (2026-12-08). Every criterion of this slice is built and has a
test or a scripted check, except the ones that need a person (listed under
"Person checks"). Next: code-reviewer and the designer, then qa-tester.

## Build and tests

| When | Command | Result |
|---|---|---|
| Baseline, before any change | `swift build --build-tests` | clean, no warnings (21 s) |
| Latest | `swift build` | clean, no warnings |
| Latest | `swift test` | 2005 tests in 258 suites passed (one known issue, from before), 129 s. An earlier run failed `HeadingResetTests` (it counts heading resets; the Trim section adds one): count updated, and the section's Trim… and Reset buttons now carry `.disabled` too |
| Latest | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (57 s), exit 0, no errors; only the two warnings below |
| Latest | `Scripts/build-app.sh` | bundle built and signed |

Two warnings show in test code when those files recompile, both from before
this branch: `SmartAlbumTests.swift:165` (unused result of `insertMasters`) and
`VirtualCopiesTests.swift:170` (redundant `#require`). Not touched.

No linter is configured in the repository (no SwiftLint or swift-format
configuration), so none was run.

### CI toolchain build

Xcode 26.3 is installed as `/Applications/Xcode_26.3.app` (and
`/Applications/Xcode-26.3.0.app`); the check ran with the first: clean, see the table.

## Probe first (design §15)

Run in a throwaway AppKit program under the scratchpad (not committed), with a
10 s, 30 fps clip in an `AVPlayerView` with inline controls.

1. **Pass.** Setting the item's `reversePlaybackEndTime` and
   `forwardPlaybackEndTime` to 3.0 and 7.0 s before `beginTrimming` puts the
   handles there over the whole clip (AVKit's dimmer views cover frames 0 to 179
   and 418 to 597 of a 597 pt track). Reopening keeps them.
2. **Partly checked; the rest is a person check.** With the player view first
   responder and keys sent to its window (the app not active): Escape is
   Cancel, Space plays, Return is Trim only once a handle has moved (AVKit's
   Trim button stays dimmed until then; it is SwiftUI-hosted, so
   `performClick` does nothing and accessibility's press works). The active-app
   path, through the local event monitor and the menu bar, needs an activated
   launch, which the owner has not allowed.
3. **Pass.** `canBeginTrimming` is true for the item with inline controls once
   it is ready to play.
4. **Pass.** Removing the player view mid-trim calls the completion once with
   Cancel; the item's end times are unchanged and nothing is saved. A
   replacement view can trim at once. The app reads the trim only on Trim.

HDR to SDR (R23), probe on an HLG ramp 0 to 1 (green channel, 8-bit result):
AVFoundation's video composition with Rec. 709 color properties gives
0, 12, 29, 42, 55, 67, 78, 88, 99, 109, 122, 138, 155, 175, 199, 225, 253,
tagged 709; Core Image's HDR-to-SDR tone map gives 1, 19, 33, 44, 56, 67, 77,
86, 96, 107, 119, 134, 152, 172, 196, 223, 253. The two agree within a few
steps, so the export uses AVFoundation's conversion (no custom kernel).
Without the color properties the frames pass through as HLG, tagged 2020.

## How it is built

- **Storage.** A trim is one edit-stack operation, `videoTrim` version 1, with
  whole-number `timescale`, `start` and `end` (either may be absent). No
  migration. `EditStack.decode` rejects a malformed trim as it does a malformed
  mask. `VideoEdits` reads a video's stack and refuses any operation it doesn't
  know (a later slice's look or sound), so this build never drops or writes over
  them: such a video is "Can't Edit This Video" and fails to export with that
  reason. The render hash covers the trim, so the poster follows it.
- **Frames.** `VideoFrameTimes` reads the source's own sample times (sample
  references, mapped through the track's edit list), variable frame rates
  included; I, O and AVKit's handles snap to them.
- **Playback.** Outside trim mode the player holds an `AVMutableComposition`
  of the source's tracks over the trimmed range (rotation kept), so its
  timeline is the export's. No video composition, so HDR clips keep playing in
  HDR. Trim mode swaps in the whole clip with the handles at the stored points.
- **Export.** `VideoExporter`: `AVAssetReader` (a video composition with
  Rec. 709 color properties, which converts HDR to SDR and keeps the source's
  frame timing; the enabled audio tracks mixed) into `AVAssetWriter` (H.264
  High or HEVC Main, 8-bit, bit rate from size, frame rate and quality), written
  to a hidden temporary file and moved into place when complete; a stop removes
  it. Videos join photos in `ExportJob`, with the same names, conflict alert and
  master protection; one export at a time as before.
- **App.** `VideoEditor` (the loupe's video: state, trim, frames, trim mode,
  saves on the write chain with one undo step each), `VideoLoupe` and its
  coordinator, the Adjust tab's Trim section, Adjust ▸ Video ▸, the export
  sheet's Video section, History and Duplicate for videos.

## Acceptance criteria

| Criterion | Check |
|---|---|
| AC1 (R1): the master's bytes and modification date are unchanged, nothing beside it | `VideoExportJobTests.replacingInTheMastersFolderWritesANumberedName` (trimmed export into the master's own folder) |
| AC2 (R1, R2): points kept after relaunch; Undo; reset; Reset All leaves videos | `VideoTrimTests.theCatalogReadsAVideosTrimWithItsItem`, `aTrimRoundTripsThroughTheStoredStack`, `adjustmentsKeepTheTrimUntouched`; scripted: I, O, Undo, Redo and History revert in the bundle (below). Reset All: batch commands already skip videos (`BatchEdit.select`); the loupe's Reset All is off for a video |
| AC3 (R2, R21): 3.0 to 7.0 s of a 10 s clip gives 4.0 s from the in-point frame, sound in step, VFR too | `VideoExportTests.aTrimIsExactToTheFrame`, `variableFrameRatesAreKept`; `VideoTrimTests.variableFrameRatesKeepTheirOwnBoundaries`, `avKitHandlesSnapToWholeFrames` |
| AC8 (R16, R24): three videos, one offline, writes two and names the third; stop leaves no partial file; Replace into the master's folder writes a numbered name; one export at a time | `VideoExportJobTests.anOfflineVideoIsNamedAndTheRestAreWritten`, `replacingInTheMastersFolderWritesANumberedName`, `exportIsOfferedForVideosButNotWhileOneRuns`; `VideoExportTests.stoppingLeavesNothing` |
| AC10 (R20): 2160p source at 1080p is 1920x1080; vertical 1080x1920; 720p at 4K stays 720p | `VideoExportTests.sizesFollowTheShortSide`, `aRotatedSourceExportsUpright` |
| AC11 (R23): real iPhone HDR clips export as SDR, tagged, look right | `VideoExportTests.hdrSourcesExportAsStandardDynamicRange` (synthetic HLG: 8-bit, 709 tags, ramp order and range); `VideoExportJobTests.hdrClipsAreFoundFromTheirFiles`. The look beside the originals is a person check (PRD) |
| AC12 (R25): "no location" has no coordinates; "all" keeps capture date and location | `VideoExportTests.metadataFollowsTheFourLevels` (all four levels, MOV and MP4). See Design question 1 for MP4's limits |
| AC13, duplicate part (R12): a duplicated video can hold a different trim | `VideoExportJobTests.aDuplicatedVideoCanHoldADifferentTrim`; `VirtualCopiesTests.videosAreDuplicated` |
| AC14, duration part (R14): the grid shows the edited duration | `VideoTrimTests.theItemShowsTheTrimmedLength`, `thePosterComesFromInsideTheTrim`; scripted grid snapshot (below) |

Also tested: invalid stored trims (`storedTrimsThatDoNotReadMakeTheStackUnreadable`),
later operations refused not dropped (`unknownVideoOperationsAreRefusedNotDropped`),
unreadable edits fail the export (`unreadableEditsFailTheVideoNotTheBatch`),
photo-only callers still skip videos (`requestsWithoutVideosSkipThem`), codecs
(`codecsAreTheChosenOnes`), settings decoding and bit rates.

### Determinism

`VideoExportTests.stoppingLeavesNothing` depends on timing in one place: it
stops the export once more than 5% is written, and passes only if the stop
lands before the remaining 95% (about a second of encoding) is done; the stop
takes effect at the next sample. 30 runs of `swift test --filter
stoppingLeavesNothing` passed 30 times, which rules out a flake of 1 in 10 or
more at about 95%. The other
new tests share no state (each writes its own temporary folder and in-memory
catalog), use no sleeps and no pool order: `anOfflineVideoIsNamedAndTheRestAreWritten`
checks only that some progress value falls between whole items, which every
video export reports per frame, and that the last is the item count, which is
reported after every item has ended.

## Scripted checks (bundle copy, scratch library)

A copy of the bundle with the identifier `….videotrimcheck`, run with
`--library-root` on a `photobench generate --jpeg 3 --dng 0 --heic 0 --videos 3
--video-seconds 6` library (6 s clips, 5 frames a second, 1280x720). No
activated launch. New debug-script commands: `video print|seek|play|in|out|reset|trim|handles|press|replace`
(`DebugVideoCommands`), and `export set vformat= vcodec= vsize= vquality=`;
`export run` now prints Activity's details and whether the bar moved within an item.

- I at 2.0 s, O at 4.5 s: trim 2.0 to 4.6 s (the frame containing 4.5 ends at
  4.6); the player holds 2.6 s and stays on source 4.5 s; History lists the
  entries; Undo goes back to the in point only, Redo forward again, the source
  frame kept. Grid badge `▶ 0:03` with the edited mark, caption **Trimmed to
  0:03 of 0:06**, VoiceOver label "MVI_00004, video, 0:03, Trimmed", value
  "4 of 6, Trimmed to 3 of 6 seconds", custom actions Trim, Set In Point, Set
  Out Point, Reset Trim.
- Trim mode: entering announces "Trimming", gives AVKit the keyboard, and dims
  Trim…, I, O, Reset Trim, Export, Duplicate, Publish and the bare keys. Cancel
  changes nothing; handles at 1 and 5 s then Trim saves 1.0 to 5.0 s (player
  4.0 s, at its first frame). Undo while the handles are up ends trim mode as
  Cancel and goes back. Trim… on a focused video in the grid opens the loupe in
  trim mode.
- History revert on a video: three entries, reverting to "Set In Point" gives
  back the in point only.
- Export, mixed: title **Export 6 Items**, subtitle "From All Photos · 3
  photos, 3 videos", Photo File Type heading; Activity "item 1 of 6" … "item 6
  of 6", bar moved within an item; "Exported 6 items."; the trimmed video
  exported at 2.600 s. Videos only: **Export 1 Video**, no preset row, the Video
  section with its captions, example name `MVI_00004.mp4`; a clash asks once,
  Keep Both writes `MVI_00004-2.mp4`; "Exported 1 video."

The window snapshot shows the video loupe's picture black: it renders the
window's layers and AVKit's player layer isn't among them. Playback itself is
a person check.

## Person checks

These need eyes or an activated launch (not allowed without the owner's OK):

1. Keyboard in trim mode with the app active: Space plays and pauses, Return
   is Trim, Escape is Cancel, and no culling key or menu item acts mid-trim.
2. I and O in the video loupe with the app active (they go through the event
   monitor), with key repeat ignored, while paused and while playing.
3. A trimmed HDR clip still plays in HDR in the loupe (the composition passes
   the samples through).
4. AC11: real iPhone HDR clips (daylight, indoor, night) exported as SDR look
   right beside the originals in QuickTime Player.
5. Look: the grid badge's edited mark, the Adjust tab's Trim section, the
   loupe caption badge, the export sheet in its three forms.

## Design questions

1. **What an MP4 can hold (R25, AC12).** AVFoundation writes an MP4 with
   iTunes and 3GPP fields only: it drops QuickTime `mdta` keys. So an MP4
   keeps capture date (as `©day`), software, location, title, description,
   creator and copyright, but not keywords or the camera's make and model, and
   its movie header's creation time is the export's (no API sets it; apps that
   read only that, Photos among them, may date it by the export). A MOV keeps
   everything. Options: (a) accept and say so (done: the sheet's caption
   "Videos keep what their file type can hold." and the user guide list it), no
   cost; (b) make MOV the first-time format, one line, but MP4 plays more
   widely; (c) rewrite the MP4's header after writing, a custom box writer,
   a few days and a new class of risk. Recommendation: (a), and the designer
   decides whether the caption should name MP4's gaps.
2. **The loupe caption's Trimmed badge** takes the Original badge's place in
   the caption's levels (a video never shows Original), so it is left out at
   the same narrow widths. Alternatively it could be an identity badge kept
   with Copy. Recommendation: as built.
3. **Adjust ▸ Video ▸ placement.** "After Reset Crop / Rotate": placed after
   Rotate Right, before Spots, reading "Reset Crop / Rotate" as the group.
   One-line move if the designer meant directly after Reset Crop.
4. **Wording for an unreadable video's mark and History.** The grid tooltip
   says "Edited" for a video whose edits this build can't read (the design
   names only "Trimmed"); the History panel's existing message says "this
   photo's edits" for a video too. Recommendation: "Edited" as built; the
   History line could say "these edits".

## Requirements issues

None blocking. `photocli export` still leaves videos out (`ExportRequest`
defaults to photos only); that is R27, a later slice.

## Review findings

None yet.

## Not filed

- Activity's "Duplicating N photos…" and the batch commands' "N videos were
  left unchanged" keep saying photos for selections with videos; copy only,
  for the designer at review.
- `In` (the Trim section's row) shares its catalog key with the album
  location picker's "In"; a translator may want two entries.
- Pre-existing test warnings listed under "Build and tests".

## README

Nothing: no new requirement, build command or folder.
