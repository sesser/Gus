# Auto Tone: design review

Issue: #344 · Reviewer: apple-ui-designer · Branch `feature/auto-tone` · Date: 2026-12-04
Against: [`design.md`](design.md), the PRD (issue body, rulings 4 and 7, R8) and the HIG.

Method: read the changed UI code and strings. I cannot see the running UI, so
everything about how it looks is a numbered manual check below. Rounds 2 of the
engineering (rulings 8 to 12) changed only PhotoCore measurement, not UI; I
checked that no UI string or control changed with them.

## Verdict

Pass. Every design requirement that can be checked from the source is met, with
no findings that block. The command has one name in every place, the Light
heading button follows the inspector's `AppKitButton` recipe, and the String
Catalog and the guide use the same terms. What remains is how the button looks
and behaves on screen (M1 to M6), and a few stale words outside the UI.

## Design requirements

| Requirement | Result | Evidence |
| --- | --- | --- |
| §1 One name, "Auto Tone", title case | Pass | Same string at all five places (below); `Auto Exposure` has no entry left in `Localizable.xcstrings` and no use in `Sources/` |
| §2 Where: `GroupLabel(.light)` trailing slot, left of the check box, 6 pt gap | Pass | `AdjustView.swift:195`; `GroupLabel` pads trailing by `InspectorMetrics.gap` (6) and keeps the check box and the 20 pt empty column after it |
| §2 `AppKitButton`, `wand.and.sparkles`, `.borderless`, `.secondaryLabelColor`, no title, default font and weight | Pass | `AdjustView.swift:196` |
| §2 `.frame(width: resetSlot)` | Pass | `AdjustView.swift:203`. Height is not framed (see Improvement 1) |
| §2 tooltip and accessibility label "Auto Tone" | Pass | `help:` and `accessibilityLabel:` both `String(localized: "Auto Tone")`; `AppKitButton` sets the label because the title is empty |
| §2 hint "Sets Exposure, Highlights, Shadows, Whites and Blacks from the photo" | Pass | passed as `accessibilityHint`, which `AppKitButton` sets as the control's accessibility help; catalog entry present with a comment |
| §2 disabled while measuring, `isEnabled:` plus `.disabled` | Pass | `AdjustView.swift:200, 205`, with the same note as the reset buttons |
| §2 no spinner, no "Measuring…" string, no custom highlight | Pass | none in code |
| §2 always available, not dimmed when the group is off; pressing turns the group on | Pass (code path) | no group condition on `isEnabled`; the result is written through `change(...)` like a slider move. Behavior on screen: M1 |
| §2 symbol is not `wand.and.stars` (the Masks pull-down keeps that) | Pass | `MasksSection.swift:89` unchanged; Light button, toolbar item and (nothing else) use `wand.and.sparkles` |
| §3 Adjust menu: `Button("Auto Tone")`, same position, same enable rule, no shortcut | Pass | `LibraryCommands.swift:655`, after the HDR item and before the Black & White menu, `.disabled(!can(adjustsTargets))`, no `.keyboardShortcut` |
| §3 Toolbar: `id: "auto"` kept, `showsByDefault: false`, label and symbol changed | Pass | `LibraryToolbar.swift:155` |
| §3 Grid context menu item, same position | Pass | `PhotoContextMenu.swift:199`, in the `adjusts` block before Reset All Adjustments |
| §3 Undo name, loupe and grid | Pass | `AdjustmentEditor.autoTone()` and `BatchActions.autoTone()` both use `String(localized: "Auto Tone", comment: "Undo action name")`; one catalog key |
| §3 Activity row "Measuring tone ‹n› of ‹m›", Stop unchanged | Pass | `ActivityToolbarItem.swift:154`; `stop:` still cancels `batchAutoTask`; catalog key renamed with comment |
| §3 No shortcut | Pass | none added |
| §3 String Catalog: renamed, added, removed; no product name | Pass | `Auto Tone`, `Measuring tone %lld of %lld`, the hint present; `Auto Exposure`, `Measuring exposure %lld of %lld` and `Set the exposure from the photo's brightness` absent; `Auto` kept (WB mode, lens Source) |
| §4 Guide: term changed on the one old mention; new text on the button | Pass | `USER_GUIDE.md:576` says **Auto Tone**; new topic "Auto Tone" at line 585 names the magic-wand icon, the **Light** heading, **Adjust ▸ Auto Tone**, the five sliders in bold, Contrast and other headings left alone, hand-set values replaced, **Undo** (⌘Z) as one step, each selected photo measured on its own. No algorithm described. "Auto Exposure" does not appear in the guide. The topic sits in the library-only block (line 247 to 1876), as the Adjust tab's other text does |
| §4 Guide terms against the UI | Pass | "Auto Tone" (menu, context menu, undo), "Light" (heading), "Exposure/Highlights/Shadows/Whites/Blacks/Contrast" (slider titles in `DevelopControls`), "View ▸ Customize Toolbar…" (the phrase the Spots topic already uses), "Activity" and "Stop" (existing terms) |
| §5 semantic color only, no glass, no animation | Pass | secondary label tint, borderless, no background |

The grid, loupe and toolbar commands call one function with one name; the debug
script's `auto` word is unchanged, as design §3 allowed.

## Findings for the engineer

None that block.

Cosmetic, take or leave in this branch (none changes behavior or a string a
person sees):

- F1. Stale words in comments: `AdjustmentEditor.swift:88` ("Auto exposure or
  white balance is measuring") and `AdjustControls.swift:696` ("an optional
  trailing control (Auto)"). Say Auto Tone.
- F2. `Tests/PhotoCoreTests/LibraryRemovalTests.swift:424, 433` and
  `StoredLookTests.swift:82` still use `"Auto Exposure"` as a history label in
  their fixtures. Harmless (not UI), but the next person grepping for the old
  name will find them.
- Not the engineer's: `docs/SCOPE.md:55` still says "Auto Exposure" (the
  engineer's status already hands it to the product manager at Ship), and
  `docs/UI_REDESIGN.md` is the historical record, so leave it.

## Improvements (judgment, not violations)

1. **Click target height.** `AppKitButton.sizeThatFits` returns the cell's size
   (at least 16 pt), and the Light button's frame only fixes the width, so the
   hit area is the glyph's cell, about 16 to 18 pt high inside a 20 pt row.
   Design §2 said "20 × 20" as the reset buttons are. The reset buttons are
   hosted the same way (`SectionHeader` frames them 20 × 20, but the hosted
   view still takes its own size), and the engineer's status says the debug
   script lists both at 16 pt, so the two read as one family and the Light
   button is no worse than the controls beside it. I would not change it here;
   if the owner finds the wand hard to hit, fix `AppKitButton` for all of them
   at once rather than this one. Correcting my own design: the 20 pt claim was
   about the slot, not the hit area.
2. **Always enabled when the group is off.** A person who has turned Light off
   to compare and presses the wand gets the group back on with new values. That
   is what design §2 and the guide say, and matches moving a slider; it is a
   deliberate choice, not an accident, so keep the sentence in the guide.
3. **Discoverability of a wand-only control.** The tooltip is the name, the menu
   item and the toolbar item carry the same name, and the guide says where the
   icon is, which is the Mac convention for an icon-only inspector control. If
   the owner later finds people do not find it, a title next to the icon is the
   fallback; PRD ruling 7 chose the icon, so no change.

## What's working

- One command, one name, one catalog key, in all five places and the guide.
- The button reuses `AppKitButton` and the reset buttons' recipe, so it keeps
  the debug script's `click`, the scroll-view workaround and the disabled
  handling; no custom chrome, so no justification is owed.
- The Masks pull-down keeps `wand.and.stars`; the Light button and the toolbar
  item share `wand.and.sparkles`, so the two wands in the Adjust tab differ.
- `id: "auto"` is kept, so saved toolbars still find the item.
- No shortcut was invented; the Adjust menu item is still the way in from the
  keyboard.

## Manual checks (for QA's "For a person" list)

M1. Light heading, 280 pt inspector width, with the group on, off, and with
nothing modified: the wand sits where "Auto" was, 6 pt left of the check box
column, vertically level with the heading's text, the check box unmoved, the
right-hand 20 pt column still empty; compare with the reset arrows of the
headings above (White Balance has none) and below. Pressing it with the group
off turns the group on.

M2. Hover the wand: the tooltip reads "Auto Tone". On a slow raw the button
dims while the measurement runs and comes back; the White Balance Mode pop-up
dims at the same time.

M3. Edit menu shows "Undo Auto Tone" after pressing, "Redo Auto Tone" after
undoing; the edit history panel names the entry "Auto Tone". Do it once from
the loupe and once from the grid with several photos selected.

M4. View ▸ Customize Toolbar…: "Auto Tone" with the sparkle wand is in the
palette; a toolbar that already had the item still has it; hovering the item in
the toolbar shows "Auto Tone". The item is dimmed in the loupe while cropping
and in the grid with no photo selected.

M5. Adjust menu: "Auto Tone" between the HDR item and Black & White, with no
shortcut, dimmed where it was dimmed before; the grid's context menu has it
before Reset All Adjustments.

M6. Select several photos in the grid and run Auto Tone: the Activity row reads
"Measuring tone ‹n› of ‹m›" with a working Stop; Stop writes nothing.

M7. Look at the wand at the inspector's size beside the Masks heading's wand
with its pull-down arrow: the two are told apart at a glance (stars against
sparkles, arrow against none). With Increase Contrast on, the wand is still
legible against the inspector background.

M8. Open Help and read "Auto Tone" under Editing: the wording matches the
button's tooltip and the menu item, and the topic is in the library app's book
only.

VoiceOver and the macOS 15 and 26 checks are left out, as the owner has ruled.

## Design questions

None.

## Requirements issues

None.

## Summary for the issue

Model: claude-sonnet-5-5 · tier: routine
Design review: pass, no blocking findings. The name "Auto Tone" is the same in the Adjust menu, toolbar item (id kept), context menu, both undo names, the Activity row, the tooltip and the guide; `Auto Exposure` is gone from the catalog and the guide.
The Light heading button follows design §2 (`AppKitButton`, `wand.and.sparkles`, label, hint, dimmed while measuring).
Open: cosmetic stale comments and two test labels (F1, F2); `docs/SCOPE.md` line 55 for Ship; eight manual checks (M1 to M8) for QA's list, none on VoiceOver or macOS 15/26.
[review.md](docs/features/auto-tone/review.md)
