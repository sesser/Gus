# Camera mattes as masks (Portrait Subject, Skin, Hair, Teeth, Glasses): design

Owner: apple-ui-designer. Date: 2026-12-03; revised 2026-12-07 (see Revisions at the end). Issue: #332 (slug `portrait-depth-mattes`).
Status: Designed. Rulings DQ-2 and DQ-3 recorded in section 13.1 (2026-12-07).

**Inputs.**

- Requirements: the issue body (the PRD, approved 2026-12-03, revised 2026-12-07), cited as R1 to R9 and AC1 to AC9.
  This document answers its designer open question: how the camera-matte choices sit beside
  Subject, People and Background in New Mask (and Add to Mask).
- Earlier records followed: [`../ai-masks/design.md`](../ai-masks/design.md) (cited as AI §n and
  AI A1 to A10, DR-1 to DR-5; the wand pull-down, the component row's state caption, A5 "a
  component with no usable result is skipped", the overlay flash, the menu rules),
  `docs/UI_REDESIGN.md` (UIR §6 menus, §10 accessibility), [`../ui-redesign/design.md`](../ui-redesign/design.md)
  (N8 limits, N10 component controls stay in the inspector), `docs/SCOPE.md` (the AI masks entry).
- Code read on `feature/portrait-depth-mattes` (same code as `develop`): `Views/MasksSection.swift`
  (`ShapeButtons`, `DetectionButton`, `ComponentRow`, `DetectionCaption`), `Model/MaskDetectionEditing.swift`
  (`MaskDetectionText`, `canDetectMask`, `canDetectComponent`, `canUpdateDetection`),
  `Views/LibraryCommands.swift` (the Adjust menu's New Mask submenu), `Views/AdjustView.swift` (the
  Adjust tab's states, including "Original Offline"), `Views/AdjustControls.swift`
  (`AppKitMenuButton.Entry` already has `.header` and `.separator`), `Edits/Masks/LocalAdjustments.swift`
  (`MaskShape`, `MaskDetectionKind`), `Loupe/MaskOverlayView.swift`.
- HIG pages read on 2026-12-03 (markdown versions): Menus, Pull-down buttons. Where the HIG is silent I
  say "judgment".

**Clean-room note.** The words are common nouns for what a photo contains (Skin, Hair, Teeth, Glasses)
plus "Portrait Subject", the name of the camera's own Portrait feature; the groups follow the types
Apple's frameworks give the camera's data, not another photo application's mask list. The layout (one more
group in this app's own wand pull-down; the AI masks' component row) extends what is already here.

## Summary of rulings

| # | Ruling |
|---|---|
| C1 | **One control, not two.** The camera's choices go into the **existing wand pull-down** (both rows) and **Adjust ▸ New Mask ▸**, as a second group under the section header **From the Camera**, after a separator. No new button, no new row, no submenu (section 2) |
| C2 | **The group is absent, not dimmed, when the photo has no camera data**, and a kind the photo lacks is absent from the group. A photo with none shows no change anywhere, not even a tooltip (R3). This departs from the HIG's "show people when a menu item is unavailable" on purpose (section 3) |
| C3 | Five kinds, fixed order: **Portrait Subject, Skin, Hair, Teeth, Glasses**. "Portrait Subject", not "Subject", so it can't be mistaken for the Vision Subject (section 1) |
| C4 | Adding is **immediate**: no Detecting line, no Cancel. The component goes into the stack at once as one undo step and one History entry. A new mask starts with +0.3 EV, the same for all five kinds, so it shows an effect (section 4) |
| C5 | The component row is the AI row without Update: icon, title, operation, Invert, Remove, and a **state caption** in the sliders' slot: Found says **"From the camera."**; Empty, Not in the photo and Can't be read say that the mask selects nothing. **Empty means the matte's highest level is 31 of 255 or less** (section 5, DQ-2) |
| C6 | A component with no usable result is **skipped**, exactly as AI A5: it contributes nothing whatever its operation or Invert (section 6) |
| C7 | **There is no Update, no stored result and no refresh** for camera components, so none of the Update Detection items, buttons or Activity rows apply to them (section 7) |
| C8 | **Offline master:** the Adjust tab is already "Original Offline" and the editor is off, so no new offline state is drawn in the inspector. A master that goes away while the photo is open reads as Can't be read (section 6) |
| C9 | No shortcuts, no bare keys, no toolbar item, no new menu (section 8). Add to Mask stays inspector-only as for every component (N10) |
| C10 | Accessibility: titles and the header read as written; captions are static text; the add is announced; no color-only state (section 9) |

## 1. Terms

| Term | Meaning | Why this word |
|---|---|---|
| **From the Camera** | The group header: choices the camera recorded in the file when the photo was taken, as opposed to the first group, which the Mac finds by looking at the picture | Says where the data comes from, which is the one fact that separates the two groups and the reason these never need Update. "Camera data" is plain; "matte" is jargon and appears nowhere in the interface |
| **Portrait Subject** | The person or subject the camera separated from the background for Portrait mode | The PRD's term and the Portrait feature's name. The prefix is what keeps it apart from **Subject** (Vision) in the same menu, the mask list, Undo and History |
| **Skin, Hair, Teeth, Glasses** | The parts the camera marked | Plain nouns, one word each, the same as the camera's categories. No "Select" verb: the existing AI items ("Subject", "People") have none either (AI §1) |

Kind title, default mask name and undo wording all use the kind's title, like the AI masks ("Skin", not
"Mask 3"). In sentences: "the camera's skin data", lowercase.

## 2. Where the choices live

**What the PRD asked.** How the camera choices sit beside Subject, People and Background in New Mask.

**What constrains it.**

- The inspector's narrowest content width is 256 pt; the New Mask row is already about 227 pt with the
  wand pull-down (AI §2). A second pull-down (about 34 pt) would make about 261 pt. It does not fit,
  and a second row would split "make a mask" across two rows.
- R3: a photo without camera data shows no change anywhere. A control that is only there on some photos
  must add nothing to the others.
- The camera choices are not detections: the file already holds them, and nothing is found or recomputed.
  But to the person they are the same job as the wand's: "make a mask from something in the photo".

**Options considered.**

| Option | Verdict | Why |
|---|---|---|
| A. Second group inside the existing wand pull-down, under a header | **Chosen** | No new control, no width, no change on photos without data, one place to look for "masks from the photo". HIG Pull-down buttons: a pull-down for "an Add button [that] could present a menu that lets people specify the item they want to add". Grouping with a separator and a header is the HIG's Menus advice ("grouping logically related items") |
| B. A second pull-down (camera or person symbol), shown only on photos with data | Rejected | Does not fit at 256 pt; a control that appears per photo moves the row's right edge as you arrow through photos |
| C. A submenu "From the Camera ▸" in the pull-down | Rejected | Two clicks, and the five items are hidden behind a chevron. HIG Menus: "Use submenus sparingly… they hide the items they contain." Nothing is gained: the flat list is at most nine rows |
| D. Fold the choices into the AI kinds (a "Source" choice on Subject) | Rejected | Different data with different behavior (no Update, no count); one row type that changes meaning is the harder thing to read |
| E. A separate "Camera" heading in the inspector | Rejected | New chrome for a conditional feature; masks are one heading (Masks) with one list |

**Resulting menu** (the pull-down on both rows, and Adjust ▸ New Mask ▸ in the menu bar). On a photo with
all five, with the header over the second group only:

```
Linear Gradient              ← menu bar only; the five shape buttons are icons in the inspector
Radial Gradient
Brush
Luminance Range
Color Range
────────────
Subject
People
Background
────────────
From the Camera              ← section header, not an item
Portrait Subject
Skin
Hair
Teeth
Glasses
```

The pull-down shows only the last two groups (the shapes are the five buttons beside it). Why a header
over the second group only: the first group's header would be a change on every photo (R3). The header
is the cheapest way to say which "Subject" is which, and it appears only when there is something to
disambiguate.

**The control itself** is unchanged: same `AppKitMenuButton`, same symbol, same width. The engineer adds
`.separator` and `.header` entries, which `AppKitMenuButton.Entry` already has. No icons on the menu items,
as in the first group (HIG Menus: "provide icons for all menu items in a group, or none of them").

**The type.** Camera kinds are a separate type (working name `CameraMatteKind`: `portrait`, `skin`,
`hair`, `teeth`, `glasses`, with `title`, `symbol`), not new cases of `MaskDetectionKind`, for the
reason AI §2 gave about shape kinds: `MaskDetectionKind` drives Update, the stored `raster`, the Vision
request and the captions. A camera kind must never reach that code, and a separate type makes that a
compile-time fact. `ComponentRow` handles both types.

## 3. Absent, not dimmed

The group (and any kind the photo lacks) is **left out of the menu**, with no dimmed copy.

- **R3 is a Must** ("a photo with none shows no change anywhere"). Five dimmed items on every JPEG, raw
  and edited export would be a change on nearly every photo.
- It is a property of the file, not a state the person can reach. Dimming serves a command that becomes
  available when something changes (a selection, a mode). Nothing the person does here makes a camera
  matte appear in a photo that has none. A permanent dead row teaches nothing.
- **This departs from the HIG.** Menus: "Show people when a menu item is unavailable. An unavailable menu
  item often appears dimmed." I judge that the guideline is about commands whose availability changes
  within a session, and that the PRD's R3 outweighs it here. Cost: a person who has never seen the group
  has no menu hint that it exists on iPhone Portrait photos. The user guide says so (section 11). If the
  owner prefers dimmed items, the change is local to the menu code; see Design question DQ-1 (resolved:
  hidden).
- **A photo with some kinds** (say no Teeth, no Glasses) lists only those it has, in the fixed order.
  A kind that is present but has no pixels set (no teeth showing) **is still listed**: it is in the file
  (R2), and the component says it selects nothing (section 5), as an AI mask that finds nothing does.
- **Until known.** The photo's list is read once, off the main thread, when the photo opens in the loupe
  (a header read, not a decode of every matte; see section 5 for the Empty state's one extra read). Until
  it lands the group is absent. It then appears without announcement, as the rest of the inspector does.
  A person who opens the pull-down in that instant sees the three AI items; the next open has the group.
- **A read that fails with no camera component in the photo is silent**: the group is simply absent. No
  Activity entry, no caption: nothing depends on it (and an error there is a change on photos R3 says
  must not change).
- **In the grid** the Masks heading is loupe-only and the New Mask menu is dimmed as a whole (existing
  `canAddMask`), so the camera group is not listed there (it belongs to the loupe's photo).

## 4. Adding a camera component

- **Immediate.** The file's list is already known when the item is offered, so adding needs no
  detection: the component goes into the stack as one undo step ("Add Skin Mask" for a new mask, "Add Skin
  to Mask" for a component) and one History entry. **No Detecting line, spinner, Cancel or announcement of
  progress.** Nothing slow happens at the click: the matte is read for rendering, like a gain map is.
- **Selection.** A new mask is selected on adding, as shape masks are; there is no wait, so the AI rule
  about a selection that moved on cannot arise.
- **Starting values.** A mask with all default values does not render (`LocalAdjustments.renderedMasks`),
  so the person would see nothing happen. As with the AI masks (AI §5), a new mask made from a camera kind
  starts with a visible effect: **+0.3 EV**, the same for Portrait Subject, Skin, Hair, Teeth and Glasses.
  One value for all five avoids tuning taste per kind; the person sets what they want. Judgment. A component added to a mask never changes its values.
- **Limits.** The 32-mask and 16-component limits apply as to every kind; the pull-down is dimmed as a
  whole with the existing tooltips (AI §2).
- **The overlay flash** (AI §9, A8) is reused: when a **Found** camera component is added to the selected
  mask with the overlay off, the overlay turns on for 1.5 s, so the person sees the edge. It ends early
  under the same conditions. Empty and problem states never flash (AI DR-3). It is the first thing to cut
  if it costs anything.

## 5. The component row

Same `ComponentRow` as every component: icon, title, operation pop-up, Invert, Remove from Mask. The slot
below, where shape sliders sit, holds the **state caption** (11 pt secondary, wraps, at the title's inset,
triangle where the state is a problem). No Update button; there is no feather or refine control
(non-goal: "beyond the AI masks' existing controls", and the AI masks have none).

```
[▣] Skin                     [Add ▾] [◐] [⊖]
    From the camera.
```
```
[▣] Teeth                    [Add ▾] [◐] [⊖]
    The camera found no teeth in this photo. It selects nothing.
```

Row icons (judgment; the engineer confirms each exists at the app's deployment target in the SF
Symbols app and otherwise picks the nearest, saying so in `status.md`): Portrait Subject
`person.crop.rectangle`, Skin `face.smiling`, Hair `comb`, Teeth `mouth`, Glasses `eyeglasses`.

### States and captions

| State | Caption (exact) | Triangle | When |
|---|---|---|---|
| **Found** | "From the camera." | no | The photo has the kind and its highest level is **32 or more** (of 255) |
| **Empty** | per kind, below | no | The photo has the kind and its highest level is **31 or less** (of 255): none of it is set in any way that selects something (DQ-2) |
| **Not in the photo** | "This photo no longer has the camera data this mask uses. It selects nothing." | yes | The component names a kind the photo's file does not carry now (the file was replaced in place, or the data stripped) |
| **Can't be read** | "The camera data in this photo could not be read. It selects nothing. Open the photo again to try once more." | yes | The file has it (or had it) but reading failed: damaged data, the volume went away after the photo opened |
| **Loading** | none (no caption, as AI's loading) | no | While the list for this photo is read |

Empty captions (one key each; a format with a lowercase noun would not translate):

- Portrait Subject: "The camera found no subject in this photo. It selects nothing."
- Skin: "The camera found no skin in this photo. It selects nothing."
- Hair: "The camera found no hair in this photo. It selects nothing."
- Teeth: "The camera found no teeth in this photo. It selects nothing."
- Glasses: "The camera found no glasses in this photo. It selects nothing."

Why these:

- **Found says where it came from, not how many.** Unlike the AI masks there is no count. The caption is
  one short line that says why this row behaves differently from "Subject" (it does not change when
  the Mac does, and Update does not apply).
- **Empty is not an error** (PRD edge): no triangle, no Activity entry, plain words (AI A4 and A10).
- **"It selects nothing"** answers "why did my slider do nothing", as for the AI masks, and avoids "this
  mask", which may hold other working components.
- **There is no remedy button.** There is nothing to recompute. The remedy is the Remove button already on
  the row, or an adjustment elsewhere; the caption does not instruct, to keep it a statement.
- Problems carry a triangle and a sentence, never color alone (HIG Color).
- Emptiness needs the matte's pixels (a small single-channel image). The engineer reads it with the
  photo's list, off the main thread. If this costs noticeably, drop the Empty state and its five captions
  (an empty matte then reads as Found) and return a Design question; the rest of the design stands.
- The stored data is the kind only (R5); every state above is derived from the file when the photo
  opens, never saved.

## 6. Absent, empty, unavailable: what renders and what is shown

- **Skipped, not literal (AI A5, inherited, not reopened).** An Empty, Not in the photo, Can't be read or
  Loading component **contributes nothing whatever its operation and Invert**: the mask renders as without
  it. Subtract of nothing leaves the mask whole; Intersect with nothing does not zero the mask; Invert on
  an idle component changes nothing until it has a result. Consequence a person may meet: Skin with Invert
  on a photo with no skin selects nothing, not everything. The caption says why.
- **Master offline (R5).** The Adjust tab already shows "Original Offline" ("Connect its volume to adjust
  this photo.") and the editor is off, so the inspector shows no mask rows at all and the edit stack is not
  rewritten. The photo keeps showing its cached preview. I read the PRD's "shows as unavailable" as
  satisfied by that existing state; nothing is added for it. A mask built on a camera kind is not special
  here.
- **A volume that goes away while the photo is open** (the editor is ready, the read then fails) reads
  as Can't be read, with an Activity warning (section 7). The stack is never written because of it.
- **Edits are never lost** (R5): none of these states changes the stored component.
- **The same photo elsewhere.** A virtual copy shares the master, so its camera masks work. A duplicate
  of the mask in the same photo works. Paste Adjustments and presets leave masks out, as for all masks
  (the Masks heading's note stays true and unchanged).
- **RAW+JPEG (R9).** A camera mask belongs to the JPEG. The RAW carries no camera data, so its pull-down
  has no group and it shows no such mask. No UI is needed.

## 7. What does not apply

Everything about a stored detection result is out for camera components:

- **No Update.** Adjust ▸ Update Detection and the ⋯ and context menus' "Update Detection" act on
  **AI detection components only**. A mask that holds only camera components has no Update Detection item
  in its ⋯ and context menus (the item shows "only when the mask has a detection component", AI §7); a
  mask with both updates only the AI ones. `canUpdateDetection` must not count a camera component.
- **No pending state** (section 4), so none of "Wait for the current detection to finish." applies to
  camera items **on their own**. The pull-down, however, is one control and dims as a whole while an AI
  detection is pending (AI DR-2). Camera items in it dim with the rest, and the menu bar's camera items
  follow the AI items' enablement, so one rule governs everything in the group (judgment: a wait of
  half a second is cheaper than two rules). The tooltips are the existing ones.
- **No Activity entry** for Empty or Not in the photo (they would repeat on every visit, as AI's Missing).
  **Can't be read** posts one warning per visit to the photo, only when a camera component uses it:
  "Couldn't read the camera data in IMG_1234.HEIC." on the first line and the reason on a second line, as
  AI A10. The row's title and the three reasons are fixed in section 13.1 (DQ-3).
- **No new count, digest or `maskRaster` row** (R5; AC5): the stack holds the kind.

## 8. Cropping, comparing, review, keyboard, other tools

All as for the AI masks (AI §10): adding is dimmed while cropping; the Adjust tab is replaced while
comparing; review mode follows `canEditLoupePhoto`; the grid has no camera items. A camera mask follows
crop and straighten (R4) and needs no UI for it.

**Menu bar.**

| Command | Menu | Shortcut | Enabled |
|---|---|---|---|
| **Portrait Subject … Glasses** under the header **From the Camera** | **Adjust ▸ New Mask ▸**, after the AI items, only for the kinds the loupe's photo has | none | As the AI items (AI §11) |
| Add to Mask with a camera kind | Inspector only: the pull-down in the Add to Mask row | none | A mask selected, under 16 components, as the AI items |

- **Every command except adding a component to an existing mask is in the menu bar**, as the shipped rule
  (N10).
- **No shortcuts.** Used a few times per photo, and the single letters are scarce (AI §11). Judgment.
- The menu bar reads the photo's kinds through `LibraryMenuContext` published with `focusedSceneValue`, as
  everything else (never a model passed into `Commands`, which SwiftUI does not refresh): add the loupe
  photo's available kinds (empty in the grid and for photos without data).
- **Header in the menu bar.** Use a SwiftUI `Section` with a header inside the New Mask `Menu`. The
  engineer checks that the header renders on the build's current macOS. If it does not, use a submenu
  "From the Camera ▸" **in the menu bar only**, not a dimmed dead item (VoiceOver reads a dead item as a
  button) and not extra words on the items. The pull-down keeps the header (`NSMenuItem.sectionHeader`
  via `.header`).
- Titles are Title Case with no ellipsis, as their neighbours (each acts at once). Header: "From the
  Camera".

## 9. Accessibility

- **Controls** are the existing AppKit wrappers. The pull-down's VoiceOver label stays "Detect"; the
  header "From the Camera" is read as a heading item that cannot be chosen, which tells VoiceOver users
  what follows. Items read their titles.
- **Tooltips on photos with camera data** (only there; photos without it keep today's two strings
  exactly, R3): New Mask row "New mask from the photo or from the camera's data", Add to Mask row "Add to
  this mask from the photo or from the camera's data". Dimmed reasons are the existing ones.
- **Row.** Title first, then the caption as static text, then the controls; the operation pop-up and
  Invert keep their labels and Invert its On / Off value. The triangle is hidden from VoiceOver
  (the sentence says it).
- **Announcement** at medium priority on adding: "Skin mask added." for Found; for Empty,
  "Teeth mask added. The camera found no teeth in this photo. It selects nothing." (one format with the
  kind's title: "%@ mask added."). Focus is not moved. Can't be read is announced by its Activity entry as
  AI A10, without a second announcement.
- **Color.** Nothing depends on it.
- **Motion.** None added; the flash is a static state.
- **Keyboard.** Tab reaches the pull-down and row controls in reading order; Space and Return press them;
  the pull-down opens with Space or ↓. No bare key is added.
- No VoiceOver check is asked of the owner (project rule); AC checks use the debug script's text.

## 10. Localization keys

All in `Localizable.xcstrings`, added by hand (`LocalizationTests` fails on a literal without an entry).
No brand value in any string.

| Key (English) | Use |
|---|---|
| "From the Camera" | Section header, pull-down and menu bar (comment: group of choices the camera recorded) |
| "Portrait Subject", "Skin", "Hair", "Teeth", "Glasses" | Items, row titles, default mask names. Comment: "Camera data kind". "Skin" etc. get their own keys with this comment, not shared with any future key of the same word |
| "New mask from the photo or from the camera's data" / "Add to this mask from the photo or from the camera's data" | Tooltips on photos with camera data |
| "From the camera." | Found caption |
| Five Empty captions (section 5) | Empty |
| "This photo no longer has the camera data this mask uses. It selects nothing." | Not in the photo |
| "The camera data in this photo could not be read. It selects nothing. Open the photo again to try once more." | Can't be read |
| "Add Portrait Subject Mask", "Add Skin Mask", … and "Add Portrait Subject to Mask", "Add Skin to Mask", … (five each) | Undo action names and History labels |
| "%@ mask added." | VoiceOver, with the kind's title |
| "Couldn't read the camera data in %@." | Activity warning, file name via `%@` |
| "Camera Data “%@”" | Activity row title, the kind's title via `%@` (DQ-3; `ActivityTitle`) |
| "The original could not be opened." / "The camera data is in a format this version can't read." / "The camera data is damaged." | Activity warning's second line (DQ-3) |

## 11. Command line names and the user guide

**`photocli mask add` and `mask list` (R8).** The shipped command takes `--shape`
(`linear|radial|brush|luminanceRange|colorRange|subject|people|background`), not `--kind`
(RI-1, resolved 2026-12-03: `--shape` it is). The camera kinds are accepted by `--shape <camera kind>`.
**Recommended identifiers** (judgment; storage is the engineer's decision, but these names are also what a
person types): prefix every one so none can collide with a future Vision kind (Subject today, and whatever #220 adds):
`cameraPortrait`, `cameraSkin`, `cameraHair`, `cameraTeeth`, `cameraGlasses`. The error when
the photo lacks the kind says so: "This photo has no camera data for skin." (and the kinds it has).

**User guide (`docs/USER_GUIDE.md`).** The engineer adds one paragraph after "Masks from the photo",
keeping the terms exact (proposed wording):

> **Masks from the camera.** Some photos carry data the camera itself recorded: iPhone Portrait photos
> mark the person or subject, skin, hair, teeth and glasses (photographers call these
> mattes). When the photo in the loupe has any, the wand button's menu (and **Adjust ▸ New Mask**) adds a
> **From the Camera** group with the ones it has: **Portrait Subject, Skin, Hair, Teeth, Glasses**.
> Other photos, raws and exports show no such group. These work like Subject and the other masks from the
> photo: they combine, invert and follow the crop. They are read from the original when the photo
> shows, nothing is detected, so there is nothing to Update, and the row says **From the camera.** If
> the camera marked nothing the row says so and selects nothing; if the photo no longer has the data,
> or the original can't be read, the row says that. They are a little soft at the edges at the camera's
> resolution, so the photo's own edges guide them (the same refinement as the other masks). Like all
> masks they are left out of Copy and Paste Adjustments and of presets.

Terms checked against the UI at review: **From the Camera, Portrait Subject, Skin, Hair, Teeth, Glasses,
From the camera.**

## 12. Debug-script needs

For the designer's, QA's and the engineer's checks (names are the engineer's; the capabilities are
required). `snapshot` leaves glass panes blank in the current design, so wording and layout are read from
`print`, not images (CLAUDE.md).

1. A synthetic HEIC with each matte (`PhotoFixtures`, in the PRD) and a way to open it in a scratch
   library, with a second that has only some kinds, and a plain JPEG.
2. `adjust mask camera <kind>` (new mask) and `adjust mask cameracomponent <kind> [op]`, in the `changing`
   undo group as CLAUDE.md requires.
3. A launch-only override to force a state for the open photo: `found`, `empty`, `absent` (file has none
   now), `unreadable`, `loading`. Never a setting.
4. `print masks` per component: kind, **state**, and the **caption text exactly as shown**, so section 5
   can be diffed. `print` of the photo's available kinds in order.
5. `menuitems "Skin"` and `menuitems "From the Camera"` work through the menu machinery (the header or the
   fallback submenu, per section 8); `buttons` lists the pull-down's tooltip (photos with and without data).
6. `print inspectorwidth` must report `fits` (the control is unchanged).

## 13. How this maps to the acceptance criteria, and what is left

| AC | Design answer |
|---|---|
| AC2 | Sections 2, 4: Skin is in the pull-down and menu on a photo that has it; adding makes a mask |
| AC3 | Sections 2, 3, 9: the group, header and the tooltips are absent without data; no new strings are shown |
| AC4 | No UI (R4 is rendering) |
| AC5 | Sections 5, 6: the stored component is the kind; offline is the existing pane; the stack is not rewritten |
| AC8 | Section 11 and RI-1 |
| AC9 | Section 6: no UI; the RAW's pull-down has no group |

**Manual checks for review (M-list preview, none involve VoiceOver or other macOS versions).** M1: the
pull-down and Adjust ▸ New Mask on a real iPhone Portrait photo (group, header, order, each kind opens a
mask that edits). M2: the same on a camera JPEG and a raw (no group, same tooltips as before). M3: each
caption's wording and wrapping at 256 pt, forced with the debug override. M4: the overlay flash on a
real portrait (edge: do Skin and Hair look right at full size). M5: Skin, Hair and Portrait Subject
combined with Intersect and Subtract. M6: the volume going away with the photo open.

### Design questions

**DQ-1 (owner): hide or dim. RESOLVED 2026-12-03: hide.** This design hides the From the Camera group
on photos without camera data (section 3), following PRD R3 over the HIG's "show people when a menu item
is unavailable". The owner accepted this ("Accept both"): the group is hidden, not dimmed. The rest stands.

Nothing else is open for the owner. **For the engineer, to verify while building (not blocking):** the five
row symbols (fallbacks allowed), `Section` header in the menu bar (fallback in section 8), the cost of
the emptiness read (fallback in section 5), the 256 pt fit.

### Requirements issues (for the product manager)

- **RI-1, AC8 and R8 say `mask add --kind <matte>`; the shipped parameter is `--shape`. RESOLVED
  2026-12-03.** The owner ruled `photocli mask add` uses the shipped `--shape` (`--shape <camera kind>`,
  with a clear error when the photo lacks that matte), not `--kind`; the product manager is recording it in
  the PRD. The `camera…` identifiers in section 11 stand so none collides with #220.
- **RI-2 (information, no decision needed): the PRD's "shows as unavailable" with the master offline.**
  The Adjust tab already shows "Original Offline" and offers no mask rows, so this design adds no
  offline state of its own (section 6). Say so if a row-level state is required there.

### 13.1 Rulings

(The engineer's Design questions are recorded here as numbered rulings, DQ-2 onward, and cited from
`status.md`.)

**DQ-2: when a camera matte is Empty. RULED 2026-12-07: a fixed peak threshold, option (b), at 31.**

- **The rule.** A matte is **Empty** when no pixel has a level above **31** (of 255), that is, its highest
  level is 31 or less. It is **Found** when its highest level is 32 or more. The constant is
  `CameraMattes.emptyLevel = 31` (today 0): "the highest level that counts as not set". It applies to
  all five kinds, and to 8-bit levels as stored. Nothing else about the state changes.
- **One constant, caption and render together.** `CameraMattes` returns `.empty` and drops the pixels,
  and an Empty component is skipped by the renderer (section 6). So the threshold changes both the
  caption and the render, by design: a faint matte (levels up to 31) is treated as selecting nothing
  everywhere, not drawn faintly under a caption that says "From the camera.". The engineer's note that
  nothing renders differently holds only in the sense that a stack that did not use a camera matte
  renders as before; no `PreviewCacheKey.currentPipelineVersion` bump is needed, since no existing
  stack names a camera kind. The visible difference is at the edges of the operations: Invert, Intersect
  and Subtract of a near-empty matte now leave the mask as it was (section 6), instead of selecting
  almost everything or almost nothing.
- **Why 31/32.** The owner's real iPhone 17 Pro Portrait photos give two groups with a wide gap: faint
  levels with a peak of 3 to 25 where nothing is there (re-measured 2026-12-07; first read as 7 to 17),
  and real mattes from 70 up: the weakest are IMG_0624's teeth at 70 and IMG_0615's glasses at 75, the
  rest at 189 to 255 (not re-measured). Any value from 26 to 69 separates them; 32 (one eighth of full
  scale) is 6 levels above the highest noise seen (25) and less than half the weakest real matte (70).
  It sits on the noise side of the gap on purpose: the worse mistake is calling a real matte Empty (see
  "Why not (c)"), so the margin that matters more is the one above the weakest real matte (38 levels).
  Judgment, from one device's samples.
- **Why not (a).** It reads faint noise as Found, so a row says "From the camera." and does nothing,
  which is the confusion the Empty state exists to remove.
- **Why not (c) (area share).** The two mistakes cost differently. Calling noise Found leaves a
  harmless true caption on a mask that does little. Calling a real but small selection Empty (thin
  glasses rims on a distant face, a handful of strong pixels in a small matte) drops it from the render
  and says "selects nothing" about something that selects something: the worse mistake. A peak rule
  cannot make that mistake for any matte whose strongest pixel is clearly set; an area rule can, and it
  has two constants to tune (the level and the share) where the peak rule has one.
- **Known limit.** One strong stray pixel makes a noise matte Found. The caption is then true ("From the
  camera.") and the mask is harmless. If a device is found with noise peaks of 32 or more, move the
  constant, not the rule.
- **Test (testable as stated).** A matte whose highest level is 31 is Empty and 32 is Found, for each
  kind; levels at 255 elsewhere are irrelevant; the real-file sample test expects the owner's Teeth and
  Glasses that show nothing (peaks 3 to 25) Empty and the weakest real ones (teeth at 70, glasses at 75)
  Found. The empty captions (section 5) and the Empty
  entries of the menus are unchanged: an Empty kind is still listed in the pull-down (section 3).

**DQ-3: the Activity warning for unreadable camera data. RULED 2026-12-07: the three detail sentences
stand with one rewording; the row title is not the bare kind.**

- **Context.** The Activity row has a title and a text of two lines (`ActivityLog.post(_:title:)`). The AI
  masks title the row with the **undo name of the action** the person took ("Add Subject Mask", "Update
  Detection"), since a detection is the result of a command. Rows with no command and no undo name use
  `ActivityTitle`: the command and its object in curly quotes (`Look-Up Table “name”` for a missing
  table, `Export to “folder”`). A camera matte's failure has no command: it is found when the photo
  opens, so it follows the `ActivityTitle` form, not the AI one.
- **Row title.** **`Camera Data “Skin”`**, with the kind's title in the quotes ("Portrait Subject",
  "Skin", "Hair", "Teeth", "Glasses"). Add `ActivityTitle.cameraData(_ kind:)`, one key
  ("Camera Data “%@”", comment: Activity row title: camera data a mask uses that could not be read), and
  use it instead of the bare `kind.title`. The bare noun was rejected: a row titled "Skin" in a list that
  also holds "Add Skin Mask" does not say what happened, and the row's text is under it, so the title
  should name the object and the text the problem. With several components using unreadable kinds, the
  first (in the stack's order) names the row, as built (one warning per visit).
- **First line, unchanged:** "Couldn't read the camera data in IMG_1234.HEIC." (with the period; it
  follows "Couldn't detect a subject in %@.").
- **Second line**, one of three fixed sentences (localized; unlike the AI detail, nothing here is the
  system's text, so nothing is left in English):
  - "The original could not be opened." Confirmed (volume gone, file moved or unreadable). Also the
    default when the cause is unknown.
  - "The camera data is in a format this version can't read." Reworded from "…in a form this app can't
    read": "format" is the plain word, and "this version" is how History says it ("This version can't
    read this photo's edits."), where the product name must not appear (Naming rules).
  - "The camera data is damaged." Confirmed.
- **Warning, not information.** It is a warning because a mask the person made does not do what it says
  and nothing in the row alone tells them; the caption says what to do (open the photo again). One row
  per visit, as built; no VoiceOver announcement beyond the existing medium-priority one from posting,
  and none from the caption (section 9, unchanged).
- **Reading the row.** Title "Camera Data “Skin”", then "Couldn't read the camera data in IMG_1234.HEIC."
  then "The camera data is damaged." Each line stands alone and none repeats another.

## Revisions

- **2026-12-07 (later): DQ-2 figures corrected; the ruling stands.** The engineer re-measured the owner's
  ten Portrait samples from the bytes (`status.md`, DQ-2): where nothing is visible Teeth and Glasses peak
  at 3 to 25 (not 7 to 17), and the weakest real mattes are 70 (IMG_0624 teeth) and 75 (IMG_0615
  glasses). The threshold 31 still separates them (26 to 69 would), but the margin above the highest
  noise is 6 levels, not "about twice". Section 13.1's "Why 31/32" and "Test" bullets now give the
  measured figures. Rule, constant, captions and render behavior unchanged.

- **2026-12-07: rulings DQ-2 and DQ-3 (engineer's Design questions).** DQ-2: Empty is now "highest
  level 31 or less" (`CameraMattes.emptyLevel = 31`), not "no pixel above 0"; changed in the summary
  (C5), the state table (section 5) and section 13.1. DQ-3: the Activity row's title is `Camera Data
  “<kind>”` and the detail sentences are fixed, one reworded; changed in section 7, the localization
  table (section 10) and section 13.1. No requirement changes; no other decision changed.

- **2026-12-07: Sky dropped.** The owner ruled that Sky is not one of the camera mattes (PRD revision of
  the same date): iPhone files carry no sky matte (10 Portrait-mode iPhone 17 Pro samples with open sky
  had none), and AVFoundation's capture matte types are only Skin, Hair, Teeth and Glasses. Sky selection
  belongs to #220. Changed in this design: the title; C3 (five kinds, not six); C4 and section 4 (the
  starting value is +0.3 EV for all five, the Sky −0.5 EV default is gone); the clean-room note; section 1
  (terms table, and the note about a possible collision with #220's Sky, removed); section 2 (menu listing,
  counts, the `CameraMatteKind` cases); section 3 (counts and example); section 5 (Sky's symbol and its
  Empty caption, counts); section 8 (menu bar row); section 10 (String Catalog rows and counts); section 11
  (the `cameraSky` identifier, the user-guide paragraph and the terms list); the engineer's verify list in
  section 13. The `camera…` identifier prefix stays: it still keeps these names apart from the Vision
  kinds (Subject today, #220's later). No other decision changed.
