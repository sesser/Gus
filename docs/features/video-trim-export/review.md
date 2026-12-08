Issue: #368 · Complexity: Hard

# Video trim and export: design review

Reviewer: apple-ui-designer, 2026-12-08, branch `feature/video-trim-export`
(`0821fc8`, `baed14d`). Against
[`../video-editing-export/design.md`](../video-editing-export/design.md) §3 to
§9 (with §13 and §14), the PRD (#100) and the HIG.

How reviewed: by reading the source, the user guide and `status.md`. I built and
ran nothing and made no launch, so "pass" means the code does it (or the
engineer's named test or scripted check shows it), and everything about how it
looks or behaves in an active app is a manual check.

## Verdict

**Changes requested.** The structure matches the design: the system trim, the
trimmed-only player, one adapting Export sheet, no new window or toolbar item.
What is left is small: one dead end in the videos-only Export sheet (F1), words
that still say "photo" for videos, and one context menu that dims instead of
hiding. One question is the owner's (the first-time video format, below).

## Design requirements

| § | Requirement | Result |
|---|---|---|
| 3 | Player holds only the trimmed range, paused on its first frame; review plays the same | Pass |
| 3 | Play at the end starts again from the in point | Pass for Space and the menu; AVKit's own button M3 |
| 3 | HDR clips keep playing in HDR | Needs manual check (M4) |
| 3 | Caption "Trimmed to 0:04 of 0:10" | Pass (ruling 17.2) |
| 4 | Enter by ⌘T, menu, inspector, context menu; from the grid opens the loupe | Pass (grid and unreadable edits: ruling 17.9) |
| 4 | Whole clip with system handles; Trim is one step; unchanged is none; Cancel changes nothing | Pass |
| 4 | Leaving the video, review or Undo ends trim mode as Cancel | Pass (History entries: ruling 17.5) |
| 4 | Events are AVKit's; bare keys, Duplicate, Export, Publish, Remove dimmed | Pass for menu state; keys in an active app M1 |
| 5 | I, O on the source's frames, playhead kept, repeat ignored, one step each | Pass; M2 |
| 5 | Reset Trim; Reset All Adjustments leaves videos | Pass |
| 5 | Trim section: In, Out, Duration as `m:ss.ff`, Trim… and Reset | Pass; look M6 |
| 5 | Video loupe context menu: Trim…, Reset Trim above Play / Pause | **Fail** (F3: dimmed, not hidden) |
| 6 | Grid frame from inside the range, trimmed length, edited mark, tooltip and VoiceOver | Pass; look M6 |
| 6 | Duplicate takes videos and their trim | Pass; words **fail** (F5) |
| 6 | History works for videos | **Fail** on words only (F2) |
| 6 | Publish stays photo-only | Pass |
| 7 | Export enabled for photos or videos, one at a time | Pass |
| 7 | Toolbar help "Export the selected photos and videos" | **Fail** (F4) |
| 8 | Titles, sections and headings for photos, videos, both; mixed subtitle | Pass |
| 8 | Videos-only sheet works with Destination, File Names, Video, Metadata | **Fail** (F1) |
| 8 | Video section choices, first values, captions, remembered | Pass |
| 8 | HDR line once files are read, announced, never blocks | Pass |
| 8 | Metadata caption for videos | Pass as designed; replaced by ruling 17.1 (F6) |
| 9 | Progress moves within a video, "video 2 of 3"; Stop; no partial file | Pass |
| 9 | Alert and results say videos, items or photos | **Fail** for the alert and folder panel (F4); results pass |
| 9 | Failures listed per file, batch continues, no alert | Pass |
| 9 | User guide | Pass, with small gaps (F7) |
| 13, 14 | Terms; value, custom actions, announcements | Pass |

## Findings for the engineer

Most severe first. Each is small and in this feature's own behavior.

**F1. A videos-only export can do nothing, silently.**
`ExportModel.answer` returns `editor.settingsIssue` (watermark image missing)
whatever is exported, with `place: .watermark`. The videos-only sheet has no
Watermark section and the header shows only `.general` issues. With the
remembered photo settings pointing at a watermark this library does not hold,
Export does nothing and says nothing. Fix: check `settingsIssue` only when
`content != .videos`, with a test. Videos take no watermark, so nothing is lost.

**F2. History says "photo" for a video.** Every untrimmed video shows "Each
change you make to this photo is listed here." (`HistoryPanel`). Fix: "…to this
video…" for a video, and the unreadable reason per ruling 17.4.

**F3. The video loupe's context menu dims Trim… and Reset Trim.** HIG, Context
menus: "Hide unavailable menu items, don't dim them", which is also this app's
rule (`PhotoContextMenu`'s header comment). A context menu lists what can be
done here; the menu bar is where unavailable commands stay visible. Fix: add
Trim… only when `canBeginTrimming`, Reset Trim only when `canResetTrim`, and
drop `autoenablesItems = false`.

**F4. Export words that still say photos.**
- Toolbar help (`LibraryToolbar`): "Export the selected photos and videos" (§7).
- Existing-file alert, some-are-originals case: "…so those photos are written
  under numbered names." For videos say "those videos", mixed "those items" (§9).
- Choose Folder panel: "Choose the folder exported photos are written to." One
  neutral string will do: "Choose the folder to export to."

**F5. Duplicate says photos for videos** (the first copy nit under Not filed in
`status.md`; this branch made it wrong, so it is fixed here). When the targets
include a video: "Duplicating N items…" and "The items couldn't be duplicated.
The library is unchanged." Photos only: as today.

**F6. Say what MP4 loses** (ruling 17.1). In a videos-only or mixed sheet,
replace "Videos keep what their file type can hold." with "MP4 files keep no
keywords or camera model, and some apps may date them by the export." Show it
only while Format is MP4 and Include is All metadata or All except location;
otherwise show no video caption. In the user guide, drop "AVFoundation" and
"movie header": readers don't know either.

**F7. User guide.** History: rows are also dimmed while the trim handles are up;
a video gets back to the start with **Reset Trim**, not Reset All Adjustments or
Original. Copies: "each selected photo or video".

Nit: this branch orphaned "%lld videos weren't duplicated.", "No Adjustments for
Videos" and "Videos have no edit history." in the String Catalog; delete them.

## Answers to the design questions

Recorded as rulings in `design.md` §17.

**1. MP4 metadata (17.1). The owner should decide.** AC12 is met as far as the
file's metadata goes: capture date and location are there, and "no location"
has none. But MP4 is the first-time format, and the date many apps read in an
MP4 is the movie header's, which holds the export time. A trimmed clip that
lands in a photo library under today's date is wrong data in the common path,
and a caption alone doesn't make it expected. R25's "as far as the file type has
a field for each" is also not quite met: the MP4 format does have a creation
date field, and it gets the wrong value (keywords and camera model are fairly
read as "no field AVFoundation can write", but that is a narrower reading than
the PRD's words).

| Option | Cost | Effect |
|---|---|---|
| (a) Keep MP4 first, document | done, plus F6 | default exports may be dated by the export |
| (b) MOV first, MP4 one click away and remembered | one line, test and guide | default keeps everything; MOV is a little less universal |
| (c) Write the capture date into the MP4 header | engineer says days | fixes the date only; new file-patching code |

My recommendation is **(b) with F6**. A photo library should not lose a capture
date unless asked to. H.264 in MOV plays on Apple devices and widely elsewhere
(my judgment, not tested against recipients). This changes my own §8 default,
so it waits for the owner. For (c), ask the engineer whether overwriting the
fixed-width creation time fields in the temporary file, with no box moved or
resized, is much cheaper than a header rewrite; I have not verified that.

Also for the engineer, and worth knowing before the owner decides: what does
`AVURLAsset.creationDate` return for an exported MP4? `VideoMetadataReader` uses
it, so it is the date this app itself shows if the export is imported again.
`metadataFollowsTheFourLevels` reads the `©day` item only.

**2. Trimmed badge in Original's slot (17.2): accepted as built.** It is dropped
only at level 12, so it outlasts the position and film strip button; videos show
few other badges, and the player and Trim section carry the length too. In
slice 2, Original takes the slot while Show Original is on.

**3. Adjust ▸ Video ▸ after Rotate Right (17.3): accepted.** That is what I
meant: after the whole Crop, Reset Crop, Rotate group.

**4. Unreadable video wording (17.4).** "Edited" as built. History: "History is
unavailable. This version can't read these edits.", one string for photos and
videos, matching "These edits…" in the Adjust tab.

**Copy nits in `status.md`.** Duplicate: fix (F5). "N videos were left
unchanged.": correct as it is, since it counts only the videos; no change.
"In" sharing a catalog key with the album picker: leave it (English only).

## Requirements issues

- **R25 wording** (product-manager, after the owner's answer to question 1): say
  whether "as far as the file type has a field for each" means the format or
  what the system's writer can write, and whether the capture date in an MP4's
  header must be the source's.

## Manual checks

At the bundled app with `--library-root`. M1 to M3 need an active app.

- **M1.** Trim mode: Space plays and pauses, Return is Trim once a handle has
  moved, Escape is Cancel; 1 to 5, P, X, ⌫ and ⌘D do nothing.
- **M2.** I and O, paused and playing: the right frame, no repeat on a held key,
  and no objectionable black flash or sound gap as the player reloads.
- **M3.** At the end of a trimmed clip, the player's own play button starts
  again from the in point.
- **M4.** A trimmed HDR clip still plays in HDR.
- **M5.** AC11: real iPhone HDR clips (daylight, indoor, night) exported as SDR
  look right beside the originals in QuickTime Player.
- **M6.** Look, light and dark and with Increase Contrast: the grid badge's mark,
  the Trim section, the caption badge in a narrow window, the Export sheet in
  its three forms.
- **M7.** Optional, and it informs question 1: export an older clip as MP4 and
  as MOV, add both to Photos by hand (delete them after) and note the dates.

## What's working

- AVKit's own trim, with the player holding only the result: what you see is
  what you export, with no custom timeline.
- One Export command and sheet; photo-only exports read exactly as before.
- Dimming every bare key and file command mid-trim.
- The edited mark is backed by tooltip, VoiceOver, caption and inspector, so the
  symbol is never the only signal.
- A newer build's edits are refused, not dropped.

## Proposed follow-up issue

Only if the owner chooses (a) or (b), since MP4 then still carries the export
date:

- **Title:** Exported MP4 videos are dated by the export in the movie header
- **Type:** Bug
- **Body:** An exported MP4 holds the capture date as `©day`, but its movie
  header's creation time is the export's, so apps that read only that show the
  wrong date. MOV is unaffected. See `docs/features/video-trim-export/review.md`,
  question 1. Slug: `video-mp4-header-date`.
- **Reason:** wrong data in export output that a photographer would hit.

## Not filed

- The Trim section has both the heading's reset button and a **Reset** button:
  redundant, but each follows something (other headings; §5).
- A trim shorter than half a second reads "Trimmed to 0:10 of 0:10": the badge
  shows whole seconds, as the grid does.
- Clicking into the inspector mid-trim takes the keyboard from AVKit until the
  player is clicked again: an unlikely path with nothing lost.
- "In" shares its catalog key with the album location picker: English only.
