# Say LUT, not look-up table, in everything a person reads: code review

Owner: code-reviewer. Date: 2026-12-23. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/lut-labels`, 9834e247..032d5b49 (#432; the issue's body is
the requirement). Build and tests: `swift build` clean; `swift test --filter`
for `LocalizationTests`, `InAppHelpTests`, `DegradedRenderTextTests`,
`DegradedRenderTests`, `BrandingTests`, `GoldenTests`, `MissingLookTable`,
`LookTable` and `Video`: 213 tests in 29 suites and 10 tests in 3 suites passed.
The RAW decode goldens were skipped (made on another macOS build; the branch
changes no rendering). The full `swift test`, `Scripts/build-app.sh all` and
`Scripts/test-app.sh` are the engineer's runs in `status.md`, not rerun here.

## Verdict

Ready for the designer's terms check, then QA. I found nothing to fix.

## Findings

None.

## Questions

Both are already in `status.md`; neither is a defect in the diff.

- Designer: the **Table** menu label under the **LUT** heading (the issue leaves
  it to the designer). The guide names the label twice, so a change to it takes
  the guide with it.
- Owner: History entries saved before this change keep "Look-Up Table", because
  the panel shows the stored label and criterion 3 keeps stored data unchanged.

## Checked and fine

- String Catalog, compared structurally with the base: valid JSON, no duplicate
  key, 2143 entries before and after, 34 removed and 34 added in the same
  positions. No other entry changed. Comments and other metadata, translation
  state, plural variations (four) and format specifiers are unchanged.
- Each of the 34 new keys has a matching Swift literal, including the
  interpolated ones, and no old key is still used as a literal. Every row of the
  issue's wording table is applied.
- Leftovers, over all tracked files outside tests and historical docs: no
  spelled-out term in a catalog value or a UI, `photocli` or debug-script
  literal; no "an LUT" or "a LUTs". The bare "table" strings left are the camera
  correction tables, the **Table** menu label and non-LUT code.
  `PreviewService.summary` reaches only `Logger.notice`.
- Scope: no identifier, stored edit-stack key, migration, golden, pipeline
  version, `Logger` text, `README.md`, `docs/SCOPE.md` or archive doc changed.
- Tests: `DegradedRenderTextTests` and `DegradedRenderTests` assert the new
  wording, the latter tighter than before (`its LUT` with and without a
  library).
- The two new guards fail on the base (its catalog and guide spell the term out
  many times). Each reads one source file and applies a regular expression, with
  no shared state, timing or order dependence, so they are deterministic by
  structure. The guide test's exact opening sentence is the owner's ruled
  wording, not incidental text.
- `docs/USER_GUIDE.md`: the only heading change is `### LUTs`, both links are
  `(#luts)` and none points at the old slug, the `<!-- -->` marker lines are
  identical to the base, the term is spelled out once, and the book tests pass.
- Debug script: nothing in `Scripts/`, `.claude/rules/` or the guide matches on
  a renamed title or printed line.
- Commits `cc74b24a` and `032d5b49` are signed.

## Not filed

- `DebugScript.swift:293` leaves out a window titled "LUTs", but no window has
  that title (the browser is a sheet): a condition that did nothing before the
  rename too, and was renamed consistently.
- The new guards cover the catalog and the guide; the `render` summary and the
  debug-script lines are not pinned by a test (checked by search here).
- `CLAUDE.md` still says "look-up table" in three places: contributor guidance,
  outside the issue's scope.
- Three `Logger.error` messages and `PreviewService.summary` still say "look-up
  table": log text, outside the ruled scope.

## Follow-up

No code-review findings to confirm.

## Second pass

2026-12-23. Reviewed `335e67b9` only (the fixes for `review.md` F1 to F3);
`f59e5ee6` before it adds review files only. `swift build` complete;
`swift test --filter 'LocalizationTests|InAppHelpTests|Help|Guide|BrandingTests'`:
69 tests in 7 suites passed. The full suite, `Scripts/build-app.sh all` and
`Scripts/test-app.sh` are the engineer's runs after the fix.

No findings. Ready for QA.

- F1: both `LabeledPopUp` titles are `LUT`. No `"Table"` literal is left in
  `Sources/`, and nothing in `Scripts/`, `Tests/`, `.claude/rules/` or the debug
  script addresses the menu by that label.
- String Catalog, compared structurally with the parent: valid JSON, no
  duplicate key, 2143 entries to 2142. Only `Table` is removed, none is added,
  and the one changed entry is the `LUT` key's comment (the designer's text).
  Order and top-level fields are unchanged.
- F2 and F3 read as the designer wrote them. Headings, `<!-- -->` marker lines
  and links are identical to the parent, and no "**Table** menu" is left.
- The rest of the commit is `status.md`. No other file changed, and the commit
  is signed.

## Third pass

2026-12-23. Reviewed `4459c91f` only (the owner's finding at sign-off: no
**LUT** heading, its check box on the menu's row). `swift build` complete;
`swift test --filter 'LocalizationTests|InAppHelpTests|Help|Guide|BrandingTests|LookTable|AdjustmentParameterTests'`:
84 tests in 11 suites and 6 tests in 1 suite passed. The full suite,
`Scripts/build-app.sh all` and `Scripts/test-app.sh` are the engineer's runs.
The app was not launched, so the layout is judged from the code.

The code and the guide do what the owner ruled. One nit, in `status.md`.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Nit | `docs/features/lut-labels/status.md:158` | The check to run in the app says "Turned off, the label and Intensity go gray". | The **LUT** label is always secondary (`LabeledPopUp` declares `groupIsOn` and never reads it), and so is Intensity's (`AdjustControls.swift:293`). Turned off, only the Intensity value goes secondary and its fill hides, and at the default 100 there is neither a fill nor a primary value to change. A person following the line sees nothing go gray and may report a bug. Behavior is as before this commit. | |

Checked and fine:

- `GroupToggle(.lookTable)` is outside both `showsTurnedOff` modifiers, so a
  turned-off group can be turned back on. The one on the `LabeledPopUp` sets the
  environment only and disables nothing.
- Its column matches `GroupLabel`'s: `checkSlot`, then a `resetSlot` spacer, no
  spacing between, 4 pt before. With no LUT the box is hidden and the slot stays,
  so choosing a LUT does not move the row.
- Both `ViewThatFits` arrangements use the one `menuRow` helper. The check box
  holds no state of its own (it reads the editor), so a change of arrangement
  loses nothing.
- `maxWidth: .infinity` leaves the row's ideal width as its content's, so
  `ViewThatFits` still chooses by the menu's title and Browse….
- `details` carries the same captions, sliders and pop-up as before, turned-off
  look included.
- The box is an `AppKitCheckbox` with the same VoiceOver label ("LUT") and
  tooltips. `AdjustText.title(.lookTable)`, undo names and History labels are
  unchanged, and nothing else showed a `GroupLabel` for this group.
- No UI string added or removed. The catalog comment on `LUT` ("Adjust tab group
  and the label of its menu; also an undo action name") still holds.
- `docs/USER_GUIDE.md`: both sentences match the layout; no heading, link or
  marker line changed, and the book tests pass.
- The commit is those two files and `status.md`, and it is signed.

Not filed:

- `menuRow`'s check box and `resetSlot` spacer repeat the trailing column of
  `GroupLabel`; `LensCorrectionGroupView` writes it out the same way.

## Fourth pass

2026-12-23. Reviewed `34f09b8b` only (`review.md` F4, Browse… always under the
menu, and C1). `swift build` complete;
`swift test --filter 'LocalizationTests|InAppHelpTests|BrandingTests|LookTable'`:
49 tests in 6 suites and 6 tests in 1 suite passed. The full suite,
`Scripts/build-app.sh all` and `Scripts/test-app.sh` are the engineer's runs.
The app was not launched, so the alignment measurements in `status.md` are the
engineer's.

No findings. Ready for QA.

- C1: **Fixed** in `34f09b8b`. The line now says the photo shows without the LUT,
  the box stays usable, and at Intensity 100 the box may be the only thing that
  changes in the inspector, which matches the code.
- F4: the `ViewThatFits` is now the designer's `VStack`. The inset,
  `InspectorMetrics.labelWidth + InspectorMetrics.gap` (86), is built from the
  two constants `LabeledPopUp` uses to place its content, and `menuRow` adds
  nothing before that. `AdjustView.swift:350` insets to the control column the
  same way. No literal to drift.
- No comment or code for the two arrangements is left, and `browseButton` and
  `menuRow` are both still used.
- `menuRow` and `details` are untouched by the diff, so the check box, both
  `showsTurnedOff` modifiers and the missing-LUT note are as the third pass
  found them.
- The commit is `EffectsControls.swift` and `status.md`, and it is signed.

Not filed:

- `menuRow` has one caller now, so its `content` closure could be inlined; the
  designer asked for it to stay as it is, and nothing is wrong with it.
