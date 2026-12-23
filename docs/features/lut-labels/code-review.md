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
