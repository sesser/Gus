# Export gain-map photos in HDR: design review

Reviewer: apple-ui-designer. Date: 2026-11-28. Issue: #286. Branch
`feature/gain-map-hdr-export` at d897f20. Against `design.md`, the PRD's
acceptance criteria and the HIG (Toggles, read again for this review).

## Verdict

**Pass.** The UI is built as designed and there is nothing the engineer has to
fix for it. One optional nit (§3). What is left is what only a person or a QA
run can see (§5).

Evidence: the code (`ExportSettingsForm.swift`, `ExportSheet.swift`,
`PublishSheet.swift`, `HDRText.swift`, `PublishText.swift`,
`ExportModel.swift`, `HDRExport.swift`, `ExportPresets.swift`,
`DebugExportCommands.swift`), the String Catalog, `docs/USER_GUIDE.md`, the
engineer's debug-script runs S1 to S3 and test results as `status.md` reports
them, and two snapshots (box on; box dimmed with ProPhoto RGB). Nothing was
built or run in this review. No snapshot of the publish sheet, of a TIFF case
or of the Activity row was seen.

## 1. Design requirements

"Code" means confirmed by reading it. "Script" and "test" are the engineer's
reported runs.

| Design | Requirement | Result | Evidence |
|---|---|---|---|
| §2 | No menu item, toolbar item or shortcut; nothing in the sheet follows Hide HDR or the display; thumbnail and watermark preview SDR | Pass | Code |
| §3, X1 | System check box **Include HDR**, last in File Type, after Color space and the ProPhoto banding line | Pass | Code, both snapshots |
| §3 | Caption 4 pt under it, leading-aligned `VStack`; full description when available | Pass | Code, snapshot (two lines, not clipped) |
| §3 | Off by default; enabled when no selected photo has HDR on | Pass | Code (availability reads settings only), S1 |
| §3 | The shared form requires the host to say whether it offers HDR | Pass | `offersHDR` has no default; Export true, File Settings false |
| §4, X2 | Dimmed, not hidden; stored value shown; reason replaces the description, caption itself not dimmed; no warning mark | Pass | Code, dimmed snapshot (checked and dimmed), S1 |
| §4 | The three captions, by format and color space | Pass | Code, catalog, S1 |
| §4 | Export stays enabled and writes SDR | Pass | Button's `disabled` unchanged; S2 `hdr 0` |
| §5.1, X3 | Line under **From ‹source›**, above a general issue; follows settings | Pass | Code, snapshots |
| §5.1 | Every row of the table: symbol, words, no line when there is nothing to say | Pass | `HDRExportNotice` and `HDRText.exportNotice` match row by row; test `notice`; S1 |
| §5.1 | 11 pt secondary, wraps; triangle only for "on and ruled out" | Pass | Code, dimmed snapshot |
| §5.1 | No alert, no confirmation, no count in the button or title; existing-files alert unchanged | Pass | Code |
| §5.2 | Videos excluded; a pair counts as its raw, in SDR; the counts are the plan | Pass | `ExportTargets.hdrCount`, `versionIDs.count` |
| §6, X4 | Before macOS 26 no box, setting counts as off, "Off" lines | Pass | Code, unit test only, as designed |
| §7, X5 | Remembered with the settings; saved in presets; Update offered; old presets load off | Pass | Code, test `presets`, S3 |
| §8, X6 | No check box on either publish page | Pass | Code (`offersHDR: false`); see note 1 |
| §8 | The line under Files' Settings row and its issue, information style, only while the setting is on | Pass | Code, S3. Look: M4 |
| §8 | Header line kept; summary silent on HDR; preset keeps its value; never-published server starts off | Pass | Code, test `publishing`, S3 |
| §8 | Setting left out of the picture digest | Pass | Test `publishing`, `publishingStaysSDR` (code review's and QA's ground) |
| §9, X7 | Two failure lines; other reasons as before; advice once, last, listed or not; success and Stop unchanged | Pass | Code, test `activityReport`, S2 |
| §10, X8 | New help tag and VoiceOver hint on the Adjust tab's box; old text gone | Pass | `HDRText.checkboxHelp`, catalog. Seen on hover: M5 |
| §11 | All strings in the catalog, wording and plural forms as given; replaced strings removed | Pass | Catalog. Singular forms not seen at run time: Q1 |
| §12 | Keyboard: Tab order, Space, dimmed skipped, Return and Esc | Needs manual check | M3 |
| §12 | VoiceOver: label and states, caption as hint, header line in order | Pass (code) | Not heard; no VoiceOver check is asked for |
| §12 | Announce at medium priority on appearance or change, not on opening | Pass (code) | `onChange`, no initial call |
| §12 | Publish line plain text; Activity rows read as before; no motion or color-only state | Pass | Code |
| §13.1 | User guide: every listed point | Pass | See §2 |
| §13.2 | Debug-script commands; print and view share functions | Pass | Code; note 1 |

Note 1: `publish settings open` passes `offersHDR: false` itself, so S3's
`hdr control absent` repeats the argument and does not prove what the view
passes. The view does pass false (`PublishSheet.swift`, File Settings page). No
change needed.

## 2. User guide terms

Pass. **Include HDR**, **File Type**, **HDR**, **View ▸ Hide HDR**, **None**,
**Edit Settings…**, **Settings** and **Publish** match the UI. The Export
section covers the conditions, which photos are written in HDR, the pair rule,
the watermark, quality, metadata **None**, the header's counts, failures and
the Apple-only difference. "Exports are SDR" no longer appears as a flat
statement, and Publishing says the setting is not used.

## 3. Fixes for the engineer

None required.

- **N1 (nit, optional).** The doc comment on `ExportTargets.hdrCount`
  (`Sources/PhotoCore/Export/ExportPresets.swift`) still says "the Export sheet
  says exports are SDR". Change it only if another source change is being made;
  on its own it is not worth a second review pass.

## 4. Rulings on what came up

- **DR-1, the caption hidden from VoiceOver: accepted.** The same text is the
  box's hint, so showing it to VoiceOver would read it twice, and the Merge to
  HDR sheet's check boxes already do this. The cost, as judgment: someone who
  turns VoiceOver hints off hears the reason for a dimmed box only from the
  header line, which appears only when the setting is on and photos have HDR
  on. If that is ever reported, unhide the caption and drop the hint.
- **DR-2, the header warning wrapping and moving the form: accepted.** One line
  grows the header little (about 4 pt, worked out from the code's padding and
  thumbnail height); the second line adds 14 pt (measured between the two
  snapshots). The second only happens when a format or color space change takes
  HDR away from photos that asked for it, which is when the person should
  notice. Reserving two lines would leave a gap in every ordinary export, and
  one line would mean cutting what to choose. M2 lets the owner overrule it.
- **DR-3, caption alignment.** `design.md` §3's drawing indents the caption and
  its text says to lay it out as the **Resolution** row. The text governs:
  leading-aligned, as the other captions in this form and in Publish. No change.
- **DR-4, correction to `design.md` §13.2.** It asks for a look in Light and
  Dark. The library window is dark only (`MainView`'s
  `.preferredColorScheme(.dark)`) and the snapshots show its sheets dark, so
  there is no Light state to check. M1 asks for Dark and Increase Contrast.

## 5. Checks

### For QA (debug script)

- Q1. Singular forms at run time: one HDR photo, setting off ("1 photo has HDR
  on. This export is SDR.") and on ("1 photo will be written in HDR."); one
  without HDR, setting on ("1 photo will be written in SDR. It doesn't have HDR
  on."); one with HDR and several without ("1 photo will be written in HDR, ‹m›
  in SDR.").
- Q2. No line: setting on and TIFF with no HDR photo selected, with the box
  dimmed and its caption showing. A RAW+JPEG pair and a video in the selection
  count as §5.2 says.
- Q3. Snapshots for the owner or the designer: TIFF with ProPhoto RGB (the
  longest warning), and the publish sheet with an HDR preset, scrolled to Files.

### For a person (this Mac)

- M1. In the Export sheet, the check box, its caption, the dimmed state and
  each header line read well and nothing is clipped, normally and with Increase
  Contrast, including at the sheet's smallest height.
- M2. With HDR photos selected and **Include HDR** on, click **TIFF** then
  **JPEG**, and choose **ProPhoto RGB** then **Display P3**. The form moves down
  and back as the warning wraps: acceptable, and the control you used is still
  easy to find. With no HDR photo selected, tick the box: the small shift as the
  line appears is not distracting.
- M3. With Keyboard Navigation on, Tab goes **Color space**, **Include HDR**,
  then **Size**; Space toggles it; dimmed, it is skipped; Return exports and Esc
  cancels with focus on it.
- M4. **File ▸ Publish…** with a preset that has the setting on: the line sits
  under **Settings**, reads well, and goes with a preset that has it off;
  **Edit Settings…** shows no **Include HDR**.
- M5. Hovering the Adjust tab's **HDR** check box shows the new help tag.

No VoiceOver, macOS 15 or macOS 26 check is asked for. AC15 and AC18 stay the
owner's, as `status.md` gives them.

## 6. Requirements issues

None from this review. `status.md`'s RI-E2 (ImageIO and the JFIF dictionary) is
not a design matter.

## What's working

One function decides what the check box shows and what the script prints; the
header rule is a plain tested value; the host has to say whether it offers HDR;
and the failure advice appears once however many photos fail.
