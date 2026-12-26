Issue: #436 · Complexity: Routine

# Adjust tab: choose the order of its sections: status

Owner: swift-macos-engineer. Branch `feature/adjust-section-order`, from
`origin/develop` at `7151dea0`. The PRD is the issue body (R1–R10, AC1–AC10);
the UI is `design.md`.

**Status: Done** (2026-12-25). Every criterion is built and checked, nothing is
blocked, and the code and design review findings are fixed (see **Review
findings**). The checks only a person can make are listed below.

States: Not started · In progress · Done · Blocked · Deferred.

## What changed

- `PhotoCore/Browser/AdjustSectionOrder.swift` (new): `AdjustTabSection` (the
  12 sections, declared in the default order; raw values are the saved names)
  and `AdjustSectionOrder` (R7's reading of a saved order, and the moves).
- `PhotoApp/Model/AdjustSectionOrderModel.swift` (new): the one copy of the
  order, read and saved in user defaults (`adjust.sectionOrder`). Owned by
  `LibraryModel.adjustSections`. Restore Defaults removes the key.
- `Views/AdjustView.swift`: the loupe's photo tab draws the headings from the
  order, identified by section. `openSettings` is read here, outside
  `AppKitScrollView`, and passed down.
- `Views/AdjustControls.swift`: **Reorder Sections…** in `SectionHeader`'s
  context menu, only where the `reorderSections` environment value is set (the
  12 photo sections). `AdjustText.heading(_:)` names each section for both the
  headings and the list.
- `Views/SettingsView.swift`, `Views/AdjustSettingsPane.swift` (new): General and
  Adjust panes; the pane last shown is kept in `settings.pane`.
- `Views/AppKitButton.swift`: a `regularPush` style and an `identifier` (the
  heading title buttons carry one, for the script).
- Strings in `Localizable.xcstrings`; `docs/USER_GUIDE.md`; the debug script
  (`Model/DebugSectionOrderCommands.swift`, new); `Scripts/test-app.sh`
  (scenario `sections`).
- No rendering, golden, pipeline-version or catalog file is in the diff.

## Build and tests

| Run | Result |
|-----|--------|
| Baseline `swift build` / `swift test` before any change | clean; 2354 tests in 285 suites (1 known issue) and 163 in 23 suites passed |
| `swift build` | clean, no warnings |
| `swift test` | 2366 tests in 286 suites (the same known issue) and 172 in 24 suites passed |
| `Scripts/build-app.sh` | passed; library Help Book built (59 topics) |
| `Scripts/test-app.sh` (all) | 10 of 10 scenarios passed, about 64 s |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | passed (Swift 6.2.4; `Xcode_26.3.app` is a link to `Xcode-26.3.0.app`). Its warnings are all in `SmartAlbumTests.swift` and `VirtualCopiesTests.swift`, which this branch doesn't touch |

## Acceptance criteria

| AC | Automated test or scripted check (scenario `sections` unless named) | By hand |
|----|----------------------------------------------------------------------|---------|
| AC1 | `theDefaultOrderAndItsSavedNames`, `theSectionsAreNamedAsTheirHeadings`; `expect sectionorder` and `expect sections` on the restored order | |
| AC2 | `aDragMovesRowsBeforeTheDestination` (Effects to the top); the scenario swaps Effects and Presets and reads all 12 headings back once | A drag; the moved sections work as before |
| AC3 | `aMoveLeavesTheEditTheUndoHistoryAndTheCropAlone` (values, undo name and count, catalog writes, crop session); the scenario: folded heading, crop in use, value and Undo's name unchanged | |
| AC4 | `aMoveIsSavedAndReadAtTheNextLaunch`; the scenario relaunches on a second library | |
| AC5 | `restoreDefaultsRemovesTheSavedOrderAndNothingElse`; the scenario clicks Restore Defaults and relaunches | |
| AC6 | The diff: no golden, `PreviewCacheKey`, renderer or catalog file; goldens pass | |
| AC7 | `AdjustSectionOrderTests`: missing middle, missing first, several in a row, unknown, repeated, unreadable, and every case holds all 12 once | |
| AC8 | The scenario's `expect sections`, and two launches that must exit 1 (a wrong order, a wrong Settings pane) | |
| AC9 | `LocalizationTests`, `HelpBookTests`, `Scripts/build-app.sh`; the guide's Adjust tab topic names Settings ▸ Adjust and the heading's menu | |
| AC10 | The scenario: the item chosen from the real menu with Settings closed (General last) and open on General; `expect headingmenu` for all 12 photo headings, and its absence on the grid's Presets, the video tab's Presets, Look, Trim, Audio, and Keywords, Metadata, Contact | A real right-click shows the item; choosing it brings Settings to the front |

R3's other tools were checked once by script, not in the scenario: the spot
tool stays on, the selected mask stays selected, and the Tone Curve channel
(Red) and Color Grading range (Shadows) stay chosen after their sections move.

## Debug script (R8)

`sectionorder set|restore`, `heading press`, `contextmenu heading <name>
[<item>]`, `settings open|close|pane|select|click|buttons|print|snapshot`,
`await settings|sections`, and `expect sections|sectionorder|headingstate|
headingmenu|settings|settingsrow|settingsfocus|settingsenabled|cropping`. The forms are in
`DebugSectionOrderCommands.swift`. An open Settings window is left out of the
script's `window`.

The Settings list's own rows can't be read from the screen (SwiftUI text), so
`expect sectionorder` reads the model the list draws. The pane was looked at in
`settings snapshot` pictures, on macOS 27 in the dark appearance: 12 rows with
no scrolling (content 298 pt, visible 298 pt).

## The design's three unconfirmed points

1. `openSettings` read inside the scroll view: tried once with a temporary
   edit. It did open the window on this Mac. It is still read outside, as the
   design says.
2. A right-click over the heading's AppKit controls: `menu(for:)` at the title
   button, the disclosure triangle and the empty row returns the SwiftUI menu.
   A real right-click is still a check by hand.
3. `contextmenu` and SwiftUI menus: it sees them and runs their items. A
   heading scrolled out of the window gets none, so `contextmenu heading`
   scrolls it into view first.

## Found and fixed while building

- AppKit logged "Application performed a reentrant operation in its
  NSTableView delegate. This warning will become an assert in the future" when
  **Restore Defaults** moved many rows of the list at once (reproduced by a
  scripted click; also with the list's styling and `onMove` removed, one at a
  time). Every row now gets a new identity when the order is replaced as a whole
  (`AdjustSectionOrderModel.replacements`), so the table removes and inserts
  rows and moves none; the selection and the keyboard focus are kept (at first
  the whole list was built anew, which lost the focus: C2). Move Up and Move
  Down never logged it. A drag couldn't be scripted: see the checks below.

## For a person

1. Settings ▸ Adjust: drag a row to the top, to the bottom and one place; the
   row stays selected and the Adjust tab follows at once. Run the app from
   Terminal and see that no "reentrant operation" line appears.
2. Right-click and Control-click a heading, over its title and over the empty
   part of the row: **Reorder Sections…** is last, after a separator. Choose it
   with Settings closed, open on General, and open on Adjust behind the library
   window: Settings comes to the front on Adjust.
3. With keyboard navigation on, Tab goes from the list to the three buttons and
   Space presses one.
4. Look at both Settings panes and a reordered Adjust tab: no clipping, scroll
   bar or empty band in Settings; separators between headings only.

## README

- `README.md` says `Scripts/test-app.sh` runs nine scenarios in about half a
  minute. It now runs ten (adds `sections`), about 64 s here.
- `CLAUDE.md` (the owner's file) also says "nine scenarios": change to ten.

## Design questions and Requirements issues

None open.

For the Ship pass: the video Adjust tab's order on screen is Presets, Look,
Trim, Audio; the PRD's non-goal lists Audio before Trim. The tab is unchanged.

## Review findings

First pass: `code-review.md` (C1, C2) and `review.md` (F1, F2), both of
`2be0a1fd`.

| Finding | Outcome |
|---------|---------|
| C1 / F1 (Should fix, R9) | Fixed. The guide's "Copy and paste adjustments" says the sheet lists the headings in the tab's starting order, whatever order you have given the tab; `CopyRow.tabOrder`'s doc comment says the same. The sheet is unchanged |
| F2 (Nit) | Fixed. The three guide topics say **Settings** ▸ **General** |
| C2 (Nit) | Fixed. `.id` moved off the `List`: the rows' identity now includes `replacements`, and each row is tagged with its section, so the table stays. `settings select` now gives the list the keyboard, `expect settingsfocus` reads it, and scenario `sections` checks it after **Restore Defaults**, and that no "reentrant operation" line was logged |

C2's evidence:

- A standalone copy of the list on macOS 27, two-row swaps and full reversals
  with three different rows selected: new row identities kept the same table,
  the focus and the selection with no warning. `.id` on the `List` lost the
  focus; no new identities logged the warning.
- Scenario `sections` failed before the fix (`expect settingsfocus: expected
  'list', actual '-'`) and passes with it. With the rows' `generation` pinned to
  0 for one run it failed with `the Settings list logs a reentrant operation`,
  so that check is not empty.

Fixes after review take `docs/WORKFLOW.md` step 4's second pass.

### Build and tests after the fixes

| Run | Result |
|-----|--------|
| `swift build` | clean, no warnings |
| `swift test` | 2366 tests in 286 suites (the same known issue) and 172 in 24 suites passed |
| `Scripts/build-app.sh` | passed; library Help Book built (59 topics) |
| `Scripts/test-app.sh` (all) | 10 of 10 scenarios passed, 63 s |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | passed |

## Not filed

- In the debug script, `adjust crop begin` leaves an unnamed Undo step (the
  `adjust` command opens an undo group that nothing registers into). Script
  only; the scenario starts the crop before the edit whose name it checks.
- `sectionorder set` with Settings open needed the same list rebuild as Restore
  Defaults; covered by the fix above.
