# Auto Tone: design

Issue: #344 · PRD: the issue body · Complexity: Routine · Status: Design complete 2026-12-04

The change to the UI is small: one command is renamed everywhere it appears,
and the Light heading's text button becomes an icon button. Nothing is added
to the window, the menu bar or the toolbar's default set. Rulings 4 and 7 of
the PRD are the input. Section numbers are for the engineer to cite.

## 1. The name

**Auto Tone** everywhere the command has a name today. It says what the
command now does (Exposure plus the tone sliders) without listing sliders, it
is two words like the other Adjust items ("Auto White Balance" stays), and it
is a verb phrase on a button or menu item as the HIG's writing guidance wants.
Title case, as the menu bar's other items.

The Adjust tab button is the only place that does not show the words (§2); its
tooltip and VoiceOver label do.

## 2. The Light heading's button

**Where.** The same slot as today's "Auto" push button: `GroupLabel(.light)`'s
`trailing` view in `DevelopControls` (`Sources/PhotoApp/Views/AdjustView.swift`),
left of the heading's check box, 6 pt (`InspectorMetrics.gap`) from it. Nothing
moves: the check box keeps its column and the group's reset behavior is
unchanged.

**What.** An `AppKitButton` (the inspector's rule: no SwiftUI button in the
scroll view; the debug script's `click` drives it), the same recipe as the
reset buttons in every other heading:

- `symbol: "wand.and.sparkles"`, `style: .borderless`, `tint: .secondaryLabelColor`,
  no title, default font and weight (an image-only borderless button draws the
  symbol at the callout size, the same as the reset arrow, so the two read as
  one family at the heading's right edge).
- `.frame(width: InspectorMetrics.resetSlot)` (20 pt) so the click target is
  20 × 20 and fills the 20 pt heading row, as the reset buttons do. Judgment:
  that is small next to the 26 pt-wide mask-shape buttons, but the row is
  20 pt high everywhere in the inspector, and a pointer-first Mac design should
  not inflate it; do not make the row taller for this.
- `help: String(localized: "Auto Tone")` (the tooltip) and
  `accessibilityLabel: String(localized: "Auto Tone")`. Add
  `accessibilityHint: String(localized: "Sets Exposure, Highlights, Shadows, Whites and Blacks from the photo")`
  so VoiceOver (and anyone reading the string catalog) gets what the tooltip
  leaves out, and so it is clear that Contrast is not touched. A tooltip that is
  only the command's name is the Mac convention for an icon-only control and
  matches the toolbar item's and the menu item's name.
- `isEnabled: !editor.isMeasuring` plus `.disabled(editor.isMeasuring)` on the
  view: as the reset buttons note, SwiftUI otherwise applies its own enabled
  state and can turn the control back on.

**Why `wand.and.sparkles`.** The owner asked for a wand with sparkles, the
common "automatic enhancement" glyph. `wand.and.sparkles` is that symbol
(in the installed CoreGlyphs on this Mac, name and `.inverse` variant). I
believe it arrived with SF Symbols 5 (macOS 14), so it is inside the app's
macOS 15 minimum; I could not confirm the introduction version offline, so
the engineer checks `NSImage(systemSymbolName: "wand.and.sparkles", …)` is
non-nil (it is on this Mac; the SF Symbols app's availability line is the
check for 15). Today's toolbar item uses `wand.and.stars`, and the Masks
heading's detection pull-down (Subject, People, Background) uses
`wand.and.stars` too. Reusing `wand.and.stars` for the Light heading would put
two identical wands in one tab with different meanings. `wand.and.sparkles`
keeps the idea (auto) and the two glyphs stay distinguishable by shape and by
the Masks one's pull-down arrow. The Masks heading is left as it is: out of
scope, and an analysis-driven control sharing a wand family with Auto Tone is
consistent.

**States.**

- Normal: secondary tint, like the reset arrow. It is always available when a
  photo is open (as "Auto" is today); it is not dimmed when the Light group is
  turned off, and pressing it turns the group back on through the ordinary
  `change` path (as moving a Light slider does).
- Measuring: dimmed (`isEnabled` false). No spinner: the measurement is on the
  256 px render, the button is a one-press command, and `isMeasuring` is shared
  with Auto White Balance, so a spinner here would also turn on while the Mode
  menu measures. Dimming is what "Auto" does today and what the Mode pop-up does
  during the same state. The tooltip and label stay "Auto Tone" (no
  "Measuring…" string).
- Hover and press: the borderless button's system behavior; no custom
  highlight.

## 3. Everywhere else

All of these are the same command and the same name. One String Catalog key,
`Auto Exposure`, serves the menu item, the context menu item, the toolbar item
and both undo names today; it is renamed, not duplicated.

| Place | Today | Auto Tone |
| --- | --- | --- |
| Adjust menu (`LibraryCommands`, `CommandMenu("Adjust")`; the PRD says "Photo menu", it is the Adjust menu) | `Button("Auto Exposure")` | `Button("Auto Tone")`; same position (after Turn On/Off HDR, before Black & White), same enable rule, still no shortcut |
| Toolbar item `id: "auto"` (`LibraryToolbar`; palette only, `showsByDefault: false`) | `Label("Auto Exposure", systemImage: "wand.and.stars")` | `Label("Auto Tone", systemImage: "wand.and.sparkles")`. Keep `id: "auto"` so a saved toolbar customization still finds it. Its palette label and its tooltip are the label. Same icon as the inspector button: it is the one command, and a toolbar glyph that differs from the inspector's would be two names for one thing |
| Grid context menu (`PhotoContextMenu`) | `String(localized: "Auto Exposure")` | `String(localized: "Auto Tone")`; same position |
| Undo name, loupe (`AdjustmentEditor.autoExposure`) and grid (`BatchActions.autoExposure`) | "Auto Exposure" | "Auto Tone" (Edit shows "Undo Auto Tone" / "Redo Auto Tone"; the edit history shows the same name) |
| Activity row while a batch measures (`ActivityToolbarItem`) | "Measuring exposure ‹n› of ‹m›" | "Measuring tone ‹n› of ‹m›". It names the work, as the sibling "Measuring color alignment" does; Stop is unchanged (File ▸ Stop, the row's button) |
| Keyboard shortcut | none | none. A command used once per photo as a starting point does not earn a global key, and the PRD does not ask for one. Do not borrow another app's |

The Swift method names (`autoExposure()`) are code identifiers and not UI; the
engineer may rename them to `autoTone()` with the measurement (the debug
script's `auto` command keeps its word).

### String Catalog (`Sources/PhotoUI/Resources/Localizable.xcstrings`)

Nothing extracts strings: edit by hand, `LocalizationTests` fails on a literal
without an entry.

- **Renamed:** `Auto Exposure` becomes `Auto Tone`; comment: "Undo action name;
  also the Adjust menu, toolbar, grid context menu item and the Light heading
  button's tooltip and label". `Measuring exposure %lld of %lld` becomes
  `Measuring tone %lld of %lld` (comment "Activity: batch Auto Tone").
- **Added:** `Sets Exposure, Highlights, Shadows, Whites and Blacks from the photo`
  (the button's accessibility hint).
- **Removed:** `Set the exposure from the photo's brightness` (the old tooltip;
  check it has no other user before deleting). `Auto` stays: it is the white
  balance mode and the lens Source choice.
- No product name appears in any of them.

## 4. `docs/USER_GUIDE.md` terms

The guide names the command once: line 576, "**Auto Exposure**, **Reset All
Adjustments**, **Paste Adjustments** and **Apply Preset** also act on every
selected photo…". Change the term to **Auto Tone**. The guide does not
describe the Light heading's Auto button at all today. The engineer should add
one or two sentences where the Adjust tab's controls are described, in these
terms: the **Auto Tone** button (the magic-wand icon at the right of the
**Light** heading) and **Adjust ▸ Auto Tone** set **Exposure**, **Highlights**,
**Shadows**, **Whites** and **Blacks** from the photo; **Contrast** and every
other heading are left alone; it replaces those five values, including ones
set by hand, and **Undo** (⌘Z) brings them back as one step; on a selection in
the grid each photo is measured on its own. Do not describe the algorithm.
Keep the `<!-- book: … -->` markers consistent with the surrounding text
(both books describe the Adjust tab only in the library app's).

Terms the review will check against the UI: "Auto Tone" (menu, toolbar palette,
context menu, undo and redo entries, tooltip), "Light" (heading), the slider
names, "magic-wand icon". "Auto Exposure" must not remain in the guide.

## 5. Accessibility and appearance

- VoiceOver: label "Auto Tone", hint as above, role button; no state
  announced beyond dimming.
- Keyboard: the inspector's controls are reached as the other `AppKitButton`s
  are; the same command is reachable from the Adjust menu, so nothing depends
  on the icon being found.
- Contrast: secondary-label tint is the system's; no custom color. Honor
  Increase Contrast by using the semantic color only (no alpha tricks).
- Liquid Glass: the button is content-layer inspector chrome, a borderless
  symbol. No glass, no bezel, no custom background.
- Not color alone, not motion: no animation.

## 6. Manual checks (for the designer's review)

- M1: Light heading with the group on, off, and with nothing modified: the wand
  sits where "Auto" was, aligned with the reset arrows of the headings above and
  below, the check box column unmoved, at 280 pt inspector width.
- M2: Hover shows the tooltip "Auto Tone"; the button dims during a slow raw's
  measurement and comes back.
- M3: Edit menu shows "Undo Auto Tone" after the press and the edit history
  names the entry the same way.
- M4: Customize Toolbar shows "Auto Tone" with the sparkle wand; a toolbar that
  already had the item keeps it.

## 7. Requirements issues

None. The PRD says "Photo menu" for the menu item; the item is in the Adjust
menu (§3). That is a wording slip in the PRD, not a requirement change.
