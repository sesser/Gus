# Video looks (#369): design review

Reviewer: apple-ui-designer (claude-sonnet-5-5). Branch `feature/video-looks`
at its stage 4 commit (`0bda95e`). Against
[`../video-editing-export/design.md`](../video-editing-export/design.md) §2,
§10, §13, §14, §17 (17.10, 17.11) and the HIG.

Method and limits: read-only review of the code and strings. I did not launch
the app (no `open`, no scripted launch) and have no shell, so the changed files
were found by searching `Sources/PhotoApp` and `Sources/PhotoUI` for the look
code, not from `git diff --stat`. I could not read the PRD (issue #100) in this
session, so requirements are checked through the design's own §10 and §17
(the design cites R11, R12, R13 only; I could not check "R15" by number). What
only a person at the bundled app can see is under "Manual checks".

## Verdict

Pass with findings, no blocker. The Look section, the browser, the Original
badge, the View and Adjust menu items and the words in §17.10 and §17.11 are
built as designed, and every system component is the app's own (`SectionHeader`,
`AppKitButton`, the existing browser sheet). The gaps are all places where the
look was wired into one surface and not its siblings: the toolbar's Original item,
the context menus, VoiceOver actions, the Presets thumbnails, and Show Original
surviving into trim mode. Six findings are Important, the rest are nits. All
are small; none needs a new design decision beyond the rulings below.

## Re-check of the fixes (second pass, 2026-12-09)

Checked against the code on the branch after `995a625` (I2 to I6, N1 to N4, N6,
N7), `bf899f8` (I1, and the owner-level ruling that a video's Show Original
works in review like a photo's and stays dimmed while trimming) and `d74b1fe`
(status). I read the current files, not `git diff` (no shell), so line numbers
are the files as they stand now. No launch.

**Result: every finding is fixed; one nit (N5) is closed by measurement. No
blocker or Important finding is open. Three new nits come from the fixes (R1 to
R3), and two manual checks are added (M9, M10).**

| Finding | State | Where |
|---|---|---|
| I1 Show Original survives into trim mode | **Fixed** | `VideoLoupe.swift:456-459` calls `model.video.trimmingBegins()` before the picture is read (`:471`, `:477`); `VideoEditState.swift:82-84` clears it; test at `VideoLoupeLookTests.swift:130`; guide `USER_GUIDE.md:327-329` |
| I2 blank Presets thumbnails for a video | **Fixed** | `PresetsSection.swift:83-100` (list shown, switch dimmed with `enabledSegments: [false, false]`, help "Presets are listed by name for videos.", stored choice not written: `:97`), `:166-171` and `:185-192` (`shownView`); guide `USER_GUIDE.md:311-313` |
| I3 toolbar Original inert for a video | **Fixed** | `LibraryToolbar.swift:148-158`: reads and toggles the video when `showsLoupeVideo`, disabled on `state.canShowOriginal` (unchanged for photos) |
| I4a Apply Preset missing from context menus | **Fixed** | `PhotoContextMenu.swift:195-215` uses `state.canApplyPreset`, and the separator test includes it (`:197`); comparison and no-preset cases keep their old result because `canApplyPreset` already has `!isComparing` and `!presetCollections.isEmpty` (`LibraryMenuContext.swift:324`) |
| I4b Show Original / Remove Look in the video loupe's menu | **Fixed** | `PhotoContextMenu.swift:108-116`, each only when it can act, as §17.6; guide `USER_GUIDE.md:242-244` |
| I5 VoiceOver actions | **Fixed** | `VideoLoupe.swift:250-257`: Show Original / Show Adjustments and Remove Look, listed only when they can act |
| I6 header reset | **Fixed** | `VideoLookSection.swift:20-28`, with `resetTitle: VideoText.removeLook` for the header's context menu; guide `USER_GUIDE.md:320-321` |
| N1 divider | **Fixed** | `LibraryCommands.swift:604` |
| N2 literal "Original" | **Fixed** | `LoupeView.swift:2054` |
| N3 "showing original" | **Fixed** | `VideoText.swift:107-110`, `VideoLoupe.swift:225-226`; catalog entry present with a comment |
| N4 help follows the state | **Fixed** | `VideoText.swift:94-97`, `VideoLookSection.swift:62` |
| N5 button row cannot wrap | **Closed, not changed** | measured 221 pt against 256 pt (status); accepted. Revisit with the first translation |
| N6 Save… help | **Fixed** | `PresetsSection.swift:54-57`; catalog entry present |
| N7 applied mark and tooltip for a video | **Fixed**, with R1 and R2 below | `PresetsSection.swift:179-201` (`videoLookPreset`, tooltip from `PresetText.videoGroups`, `PresetActions.swift:420-426`), `PresetList.swift:20-27`, "Applied to this video" as the row's VoiceOver value (`PresetList.swift:131, 145`) |
| N8 `\` in review mode | **Fixed** | `VideoEditor.swift:154-157`: no `isReviewing` test, `!isTrimming` kept, as ruled |
| N9 words left | unchanged | no action |

What I checked in the fixes for new problems:

- **List-only Presets view for a video.** Correct and not a trap: List is
  shown selected, both segments dimmed, tooltip says why on both segments, and
  the person's Thumbnails choice returns with the next photo. A dimmed control
  rather than a hidden one is what the section's own comment ("shown and
  enabled in every state") and the HIG ask for a control that exists but can't
  act. The hover guard (`PresetPreviewModel.swift:90`) and the render guard
  (`:48`) stay, so nothing starts a render for a video. Whether a tooltip shows
  on a disabled `NSSegmentedControl` segment is a manual check (M9).
- **Video loupe context menu.** Order is Trim…, Reset Trim, Show Original /
  Show Adjustments, Remove Look, Play / Pause: the look commands sit with the
  other video edits, before the player's own. Trim mode never shows this menu
  (the monitor hands every click to AVKit), so there is no dimmed-in-trim case
  to handle.
- **VoiceOver actions.** Remove Look stays available in trim mode and Show
  Original does not, which is exactly ruling 1 of the verdicts below.
- **Toolbar item.** One command, one answer: menu, `\`, button and toolbar now
  agree for photo and video.
- **New strings.** Four: "Presets are listed by name for videos.", "Videos
  can't be saved as presets.", "Show the video with its look again (\)",
  "showing original". Each is in `Localizable.xcstrings` with a comment, none
  has a count, wording matches the app's sentence style (sentence case, period
  on sentences, none on help-tag fragments, which follows the neighbours).
  "Applied to this video" is a reused key.

New nits from the fixes (fix or drop; none is filed):

- **R1. The video tooltip can overstate, and one case reads oddly.**
  `PresetActions.swift:422-426` lists a group the video takes by group, so a
  preset whose White Balance is a Kelvin value shows "White Balance" though the
  video will skip it (§17.10's "White Balance (Kelvin)"), and a preset with
  nothing for video says "No settings", which reads as an empty preset. Say
  "Nothing a video takes" for that case. The group names are still the
  inspector's, so this is only wording.
- **R2. The row mark is by name.** `PresetsSection.swift:194-201` marks every
  preset of that name (the comment says so), and a preset renamed or replaced
  afterwards no longer matches. Acceptable for a mark that costs no stored
  data; keep it a mark, never a claim, which is how it reads ("Applied to this
  video"). Related: `PresetListRowButton.configure` (`PresetList.swift:123`)
  does not include `forVideo` in its "nothing changed" guard, so a row that is
  applied to a photo and then to a video of the same preset name keeps the
  photo's VoiceOver value until something else changes. Add `forVideo` to the
  guard if it is touched again; it needs two same-named looks to show.
- **R3. Review mode.** `canShowOriginal` no longer excludes review
  (`VideoEditor.swift:157`), so `\`, the menu and the toolbar item work there;
  the Look section does not show in review, and `follow()` swaps the picture
  as in the loupe (`VideoLoupe.swift:354`). Nothing to change; M10 confirms it
  on screen.

## Verdicts on the engineer's design questions

These rulings are recorded here; I will add them to `design.md` as 17.12 on
its next edit so the engineer can cite one place.

| # | Question | Verdict |
|---|---|---|
| 1 | Show Original dimmed in trim mode | **Accept the dimming, with one change (finding I1).** Dimmed matches Crop for photos and matches "every key and click is AVKit's" in trim mode (`\` can't reach the app there anyway). The reason given ("swapping the composition under AVKit's trim UI was not tried") is moot: applying or removing a look in trim mode already swaps the composition on the same item through `showPicture` (`VideoLoupe.swift:399`), which is the path Show Original uses. So the dimming is a convention choice, not a technical limit. Change: starting trim mode ends Show Original, so trim mode shows the look as §10.4 says. Apply preset, apply table and Remove Look stay enabled in trim mode: accept. |
| 2 | Undo and History names | **Accept.** "Look-Up Table" for a table is the photo's own History label, so one term covers both media. "Remove Look" is a verb phrase that matches the button, menu item and Undo menu text. "Apply Preset Name" is the photo's. |
| 3 | Look section layout | **Accept the rows, change the header.** Choose Look-Up Table… on its own row, then Remove Look and Show Original / Show Adjustments on one row, is right: the first is a different kind of action (opens a sheet), and it mirrors the Trim section's row. Change: the header gets a reset (finding I6), because the Trim section directly below it has one and every photo section does. Help tags: accept all three ("Choose a look-up table as this video's look" and "Play and export the video without a look" mirror Trim's "Play and export the whole clip again"). Show Original's help should say what pressing does while Original is on (nit N4). |
| 4a | Browser mark "Applied to this video" | **Accept.** Parallel to "Applied to this photo". |
| 4b | Original badge help "Showing the video without its look. Press \ to show it again." | **Accept.** Parallel to the photo's, names the key. |
| 4c | VoiceOver value ends "look applied" or "Original" | **Accept "look applied". Change "Original" to "showing original".** After the position ("3 of 10") a bare "Original" does not read as a state; "showing original" does, and it stays a lowercase list part like "look applied" and "no rating". (N3.) |
| 4d | Activity "N videos were left unchanged: their edits can't be changed in this version." | **Accept.** It is the photo sentence ("photos were left unchanged: their edits can't be changed in this version") with the noun swapped, and the catalog has the plural for it. |
| 5 | Show Original ends on any look change | **Accept.** The photo's ends on an edit; a new look is shown, never hidden behind the toggle. The Look section's note is cleared by the same event, which is right. |

## Findings

Ranked blocker, important, nit. Each has file:line, why it matters on the Mac,
and the fix. "Fix" is a suggestion for the engineer; the file lines are on this
branch.

### Blockers

None.

### Important

**I1. Show Original stays on when trim mode starts, and then cannot be turned off.**
`VideoLoupe.swift:445` (`beginTrimming`) builds trim mode's picture from
`model.video.picture` (line 458, `showPicture` at 464). If Show Original is on,
that is `.original`: trim mode shows the look-less picture, the "Original" badge
stays, and the Look section's **Show Adjustments** button and the View item are
dimmed (`VideoEditor.swift:156`, `!isTrimming`), `\` belongs to AVKit. Design
§10.4 says trim mode shows the look; `docs/USER_GUIDE.md:319` says Show Original
"is off while the trim handles are up", which reads as "ends". The person is
stuck looking at the original with no way back until they leave trim mode.
Principle: user control, and consistency with §10.4. Fix: end Show Original
before the coordinator reads the picture (one call in the coordinator's
`beginTrimming`, so ⌘T, the menu, the inspector and Trim… from the grid all go
through it), add a `VideoLoupeLookTests` case, and say "Starting Trim turns it
off." in the guide (`USER_GUIDE.md:319-320`).

**I2. A video's Presets show blank tiles in the Thumbnails view.**
`PresetPreviewModel.swift:48` returns for a video, so no tile ever gets a picture,
and `ImageTile` (`AdjustControls.swift:945-948`) draws its placeholder: a `photo`
glyph, on a video, for ever. `PresetsSection.swift:156-161` and the `PresetGrid`
`.task` (`:226-232`) are reached for a video in the loupe and in the grid. List is
the default view, so most people see nothing wrong, but anyone on Thumbnails
sees a section that looks broken, and the preset's name is only a caption under
a glyph. Design §10.2 ruled out hover preview and Save from a video; it did not
decide thumbnails, so this is a gap, not a deviation. Fix (minimum): while the
focused item is a video, show the list view whatever the stored choice (never
write the preference), keep the switch visible but dimmed with the help "Presets
are listed by name for videos.", and note it in the guide (`USER_GUIDE.md:308`).
Better, later and not asked for: render the tiles from the video's poster with
`VideoLook.from(preset).look`, which would also show only what a video takes.
That is a feature, not a fix on this branch.

**I3. The toolbar's customizable Original item is dead for a video.**
`LibraryToolbar.swift:148-154` reads `state.showsOriginal && state.showsLoupePhoto`,
calls `model.editor.toggleOriginal()` and is disabled unless `canEditLoupePhoto`.
View ▸ Show Original and `\` act on a video with a look; the toolbar button, if
the person added it, stays dimmed on the same video. Same command, two answers
(consistency, and HIG: a toolbar item must match its menu command). Fix: `get:
state.showsOriginal`, `set` routes to `model.video.toggleOriginal()` when
`state.showsLoupeVideo`, `.disabled(!state.canShowOriginal)` (that property is
already `canEditLoupePhoto && !isCropping` for a photo, so photos are unchanged).

**I4. The context menus leave out the look commands the menu bar enables.**
(a) `PhotoContextMenu.swift:198` gates **Apply Preset** on
`state.targetsIncludePhoto`, so right-clicking a video, in the grid or in the loupe,
has no Apply Preset while Adjust ▸ Apply Preset is enabled for it
(`LibraryMenuContext.swift:324`, `canApplyPreset`). Use `state.canApplyPreset`
there. (b) `PhotoContextMenu.videoLoupe` (`:95-116`) has no **Show Original /
Show Adjustments**, which the photo loupe's menu has (`:52-57`); the loupe is
where a pointer user compares. Add it when `model.video.canShowOriginal`, hiding
it otherwise, as §17.6 rules for Trim… (HIG, Context menus: hide, don't dim).
Judgment: also add **Remove Look** when `model.video.canRemoveLook`. If any of
this is added, `USER_GUIDE.md:241-242` lists the loupe menu's items and must
follow.

**I5. VoiceOver has no action for the look in the video loupe.**
`VideoLoupe.swift:233-254` offers culling, Trim, Set In/Out, Reset Trim, Play and
Show Grid. The photo loupe always lists Show Original / Show Adjustments
(`LoupeView.swift:1517-1522`). A VoiceOver user can hear "look applied" and
"showing original" but cannot toggle or remove it from the loupe's actions, and
the key `\` is not a VoiceOver path. Add **Show Original** / **Show
Adjustments** when `video.canShowOriginal` and **Remove Look** when
`video.canRemoveLook`, built with `PhotoAccessibility.action` as the trim
actions are, listed only when they can act (§14: "no information or action by
motion or key alone").

**I6. The Look section's header has no reset; the Trim section's does.**
`VideoLookSection.swift:20` uses the bare `SectionHeader`; `VideoTrimSection.swift:60-67`
passes `reset:` and a trailing `arrow.counterclockwise` button, and every photo
section does too. Two neighbouring video sections now differ, and the header's
context menu offers no reset for Look. Fix: pass `reset: video.canRemoveLook ? {
video.removeLook() } : nil`, `resetTitle: VideoText.removeLook`, and the same
trailing button with help "Remove Look" (keep the Remove Look push button as
Trim keeps its Reset).

### Nits

**N1. No separator between the trim items and Remove Look.**
`LibraryCommands.swift:602-606`: Reset Trim and Remove Look are different
subjects. A `Divider()` before Remove Look keeps Trim, I, O, Reset together.

**N2. Duplicate literal.** `LoupeView.swift:2054` writes `String(localized:
"Original")`; `VideoText.originalValue` (`VideoText.swift:103`) exists for it.
Use it so a later wording change is one edit.

**N3. VoiceOver value wording.** `VideoText.swift:99-103`, `VideoLoupe.swift:225-229`:
"Original" becomes "showing original" (comment: VoiceOver part, after the
position, while Show Original is on). The grid is not affected.

**N4. Show Original's help does not follow the state.** `VideoText.swift:90-92`,
used at `VideoLookSection.swift:53`. While the button reads "Show Adjustments",
"Compare with the original (\)" describes the opposite of what a press does. For
a video: "Show the video with its look again (\)" while Original is on.

**N5. The button row cannot wrap.** `VideoLookSection.swift:44-58` puts Remove
Look and Show Adjustments in one `HStack`; push buttons do not shrink. At the
narrowest inspector (280 pt, 256 pt of content, `InspectorMetrics`) I estimate
the English pair at about 210 pt, so it fits; I did not measure it, and a longer
translation would clip. The Presets bar solved this with `PresetsBarLayout`. Not
needed now; note it for localization.

**N6. Save… help names a photo while dimmed for a video.**
`PresetsSection.swift:54`: "Save this photo's adjustments as a preset" on a
dimmed button. For a video, help that says why ("Videos can't be saved as
presets.") costs one string and explains the dimming.

**N7. Presets rows carry no applied mark for a video, and their tooltip lists
groups the video won't take.** `PresetsSection.swift:175-183` returns nil
without the photo editor, and `:168-170` lists the preset's groups
("Exposure, Sharpening, Grain"). The Look section names the preset, so state is
findable. Optional: mark the row when `look.source == .preset` and the names
match; do not do it if it needs more than a few lines (names are not unique).

**N8. `\` is dead in review mode for a video, alive for a photo.**
`VideoEditor.swift:156` builds `canShowOriginal` on `canEdit`, which includes
`!isReviewing`. Show Original is not an edit. Use `state == .ready && !isTrimming
&& look != nil`; the Look section's other buttons can stay on `canEdit`.

**N9. Words I checked and am leaving.** "Videos skipped: …" in a single video's
Look section reads plural, but it is §10.3's own sentence, shared with Activity.
"LUT: Name" uses the §13 term. "No Look" is Title Case and secondary, like an
empty state. No change.

## Design requirements

| Requirement | Result |
|---|---|
| §2 order Presets, Look, Trim in the Adjust tab; same `AppKitScrollView`, `SectionHeader`, `AppKitButton` | Pass (`VideoTrimSection.swift:36-46`). Header differs: I6. |
| §2 Remove Look in Adjust ▸ Video ▸; View ▸ Show Original with `\`; Browse Look-Up Tables… | Pass; see N1 |
| §2 grid: Presets section under "Open a Video to Edit It" | Pass (`AdjustView.swift:19-39`); thumbnails: I2 |
| §10.1 one look, replaced whole, Remove Look clears it | Pass in the model and strings; no sliders |
| §10.1 no command applies a LUT to a selection | Pass: the browser targets only the loupe's video |
| §10.2 Look section: name or "No Look", Choose Look-Up Table…, Remove Look, Show Original / Show Adjustments, HDR caption | Pass (`VideoLookSection.swift:22-58`) |
| §10.2 browser: Apply sets the look, bottom-left Remove Look, previews on the video's thumbnail frame, hint wording | Pass (`LookTableBrowserSheet.swift:39-46, 59-62`; `LookTableLibraryModel.swift:334-388`); applied mark only for a LUT look, not a preset's, correct |
| §10.2 Adjust ▸ Apply Preset enabled for photos or videos | Pass in the menu bar; fails in the context menus: I4 |
| §10.2 Apply Preset on a mixed selection is one undo step | Not reviewed in this pass: code and test (`aPresetReachesPhotosAndVideosAsOneChange`) per status; scripted s3 passed |
| §10.2 no hover preview, no Save from a video | Pass (`PresetPreviewModel.swift:90`, `canSaveAdjustmentPreset`); N6 |
| §10.3 skipped parts in Activity, Look section caption, VoiceOver; never an alert; no step when nothing applies | Pass (`PresetActions.swift:86-100`, `VideoLookSection.swift:32-34`) |
| §10.4 loupe, trim mode, thumbnails show the look | Pass for the loupe and thumbnails; trim mode with Show Original on: I1 |
| §10.4 Show Original keeps trim and position, SDR, resets on leaving the video, caption "Original" | Pass (`VideoEditState.swift:55, 66-69, 126-131`; `LoupeView.swift:2052-2055`) |
| §14 video loupe VoiceOver value adds the look | Pass; wording N3. Actions: I5 |
| §17.2 Original takes the Trimmed badge's slot | Pass (`LoupeView.swift:2052-2056`) |
| §17.10 "White Balance (Auto)" | Pass (`VideoText.swift:117-118`) |
| §17.11 grid tooltip and VoiceOver "Look applied", "Trimmed, look applied", unreadable stays "Edited"; each part its own string | Pass (`VideoText.swift:54-65`, `LibraryQuery.swift:178-184`, `PhotoCell.swift:274-277`, `PhotoAccessibility.swift:25-27`) |
| §13 terms "Look", "LUT"; strings in the catalog with plurals | Pass: every new key is in `Localizable.xcstrings` (lines 23969-24189) with a comment; the one count has `one`/`other` |
| User guide terms | Pass: "Look", "Choose Look-Up Table…", "Show Adjustments", "Original", "LUT:", "No Look", "White Balance (Kelvin)/(Auto)" match the UI. Edits needed: `USER_GUIDE.md:319-320` (I1), `:308` (I2), `:241-242` (I4 if done) |

## What's working (don't change)

- The Look section's content order: name, then the HDR caption, then the note,
  then the buttons. The note explains a click that changed nothing, as §10.3 asks.
- Using `\` and the View item for a video with the same wording and `canByKey`
  rule as the photo.
- Grid tooltip and VoiceOver built from parts that join with commas; "Look
  applied" lowercases after another part.
- The browser reusing the photo's sheet and tile with one `LookTableTarget`.
- Trim mode keeping the look when it is applied or removed, and the loupe keeping
  time and play state across a look change.

## Manual checks

For a person at the bundled app (scripted launches show strings, not glass or
VoiceOver):

- **M1.** Look section on a video: layout between Presets and Trim at the
  narrowest and widest inspector, with a long preset name (two lines, middle
  truncation), with the HDR caption and a "Videos skipped" caption together.
- **M2.** Show Original on a video, then ⌘T: after I1 trim mode shows the look.
- **M3.** Presets, Thumbnails view, on a video in the loupe and in the grid (I2).
- **M4.** Add the Original item to the toolbar (Customize Toolbar…), open a video
  with a look: it is enabled and toggles (I3).
- **M5.** Right-click a video in the grid and in the loupe: Apply Preset, Show
  Original (I4).
- **M6.** Reduce Transparency and Increase Contrast on, Look section and browser:
  captions and the applied mark stay legible.
- **M7.** Full Keyboard Access: Tab reaches Choose Look-Up Table…, Remove Look
  and Show Original in the Look section, in that order, and Space presses each.
- **M8.** VoiceOver (owner's note: the project does not ask for it; listed only
  because §14 requires the strings): the grid cell says "Trimmed, look applied"
  and the loupe value ends "look applied" or "showing original".
- **M9.** (second pass) With a video focused, the Presets view switch is dimmed
  on List, and hovering either segment shows "Presets are listed by name for
  videos."; the Save… button shows "Videos can't be saved as presets."; focus a
  photo again and Thumbnails (if it was your choice) comes back.
- **M10.** (second pass) In review mode on a video with a look: `\`, View ▸ Show
  Original and the toolbar Original item toggle it; press ⌘T with Show Original
  on: trim mode shows the look and the Original badge is gone.

## Not filed

- Preset tiles rendered from a video's poster with only the parts a video takes
  (I2, "better"): a feature idea no PRD asks for.
- Measuring the Look button row at 280 pt in a longer translation (N5): there
  are no translations yet.

## Summary for the issue

Model: claude-sonnet-5-5 · tier: hard
Second pass (after `995a625`, `bf899f8`, `d74b1fe`): all findings fixed, none
open. I1 to I6 and N1 to N4, N6 to N8 are fixed in code, strings and guide; N5
closed by measurement (221 of 256 pt). Three new nits from the fixes (R1 tooltip
wording "No settings" for a video, R2 name-based preset mark, R3 review mode),
none worth a change now. Design questions: all five accepted as ruled.
Open: manual checks M1 to M10 only (the Look section's layout, the dimmed
Presets switch and its tooltips, `\` in review, trim mode after Show Original).
No follow-up issues proposed.
Details: docs/features/video-looks/design-review.md
