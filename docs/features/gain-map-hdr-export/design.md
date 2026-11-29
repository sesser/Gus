# Export gain-map photos in HDR: design

Owner: apple-ui-designer. Date: 2026-11-28.
Issue: #286 · Slug: `gain-map-hdr-export` · PRD: the issue body (approved
2026-11-28). Builds on #282 (`docs/features/gain-map-hdr-editing/design.md`,
"#282") and #28 (`docs/features/publishing-engine/design.md`, "#28"). Writing
facts are from spike #311. Status: complete. Requirements issues are in §14;
the design follows the recommended answer of each.

HIG: Toggles was read for this design (2026-11-28); the one Alerts point is
taken from #282 §10 and was not re-read. Everything else here is the app's own
convention or design judgment, not Apple policy.

**Custom chrome.** None: one system check box, caption text and the sheet's
existing information lines.

## 1. Rulings in one place

| # | Ruling | Section |
|---|---|---|
| X1 | One check box, **Include HDR**, last in the Export form's **File Type** section | §3 |
| X2 | When the format or color space rules HDR out, the box is dimmed, keeps its stored state, and a caption under it says what to choose | §4 |
| X3 | The HDR and SDR counts sit in the sheet's fixed header, in the slot of #282's notice, and follow the settings live | §5 |
| X4 | Before macOS 26 there is no check box and the setting counts as off. No new wording | §6 |
| X5 | Presets and remembered settings carry the setting like any other | §7 |
| X6 | The publish sheet never shows the check box; one line says so when its settings have the setting on | §8 |
| X7 | A failed HDR photo is one line of the export's warning row, followed once by what to do | §9 |
| X8 | #282's check box help tag changes: it can no longer say exports are SDR | §10 |

## 2. Model

Two controls answer two questions and are named differently.

| | #282's **HDR** check box | **Include HDR** |
|---|---|---|
| Where | Adjust tab header | Export sheet, File Type |
| Belongs to | one photo, saved with its edits | the export settings and their presets |
| Question | Is this photo edited and shown in HDR? | May this export write HDR? |

A photo is written in HDR only when both are on, the format is JPEG, the color
space is sRGB or Display P3, and the Mac runs macOS 26 or later. Below, "the
setting" is **Include HDR**, "available" means format, color space and macOS
allow it, and **n** and **m** are the exported photos with and without HDR on
(§5.2). **View ▸ Hide HDR** and the display change nothing in the sheet (R5),
and the sheet says nothing about them. The header thumbnail and the watermark
preview stay SDR.

No menu item, toolbar item or shortcut is added: this is a setting inside a
sheet, like format and color space, and is reached through **File ▸ Export…**.

## 3. The check box (R1, R7)

In `ExportSettingsSections`, **File Type**, after **Color space** and after the
ProPhoto banding line when that shows:

```
File Type
  Format        [ JPEG | TIFF ]
  Quality       ───────────●──  90%
  Color space   [ Display P3 ▾ ]
  [x] Include HDR
      Photos with HDR on are written with a gain map, so they show in HDR
      where it's supported and in SDR elsewhere.
```

- `Toggle` with `.toggleStyle(.checkbox)`, as **Add a watermark** and **Show in
  Finder when done**. HIG, Toggles (macOS): "To present a single setting that
  can be on or off, prefer a checkbox."
- Title: **Include HDR**. Not "HDR" (that is the per-photo box of §2) and
  nothing with "HDR photos", which in the app also means HLG, PQ and DNG photos,
  whose exports don't change.
- Off by default (R1). Row layout as the **Resolution** row: a leading `VStack`
  of the control and a `Caption`, 4 pt apart.
- It sits under the two controls that can rule it out, so cause and effect read
  top to bottom.
- It stays enabled when no selected photo has HDR on: it is a setting, saved in
  presets, and is set up independently of the selection. The header (§5) says
  what this export will do.
- The shared form takes a required parameter saying whether the host offers HDR:
  Export yes, the publish sheet's **File Settings** page no (§8). Required, so a
  later host has to decide.

## 4. When HDR is unavailable (R7, AC7)

The box is **dimmed**, not hidden, and shows the stored value (checked stays
checked). Its caption is replaced by one of:

| Format | Color space | Caption |
|---|---|---|
| TIFF | sRGB or Display P3 | **To export HDR, choose JPEG.** |
| JPEG | Adobe RGB (1998) or ProPhoto RGB | **To export HDR, choose sRGB or Display P3.** |
| TIFF | Adobe RGB (1998) or ProPhoto RGB | **To export HDR, choose JPEG and sRGB or Display P3.** |

- The wording says what to choose. It never says macOS or the color space
  "can't": the color space limit is a product choice (ruling 7).
- The caption shows whether the setting is on or off, so the reason is there
  before anyone tries to click.
- Hidden would lose the reason and make rows jump. Unchecking the box instead
  would lose the choice; the form already keeps every mode's values (switching
  to TIFF and back keeps the quality).
- `Caption` style, no warning mark. The warning, when one is due, is in the
  header (§5.1).
- Export stays enabled and writes SDR files (RI-3).

## 5. The counts (R10, AC10)

### 5.1 The header line

In `ExportHeader`, under **From ‹source›**, in the slot #282's notice has now,
above any general issue line. It follows the settings as they change.

| Setting | Available | Photos | Symbol | Text |
|---|---|---|---|---|
| Off | either | n = 0 | none | no line (as today) |
| Off | either | n > 0 | `info.circle` | **‹n› photos have HDR on. This export is SDR.** |
| On | yes | n > 0, m > 0 | `info.circle` | **‹n› photos will be written in HDR, ‹m› in SDR.** |
| On | yes | n > 0, m = 0 | `info.circle` | **‹n› photos will be written in HDR.** |
| On | yes | n = 0 | `info.circle` | **‹m› photos will be written in SDR. None has HDR on.** |
| On | no | n > 0 | `exclamationmark.triangle` | **‹n› photos have HDR on. This export is SDR.** then §4's caption for the case, one space between |
| On | no | n = 0 | none | no line |
| Any | macOS before 26 | as the "Off" rows | | |

- Singular forms are in §11. With one photo: "1 photo will be written in SDR. It
  doesn't have HDR on."
- 11 pt secondary, wrapping (`fixedSize(horizontal: false, vertical: true)`).
  The warning case uses `IssueText`; the others the `info.circle` label there
  now.
- The triangle marks "you asked for HDR and won't get it", as in #282 §4. It is
  the symbol and the words that say so, not color.
- No alert, no extra confirmation, no change to the buttons or their defaults.
  HIG, Alerts, as #282 §10 cites it: information belongs in context, not in an
  alert.
- No count in the **Export ‹N› Photos** button or title.
- **Replace**, **Keep Both**, **Skip Them** and the existing-files alert are
  unchanged.

### 5.2 What is counted

- Over the sheet's frozen photos, videos excluded.
- n is `ExportTargets.hdrCount`, as now: a RAW+JPEG pair exports its raw, which
  has no choice, so it counts in m even if its JPEG or HEIC has HDR on.
- m is the number of photos exported minus n.
- The counts are the plan, as the title's number is. A photo that later fails
  (offline, §9) or is skipped as an existing file is reported afterwards
  (RI-4).

## 6. macOS before 26 (R1)

No check box and no caption, as #282 shows no HDR control there. A stored or
preset value of "on" is kept, written back unchanged and ignored: files are SDR.
The header shows the "Off" rows, so a photo with HDR on is still announced
(RI-2). No new string, no manual check; the rule is a plain function in
PhotoCore that a unit test calls with the platform answer passed in.

## 7. Remembering and presets (R12, AC12)

- The setting is remembered between exports with the other settings
  (`export.settings`).
- It is part of `ExportSettings`, so **Save as Preset…** saves it, choosing a
  preset restores it, changing it offers **Update “‹name›”**, and an older
  preset loads with it off. No preset UI changes.
- A preset that has it on with TIFF or an unsupported color space loads as
  saved: dimmed and checked, per §4.
- Choosing a preset doesn't change n or m; the header line follows the new
  settings (§5.1).

## 8. Publish sheet (R14, AC14)

- No check box, on the main page or on **File Settings**. Not a dimmed one:
  publishing has no HDR to offer, so there is nothing to turn on later.
- The header line **‹n› photos have HDR on. Published photos are SDR.** stays as
  it is.
- The **Settings** summary does not mention HDR.
- When the publish sheet's current settings have the setting on, an information
  line shows in **Files**, directly under the **Settings** row and its issue
  line:

  > **Include HDR is on in these settings. It applies to Export only; published
  > files are SDR.**

  The sheet's `InfoLine` style. It shows whatever n, format and color space are,
  and goes when the settings change to ones without it. It is not an issue: it
  dims nothing.
- Choosing a preset keeps its value in the publish settings, unseen, so
  **Update “‹name›”** and **Save as Preset…** from this sheet don't turn it off
  behind the person's back.
- A server never published to starts from Export's current settings (#28 §3.7)
  **with the setting off**. Otherwise the line above would appear for anyone who
  last exported in HDR, about a control this sheet doesn't have, and stay in
  that server's remembered choices. A preset is the one way it arrives here.
- Engineering consequence: the picture digest encodes `ExportSettings` as JSON,
  so the new key must be left out of it (and of the rendering) whatever its
  value, or AC14 fails.

## 9. Failures in Activity (R11, AC11)

The export's row stays one warning row: the finished sentence, up to ten failure
lines, **And ‹N› more.** No alert, no new row type.

| Case | Line |
|---|---|
| The HDR version could not be made, or the gain map could not be attached | **‹name›: the HDR version could not be made, so no file was written.** |
| The original has no gain map that can be used (the file changed, say) | **‹name›: the original has no usable gain map, so no file was written.** |
| Offline, unreadable, missing watermark | today's lines |
| Any other write error (disk full, permissions) | today's **‹name›: ‹system reason›** |

- When at least one failure is one of the first two, listed or not, one line is
  added at the end of the row, once:
  **A photo that failed in HDR can be exported in SDR: turn off Include HDR.**
- "No file was written" is true under every existing-file choice: with
  **Replace**, the file already there is left as it was.
- Success messages are unchanged: **Exported ‹n› photos.** The sheet already
  said how many would be HDR, and a photo that couldn't be is listed as failed.
- **Stop** and its message are unchanged.

## 10. The Adjust tab's help tag

#282's help tag ends "Exports are SDR.", which stops being true. New text, same
two uses (help tag and VoiceOver hint of the **HDR** check box):

> **Show and edit this photo in HDR, using the brightness information in its
> file. To export it in HDR, turn on Include HDR when you export.**

This section and §5 replace #282 §10 and the string in #282 §2.1.

## 11. Strings

All in `Localizable.xcstrings`. Plural variations follow the first number.

| New or changed | `other` | `one` |
|---|---|---|
| New | Include HDR | |
| New | Photos with HDR on are written with a gain map, so they show in HDR where it's supported and in SDR elsewhere. | |
| New | To export HDR, choose JPEG. | |
| New | To export HDR, choose sRGB or Display P3. | |
| New | To export HDR, choose JPEG and sRGB or Display P3. | |
| Replaces "…Exports are SDR." | %lld photos have HDR on. This export is SDR. | %lld photo has HDR on. This export is SDR. |
| New | %lld photos will be written in HDR, %lld in SDR. | %lld photo will be written in HDR, %lld in SDR. |
| New | %lld photos will be written in HDR. | %lld photo will be written in HDR. |
| New | %lld photos will be written in SDR. None has HDR on. | %lld photo will be written in SDR. It doesn't have HDR on. |
| New | %@: the HDR version could not be made, so no file was written. | |
| New | %@: the original has no usable gain map, so no file was written. | |
| New | A photo that failed in HDR can be exported in SDR: turn off Include HDR. | |
| New | Include HDR is on in these settings. It applies to Export only; published files are SDR. | |
| Replaces §10's old text | Show and edit this photo in HDR, using the brightness information in its file. To export it in HDR, turn on Include HDR when you export. | |

`photocli`'s wording is the engineer's. For Adobe RGB and ProPhoto RGB it
follows §4: it says what to choose and doesn't blame macOS (AC7).

## 12. Keyboard and VoiceOver

**Keyboard**

- With Keyboard Navigation on, Tab reaches **Include HDR** after **Color space**
  and before **Size**; Space toggles it. Dimmed, it is skipped as system
  controls are.
- No new shortcut. Return still exports, Esc still cancels, with focus on the
  box as anywhere else in the form.

**VoiceOver**

- The check box: label **Include HDR**, the system's checked and dimmed states,
  and as its hint the caption showing under it (the description or §4's reason).
- The header line is text in reading order after the source line; the symbol is
  not read on its own.
- When the line's words change or it appears while the sheet is up (the box,
  format, color space or a preset changed), announce it at medium priority
  (`AccessibilityText.announce`), as the publish sheet announces its issues. Not
  when the sheet opens.
- The publish line (§8) is plain text in reading order.
- Activity rows are read as they are today.
- No motion and no color-only state, so nothing for Reduce Motion or Increase
  Contrast beyond what the system controls do.

## 13. User guide and debug script

### 13.1 User guide (the engineer's, in the same change)

- **Export**: add **HDR** to the settings list: **Include HDR**; JPEG, sRGB or
  Display P3, macOS 26 or later; only photos with HDR on, the rest as ordinary
  SDR files, a RAW+JPEG pair from its raw and so SDR; the file looks like the
  SDR export where HDR isn't supported; it states the original's headroom;
  watermark at normal brightness; quality sets the base picture only, so file
  size falls less at low quality; the gain map is kept at metadata **None**; a
  photo that can't be written in HDR fails and is listed.
- Replace "Exports are SDR: when photos with HDR on…" with the header's counts.
- **HDR photos with a gain map**: "exports are always SDR" and the sentence
  about the Export sheet change; thumbnails, the film strip, cached previews and
  `photocli render` stay SDR.
- **Publishing**: say **Include HDR** is not used and the sheet says so.
- **photocli**: the setting's key and the HDR count in the output.

### 13.2 Debug script (names are suggestions)

| Command | Prints or does |
|---|---|
| `export set hdr=on\|off` | sets the setting, available or not |
| `export print` | adds: `hdr control absent\|enabled\|dimmed checked <bool> caption '<text>'` and `hdr notice info\|warning\|none '<text>'` (replacing today's notice line) |
| `export hdrfail on\|nogainmap\|off` | HDR photos of later exports fail with §9's first (`on`) or second (`nogainmap`) line |
| `export run` | the summary adds `hdr <files written with a gain map>` |
| `publish preset apply <name>` | the Preset menu on the publish sheet |
| `publish print` | adds `hdrSettingLine '<text or ->'` |
| `publish settings open` | prints `hdr control absent` |

Snapshots: `export window`, `publish scroll bottom`, `export windowshot <png>`.
The printed caption and control state must come from the same functions the views
read. The scratch library needs gain-map files (`HDRTestImages`) with HDR turned
on by `adjust hdr on`.

| Check | How |
|---|---|
| R1, X1 | `export print` on a fresh launch: enabled, unchecked |
| R7, AC7 (sheet) | `export set color=adobe`, `color=prophoto`, `format=tiff`, with the setting on and off: dimmed, each caption; `export run` reports `hdr 0` |
| R10, AC10 | two HDR photos and three others: setting on, "2 photos will be written in HDR, 3 in SDR."; off, "2 photos have HDR on. This export is SDR." Then only HDR photos, and none |
| R11, AC11 | `export hdrfail on`, then `nogainmap`; `export run`; `print messages`; the folder holds the other files only |
| R12, AC12 | `export preset save`, change, `export preset apply`, `export print`; an old preset's JSON in a unit test |
| R14, AC14 (sheet) | apply an HDR preset: `publish print` shows the line; apply another: `-`. A never-published server after an HDR export: `-` |
| §6 | unit test only |
| §10, §11 | the catalog tests |

For the design review's manual checks (a person, this Mac): the row and every
header line in Light and Dark; whether the form's small shift when the header
line appears or wraps is acceptable; Tab and Space with Keyboard Navigation. The
owner's AC15 and AC18 are in the PRD. Nothing asks anyone to check VoiceOver,
macOS 15 or macOS 26 by hand.

## 14. Questions

### 14.1 Requirements issues

None blocks implementation; the design follows each recommendation.

- **RI-1. R10 quotes "Exports are SDR".** Once the app can export HDR the
  sentence is false as written. *Recommended:* "This export is SDR.", same place
  and conditions (§5.1).
- **RI-2. R1 against R11 before macOS 26.** A preset or remembered value can be
  "on" where HDR isn't offered. *Recommended:* treat it as off, write SDR, show
  the "Off" line; `photocli` writes SDR and reports no HDR files. R11 doesn't
  apply there.
- **RI-3. R7 against R11: the setting on with TIFF, Adobe RGB or ProPhoto RGB.**
  R7 says HDR is unavailable; R11 says a photo that should be HDR is never
  silently SDR. *Recommended:* the export runs and writes SDR, the sheet and
  `photocli` say why; R11 covers only exports where HDR is available. The
  alternative, dimming **Export**, would block an ordinary TIFF export over a
  remembered check box.
- **RI-4. R10, "will be written".** Offline originals and skipped files are not
  known to the counts. *Recommended:* the counts are the plan, as the title's
  number is; Activity reports the difference.

### 14.2 Design judgments the owner may overrule

- **DQ-1** (§8): a never-published server starts with the setting off. Default:
  yes.
- **DQ-2** (§4): unavailable shows as dimmed and still checked, not hidden or
  cleared. Default: yes.
- **DQ-3** (§9): Activity's success message gets no HDR count. Default: none.
