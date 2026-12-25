# Adjust tab: choose the order of its sections (design review)

Issue: #436
Date: 2026-12-25
Reviewed: branch `feature/adjust-section-order` against `design.md` (with its
revision and section 4.1) and the PRD's R1–R10 / AC1–AC10. Source review only:
nothing was built or run.

## Verdict

**Pass, with the checks by hand below (M1–M4) and S1 still to run.** F1 and F2
are closed and there is no new finding (see **Confirmation of the fixes**).

The first pass found one fix needed (F1, user guide). The UI matches the design: two system
Settings panes, a system `List` with `onMove`, Move Up, Move Down and Restore
Defaults, and **Reorder Sections…** on the 12 photo headings only. Nothing
custom was built where the design asked for a system component. No Design
questions and no Requirements issues.

## Confirmation of the fixes

Date: 2026-12-25. Source review only; the script results are the engineer's, from
`status.md`.

| Finding | State | Seen |
|---------|-------|------|
| F1 | Closed | The guide's "Copy and paste adjustments" says the sheet lists the headings "in the tab's starting order, whatever order you have given the tab"; the `CopyRow.tabOrder` doc comment says the same |
| F2 | Closed | "Importing from a card or folder", "Titles, descriptions and contact details" and "XMP sidecars" say **Settings** ▸ **General** |

**Restore Defaults and the list (code review's C2).** Matches design section 3,
no new finding. The `List` is no longer rebuilt; each row's identity includes
`order.replacements` and each row is tagged with its section.

- Selection (§3.2): the selection is the section, not the row's identity, so it
  outlasts the new rows. Scenario `sections` reads `settingsrow effects` and the
  matching button states after **Restore Defaults**.
- Focus: the same table stays, so it keeps the keyboard and the arrows go on
  working. The scenario checks `settingsfocus list`. This closes the lost focus
  noted under **Not filed** in the first pass.
- **Move Up** and **Move Down** (§3.3): a move does not change `replacements`, so
  rows keep their identity; the dimming rules are as before.
- Drag (§3.2): `onMove` is unchanged and still selects the moved section.
- M1–M4 and S1 are unchanged. S1 is not in scenario `sections` yet, so it is
  still qa-tester's to script.

## Findings for the engineer

Both closed; the text below is the first pass's.

**F1. The user guide now says something false about Copy Adjustments.**
`docs/USER_GUIDE.md`, "Copy and paste adjustments": the sheet lists **Crop &
Straighten** "and the Adjust tab's headings in the tab's order". The sheet keeps
its own fixed order (PRD non-goal; `CopyRow.tabOrder`), so after a reorder the
two differ, and R9 asks that the guide state no position as fixed or following
when it does not. Say it lists them in the tab's starting order, whatever order
you have given the tab. `design.md` section 8 missed this sentence. The doc
comment on `CopyRow.tabOrder` ("in the order the tab shows them") is stale for
the same reason; correct it in the same change.

**F2 (Nit). "Settings" now has two pages.** The guide says to turn card-import
opening and sidecar writing off in **Settings** (three topics: "Importing from a
card or folder", "Titles, descriptions and contact details" and "XMP
sidecars"). Settings reopens on the page last used, which may be **Adjust**.
Write **Settings** ▸ **General**.

## Design requirements

| Design | Requirement | Result |
|--------|-------------|--------|
| §2 | `TabView` with `Tab` in the `Settings` scene; General (`gearshape`), then Adjust (`slider.horizontal.3`) | Pass |
| §2 | Reopens on the pane last used; General with none (`settings.pane`) | Pass |
| §2 | Both panes 480 pt, each its own height; General's content unchanged | Pass in source; look: M4 |
| §2 | Window titled by the pane, minimize and zoom dimmed (system's) | Needs manual check (M4) |
| §3.1 | Leading `VStack`, 20 pt padding, caption explanation above, 12 pt and 8 pt gaps, Restore Defaults trailing | Pass |
| §3.2 | System `List`, single selection, `.bordered`, `onMove`; no icons, grips or alternating rows; no bounce | Pass |
| §3.2 | All 12 rows without scrolling (300 pt frame; engineer measured 298 pt of content) | Pass |
| §3.2 | Names from the headings' own function (`AdjustText.heading`), no second copy | Pass |
| §3.2 | A moved row stays selected (drag, buttons, Restore Defaults) | Pass; drag itself: M1 |
| §3.2 | Nothing selected when the pane opens | Needs check (S1): rests on `onDisappear` firing |
| §3.3 | Regular push buttons; Move Up dimmed with no selection or on the first row, Move Down with none or on the last | Pass |
| §3.3 | No custom shortcuts, row menu or menu bar items | Pass |
| §3.3 | Keyboard path: Tab to list and buttons, Space presses | Needs manual check (M3) |
| §3.4 | Restore Defaults: no ellipsis or confirmation, dimmed at the default, removes the saved key, changes nothing else | Pass |
| §3.5 | No undo registration | Pass |
| §4 | Tab drawn from the saved order, identified by section; separators between neighbors only; no animation or scrolling | Pass |
| §4 | Open state, tools and selections survive a move (engineer's scripted checks) | Pass |
| §4.1 | Item on the 12 photo headings only, through an environment action; none on video, grid or Info headings | Pass |
| §4.1 | Last, after its own separator; rest of the menu unchanged; U+2026, no symbol or key, never dimmed | Pass |
| §4.1 | One SwiftUI `.contextMenu` on the row; no `NSMenu` on the header's AppKit controls | Pass; real right-click: M2 |
| §4.1 | Sets the pane, then `openSettings`, read outside `AppKitScrollView`; no private selector or `SettingsLink` | Pass; bringing to front: M2 |
| §5 | The eight strings and their comments exactly as listed | Pass |
| §6 | List labeled `Adjust tab sections`; buttons named by title and dimmed; no meaning from color or motion | Pass in source |
| §7 | Script reaches items 1–8; the Settings window is left out of `window` | Pass |
| §8 | Guide: starting order, Settings ▸ Adjust, both buttons, Restore Defaults, scope, the heading menu; two position claims dropped | Pass (F1 closed) |

## Acceptance criteria

| AC | Result |
|----|--------|
| AC1, AC2, AC4, AC5 | Pass (model and scripted scenario `sections`); a drag: M1 |
| AC3 | Pass |
| AC6, AC7 | Code review's and QA's; the order type places missing, unknown, repeated and unreadable entries as R7 says |
| AC8 | Pass (scenario, including the two launches that must fail) |
| AC9 | Pass (F1 closed); terms match the UI |
| AC10 | Pass for the scripted parts; the by-hand part: M2 |

## The design's three unconfirmed points

Settled as `status.md` records them: the menu opens from the title, the triangle
and the empty row (`menu(for:)`), the script sees and runs SwiftUI menu items,
and `openSettings` worked even inside the scroll view (still read outside, as
designed). Only a real right-click remains (M2).

## For qa-tester to script

- **S1.** On Settings ▸ Adjust: `settings select effects`, switch to General and
  back, `expect settingsrow -`. Then select again, `settings close`, `settings
  open`, `expect settingsrow -`. A failure is a finding against §3.2.

## Manual checks

- **M1.** Settings ▸ Adjust: drag a row to the top, to the bottom and by one
  place. It stays selected and the Adjust tab follows at once. Run from
  Terminal: no "reentrant operation" line.
- **M2.** Right-click and Control-click a photo heading, on its title and on the
  empty part of the row: **Reorder Sections…** is last, after a separator.
  Choose it with Settings closed, open on General, and open on Adjust behind the
  library window: one Settings window comes to the front on Adjust.
- **M3.** With keyboard navigation on: Tab reaches the list, then the buttons;
  arrows pick a row; Space presses.
- **M4.** Both Settings panes: titles follow the pane, no clipping, scroll bar
  or empty band. A reordered Adjust tab: separators between headings only.

## Not filed

- An order moved back to the default by hand stays saved, with Restore Defaults
  dimmed. A later build's new section is still placed by R7.

## What works and should not change

The single `heading(_:)` name source, identity by section in the inspector, the
environment action that keeps the menu item off other headings by default, and
the plain system list.
