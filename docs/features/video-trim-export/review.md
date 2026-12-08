Issue: #368 · Complexity: Hard

# Video trim and export: design review

Reviewer: apple-ui-designer, branch `feature/video-trim-export`. First pass
2026-12-08 (`0821fc8`, `baed14d`); second pass 2026-12-08 (review fixes,
`ef5863e`). Against
[`../video-editing-export/design.md`](../video-editing-export/design.md) §3 to
§9 (with §13, §14 and §17), the PRD (#100) and the HIG.

How reviewed: by reading the source, the String Catalog, the user guide and
`status.md`. I built and ran nothing and made no launch, so "pass" means the
code does it (or the engineer's named test or scripted check shows it), and
everything about how it looks or behaves in an active app is a manual check.

## Verdict

**Approved with one small change (F8).** F1 to F7 and the catalog nit are fixed
as asked. The owner ruled that video export starts on MOV, which the code
already does; what is left is to list MOV first in the Format pop-up.

## Design requirements

| § | Requirement | Result |
|---|---|---|
| 3 | Player holds only the trimmed range, paused on its first frame; review plays the same | Pass |
| 3 | Play at the end starts again from the in point | Pass for Space and the menu; AVKit's own button M3 |
| 3 | HDR clips keep playing in HDR | Needs manual check (M4) |
| 3 | Caption "Trimmed to 0:04 of 0:10" | Pass (17.2) |
| 4 | Enter by ⌘T, menu, inspector, context menu; from the grid opens the loupe | Pass (grid and unreadable edits: 17.9) |
| 4 | Whole clip with system handles; Trim is one step; unchanged is none; Cancel changes nothing | Pass |
| 4 | Leaving the video, review or Undo ends trim mode as Cancel | Pass (History entries: 17.5) |
| 4 | Events are AVKit's; bare keys, Duplicate, Export, Publish, Remove dimmed | Pass for menu state; keys in an active app M1 |
| 5 | I, O on the source's frames, playhead kept, repeat ignored, one step each | Pass; M2 |
| 5 | Reset Trim; Reset All Adjustments leaves videos | Pass |
| 5 | Trim section: In, Out, Duration as `m:ss.ff`, Trim… and Reset | Pass; look M6 |
| 5 | Video loupe context menu: Trim…, Reset Trim above Play / Pause, hidden when they can't act | Pass (F3 fixed, 17.6) |
| 6 | Grid frame from inside the range, trimmed length, edited mark, tooltip and VoiceOver | Pass; look M6 |
| 6 | Duplicate takes videos and their trim, and says "items" | Pass (F5 fixed) |
| 6 | History works for videos, in video words | Pass (F2 fixed, 17.4) |
| 6 | Publish stays photo-only | Pass |
| 7 | Export enabled for photos or videos, one at a time | Pass |
| 7 | Toolbar help "Export the selected photos and videos" | Pass (F4 fixed) |
| 8 | Titles, sections and headings for photos, videos, both; mixed subtitle | Pass |
| 8 | Videos-only sheet works with Destination, File Names, Video, Metadata | Pass (F1 fixed) |
| 8 | Video section choices, first values (Format MOV), captions, remembered | Pass |
| 8 | Format pop-up lists MOV, then MP4 (17.1) | **Fail** (F8) |
| 8 | HDR line once files are read, announced, never blocks | Pass |
| 8 | Metadata caption for MP4 (17.1) | Pass (F6 fixed) |
| 9 | Progress moves within a video, "video 2 of 3"; Stop; no partial file | Pass |
| 9 | Alert, folder panel and results say videos, items or photos | Pass (F4 fixed, 17.7) |
| 9 | Failures listed per file, batch continues, no alert | Pass |
| 9 | User guide | Pass (F7 fixed) |
| 13, 14 | Terms; value, custom actions, announcements | Pass |

## Findings for the engineer

**Open**

**F8. List MOV first in the Format pop-up.** `VideoExportSection`
(`Sources/PhotoApp/Views/ExportSettingsForm.swift`) lists MP4, then MOV, from
when MP4 was the first-time value. Swap the two `Text` rows. HIG, Menus: "Prefer
listing important or frequently used menu items first", guidance it applies to
pop-up menus too; Codec and Quality already list their defaults first. No new
string, test or guide change (the guide already says MOV first).

**Closed at the second pass**

| # | Finding | Confirmed |
|---|---|---|
| F1 | Videos-only export silently refused over a missing watermark | The check applies only when photos are exported (`requiredWatermark(exportsPhotos:)`); test `aMissingWatermarkDoesNotHoldBackVideos` |
| F2 | History said "photo" for a video | Video's empty list and the one unreadable line, as in 17.4 |
| F3 | Context menu dimmed Trim… and Reset Trim | Each is added only when it can act |
| F4 | Export words for videos | Toolbar help; photos, videos or items in the existing-file alert, singular forms included; "Choose the folder to export to." |
| F5 | Duplicate said photos for videos | "items" when a video is among the targets |
| F6 | Say what MP4 loses | The 17.1 caption, only with videos, MP4 and the two fuller levels; guide no longer names AVFoundation or the movie header |
| F7 | User guide gaps | History during trim mode, Reset Trim or Undo, "photo or video" |
| Nit | Orphaned catalog keys | Gone |

## Rulings

Recorded in `design.md` §17.

- **First-time format (17.1).** The owner ruled MOV on 2026-12-08; §8, §16 and
  §17.1 now say so, and MOV is listed first (F8). §12 (slice 4) now falls back
  to MOV rather than MP4.
- **Code review C3 against 17.9: 17.9 stands, no code change.** From the grid,
  Trim… stays enabled, as Crop does for a photo whose edits can't be read. The
  one-line fix on offer (`videoIsEdited && videoTrim == nil`) does not mean
  "unreadable": a readable video with only a look (slice 2) matches it, and
  Trim… would be wrongly dimmed. §4 now points to 17.9, and 17.9 now says it is
  the Adjust tab, not the loupe picture, that gives the reason.
- **The earlier design questions** (17.2 to 17.4) are unchanged. "N videos were
  left unchanged." is correct as it is.

## Requirements issues

None open from this review. The first pass asked for R25's wording to be
settled; `status.md` records R17, R25 and AC12 as revised for the owner's
ruling. I have not seen the revised PRD text.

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
  its three forms, with Format on MP4 once to see the Metadata caption.
- **M7.** Optional: export an older clip with the default (MOV), add it to
  Photos by hand (delete it after) and check it is dated by the capture. The
  file's movie header holds the export time even in a MOV (`status.md`), so
  this is what the default rests on, and it has not been checked in Photos.

## What's working

- AVKit's own trim, with the player holding only the result: what you see is
  what you export, with no custom timeline.
- One Export command and sheet; photo-only exports read exactly as before.
- Dimming every bare key and file command mid-trim.
- The edited mark is backed by tooltip, VoiceOver, caption and inspector, so the
  symbol is never the only signal.
- A newer build's edits are refused, not dropped.

## Proposed follow-up issue

Replaces the first pass's wording, which said MOV is unaffected and left out the
import side.

- **Title:** Exported MP4 videos are dated by the export
- **Type:** Bug
- **Body:** An exported MP4 holds the capture date in its metadata, but its movie
  header's creation time is the export's, and AVFoundation reads the header. Apps
  that do the same show the wrong date, this app included: re-importing the file
  gives it the export date and no location (`VideoMetadataReader` reads neither
  the MP4's date item nor its location item). A MOV re-imports with both, though
  its header also holds the export time. MP4 is now opt-in and the export sheet
  warns. See `docs/features/video-trim-export/status.md`, "Answer to the
  designer". Slug: `video-mp4-header-date`.
- **Reason:** wrong data in export output, reachable in normal use by anyone who
  picks MP4.

## Not filed

- The Trim section has both the heading's reset button and a **Reset** button:
  redundant, but each follows something (other headings; §5).
- A trim shorter than half a second reads "Trimmed to 0:10 of 0:10": the badge
  shows whole seconds, as the grid does.
- Clicking into the inspector mid-trim takes the keyboard from AVKit until the
  player is clicked again: an unlikely path with nothing lost.
- "In" shares its catalog key with the album location picker: English only.
- ⌘T from the grid on a video with a newer version's edits says why only in the
  Adjust tab, so with the inspector hidden nothing does: needs a downgrade, and
  nothing is lost.
- In a mixed export the MP4 caption sits in Metadata, above the Format control
  that brings it up: it is about metadata, and MP4 is now a deliberate choice.
