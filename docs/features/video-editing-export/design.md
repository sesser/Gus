# Video trimming, audio, looks and export: design

Issue: #100 (the PRD is the issue body). Slices: #368 `video-trim-export`,
#369 `video-looks`, #370 `video-audio`, #371 `video-ffmpeg-export`.

**How to read this by slice.** §1 and §2 apply to all. §3 to §9 are slice 1 and
are complete without the rest. §10 is slice 2, §11 slice 3, §12 slice 4. A
slice adds its controls where §2 says; nothing for a later slice is shown,
dimmed or reserved before that slice builds it. Strings are in §13,
accessibility in §14, what to probe first in §15.

## 1. Decisions in brief

- **No new window, mode, toolbar item or top-level menu.** Video controls live
  in the places photos already use: the loupe, the inspector's Adjust tab, one
  Adjust submenu, and File ▸ Export…. A library with no videos selected looks
  as it does today (owner's photo-first ruling).
- **Trimming is AVKit's own** (`AVPlayerView.beginTrimming`), the QuickTime
  Player experience (HIG, Playing video: use the system player). No custom
  timeline or handles.
- **One Export command.** The sheet adapts to what is selected; a mixed
  selection exports both in one run (§8).
- **Skipped preset parts** are reported in Activity, and in the video's Look
  section (§10.3).
- **HDR** (ruled by the owner, 2026-12-08): a clip with no look plays in HDR as
  today; with a look the loupe shows SDR, as it exports.

## 2. Where everything lives

| What | Pointer | Menu bar | Key | Slice |
|---|---|---|---|---|
| Trim mode | Trim… (inspector, video loupe context menu) | Adjust ▸ Video ▸ Trim… | ⌘T | 1 |
| In / out at the playhead | trim handles | Adjust ▸ Video ▸ Set In Point, Set Out Point | I, O | 1 |
| Whole clip again | Reset (inspector), context menu | Adjust ▸ Video ▸ Reset Trim | | 1 |
| Export | toolbar, context menu | File ▸ Export… | ⇧⌘E | 1 |
| Duplicate | context menu | File ▸ Duplicate | ⌘D | 1 |
| Preset | Presets section | Adjust ▸ Apply Preset | | 2 |
| LUT | Look section | Adjust ▸ Browse Look-Up Tables… | | 2 |
| Remove look | Look section | Adjust ▸ Video ▸ Remove Look | | 2 |
| Compare | Look section | View ▸ Show Original | \ | 2 |
| Audio | Audio section | Adjust ▸ Video ▸ Original Sound, Add Audio File…, Remove Audio File | | 3 |
| Encoder | export sheet | | | 4 |

**Adjust ▸ Video ▸** is a submenu placed after Reset Crop / Rotate (trim is to
time what Crop is to the frame). One line keeps the photo menu uncluttered. As
for Spots, the submenu title stays enabled and items that can't act are dimmed,
not hidden (HIG, The menu bar). ⌘T matches Trim in QuickTime Player and is
unused here. `I` and `O` are bare keys: shown on the items, handled by the
video loupe's event monitor, enabled only while the video loupe has the
keyboard.

**Inspector, Adjust tab, for a video in the loupe.** It replaces "No
Adjustments for Videos" with collapsible sections, in this order once all
slices exist: Presets (2), Look (2), Trim (1), Audio (3). Same `AppKitScrollView`,
`SectionHeader` and `AppKitButton` as the photo's sections.

In the grid, a focused video's Adjust tab says **Open a Video to Edit It** with
Open in Loupe (and, from slice 2, the Presets section below, as for photos).
Offline: "Original Offline", "Connect its volume to edit this video." Stored
edits this build can't read: "Can't Edit This Video" with the existing
unreadable message; editing is off, the loupe plays the whole original, and
export fails for it with that reason rather than dropping the edits.

The toolbar's Crop stays dimmed for videos. No histogram, as today.

---

# Slice 1: trim and export (#368)

## 3. Playing a trimmed video (R13)

- Outside trim mode the player holds **only the trimmed range**: its timeline,
  times and duration are those of the export. QuickTime behaves this way after
  a trim.
- It opens paused on the first frame of the range. Play at the end starts again
  from the in point.
- Review mode plays the same range.
- HDR clips keep playing in HDR (§1).
- The loupe caption adds **Trimmed to 0:04 of 0:10** so a short result is not
  mistaken for a short original.

## 4. Trim mode

**Entering:** ⌘T, the menu item, the inspector's Trim… button or the context
menu. From the grid, Trim… on a focused video opens the loupe and starts
trimming, as Crop does. Dimmed when `canBeginTrimming` is false, the original
is offline, the edits are unreadable (loupe only: in the grid see §17.9), or in
review.

**In it:** playback pauses; the player shows the **whole clip** with the system
handles at the current in and out points, and the system's Trim and Cancel
buttons. This is how a trim is widened (R13).

- **Trim** saves both points as one undo step ("Trim"), then shows the new
  range paused at its first frame. Handles at both ends clear the trim.
  Unchanged handles make no undo step.
- **Cancel** or Escape changes nothing.
- Leaving the video (film strip, closing the loupe, review, quitting) cancels.
  This differs from Crop, which keeps its change: here the system's Trim button
  is the commit.
- If the video's stored trim changes underneath (Undo, Redo), trim mode ends as
  Cancel. History rows are dimmed during trim mode (§17.5). AVKit has no public call to cancel trimming, so
  replace the player view if need be.

**Keyboard in trim mode.** Every key, click, double-click and right-click
belongs to AVKit: the local event monitor passes events through untouched, and
the player view is first responder (the host view takes it back on exit). All
bare-key menu items (rating, flags, labels, Play / Pause, I, O, F, S, ⌫), File
▸ Duplicate, Export…, Publish… and Remove from Library… are dimmed. Without
this the culling keys would reach the menu bar and rate the video mid-trim.
Required: Space plays and pauses, Return is Trim, Escape is Cancel (§15).

## 5. Set In Point, Set Out Point, Reset Trim (R2)

Outside trim mode, in the video loupe:

- **I:** the in point becomes the start of the frame on screen.
- **O:** the out point becomes the end of the frame on screen, so that frame is
  included.
- The playhead stays on the same source frame; if playing, it keeps playing.
- Because only the trimmed range is playable, I and O can only narrow it and can
  never cross. The shortest result is one frame. At the very end of the range, I
  takes the last frame.
- Each press is one undo step ("Set In Point", "Set Out Point"). A press that
  changes nothing makes none. Key repeat is ignored.
- **Reset Trim** restores the whole clip, one undo step, dimmed when there is no
  trim. It acts on the loupe's video only. **Adjust ▸ Reset All Adjustments**
  leaves videos alone (ruled by the owner, 2026-12-08), so resetting a mixed
  selection never wipes trims.

Points are stored on frame boundaries of the source's own sample times (variable
frame rate included), so what is shown is what is exported (AC3).

**Trim section** (inspector): three read-only rows on the 80 pt label column, In,
Out and Duration, as `m:ss.ff` where `ff` is hundredths of a second (`h:mm:ss.ff`
past an hour), monospaced digits. Below, **Trim…** and **Reset**. No typed
times.

**Video loupe context menu** adds Trim… and, when trimmed, Reset Trim, above
Play / Pause. Duplicate and Export… appear there by the existing rules.

## 6. Grid, film strip, History, Duplicate

- The thumbnail is a frame from inside the range (the existing poster rule
  applied to the range).
- The badge shows the trimmed length, **▶ 0:04**, followed by the SF Symbol
  `slider.horizontal.3` when the video has any edit. The same mark serves looks
  and audio. Tooltip and VoiceOver say what is edited ("Trimmed").
- **Duplicate** now includes videos (R12): the copy takes the edits and is named
  and placed as a photo copy is. The "videos skipped" report goes.
- **History** works for videos: entries carry the undo names above, and
  returning to an entry behaves as for photos. "Videos have no edit history."
  goes.
- Copy / Paste Adjustments, Auto Tone, Rotate, Compare, Merge to HDR and Publish
  treat videos as before. Note that `ExportTargets` is shared with Publish:
  Publish must stay photo-only when Export opens to videos.

## 7. Export: who and when

File ▸ Export…, the toolbar's Export (help: "Export the selected photos and
videos") and the context menus are enabled when the targets include a photo
**or a video** and no export runs. Videos with no edits export too (R16). One
export runs at a time, with no queue (ruled by the owner, 2026-12-08), so a long
video export holds the next one until it ends or is stopped.

## 8. Export sheet

The existing sheet; what it shows follows the frozen targets.

| Targets | Title and button | Sections |
|---|---|---|
| Photos only | Export N Photos | exactly as today |
| Videos only | Export N Videos | Destination, File Names, Video, Metadata. No preset row (export presets are photo settings) |
| Both | Export N Items | Preset, Destination, File Names, Photo File Type, Photo Size, Metadata, Photo Watermark, Video |

In a mixed export the three photo-only headings gain "Photo". Destination, File
Names and Metadata apply to both, with one remembered value each; one `{seq}`
runs over the whole selection. The subtitle in a mixed export adds "2 photos, 1
video"; "videos are skipped" goes from Export (Publish keeps its own).

**Video section** (grouped form, pop-up buttons):

| Row | Choices | First-time value |
|---|---|---|
| Format | MOV, MP4 | MOV (ruled by the owner, 2026-12-08: §17.1) |
| Codec | H.264, H.265 (HEVC) | H.264 |
| Size | Original, 4K (2160p), 1080p, 720p | 1080p |
| Quality | High, Medium, Small | High |

Captions: under Codec, "Plays almost everywhere." or "Smaller files. Some older
devices can't play it."; under Size, when it is not Original, "The number is the
shorter side. Videos are never enlarged." The last values are remembered. No
bitrates, no frame rate, no video presets.

**HDR notice** (R23): an information line in the header, in the style of the
photo HDR line and below it when both apply: "This video is HDR. It is exported
in standard dynamic range (SDR)." / "N videos are HDR. They are exported in
standard dynamic range (SDR)." It appears once the files have been read and is
announced then. It is not a warning and never blocks. Include HDR concerns
photos only.

**Metadata** keeps its four choices. In a videos-only or mixed sheet a caption
says "Videos keep what their file type can hold."

## 9. Running, stopping, reporting (R24)

- Activity shows determinate progress that moves **within** a video, not only
  between items, labeled with position ("video 2 of 3" or "item 2 of 5"). Stop
  and ⌘. as today. No partial file remains.
- Names, existing-file alert and the master protection are photo export's. Its
  messages and Activity's results say "videos" when all are videos, "items" when
  mixed, "photos" otherwise: finished, stopped, skipped, failed.
- Failures (offline, unreadable original, unreadable edits, encoder error) are
  listed per file in the same warning row; the batch continues. No alert.
- The quit alert ("Quit While Exporting?", "The rest is not exported.") already
  reads correctly.

`docs/USER_GUIDE.md`: replace "There is no video editing or export", add ⌘T, I
and O to the shortcut table, and update Export, Duplicate and History.

---

# Slice 2: looks (#369)

## 10.1 What a look is

A video has **at most one look**: the color and tone parts of one preset (R8),
or one LUT. Applying either **replaces** the whole look; Remove Look clears it.
With no sliders, merging would build a stack the person can neither see nor
edit. Photos keep merging as today. (Ruled by the owner, 2026-12-08.) A LUT
reaches a selection only through a preset; there is no command to apply a LUT to
a selection (ruled by the owner, 2026-12-08).

## 10.2 Controls

- **Presets section:** the photo's section, applying to the loupe's video or, in
  the grid, the selection. No hover preview on a video and no saving a preset
  from one.
- **Look section:** the look's name ("Preset: Warm Dusk", "LUT: Name") or "No
  Look"; **Choose Look-Up Table…** (the existing browser), **Remove Look**, and
  **Show Original** / **Show Adjustments**. On an HDR clip with a look, a
  caption: "Shown and exported in SDR while it has a look." This explains why
  the picture dims when the look goes on.
- **Look-up table browser** with a video in the loupe: Apply sets the look; the
  bottom-left button reads **Remove Look**; any preview it draws of the current
  item uses the video's thumbnail frame; the hint reads "Open a photo or video
  in the loupe to preview look-up tables on it."
- **Adjust ▸ Apply Preset** is enabled when targets include a photo or a video.
  **Adjust ▸ Video ▸ Remove Look** acts on every targeted video, one undo step.
- A preset on a mixed selection changes photos and videos in **one** undo step
  (R11).

## 10.3 Saying what was skipped (R9)

After applying, name every part of the preset that did not reach video, using
the inspector's own heading and control names (Sharpening, Noise Reduction,
Vignette, Grain, Lens, White Balance (Kelvin), and so on).

- Activity information row: "Videos skipped: Sharpening, Grain." If nothing
  applies: "“Name” has nothing that applies to video." The video is unchanged
  and no undo step is made; photos in the selection still change.
- The same sentence appears as a caption in the Look section of the loupe's
  video until another item is shown or the look changes. Otherwise a click that
  changes nothing looks broken.
- Announced to VoiceOver. Never an alert (the app's rule for batch results).

## 10.4 Seeing it

- The loupe, trim mode, thumbnails and the badge mark show the look. Playback
  may drop frames at 4K but never drops the look; a paused frame is full
  quality.
- **Show Original** (View menu, `\`, the section button) is enabled when the
  video has a look. It keeps the trim and the position, and shows the picture
  without the look in **SDR**, so the look is the only difference. It resets on
  leaving the video. The caption says "Original" while it is on.

---

# Slice 3: audio (#370)

## 11. Audio section

Keep, remove, replace and mix come from two controls, with no mode picker:

1. **Original Sound** checkbox (on by default), with a **Volume** slider and
   percent value under it; the slider is dimmed when off. A clip with no sound
   shows "This video has no sound." instead.
2. **Added Audio:** with none, **Add Audio File…**. With one, its name (middle
   truncation, full name as tooltip), its own **Volume** slider, **Replace…**
   and **Remove**. Caption: "Starts at the in point and stops at the out point."

| Original Sound | Added file | Result |
|---|---|---|
| on | none | keep |
| off | none | remove |
| off | yes | replace |
| on | yes | mix |

A newly added file mixes (original stays on, both 100%), so nothing disappears
unasked. Sliders are 0 to 100%, one undo step per drag. Undo names: "Original
Sound", "Add Audio", "Replace Audio", "Remove Audio", "Original Volume", "Added
Volume".

- **Add** is an open panel as a sheet, limited to audio types. An unreadable
  file gets a sheet alert: "“name” can't be added." plus the reason; nothing
  changes.
- **Menu:** Adjust ▸ Video ▸ Original Sound (checked item), Add Audio File…
  (titled "Replace Audio File…" when there is one), Remove Audio File. Loupe
  video only.
- The player's own volume and mute are for listening only and never change the
  stored levels or the export; the user guide says so.
- In trim mode the original sound plays and the added file does not, since its
  start is what is being moved.
- Export carries the choices with no new sheet controls.

---

# Slice 4: ffmpeg (#371)

## 12. Export with ffmpeg

- **ffmpeg found:** the Video section gains **Encoder** at the top: "Built-in"
  (first-time value) or "ffmpeg". With ffmpeg, Format adds MKV and Codec adds
  AV1, listing only what that ffmpeg can write; Codec follows Format so no
  invalid pair can be chosen. Switching to a choice the other encoder lacks
  falls back to MOV and H.264, the first-time values (§17.1).
- **Not found:** no Encoder row (no dimmed control). A caption under the section:
  "Installing ffmpeg adds MKV files and AV1."
- **Gone since last time:** built-in is selected and a warning line says "ffmpeg
  wasn't found, so the built-in encoder is selected." The remembered ffmpeg
  choice is kept for when it returns.
- **Gone between opening the sheet and Export:** the export does not start; the
  sheet updates and shows that line. Gone mid-run: the remaining videos fail
  with the reason; nothing silently changes format.
- Captions: MKV, "QuickTime Player and ‹app name› can't open MKV files."; AV1,
  "Only newer devices play AV1, and it can be slow to export."
- No path setting and no install button (as ExifTool).
- **About window:** ffmpeg listed with "Adds MKV and AV1 export when it is
  installed; not part of the app."
- `photocli export` (R27) has no UI.

---

## 13. Strings

New strings go in `Localizable.xcstrings` with plurals for every count. "In
Point", "Out Point", "Trim", "Look", "LUT" are the terms used in the app and the
user guide; do not use "cut" or "clip start".

## 14. Accessibility

- AVKit's player and trim controls keep their own accessibility. Do not hide or
  rewrap them.
- Video loupe VoiceOver value adds "Trimmed to N of M seconds" (and later the
  look and audio). Custom actions add Trim, Set In Point, Set Out Point, and
  Reset Trim when trimmed.
- I, O and Reset announce the result ("In point 0:03.00, duration 0:07.00").
  Entering trim mode announces "Trimming".
- Volume sliders are labeled "Original sound volume" and "Added audio volume"
  with percent values. The edited mark is never the only signal: the same
  information is in the tooltip, VoiceOver text and inspector.
- All inspector buttons are reachable with Full Keyboard Access, and every
  command is in the menu bar.

## 15. Probe first (engineer, before building slice 1)

AVKit documents little about trim mode. Check these in a throwaway build; if one
fails, stop and return a **Design question** rather than building custom
handles.

1. Setting the item's `reversePlaybackEndTime` and `forwardPlaybackEndTime`
   before `beginTrimming` puts the handles at the existing trim, over the whole
   clip. Reopening a trim depends on it.
2. With the player view first responder and the monitor passing through, Space,
   Return and Escape behave as §4 says.
3. `canBeginTrimming` is true for the app's item with inline controls, once
   loaded.
4. Removing or replacing the player view mid-trim is safe and leaves nothing
   saved.

Scripted checks need an activated launch for the monitor
(`.claude/rules/ui-checks.md`), so ask the owner before running one; trim keys
are a person check otherwise.

## 16. Owner rulings and open questions

Ruled by the owner, 2026-12-08 (the PRD's Revisions record them too):

- **Ruled.** A clip with no look keeps playing in HDR (§1, §3). §10.4's SDR
  "original" is built on this.
- **Ruled.** One export runs at a time; there is no queue (§7).
- **Ruled.** Reset All Adjustments leaves videos alone (§5).
- **Ruled.** A preset or LUT replaces a video's whole look (§10.1).
- **Ruled.** LUTs reach a selection only through presets (§10.1).
- **Ruled.** Video export starts on MOV the first time; MP4 stays a choice and
  the last choice is remembered (§8, §17.1).

Open: none.

## 17. Rulings

Answers to Design questions are added here, numbered 17.1 onwards. 17.1 to 17.9
are from the design review of slice 1 (#368, 2026-12-08); where they differ from
the sections above, they win.

**17.1 MP4 metadata and the first-time format.** The owner ruled on 2026-12-08
that **video export starts on MOV** the first time, because an MP4 loses
keywords and camera model and some apps date it by the export. MP4 stays one
choice away and the last choice is remembered. The Format pop-up lists **MOV,
then MP4**: the default and the format that keeps everything comes first (HIG,
Menus: list important or frequently used items first), as Codec and Quality
already list their defaults first.

In a videos-only or mixed sheet the Metadata caption of §8 is replaced by "MP4
files keep no keywords or camera model, and some apps may date them by the
export.", shown only while Format is MP4 and Include is All metadata or All
except location. No video caption otherwise.

**17.2 The Trimmed badge** takes the Original badge's slot and width level in the
loupe caption. In slice 2, Original takes the slot while Show Original is on.

**17.3 Adjust ▸ Video ▸** sits after Rotate Right, before Spots.

**17.4 Unreadable video edits.** The grid tooltip and VoiceOver say "Edited". The
History panel says "History is unavailable. This version can't read these
edits." for photos and videos. The empty History panel of a video says "Each
change you make to this video is listed here."

**17.5 History during trim mode.** The rows are dimmed and do nothing, as during
a crop. Undo and Redo still end trim mode as Cancel.

**17.6 Context menu.** The video loupe's context menu leaves out Trim… and Reset
Trim when they can't act (HIG, Context menus: hide, don't dim). The menu bar
dims them.

**17.7 Words for videos.** §9's rule (videos, items, photos) also covers the
existing-file alert and Duplicate's Activity messages ("items" when a video is
among them). The Choose Folder panel says "Choose the folder to export to."

**17.8 Return in trim mode** is AVKit's: its Trim button stays dimmed, and Return
does nothing, until a handle moves. Accepted.

**17.9 Trim… from the grid** stays enabled for a video whose edits can't be read:
it opens the loupe, where the Adjust tab says why, and trim mode does not start.
This is what Crop does from the grid, and it is deliberate: the grid's item does
not record whether a video's stack is readable. "Edited with no trim" is not a
test for it, since from slice 2 a video with only a look is exactly that. Confirmed
at the second review pass (2026-12-08, code review C3): no change.

Slice 2 (looks, #369), design questions before the app layer (2026-12-09):

**17.10 A skipped Auto white balance is named "White Balance (Auto)"** in the
"Videos skipped: …" row and in the Look section's caption, beside §10.3's
"White Balance (Kelvin)". Reason: §10.3 names a skip by the inspector's heading
plus the control that carried it, and the White Balance Mode pop-up's item is
"Auto" (`AdjustView`); the preset-import wording "Auto white balance and auto
tone" is a different thing (a Camera Raw feature, sentence case) and is not reused.

**17.11 Grid tooltip and VoiceOver for a video with a look.** The text says what is
edited, as "Trimmed" does, in parts the grid joins with a comma:

- trim only: **Trimmed** (unchanged);
- look only: **Look applied**;
- both: **Trimmed, look applied** (the look part is lowercase after another part,
  as `PhotoAccessibility.text(_:midSentence:)` lowercases "no rating");
- a stack this version can't read stays **Edited** alone (§17.4), whatever else
  is stored.

Reasons: "Trimmed" is a past participle that names the edit, so the look's part is
too ("Look" is the app's term, §13; "applied" is the verb the app already uses,
"Apply Preset", "Machine learning not applied"); a bare "Look" would not read as
a state in VoiceOver, and "Has a look" breaks the participle pattern and cannot
be joined ("Trimmed, has a look"). Each part is its own catalog string (the
tooltip and the VoiceOver label share them), so audio (#370) adds a part
(its wording is for that slice to rule) instead of multiplying combined strings.

Slice 2 (looks, #369), design review rulings (2026-12-09, `docs/features/video-looks/design-review.md`):

**17.12 Look controls: what the review settled.** (a) Show Original is dimmed while
trim mode is on, and starting trim mode ends it, so trim mode shows the look (§10.4).
Show Original is a way of looking, not an edit: it works in review mode as a photo's
does. Applying a preset or table and Remove Look stay enabled in trim mode. (b) The
Look section's header has a reset (Remove Look), as the Trim section's has. (c) With a
video focused the Presets section lists by name whatever the stored view choice (kept,
not overwritten), the view switch is dimmed with the help "Presets are listed by name
for videos.", and Save… is dimmed with "Videos can't be saved as presets." (d) The
video loupe's context menu leaves out Show Original / Show Adjustments and Remove Look
when they can't act (as §17.6); Apply Preset is in the context menus whenever Adjust ▸
Apply Preset is enabled. The toolbar's Original item, the View item and `\` act on a
video as on a photo. (e) The video loupe's VoiceOver value ends "look applied" or
"showing original", and its custom actions include Show Original / Show Adjustments and
Remove Look when they can act. (f) Undo and History names: a table on a video is
"Look-Up Table" (the photo's name), removal "Remove Look", a preset "Apply Preset
Name".

**17.13 The look-up table browser starts each opening with nothing picked.** Closing
the sheet by any route (Apply, Cancel, Escape) clears the table picked in it, so on the
next opening, for the same or another photo or video, Apply is dimmed until a tile is
chosen. Applies to photos and videos alike; Import and Manage pages do not clear it
(they are pages of the same opening). The collection pop-up and expanded panes are view
state and are kept, as today. Rejected: (a) keeping it, because Apply is the sheet's
default button, so Return on reopening would apply a table chosen for a different item
that is nowhere on screen; (c) starting on the item's own table, because that makes
Return a re-apply of what is already there (for a video, a rewrite that replaces a
preset's look with its table) and the applied tile already carries its own mark
(`checkmark.circle.fill`, "Applied to this photo" / "Applied to this video"). A
default button that acts on a stale choice breaks the HIG rule that the default action
is the one the person expects now, and no other sheet here carries a pending pick over:
Merge and Export reset their per-opening state in `begin()`, and what Export and
Publish remember is a setting (format, folder, preset), which is a different thing from
a target chosen but not yet applied.
