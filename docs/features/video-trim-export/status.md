Issue: #368 · Complexity: Hard

# Video trim and export: status

Owner: swift-macos-engineer. Branch `feature/video-trim-export`.
Spec: the PRD (issue #100 body; this slice's requirements R1, R2, R12, R13 and
R14 for trim, R16, R17, R20, R21, R23 to R25; criteria AC1 to AC3, AC8, AC10 to
AC12, the duplicate part of AC13 and the duration part of AC14) and
[`../video-editing-export/design.md`](../video-editing-export/design.md) §1 to §9,
§13 to §15 and §17. Owner rulings of 2026-12-08 applied: photo-first; an HDR
clip with no look plays in HDR and exports SDR; one export at a time; Reset All
Adjustments leaves video edits alone; video export starts on MOV the first time
(MP4 stays a choice, the last choice remembered: PRD R17, R25, AC12).

**State: Done** (2026-12-08, CI fix for macOS 26: see "CI on macOS 26: MP4
metadata"; the next macOS 26 CI run confirms it). Every criterion of this
slice is built and has a test or a scripted check, except the ones that need
a person (listed under "Person checks"), and the review findings are fixed or
answered (see "Review findings"). Next: code-reviewer on the CI fix, then
qa-tester's re-check of AC12 (MP4 metadata).

## Build and tests

| When | Command | Result |
|---|---|---|
| Baseline, before any change | `swift build --build-tests` | clean, no warnings (21 s) |
| First build | `swift test` | 2005 tests in 258 suites passed (one known issue, from before), 129 s. An earlier run failed `HeadingResetTests` (it counts heading resets; the Trim section adds one): count updated, and the section's Trim… and Reset buttons now carry `.disabled` too |
| Review fixes, before | `swift build --build-tests` | clean (from `cc274a3`) |
| Review fixes (`ef5863e`) | `swift build --build-tests` | clean, no new warnings |
| Review fixes (`ef5863e`) | `swift test` | 2014 tests in 259 suites passed (one known issue, from before), 131 s |
| Review fixes (`ef5863e`) | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | exit 0, no errors; only the `SmartAlbumTests.swift:165` warning below |
| Review fixes (`ef5863e`) | `Scripts/build-app.sh` | bundle built and signed, help book 54 topics |
| F8 (`56841d9`) | `swift build --build-tests` | clean |
| F8 (`56841d9`) | `swift test` | 2014 tests in 259 suites passed (one known issue, from before), 122 s |
| F8 (`56841d9`) | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, exit 0, no errors or warnings |
| QA Q1 | `swift build --build-tests` | clean, no new warnings |
| QA Q1 | `swift test` | 2015 tests in 259 suites passed (one known issue, from before), 126 s |
| QA Q1 | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, exit 0, no errors or warnings |
| CI fix (macOS 26 MP4 date) | `swift build --build-tests` | clean, no new warnings |
| CI fix (macOS 26 MP4 date) | `swift test` | 2015 tests in 259 suites passed (one known issue, from before), 118 s |
| CI fix (macOS 26 MP4 date) | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, exit 0; only the `SmartAlbumTests.swift:165` warning from before |

Two warnings show in test code when those files recompile, both from before
this branch: `SmartAlbumTests.swift:165` (unused result of `insertMasters`) and
`VirtualCopiesTests.swift:170` (redundant `#require`). Not touched.

No linter is configured in the repository (no SwiftLint or swift-format
configuration), so none was run.

### CI toolchain build

Xcode 26.3 is installed as `/Applications/Xcode_26.3.app` (and
`/Applications/Xcode-26.3.0.app`); the check ran with the first: clean, see the table.

### CI on macOS 26: MP4 metadata

PR #372 at `2af6794`, job "Build and test (macos-26)" (Xcode 26.3): one test
failed, `VideoExportTests.metadataFollowsTheFourLevels`, MP4 only (lines
307 to 310, 321, 324, 325). The iTunes items (`©day` date, `©nam` title,
`cprt` copyright, `©ART` creator) don't read back; the 3GPP location
(`udta/loci`) does. It passes on macOS 27.2. (The bundle job never got a
runner: infrastructure.)

What macOS 27.2 writes for the product's MP4 at "all" (box dump, this Mac):
`moov/udta` holds the ISO/3GPP boxes `titl`, `perf`, `cprt`, `dscp`, `loci`
and a `meta` (handler `mdir`) whose `ilst` has `©nam`, `©ART`, `cprt`,
`©des`, `©day`; AVFoundation reads both sets back (`itsk/…` and `uiso/…`).
AVFoundation on 27.2 adds the 3GPP copies of the iTunes items itself, and
turns `mdta` and common identifiers in an MP4 into 3GPP/ISO boxes too
(`uiso/titl`, `uiso/cprt`, `uiso/dscp`, `uiso/date`).

**Diagnosis** (temporary test `VideoMetadataDiagnosticTests`, `65612d0`,
CI log of that commit; removed with the fix): macOS 26.7.2 **does not write**
the iTunes list. The product's MP4 there has no `meta`/`ilst` box at all;
`moov/udta` holds only `dscp`, `perf`, `cprt`, `loci`, `titl` (AVFoundation's
3GPP twins of the iTunes items, plus our location), and AVFoundation reads
back exactly those (`org.mp4ra` only). The same with a UTF-8 data type or
iTunes key space and key. Common and `mdta` identifiers become ISO/3GPP
boxes (`titl`, `cprt`, `dscp`, `date`), and the ISO user-data date
(`uiso/date`) is written and read back on macOS 26 as on 27.

So on macOS 26 an exported MP4 held, before the fix: title, caption,
creator (as 3GPP performer), copyright and location (at "all"), but **no
capture date** (`©day` lived only in the missing `ilst`) and no software.
The test failed only because it read the iTunes keys.

**Fix** (`ExportVideoMetadata`): an MP4 also gets the capture date as the
ISO user-data date `udta/date`, beside `©day`. AVFoundation reads that box
as the file's creation date (`AVURLAsset.creationDate`, checked on 27.2 with
`+02:00`, `+0200`, fractional and `Z` forms), so this app's import
(`VideoMetadataReader`) now dates a re-imported MP4 by its capture, on both
systems; only apps that read the movie header alone still see the export
time. On 27.2 explicit 3GPP title, copyright, author and caption items would
sit beside AVFoundation's own twins as duplicate boxes, so the fix adds
none: the twins AVFoundation writes from the iTunes items are what macOS 26
keeps. Software has no 3GPP or ISO field: on macOS 26 an MP4 keeps none.

After the fix, a macOS 26 MP4 at "all" holds `titl`, `dscp`, `perf`,
`cprt`, `loci` and `date` (expected from the diagnostic; CI will confirm);
on 27.2 it holds those and the `ilst` (`©nam`, `©des`, `©ART`, `cprt`,
`©day`, `©too`).

**Test** (`metadataFollowsTheFourLevels`): an MP4 is now checked by the
3GPP/ISO fields both systems write (title, caption, creator, copyright,
date, location) and by `AVURLAsset.creationDate` (both formats); when the
file has an iTunes list (macOS 27), its five items must all be there and
agree. Not gated on the system. Without the fix (MP4 date as `©day` only)
it fails on 27.2 too (date and `creationDate`, at "all" and "no location"):
checked by reverting the line locally.

Guide: the MP4 sentence no longer lists software, and no longer says this
app dates a re-imported MP4 by the export. The sheet's caption ("some apps
may date them by the export") stays true and is unchanged.
`docs/SCOPE.md` (the product manager's) still says a re-imported MP4 export
has the export's date and that `VideoMetadataReader` reads no MP4 date item:
the date part changes with this fix (the location part stands).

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
| AC3 (R2, R21): 3.0 to 7.0 s of a 10 s clip gives 4.0 s from the in-point frame, sound in step, VFR too | `VideoExportTests.aTrimIsExactToTheFrame`, `variableFrameRatesAreKept`, `soundStaysInStepWithThePicture` (QA Q1: sound bursts found at source time minus in point, with the source's frame on screen there, constant and variable frame rate); `VideoTrimTests.variableFrameRatesKeepTheirOwnBoundaries`, `avKitHandlesSnapToWholeFrames` |
| AC8 (R16, R24): three videos, one offline, writes two and names the third; stop leaves no partial file; Replace into the master's folder writes a numbered name; one export at a time | `VideoExportJobTests.anOfflineVideoIsNamedAndTheRestAreWritten`, `replacingInTheMastersFolderWritesANumberedName`, `exportIsOfferedForVideosButNotWhileOneRuns`; `VideoExportTests.stoppingLeavesNothing` |
| AC10 (R20): 2160p source at 1080p is 1920x1080; vertical 1080x1920; 720p at 4K stays 720p | `VideoExportTests.sizesFollowTheShortSide`, `aRotatedSourceExportsUpright` |
| AC11 (R23): real iPhone HDR clips export as SDR, tagged, look right | `VideoExportTests.hdrSourcesExportAsStandardDynamicRange` (synthetic HLG: 8-bit, 709 tags, ramp order and range); `VideoExportJobTests.hdrClipsAreFoundFromTheirFiles`. The look beside the originals is a person check (PRD) |
| AC12 (R17, R25): first-time format MOV, then the last choice; "no location" has no coordinates; "all" keeps capture date and location; MP4's gaps said in the sheet and the guide | `VideoExportTests.theFirstExportIsMOVAndTheLastChoiceIsKept` (first-time MOV, MP4 remembered after it is chosen, back to MOV, unreadable value starts over), `metadataFollowsTheFourLevels` (all four levels, MOV and MP4), `onlyMP4AtTheFullerLevelsLosesMetadata` (when the sheet's MP4 caption shows); the guide's Export section |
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

Questions 1 to 4 were answered in design.md §17 (17.1 to 17.4), and question 1
by the owner (MOV first). One new item and one answer follow them.

1. *(Answered: §17.1 and the owner's ruling; MOV is now the first-time format.)*
   **What an MP4 can hold (R25, AC12).** AVFoundation writes an MP4 with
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

5. *(Answered: design.md now records MOV as the first-time format, and review
   F8 lists MOV first in the Format pop-up, done.)*
   **§8 and §16 still say MP4 is the first-time format.** design.md §8's
   Video table ("Format | MP4, MOV | MP4") and §16's open item, and §17.1's
   "until then §8's MP4 stands", predate the owner's ruling of 2026-12-08 (MOV
   first, PRD R17 and AC12). The code follows the ruling; the designer's file
   needs the ruling recorded. Not edited here (the designer owns it). The
   Format pop-up keeps §8's order, MP4 then MOV; say if MOV should now be
   listed first.
6. **Code review C3 against ruling 17.9.** C3 asks to dim Trim… in the grid for
   a video whose edits can't be read (design §4's first wording); ruling 17.9
   keeps it enabled (the loupe opens and says why, trim mode does not start).
   They contradict; §17 wins over the sections above it, so the code is
   unchanged and C3 is answered by 17.9. If the designer meant otherwise, the
   fix is one line (`canTrim` in `LibraryMenuContext` also checks
   `!(item.videoIsEdited && item.videoTrim == nil)`).

### Answer to the designer: `AVURLAsset.creationDate` of an exported file

Probed on this Mac (macOS 27.2) with a throwaway test (not committed): a
synthetic MOV with `com.apple.quicktime.creationdate` 2024-05-01 08:00 UTC,
exported by `VideoExporter` at each level, then read with
`asset.load(.creationDate)` and `VideoMetadataReader.read`:

| Exported as | Include | `creationDate` (common key) | Movie header (`mvhd`) |
|---|---|---|---|
| MP4 | All metadata | export time (2026-12-08 14:35 UTC) | export time |
| MP4 | Copyright only | export time | export time |
| MOV | All metadata | 2024-05-01 08:00 UTC, the capture date | export time |
| MOV | Copyright only | export time (no date written at that level) | export time |

*(Superseded for MP4 by the macOS 26 fix above: an MP4 now carries the ISO
user-data date, which `creationDate` reads, so it re-imports with its capture
date. The table and paragraph below are the state before that fix.)*

So for an MP4 AVFoundation's common `creationDate` falls back to the movie
header: the `©day` item the export writes is not used for it. This app's own
import (`VideoMetadataReader`) therefore dates a re-imported MP4 by the
export, and it also reads no location from it (it reads only the QuickTime
ISO 6709 key, and an MP4 holds the 3GPP one). A MOV re-imports with its
capture date and location. The user guide now says this app is among those
that date an MP4 by the export. Every exported file's movie header holds the
export time, MOV too; apps that read only the header date a MOV by the export
as well, but AVFoundation and apps built on it read the MOV's metadata date
first.

## Requirements issues

None blocking. `photocli export` still leaves videos out (`ExportRequest`
defaults to photos only); that is R27, a later slice.

## Review findings

From `code-review.md` and `review.md` (2026-12-08), and the owner's ruling of
the same day.

| # | Finding | What was done |
|---|---|---|
| C1 | A stack adopted while the video loads was overwritten by the read's older one | Fixed. The read state (phase, stack, trim, frames) moved to PhotoCore's `VideoEditState`, which `VideoEditor` holds; `loaded(_:frames:)` keeps a stack adopted while loading. Test: `VideoEditStateTests.aWriteWhileLoadingOutlivesTheRead`, which fails with the old rule (read stack wins: 2 failed expectations, run 2026-12-08), plus five tests of the other transitions |
| C2 | Toolbar Export help said photos | Fixed: "Export the selected photos and videos" (with F4) |
| C3 | Trim… enabled in the grid for unreadable edits | Not changed: design ruling 17.9 keeps it enabled. See Design question 6 |
| F1 | Videos-only export silently refused over a missing watermark | Fixed: the watermark check applies only when photos are exported (`ExportSettings.requiredWatermark(exportsPhotos:)`, used by `ExportSettingsEditor.settingsIssue(exportsPhotos:)`). Test: `VideoExportJobTests.aMissingWatermarkDoesNotHoldBackVideos` (the rule, and a job run where the video is written and the photo fails as missing watermark); it fails when the rule ignores `exportsPhotos` |
| F2 | History said "photo" for a video | Fixed: "Each change you make to this video is listed here." for a video; the unreadable reason is "History is unavailable. This version can't read these edits." for both (17.4) |
| F3 | Video loupe context menu dimmed Trim… and Reset Trim | Fixed: each is added only when it can act; `autoenablesItems = false` removed (17.6) |
| F4 | Export words for videos | Fixed: toolbar help; the existing-file alert's some-are-originals case says photos, videos or items (with its singular forms); the folder panel says "Choose the folder to export to." (17.7) |
| F5 | Duplicate said photos for videos | Fixed: "Duplicating N items…" and "The items couldn't be duplicated. The library is unchanged." when a video is among the targets |
| F6 | Say what MP4 loses | Fixed: the caption is "MP4 files keep no keywords or camera model, and some apps may date them by the export.", shown only with videos, Format MP4 and Include All metadata or All except location (`VideoExportSettings.losesMetadata(at:)`, tested by `onlyMP4AtTheFullerLevelsLosesMetadata`); the guide no longer names AVFoundation or the movie header |
| F7 | User guide gaps | Fixed: History rows dimmed while trim handles show; Reset Trim or Undo to get a video back to the start; Copies "each selected photo or video" |
| Nit | Orphaned catalog keys | Deleted: "%lld videos weren't duplicated.", "No Adjustments for Videos", "Videos have no edit history.", and the four keys this round replaced |
| F8 | Format pop-up should list MOV first (second design pass) | Fixed: `VideoExportSection` lists MOV, then MP4 |
| Q1 (QA) | No test failed when exported sound was out of step | Fixed, tests only. `VideoExportTests.soundStaysInStepWithThePicture`: the source sounds 50 ms bursts of 1 kHz at known times with silence between (new `toneBursts` option of the `SyntheticVideo` fixture in `Sources/PhotoFixtures`; nil keeps the old constant tone, so no other test or the debug script changes). The export's decoded sound must have each burst inside the trim at its source time minus the in point, within half a 30 fps frame (measured: exact to the millisecond), none from outside the trim, and the picture there must be the source's frame at that time. Constant rate (10 s at 10 fps trimmed 3.0 to 7.0 s, MOV and MP4: bursts at 1.0 and 3.5 s, frames 40 and 65) and variable rate (trimmed 0.35 to 1.5 s: 0.25 and 0.85 s, frames 4 and 7). With the exporter's sound shifted one 30 fps frame late (a throwaway patch, reverted) it fails all six timing checks. Deterministic by structure: it decodes files it wrote itself, with no timing, shared state or pool order |
| Owner | Video export starts on MOV | Done: `VideoExportSettings` defaults (property, initializer, decoding) are MOV; the remembered choice moved to `VideoExportSettings.remembered(in:)` and `remember(in:)` (same defaults key, `export.video`) so it is tested; the guide says MOV is the default. Tests whose output names said `.mp4` with the default format now say `.mov`, and the codec test writes its H.264 file as an explicit MP4 so both containers stay covered |

## Not filed

- ~~Activity's "Duplicating N photos…"~~ fixed as F5; "N videos were left
  unchanged" is correct as it is (review.md).
- `In` (the Trim section's row) shares its catalog key with the album
  location picker's "In"; left as is (review.md: English only).
- `VideoMetadataReader` (import, not this branch's code) reads a video's date
  from AVFoundation's common `creationDate` and its location from the
  QuickTime ISO 6709 key only, so an MP4 whose date and place are in `©day`
  and the 3GPP location item (this app's MP4 exports, some other apps') is
  imported with the movie header's date and no place. Only a re-imported
  export hits it here, and MOV is now the default; the designer's proposed
  issue on MP4 header dates covers the same ground.
- Pre-existing test warnings listed under "Build and tests".

## README

Nothing: no new requirement, build command or folder.
