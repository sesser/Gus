# Adjust tab: choose the order of its sections (design)

Issue: #436
PRD: the issue body (R1–R9, AC1–AC9)
Date: 2026-12-25

## 1. Summary

The Settings window gets two panes, **General** (today's content, unchanged)
and **Adjust**. The Adjust pane is one reorderable list of the 12 sections,
with **Move Up**, **Move Down** and **Restore Defaults** under it. The
inspector looks as it does today, in the chosen order. All components are the
system's; there is no custom chrome.

HIG pages used: Settings, Lists and tables, Drag and drop, Accessibility.

One tradeoff is taken on purpose. The Settings page of the HIG prefers that
reordering a collection happens in the view it affects. The owner chose a
Settings pane and the PRD makes dragging in the inspector a non-goal, so this
design follows the PRD.

## 2. Settings window

- A `TabView` in the existing `Settings` scene, using `Tab` (macOS 15). The
  system draws it as the standard settings toolbar, titles the window after
  the pane, and dims minimize and zoom. Don't draw any of that by hand.
- Panes, in this order:

| Pane | SF Symbol | Content |
|------|-----------|---------|
| General | `gearshape` | Today's form: **Importing** and **Metadata**, unchanged |
| Adjust | `slider.horizontal.3` | Section 3 |

- "General" is the usual Mac name for a catch-all pane. "Adjust" is the name
  of the inspector tab the pane configures.
- The window reopens on the pane last used (HIG, Settings: "Restore the most
  recently viewed pane"). Bind the selection to a stored preference
  (`@AppStorage`); with none, General.
- Both panes are 480 pt wide, as now, so switching changes only the height.
  Each pane takes its own height: no clipping, no scroll bar, no empty band
  (check General in particular, since it is moving into the `TabView`).
- Opening it is unchanged: **Settings…** (⌘,) in the app menu.

## 3. The Adjust pane

```
  [ General ]  [ Adjust ]                      (window title: Adjust)

  Drag to set the order of the sections in the Adjust tab for photos.
  The order does not change how photos look.

  +------------------------------------------------------------+
  | Presets                                                    |
  | Crop & Straighten                                          |
  | Spots                                                      |
  | Light                                                      |
  | ...                                                        |
  | Effects                                                    |
  +------------------------------------------------------------+
  [ Move Up ] [ Move Down ]                 [ Restore Defaults ]
```

### 3.1 Layout

- A leading-aligned `VStack`, 20 pt padding.
- The explanation first, styled like the General pane's explanation
  (`.caption`, secondary), wrapping. It goes above the list because it says
  what to do there. The second sentence matters: in a photo editor, a list
  order can easily be read as processing order.
- 12 pt, then the list. 8 pt, then the button row: Move Up and Move Down
  leading (8 pt apart), Restore Defaults trailing.

### 3.2 The list

- A SwiftUI `List` with single selection, `.listStyle(.bordered)`, and
  `ForEach(...).onMove`. On the Mac this gives drag reordering with the
  system's insertion line and no edit mode. Don't use a grouped `Form` for the
  rows, and don't build a drag gesture.
- One line of body text per row: the section's name. No icons (the headings
  have none), no alternating row colors (one column), no grip glyph. On the Mac
  the whole row is the drag target; the three-line grip is iOS edit mode's
  convention.
- All 12 rows show without scrolling. A `List` has no height of its own, so
  give it one that fits 12 rows (about 24 pt each), with no bounce when
  everything fits.
- Nothing is selected when the pane opens.
- A moved row stays selected, however it was moved.
- The names are the tab's own, from the same catalog keys, never a second
  copy: **Presets**, **Crop & Straighten**, **Spots**, **Light**, **Tone
  Curve**, **Color Mixer**, **Black & White**, **Color Grading**, **Details**,
  **Lens**, **Masks**, **Effects**. Nine come from
  `AdjustText.title(Adjustments.Section)` (it uses `BlackAndWhiteText.title`);
  Presets, Crop & Straighten and Masks are written at their headings today.

### 3.3 Move Up and Move Down

Dragging is not enough on its own. The HIG (Drag and drop) says to offer
another way to do what a drag does, and (Accessibility) to support keyboard-only
use. The list's arrow keys move the selection, not the row.

- Two text push buttons, regular size. Each moves the selected section one
  place.
- Move Up is dimmed with nothing selected or the first row selected; Move Down
  with nothing selected or the last row selected.
- Keyboard: Tab reaches the list, then the buttons (with the system's keyboard
  navigation on); arrows pick a row; Space presses a button.
- No custom key equivalents and no row context menu. The buttons are on screen,
  and a shortcut that exists only in a Settings pane would not be found.
- No menu bar items: this is a preference, and **Settings…** is its menu
  command.

### 3.4 Restore Defaults

- A push button, regular size, at the trailing end. No ellipsis and no
  confirmation: all it discards is an order that a few drags remake.
- Dimmed while the list already shows the default order, so the button also
  says whether the order has been changed.
- It removes the saved order, rather than saving today's default, so that a
  later build's default applies to someone who restored.
- It changes nothing else (R5): not the open headings, not the last pane.

### 3.5 Undo

Changing the order is not an Edit ▸ Undo step (PRD assumption). It registers
nothing with any undo manager. Move Up and Move Down reverse each other, and
Restore Defaults returns to the start. It cannot bring back an earlier custom
order; that is accepted.

## 4. The inspector

- The loupe's photo Adjust tab draws its headings from the saved order, with
  the same `InspectorSeparator` between neighbors and none before the first or
  after the last. Nothing else about a section changes.
- Give the `ForEach` the section as each item's identity, not its position, so
  a section keeps its own state when it moves (R3): open or folded, a crop,
  spot or mask tool in use, the selected mask.
- The change is immediate in an open window, with no animation. The scroll
  position is left alone; don't scroll to follow a section.
- The pinned row, Collapse All, Expand All, tool shortcuts and every other
  state of the tab (grid, comparing, offline, video) are as today.
- Each section's saved open/closed state and defaults are unchanged. Presets
  stays folded by default wherever it is put.

## 5. Strings

Every user-facing string the feature shows, apart from the 12 section names,
which are in the catalog already.

| String (exact) | In the catalog | Comment to give it |
|----------------|----------------|--------------------|
| `General` | new | Settings window pane |
| `Adjust` | yes; extend the comment | Inspector tab with the photo's adjustments; also the Settings window pane that orders its sections |
| `Drag to set the order of the sections in the Adjust tab for photos. The order does not change how photos look.` | new | Settings ▸ Adjust, above the list of sections |
| `Adjust tab sections` | new | VoiceOver: the list in Settings ▸ Adjust |
| `Move Up` | yes; extend the comment | Mask row context menu: applied earlier; also the Settings ▸ Adjust button that moves a section up |
| `Move Down` | yes; extend the comment | Mask row context menu: applied later; also the Settings ▸ Adjust button that moves a section down |
| `Restore Defaults` | new | Settings ▸ Adjust button: the sections' original order |

## 6. Accessibility

- The list is labeled `Adjust tab sections`; each row reads its section name.
- The three buttons are named by their titles and report when dimmed.
- Reordering never depends on dragging (section 3.3).
- No color, motion or custom drawing carries meaning; appearance, accent color,
  Increase Contrast and Reduce Transparency come with the system components.

## 7. What the debug script and QA must reach

The command form is the engineer's (R8). The design needs these to be
reachable in a scripted launch:

1. Open Settings, show the Adjust pane (and General), and snapshot it. The
   script's `window` is the library window, and today it takes the first
   visible window of a matching class, so make sure an open Settings window
   can't be picked up by the other commands.
2. Select a row in the list.
3. **Move Up**, **Move Down** and **Restore Defaults**, by `click`, with their
   enabled state listed by `buttons`. Make them `AppKitButton`s. Its `.push`
   style is small today, so it needs a regular size for these three, and keep
   `.disabled(_:)` in step with `isEnabled` as the heading reset buttons do.
4. The order the tab actually shows (AC8), read from the headings on screen and
   not from the stored preference.

Dragging a row is a check by hand.

## 8. User guide (R9)

- "The Adjust tab": give the list as the starting order, then say that
  **Settings** (⌘,) ▸ **Adjust** changes it, by dragging or with **Move Up** and
  **Move Down**; that **Restore Defaults** returns the starting order; that it
  applies to every photo and library on this Mac, does not change how photos
  look, and leaves a video's Adjust tab as it is.
- "Crop and straighten": drop "follows **Presets** at the top of the Adjust
  tab"; call it the Adjust tab's **Crop & Straighten** heading.
- The Presets topic: drop "the Adjust tab's first heading".
- "at the top of the Adjust tab" for Original, HDR and the ⋯ menu stays true.
