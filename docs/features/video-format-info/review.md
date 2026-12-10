# Video format on the Info tab and a size mark in the grid: design review

Issue: #381 · Complexity: Hard
Reviewed: `feature/video-format-info` at `c16c1df`, against
[`design.md`](design.md) and the PRD (2026-12-10).

## Verdict

**Pass (re-check of `4262ee1`, 2026-12-10).** F1, F2, N1, N2 and the ruling in
design §11.2 are done. Nothing is left for the engineer from design review; the
manual checks below are still open.

The first review's verdict, at `c16c1df`, was two small fixes, nothing
blocking: F1, a brief flicker when moving between offline videos, and F2, the
ruling on Dolby Vision codec names (design §11.1).

## Re-check at `4262ee1`

| Item | Result | What is there now |
|---|---|---|
| F1 | Done | `VideoFormatRows.rows` returns `.hidden` for an offline focus before it tests for a trailing section. `rowStates` covers a trailing section with an offline focus, with no read and with the previous video's read. |
| F2 | Done | `dva1` and `dvav` read `H.264`, `dav1` reads `AV1`; all three are in `codecNames`. |
| N1 | Done | The guide says "in the bottom-left corner of its thumbnail". |
| N2 | Done | The guide says an iPhone's HDR clips "are usually Dolby Vision". |
| §11.2 | Done | The rate is formatted with the user's locale set to `latn` digits, for whole and fractional rates. Tests cover `de_DE` (`29,97p`), `ar_SA` and `fa_IR`, and the whole line under `ar_SA`. Audio track counts still come from the String Catalog. |

Checked by reading the source, tests and user guide in the worktree at that
commit. I did not run the app or the tests.

## First review

How this was checked: by reading the source, the tests and the user guide, and
by looking at the engineer's grid snapshots (dark appearance; 80 pt, 110 pt
and the default size; a trimmed, rated, picked cell and an offline one). I did
not run the app or the tests. No snapshot shows the Info tab, so its look has
not been seen in review (M1, M2).

## Fixes for the engineer

All done in `4262ee1` (see the re-check above). Kept as first written.

### F1 (Minor): the Format row flashes when moving between offline videos

`VideoFormatRows.rows` (`Sources/PhotoCore/Video/VideoFormatText.swift`) tests
for a section that trails the focus before it tests whether the focused video
is online. Arrowing from one offline video to another therefore gives hidden,
then `.reading` (an empty **Format** row appears and pushes Captured, File and
the rest down), then hidden again when the details arrive. Design §5 says an
offline video has no Format row, and the empty row exists to stop rows jumping,
not to cause it.

Fix: move `guard focusedIsOnline else { return .hidden }` above the
`focusedVersionID == shownVersionID` guard, and add to `rowStates` that a
trailing section with an offline focus is `.hidden`. The other cases there are
unaffected.

### F2 (Minor): name the Dolby Vision codecs (design §11.1)

In `VideoFormatText.names`, add `dva1` and `dvav` as `H.264` and `dav1` as
`AV1`, with the three in `codecNames`.

### Nits (user guide, Videos topic; fix or drop)

- **N1.** "marked 4K, HD or SD at the bottom of its picture": it is the bottom
  *left* corner of the thumbnail, and on a widescreen clip it sits partly below
  the picture. Suggest "in the bottom-left corner of its thumbnail".
- **N2.** "an iPhone's HDR clips are Dolby Vision" is too absolute: as far as I
  know (not verified here) an iPhone's ProRes HDR recordings are HLG. Suggest
  "are usually Dolby Vision".

## Design requirements

| Design | Requirement | AC | Result |
|---|---|---|---|
| §1 | No new commands, menus, settings or toolbar items; photos unchanged | AC11 | Pass |
| §2 | Format and HDR are plain `InfoRow`s under Size; Size unchanged; first row without a Size; focused video's | | Pass in code; look is M1 |
| §3.1 | 4K, 1080, 720 by name in either orientation, else `W×H` as shown | AC1, AC2, AC6 | Pass |
| §3.2 | `p` suffix; four fractional rates with the locale's separator, tight match; others whole; no `p` when interlaced | AC7 | Pass; real slow-motion file is M6 |
| §11.2 | Frame rate in digits 0 to 9 in every locale, with the locale's decimal separator for them | AC7 | Pass |
| §3.3, §11.1 | Codec names, Dolby Vision codes included; unknown code shown trimmed; unprintable code treated as unreadable | AC8 | Pass |
| §3.4 | No audio, one, several | AC9 | Pass |
| §3.5 | Each missing part leaves with its separator; "No audio" only when tracks were read; no row when nothing | AC8 | Pass |
| §3.5 | Line wraps, never truncated or shrunk | | Needs manual check (M2) |
| §4 | HDR row: HLG, HDR10 or Dolby Vision as plain text; none for SDR or unknown | AC3 | Pass; real camera files are M6 |
| §5 | Offline: neither row | AC5 | Pass in code (F1 fixed); M4 |
| §5 | Empty value while reading; removed when nothing is found or the read fails; no spinner or error | AC5 | Pass in code; M3 |
| §5 | Own task, cancelled on focus change; result shown only on its own video; failure not remembered | AC4, AC5, AC11 | Pass in code; M3, M4, M5 |
| §5 | Describes the original, whatever the edits | AC10 | Pass |
| §6.1 | 4K / HD / SD rule in PhotoCore; none for photos or unknown size | AC12, AC13 | Pass |
| §6.2 | 22 × 18 pt, `markBacking`, radius 4, white 10 pt bold, centered, one cached image per label | | Pass (snapshots, dark); light, selected and rejected are M7 |
| §6.3 | Bottom-leading corner of the image area, inset 4; right-to-left rule | | Pass (snapshots; right-to-left from the engineer's scripted run) |
| §6.4 | Every size, with or without File Info; nothing moves or overlaps | AC14, AC15 | Pass at 80, 110 and default size; File Info off is M7 |
| §6.5 | Not in film strip, loupe, comparison or import; tooltip unchanged | | Pass |
| §7 | Grid VoiceOver label has the size after "video"; loupe and film strip unchanged; no color or motion meaning | AC16 | Pass |
| §8 | Catalog keys, plurals, extended comments; names and units not translated | | Pass |
| §9 | User guide: both rows, the mark, offline behavior | | Pass (N1, N2 fixed) |

## User guide terms

**Format**, **HDR**, Size, Info tab, **4K** / **HD** / **SD**, **no audio**,
**+1 audio track**, **HLG**, **HDR10** and **Dolby Vision** all match what the
app shows. The topic is inside the library-only block, so the importer's Help
Book doesn't describe a grid mark or Info tab it doesn't have.

## What's working (keep)

- Each read is tagged with its version, so another video's line can't appear.
  That is structural, not a matter of timing.
- The mark's layer keeps `contentsScale` 2 with centered contents and is left
  out of `viewDidChangeBackingProperties`. Adding it there would draw the text
  at the wrong size on a 1x display.
- The marks line up down a column and stay clear of the length badge, stars,
  flag and offline mark in every snapshot.

## Manual checks (for a person)

- **M1.** Info tab with a video focused: **Format** directly under Size, **HDR**
  under it for an HDR clip, aligned with the other rows, values selectable. A
  photo's Info tab looks as before.
- **M2.** Drag the inspector to its narrowest and select a clip with a long
  line (two audio tracks, unnamed size, such as
  `1440×1080/24p H.264/AAC, +1 audio track`): it wraps to a second line, with
  nothing cut off and Captured below it, not overlapping.
- **M3.** Hold an arrow key through several videos: the Format label stays put
  with a briefly empty value, the rows below don't jump (an HDR row coming and
  going is expected), and the line always matches the selected clip.
- **M4.** An offline video has no Format row and no error. Arrowing between two
  offline videos shows no flash of a Format row. Connect the drive, select it
  again: the row appears.
- **M5.** Arrow through videos on a slow network drive: the app stays
  responsive.
- **M6.** Real files: an iPhone HDR clip says Dolby Vision; a camera's HLG and
  HDR10 files say HLG and HDR10; an iPhone slow-motion clip shows its stored
  rate; a file with a real AC-3 track says AC-3.
- **M7.** The grid mark in light appearance, on a selected cell, on a rejected
  video (picture dims, mark doesn't), over a bright picture, and with
  **View ▸ Hide File Names** on: readable and in the same corner each time.
- **M8.** If a non-Retina display is handy, the mark's text there is sharp
  enough to read.

## Follow-ups

None proposed.

## Not filed

- The translator comment on the `4K` key says "3840 or 4096 pixels wide", but
  the grid's 4K also covers portrait and 8K. Comment only, one language today.
