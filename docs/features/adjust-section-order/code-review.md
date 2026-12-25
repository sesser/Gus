# Adjust tab: choose the order of its sections: code review

Owner: code-reviewer. Date: 2026-12-25. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/adjust-section-order`, `7151dea0`..`2be0a1fd`
(`2432c174`, the design review's file, landed during this pass and changes no
code). Build and tests: `swift build` clean; `swift test` passed, 2366 tests in
286 suites (1 known issue) and 172 in 24 suites. `Scripts/test-app.sh` and the
Xcode 26.3 build were not re-run here (the first launches the app, which is
qa-tester's).

## Verdict

Not quite ready for QA: the code is sound, but the user guide now says something
false about Copy Adjustments (C1). One Should fix, one Nit.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Should fix | `docs/USER_GUIDE.md:1571-1572`; `Sources/PhotoCore/Edits/CopyAdjustments.swift:57-58` | The guide says the Copy Adjustments sheet lists the headings "in the tab's order", and `CopyRow.tabOrder`'s doc comment says the same. The sheet keeps its fixed order (PRD non-goal), from `tabOrder`. Also the design review's F1. | Move Effects to the top in Settings, then open Copy Adjustments: Effects is still last, against what the guide says. | R9 |
| C2 | Nit | `Sources/PhotoApp/Views/AdjustSettingsPane.swift:48` | `.id(order.replacements)` replaces the `NSTableView`, so a list that had keyboard focus loses it. The selected row is kept. | Click a row, click Restore Defaults (a click does not take focus from the list), press an arrow key: nothing moves until the list is clicked or tabbed to again. Seen in a standalone copy of the list: after the rebuild the window's first responder is the window itself. | design §3.3 |

## Questions

For the product manager (wording only, no behavior): the PRD's video non-goal
lists "Presets, Look, Audio and Trim"; the tab, which this branch does not
change, shows Presets, Look, Trim, Audio.

## The table rebuild and drag (checked separately)

A standalone SwiftUI program with the same bordered `List`, `onMove` and `.id`,
on this Mac (macOS 27):

- Two rows changing places in one update (Effects and Presets swapped, then
  restored) without the `.id` change logged "Application performed a reentrant
  operation in its NSTableView delegate", both times. With it, no warning. So
  the change removes the batch update that causes the warning; it does not hide
  a message.
- Every single-row move (all source and destination pairs), which is what Move
  Up, Move Down and a one-row drag do to the data, logged nothing. The list
  allows one selected row, so a drag cannot move several.
- The real drop handler could not be driven (a made-up drag is refused), so a
  real drag stays a check by hand (`status.md`, For a person 1).
- Both paths that replace the whole order (`set`, `restoreDefaults`) raise
  `replacements`; nothing else changes several places at once.

## Checked and fine

- R7/AC7: `AdjustSectionOrder(saved:)` handles missing (middle, first, several),
  unknown, repeated and unreadable values as written; the tests expect the right
  results. Saved names and the keys `adjust.sectionOrder` and `settings.pane`
  are generic.
- R3/AC3: the `ForEach` is identified by section, and the optional separator
  does not shift a section's place in its row, so view state moves with it.
  Crop, spot and mask sessions live in the editor. Nothing ends a session when
  the library window stops being key.
- R10: the environment action is set only around the loupe's photo sections; the
  `SectionHeader`s of the video tab, the grid and the Info tab never see it, and
  no section nests another heading.
- AC6: no rendering, golden, pipeline-version or catalog file in the diff.
- `AppKitButton`: `.push`, `.toggle` and `.borderless` keep their fonts and
  sizes; the new identifier is nil for every button but heading titles. The
  `CropControls`, `MasksSection` and `PresetsSection` edits swap a literal for
  the same catalog key.
- `ScratchLibrary`: the injected `MemoryDefaults` keeps tests off the standard
  domain; `LibraryModel`'s default argument is what the app uses.
- Debug code: `DebugSectionOrderCommands.swift` is wrapped whole in
  `#if DEBUG_SCRIPT`, and only guarded files refer to it. Leaving the Settings
  window out of `DebugScript.window` changes nothing for existing scripts.
- `Scripts/test-app.sh`: the new scenario uses its own libraries, restores the
  order at its start, and has the two runs that must fail (AC8). Read, not run.
- Concurrency: the model is `@MainActor`; no new tasks, shared state or undo
  registration.
- Strings are in the catalog; `LocalizationTests`, branding and Help Book tests
  pass. Nothing tailored to macOS 15.
- Settings selection is cleared when the window closes: `onDisappear` fires on
  close in a standalone `Settings` scene (design §3.2).
- The list's rows stay 24 pt at all three sidebar icon sizes, so all 12 fit
  (same standalone list).
- Determinism: no claim is made in `status.md`. The new unit tests are pure or
  use their own `MemoryDefaults`; the one async test waits on conditions.

## Not filed

- `CLAUDE.md` and `README.md` say `Scripts/test-app.sh` runs nine scenarios;
  it runs ten. The README is Ship's; `CLAUDE.md` is the owner's.
- `docs/SCOPE.md:1173` describes the Copy Adjustments sheet as "in the tab's
  order"; for the product manager at Ship.
- `DebugLensCommands.window` does not exclude the Settings window: script only,
  and the library window is found first.
- An order moved back to the default by hand stays saved, with Restore Defaults
  dimmed: it differs only if a later build changes the default order.
- The new script commands wait fixed times after a click or a row selection, as
  other script commands do.

## Follow-up

Second pass, 2026-12-25: `2be0a1fd`..`d2c36c15` (`6821b80c`, the design
review's confirmation, changes only `review.md`). `swift build` clean; `swift
test` passed, 2366 tests in 286 suites (1 known issue) and 172 in 24 suites.

**Verdict: ready for qa-tester.** C1 and C2 are fixed; no new findings.

| Finding | State | Commit | Checked |
|---------|-------|--------|---------|
| C1 | Fixed | `bbdceac0` | The guide and `CopyRow.tabOrder`'s doc comment now say the sheet keeps the tab's starting order. The Swift change is the comment only, so the sheet behaves as before. |
| C2 | Fixed | `333d2214` | The `List` keeps its identity; only the rows change theirs, and each is tagged with its section. Evidence below. |

The design review's F2 (same commit as C1) is guide text only: **Settings** ▸
**General** in the three topics, and both settings named there are on that pane.

C2's evidence, run in a throwaway clone of the branch:

- Scenario `sections` passes on the branch.
- With the pane of `2be0a1fd` put back under the new script, it fails:
  `expect settingsfocus: expected 'list', actual '-'`.
- With the rows' `generation` pinned to 0, it fails: `the Settings list logs a
  reentrant operation`. Both checks therefore test what they name.
- A temporary probe (an arrow-key command and one more scenario, not on the
  branch) passed with no such line: four different rows selected across
  `sectionorder set` and Restore Defaults kept their selection and the focus,
  the arrow keys then moved from the selected row, Move Up and Move Down worked
  on the new row identities, and three replacements in a row did too.
- A drag and Move Up / Move Down leave `replacements` alone, so row identities
  do not change under `.onMove`. A real drag is still a check by hand
  (`status.md`, For a person 1).

The new debug pieces (`expect settingsfocus`, `settings select` focusing the
list) are inside the file's `#if DEBUG_SCRIPT`; the one non-debug change is in
the pane itself.
