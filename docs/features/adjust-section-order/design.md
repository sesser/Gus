# Adjust tab: choose the order of its sections (design)

Issue: #436
PRD: the issue body (R1–R10, AC1–AC10)
Date: 2026-12-25

**Revision, 2026-12-25 (R10, AC10; accepted by the owner):** each photo section
heading's context menu gets **Reorder Sections…**, which opens Settings on the
Adjust pane. New: **section 4.1**. Also changed: sections 1, 4, 5, 6, 7
(items 5–8) and 8. Nothing in sections 2 and 3 changed.

## 1. Summary

The Settings window gets two panes, **General** (today's content, unchanged)
and **Adjust**. The Adjust pane is one reorderable list of the 12 sections,
with **Move Up**, **Move Down** and **Restore Defaults** under it. The
inspector looks as it does today, in the chosen order, and each photo section
heading's context menu has **Reorder Sections…**, which opens that pane
(section 4.1). All components are the system's; there is no custom chrome.

HIG pages used: Settings, Lists and tables, Drag and drop, Accessibility, Menus,
Context menus.

One tradeoff is taken on purpose. The Settings page of the HIG prefers that
reordering a collection happens in the view it affects. The owner chose a
Settings pane and the PRD makes dragging in the inspector a non-goal, so this
design follows the PRD. **Reorder Sections…** covers the cost that matters most:
the pane can be found from the view it affects.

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

### 4.1 Reorder Sections… on the headings (R10)

**Which headings.** The 12 headings of the loupe's photo Adjust tab, open or
folded. No other heading gets the item: not the video Adjust tab's (Presets,
Look, Audio, Trim), not the Info tab's, and not the Presets heading shown in the
grid. Two things follow for the code:

- Don't key the item on `family == .adjust`: the video headings use that family
  too.
- Don't put it in `PresetsSection` unconditionally: the grid and video states
  share that view. The photo section list asks for the item, for example with an
  optional action in the environment that it sets around its 12 sections and
  `SectionHeader` reads. With no action, there is no item.

**Where in the menu.** Last, after a separator of its own. The rest of the menu
is unchanged:

```
  Turn Off                 (or Turn On; only when there is something to turn off)
  Reset                    (or Delete All Spots; only when there is something to reset)
  ------------------       (only when either of the two above is shown)
  Collapse All
  Expand All
  ------------------
  Reorder Sections…
```

Presets and Masks have no first group, so theirs is Collapse All, Expand All,
separator, Reorder Sections….

- The order runs from this section, to all the headings, to leaving for another
  window. It is the item used least, so it goes last, as **Customize Toolbar…**
  does in a toolbar's menu. Three groups is the most the HIG (Context menus)
  suggests.
- The ellipsis (the single character U+2026) says the choice is made somewhere
  else before anything happens (HIG, Menus). Title-style capitalization.
- No symbol, as its neighbors have none (HIG, Menus: treat a menu's items
  alike). No key equivalent.
- Always shown and never dimmed: it doesn't depend on the photo's edits.

**Attaching it.** Add a `Button` to the SwiftUI `.contextMenu` that
`SectionHeader` already has on its whole row. Don't give the row's AppKit-backed
controls (disclosure, title, check box, reset) an `NSMenu` of their own. The
menu must open over the title and over the empty part of the row; if an AppKit
control swallows the right-click, return that as a Design question.

**What it does.**

1. Set the stored pane selection (section 2) to Adjust.
2. Call SwiftUI's `openSettings` environment action (macOS 14). Don't send the
   private `showSettingsWindow:` selector, and don't use `SettingsLink`, which
   gives no dependable place to do step 1 first.

Read `openSettings` outside the tab's `AppKitScrollView` (in `AdjustView`, say)
and hand the headings a closure. The scroll view builds an `NSHostingView` of its
own that is not given the outer environment, so the action may do nothing if read
inside it (not tried; confirm on screen).

| Settings before | Result |
|-----------------|--------|
| Closed | Opens on Adjust, whichever pane was last used |
| Open on General | Switches to Adjust (the title follows), comes to the front and takes the keyboard |
| Open on Adjust, behind the library window | Comes to the front; the list and its selection are as they were |

- Never a second Settings window, and an open one is not moved.
- Adjust is then the pane last viewed, so the next ⌘, shows it.
- No row is preselected for the heading that was clicked; section 3.2's "nothing
  selected when the pane opens" holds.
- Nothing in the library window changes: not the heading's open state, the photo,
  its adjustments, Undo, or a crop, spot or mask tool in use (R3, R10). Closing
  Settings returns to it as it was.

The HIG (Context menus) asks for context menu items to be available elsewhere,
on the Mac in the menu bar. **Settings…** ▸ Adjust is that route. A separate menu
bar item is a PRD non-goal, and none is needed.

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
| `Reorder Sections…` | new | Context menu of a photo Adjust tab section heading: opens Settings on the Adjust pane, where the sections are ordered |

## 6. Accessibility

- The list is labeled `Adjust tab sections`; each row reads its section name.
- The three buttons are named by their titles and report when dimmed.
- Reordering never depends on dragging (section 3.3).
- **Reorder Sections…** is an ordinary item of the system's context menu, so it
  is reached and read as Collapse All is. It is a shortcut, not the only way:
  **Settings…** (⌘,), then the Adjust pane in the settings toolbar, reaches the
  same list from the keyboard or with VoiceOver, with no context menu.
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
5. A heading's context menu, by the heading's name, open or folded: list its
   items and separators. This is needed for the 12 photo headings and, to show
   the item is absent, the video Adjust tab's, the Info tab's and the grid's
   Presets heading (AC10). The existing `contextmenu` command finds menus through
   `NSView.menu(for:)`; whether that returns a SwiftUI `.contextMenu` from inside
   the inspector's hosting view is not confirmed.
6. Choose **Reorder Sections…** from that menu, running the real item and not the
   action behind it, so that broken wiring fails the run.
7. Close the Settings window, so a script can leave General as the pane last
   used (show General, then close) and start from closed.
8. Which pane Settings is showing, and that there is one Settings window, read
   from the window on screen (its title is the pane's name) and not from the
   stored preference, which would pass even if nothing opened. A wrong
   expectation fails the run (AC10).

Dragging a row is a check by hand. So are two parts of AC10, since a scripted
launch is not the active app: that a real right-click shows the item (over the
title and over the empty row), and that choosing it brings Settings to the front.

## 8. User guide (R9)

- "The Adjust tab": give the list as the starting order, then say that
  **Settings** (⌘,) ▸ **Adjust** changes it, by dragging or with **Move Up** and
  **Move Down**; that **Restore Defaults** returns the starting order; that it
  applies to every photo and library on this Mac, does not change how photos
  look, and leaves a video's Adjust tab as it is.
- In the same place, say that right-clicking (or Control-clicking) a section
  heading of a photo's Adjust tab and choosing **Reorder Sections…** opens that
  pane (AC9).
- "Crop and straighten": drop "follows **Presets** at the top of the Adjust
  tab"; call it the Adjust tab's **Crop & Straighten** heading.
- The Presets topic: drop "the Adjust tab's first heading".
- "at the top of the Adjust tab" for Original, HDR and the ⋯ menu stays true.
