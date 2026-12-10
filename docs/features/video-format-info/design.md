# Video format on the Info tab and a size badge in the grid: design

Issue: #381
PRD: the issue's body (approved 2026-12-10). R and AC numbers below are its.
Status: Design complete (2026-12-10)

## 1. What changes

Two additions, both for videos only:

1. The Info tab gains a **Format** row, and an **HDR** row when the video is HDR.
2. A video's cell in the library grid gains a **4K**, **HD** or **SD** mark.

No new commands, menu items, shortcuts, settings, windows or toolbar items:
both are read-only information. Photos look exactly as they did.

## 2. Info tab: placement

The two rows join the existing label-and-value rows (`InfoRow`, 80 pt label
column, 11 pt, selectable value), directly under **Size**:

```
Size       8 MP · 3,840 × 2,160
Format     4K/60p HEVC/AAC
HDR        Dolby Vision
Captured   Dec 3, 2026 at 4:12 PM
File       IMG_0412.MOV
Folder     Users/sam/Movies/
Volume     Macintosh HD
```

- **The Size row stays, unchanged.** It comes from the catalog, so it is the
  only pixel size an offline video has (AC5: its other rows are as before), and
  it gives the exact pixels that "4K" rounds over (3840 or 4096 wide). When
  Format shows dimensions for an unnamed size, the repeat is accepted.
- Without a Size row (size unknown), Format is simply the first row.
- With several videos selected, the rows describe the focused one, as every
  row in this group does.
- Both rows are ordinary `InfoRow`s. No new component, icon or color.

Why rows and not a headline or chip: the group is already where a person reads
facts about the file, it is selectable and VoiceOver reads label then value,
and it needs no custom chrome.

## 3. The Format line

Shape: `resolution/rate video codec/audio codec`. A slash with no spaces joins
each pair; one space separates the picture pair from the codec pair.

### 3.1 Resolution (R6)

| Video's size, either orientation | Shown |
|---|---|
| 3840×2160 or 4096×2160 | `4K` |
| 1920×1080 | `1080` |
| 1280×720 | `720` |
| Anything else | `2560×1440` |

Dimensions are width×height as the video is shown (a portrait clip reads
`1440×1920`), with `×` (U+00D7), no spaces and no thousands separators.

### 3.2 Frame rate (R7, R8)

- The rate followed by `p`: `60p`, `29.97p`, `240p`.
- `23.976`, `29.97`, `59.94` and `119.88` keep their decimals, with the
  locale's decimal separator. Everything else is a whole number. The match for
  the four must be tight enough that a true 24 or 30 is never shown as 23.976
  or 29.97.
- Digits are always 0 to 9 (11.2).
- If the engineer finds interlaced video can be detected in these file types,
  drop the `p` for it (`1080/29.97`), as the PRD proposes.

### 3.3 Codec names (R9)

Names are not translated.

| File's code | Shown |
|---|---|
| `avc1`, `avc3`, `dva1`, `dvav` | `H.264` |
| `hvc1`, `hev1`, `dvh1`, `dvhe` | `HEVC` |
| `apco`, `apcs`, `apcn`, `apch`, `ap4h`, `ap4x` | `ProRes` |
| `aprn`, `aprh` | `ProRes RAW` |
| `av01`, `dav1` | `AV1` |
| `vp09` | `VP9` |
| `jpeg` | `Motion JPEG` |
| `mp4v` | `MPEG-4` |
| any AAC variant (`aac `, `aach`, `aacp`, and the like) | `AAC` |
| `ac-3` | `AC-3` |
| `ec-3` | `E-AC-3` |
| `.mp3` | `MP3` |
| `lpcm` | `PCM` |
| `alac` | `Apple Lossless` |
| any other | the four-character code as the file gives it, trailing spaces trimmed |

The code comes from an outside file: if it is not four printable ASCII
characters, treat the codec as unreadable (R12) rather than showing it.

### 3.4 Audio: none, and more than one (R10, R11)

| Case | Line |
|---|---|
| One audio track | `4K/60p H.264/AC-3` |
| No audio track | `4K/60p H.264, no audio` |
| Two audio tracks | `4K/60p HEVC/AAC, +1 audio track` |
| Three audio tracks | `4K/60p HEVC/AAC, +2 audio tracks` |

Only audio tracks are counted. The codec shown is the first audio track's.

### 3.5 Parts that can't be read (R12)

Leave out the part and the slash or space that went with it. Never show a
placeholder such as "Unknown".

| Missing | Line |
|---|---|
| Audio codec (one track) | `4K/60p H.264` |
| Video codec | `4K/60p AAC` |
| Frame rate | `4K H.264/AAC` |
| Resolution | `60p H.264/AAC` |
| First audio codec, two tracks | `4K/60p H.264, 2 audio tracks` |
| Video codec, no audio track | `4K/60p, no audio` |
| Everything but "no audio track" | `No audio` |
| Everything | no Format row |

"No audio" is only for a file whose tracks were read and include no audio. A
file whose tracks couldn't be read says nothing about audio.

The line wraps onto a second line when the inspector is narrow. It is never
truncated and the text is never shrunk.

## 4. The HDR row (R3)

Label `HDR`, value one of `HLG`, `HDR10`, `Dolby Vision`, by R3's rule (Dolby
Vision wins over a compatible base). SDR video, or a kind that can't be read,
has no row. The value is plain text in the same style as the others: no
colored badge, so the meaning never depends on color.

## 5. Reading, offline and timing (R5, R13, R14)

| State | Format row | HDR row |
|---|---|---|
| Video, original offline | not shown | not shown |
| Video, online, still reading | label with an empty value | not shown |
| Read, something found | the line | shown if HDR |
| Read, nothing found, or the read failed | removed | not shown |
| Photo | not shown | not shown |

- The empty value holds the row's place so Captured, File and the rest don't
  jump while arrowing through videos. No spinner, no "Loading…", no error. An
  HDR row appearing a moment later is accepted.
- Reading the file is a task of its own, off the main thread. The other Info
  rows, keywords and metadata never wait for it.
- Cancel it when the focus moves, and show a result only on the video it was
  read from: another video's line must never appear, even for a frame (AC11).
- A failed read is not remembered: selecting the video again reads again, so
  the rows appear once the drive is back (AC5). Appearing on reconnect without
  reselecting is fine but not required.
- The rows describe the original file. Edits don't change them (R13).

## 6. Grid: the size mark (R15 to R20)

### 6.1 Which label

R16 as written, from the catalog's pixel size, longer side L and shorter side S:
`4K` when L ≥ 3840 or S ≥ 2160; otherwise `HD` when L ≥ 1280 or S ≥ 720;
otherwise `SD`. No mark when either side is unknown or zero (R17), and none on
photos. Keep the rule in PhotoCore so it is unit tested (AC12, AC13).

### 6.2 Look

The same family as the offline and copy marks, with text in place of a glyph:

- 22 × 18 pt (`PhotoCellView.markSize`) for all three labels, so they line up
  down a column of cells. Widen only if a translation doesn't fit.
- `markBacking` (black at 55%), corner radius `markCornerRadius` (4).
- White, system font 10 pt bold, centered. 10 pt is the HIG's macOS minimum;
  white on this backing is about 4.8:1 even over a white picture.
- The same in every appearance and selection state. A rejected video's picture
  dims; the mark doesn't, like the other marks.
- One cached image per label, as `Symbols` and `Badges` do; no per-cell text
  drawing while scrolling.

### 6.3 Position

The **bottom-leading corner of the image area**, inset `markInset` (4 pt),
anchored to the image frame as the offline and copy marks are (not to the
fitted picture).

```
┌──────────────────────────┐
│ [offline]         [copy] │
│                          │
│         picture          │
│                          │
│ [4K]                     │
│ name.mov       ▶ 0:42 ⚙  │   File Info row (≥ 120 pt)
│ ★★★                ● ⚑   │   strip (≥ 96 pt)
└──────────────────────────┘
```

That corner is the only one nothing else uses at any size. It follows the
layout direction like the offline mark, with one exception: in a
right-to-left layout with the strip hidden (cell under 96 pt) it stays at the
bottom left, because the flag sits at the bottom right there in both
directions.

It is not in the File Info row beside the length badge: that row is hidden in
cells under 120 pt and when file names are turned off, and it would take width
from the file name. The goal is to pick out 4K clips by looking at the grid.

### 6.4 Small cells

The mark shows at **every** thumbnail size, down to the smallest (80 pt), and
whether File Info is shown or hidden.

| Cell width | A video's cell shows |
|---|---|
| 120 pt and up, File Info on | size mark, name, length and edited badge, stars, flag, label, offline, copy |
| 96 to 119 pt, or File Info off | size mark, stars, flag, label, offline, copy |
| under 96 pt | size mark, flag, label, offline, copy |

Nothing existing moves, shrinks or hides to make room (R19). The mark does not
overlap any of them at any width (AC15).

### 6.5 Where it is not

Not in the film strip, loupe, comparison view or import window. No tooltip of
its own, and the cell's tooltip is unchanged.

## 7. Accessibility

- **Grid cell (R21, AC16).** The size joins the VoiceOver label after the word
  "video": "DSC00400, video, 4K, 0:42, Trimmed". Left out when there is no
  mark. Grid cells only: the loupe's and film strip's labels and tooltips are
  unchanged.
- **Info tab.** `InfoRow` already reads the label and then the value. No custom
  accessibility labels.
- No color or motion carries meaning. Nothing animates.

## 8. Strings

String Catalog keys (add by hand):

| English | Where | Note |
|---|---|---|
| `Format` | Info tab row label | Key exists (export window); extend its comment |
| `HDR` | Info tab row label | Key exists (loupe badge); extend its comment |
| `4K` | Grid mark, VoiceOver, Format line | New |
| `HD` | Grid mark, VoiceOver | New |
| `SD` | Grid mark, VoiceOver | New |
| `no audio` | Format line, after other parts | New |
| `No audio` | Format line, alone | New |
| `+%lld audio tracks` (one: `+%lld audio track`) | Format line, the tracks after the first | New, plural |
| `%lld audio tracks` (one: `%lld audio track`) | Format line, when the first track's codec can't be read | New, plural; only used for 2 or more |

The suffix is joined to the rest with the comma list already used elsewhere
(`AccessibilityText.list` or an equivalent localized join).

Not translated (use verbatim text): `1080`, `720`, the dimensions, the `p`,
the slashes, the codec names in 3.3, `HLG`, `HDR10`, `Dolby Vision`.

## 9. User guide

In the same change: where the guide describes the Info tab, say that a video
also shows **Format** (resolution, frame rate, video and audio codec) and, for
HDR video, **HDR** with its kind, and that both need the original to be
connected. Where it describes grid cells, say videos are marked **4K**, **HD**
or **SD**, including offline ones.

## 10. Assumptions and judgment calls

The HIG says nothing specific about video format labels or marks on
thumbnails; sections 2 and 6 are judgment, following the app's existing rows
and marks (Consistency). The 10 pt minimum and 4.5:1 contrast are from the
HIG's Accessibility page, checked 2026-12-10.

- Size row unchanged for videos, megapixels included (section 2).
- The mark ignores the File Info setting (section 6.4).
- All ProRes flavors read "ProRes", except ProRes RAW, which is a different
  format.

## 11. Rulings

### 11.1 Dolby Vision on H.264 or AV1 (2026-12-10)

Engineer's question: `dva1`, `dvav` (Dolby Vision on H.264) and `dav1` (on
AV1) were not in 3.3's table, so the Format line showed the raw code.

**Ruling: name them.** `dva1` and `dvav` read `H.264`; `dav1` reads `AV1`
(3.3's table now says so). The Format line names the codec and the HDR row
names the HDR kind, as 3.3 already does for `dvh1` and `dvhe`. R9 asks for the
usual name wherever there is one, and `dvav` tells a person nothing. The HDR
row is unchanged.

### 11.2 Digits in the frame rate (2026-12-10)

Code review's question (Q1): the rate was formatted wholly for the user's
locale, so under `ar_SA` the line read `1080/٦٠p H.264/AAC`, beside a
resolution always written in 0 to 9.

**Ruling: digits 0 to 9, with the locale's decimal separator for those
digits.** `de_DE` reads `29,97p`; `ar_SA` and `fa_IR` read `60p`. The line is
one technical label (`1080`, `2560×1440`, `H.264`, `p`), none of it translated,
and two digit systems inside it read as a fault. This is judgment; the HIG
says nothing about it.

To build it, format the rate with the user's locale with its numbering system
set to Latin (`latn`), which also gives the separator that goes with those
digits, and test `ar_SA`, `fa_IR` and `de_DE`. The audio track counts are part
of translated phrases and stay as the String Catalog formats them.
