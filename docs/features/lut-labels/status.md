Issue: #432 · Complexity: Routine

# Say LUT, not look-up table, in everything a person reads: status

Owner: swift-macos-engineer. Branch `feature/lut-labels`, from `origin/develop`
at `9834e247`. The issue's body is the requirement; there is no PRD or
`design.md`.

**Status: Done** (criteria 1 to 4; criterion 5 is the product manager's, at
Ship). Next: code-reviewer and the designer's terms check, then qa-tester. No
risk area: wording only.

States: Not started · In progress · Done · Blocked · Deferred.

## What changed

- `Localizable.xcstrings`: 34 keys renamed, with their English values (four of
  them plural), in place; no old key is left. The Swift literals that are those
  keys changed with them (`Sources/PhotoApp`).
- `photocli`: the `render` command's summary and its `notRenderedAsEdited`
  message. Debug script: the "no LUT named …" lines, `lutwindow page`
  (`page LUTs`, `page import (N of M LUTs)`), and two `lutwindow` errors.
- `docs/USER_GUIDE.md`: the topic is `### LUTs` (`#luts`), it opens "A LUT
  (look-up table, a `.cube` file) …", and every other mention says LUT.
- Bare "table" meaning a LUT follows, button and placeholder titles included:
  **Add LUTs…** (was Add Tables…), **LUT name**, **Not a readable LUT**. The
  Adjust group's **Table** menu label is unchanged (Design questions).

Not changed: identifiers, stored data, edit-stack keys, catalog, goldens,
pipeline version, code and String Catalog comments, `Logger` messages, test and
suite names.

## Acceptance criteria

| # | State | Test or check |
|---|-------|---------------|
| 1 | Done | `LocalizationTests.noUIStringSpellsOutLookUpTable` (new: every catalog key and English value), `everyUIStringHasACatalogEntry`, `everyCatalogEntryHasAnEnglishValueWithMatchingArguments`; `DegradedRenderTextTests`; `DegradedRenderTests` (the `render` message, with and without a library); the leftover grep below |
| 2 | Done | `InAppHelpTests.lookUpTableIsSpelledOutOnce` (new); the book tests, which fail on a link to a missing topic; `Scripts/build-app.sh all` built both books and `luts.html` |
| 3 | Done | The diff touches no catalog, migration, edit-stack, preview or golden file; `GoldenTests` pass |
| 4 | Done | See Build and tests |
| 5 | Deferred (Ship) | See README |

The two new tests are deterministic by structure: each reads one file from the
source tree and runs a regular expression on it, with no shared state, timing or
order dependence.

## Build and tests (2026-12-23)

- Baseline: `swift build` on the untouched branch, complete.
- `swift test`: 2354 tests in 285 suites passed (1 known issue), and 163 tests
  in 23 suites passed.
- `Scripts/build-app.sh all`: exit 0; 59 help topics (library book), 3
  (importer book).
- `Scripts/test-app.sh --bundle build/Gus.app`: 9 passed, 0 failed.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (Swift 6.2.4),
  `Build complete!`. Its warnings are in test files this branch doesn't change.

## Debug-script check

A copy of the development bundle with its own identifier
(`me.sesser.gus.lutcheck`), on a three-photo scratch library, with one readable
and one unreadable `.cube`. Exit 0.

- `menuitems LUT`: **Adjust ▸ Import LUTs…** and **Browse LUTs…** (printed as
  disabled: a shell launch has no key window).
- `expect undo LUT` after `lut Warm`: ok.
- Activity: `[Import LUTs] Imported 1 LUT.`
- Sheet snapshots read: **Import LUTs** with **Not a readable LUT**; **Manage
  LUTs** with **Add LUTs…** and "Photos that use a removed LUT keep their look."
- Not covered: the inspector's **LUT** heading (the snapshot leaves the pane
  blank), tooltips, the video **Choose LUT…** button, plural forms above one.

`DebugScript.swift`'s window filter compares against the renamed
`String(localized: "LUTs")` key. No `test-app.sh` scenario names a LUT title.

## Leftover "look-up table"

```zsh
git grep -niE 'look[- ]?up[ -]?table' -- Sources Tests Scripts docs/USER_GUIDE.md ':!Sources/CLibRaw' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|"comment" :)'
```

80 lines, none of them visible text:

| Lines | What | Why it stays |
|-------|------|--------------|
| 27 | `comment:` arguments of `String(localized:)` and `Text` | String Catalog comments |
| 12 | `lookUpTable`, `leaveOutLookUpTable`, `presetPackTool.lookUpTable` | identifiers |
| 4 | `Self.log.error` (3) and `PreviewService.summary`, whose only caller is `Self.log.notice` | log messages |
| 36 | `Tests/` | test and suite names, test data, identifiers, the two new tests that search for the term |
| 1 | `docs/USER_GUIDE.md`, LUTs topic | the one spelled-out mention (owner ruling) |

"Lookup table" in the math sense (lens kernels, `EmbeddedLensTests`) is a
different thing. The camera "table" in the lens-correction captions and guide is
the maker's correction data, not a LUT.

## To check in the bundled app

- Adjust tab ▸ Effects: the group heading reads **LUT**; its menu label still
  reads **Table**; the menu's and **Browse…**'s tooltips say LUT.
- **Adjust** menu: **Import LUTs…**, **Browse LUTs…**.
- A video's **Look** section: **Choose LUT…** and its tooltip.
- **Help**: search "look-up table" and "LUT"; both should find the LUTs topic.

## README

For the product manager at Ship: `README.md` (about lines 76 and 139) and
`docs/SCOPE.md` say "look-up table" for current behavior. Build commands,
requirements and layout are unchanged.

## Design questions

1. **The Adjust group's Table menu label**, under a heading that now reads LUT
   (issue: the designer's call). (a) Keep **Table**: no change, but it is the one
   place the app still calls a LUT a table. (b) **LUT**: two literals, one new
   catalog key and two guide mentions; it repeats the heading, and matches the
   video's "LUT: Name". Recommendation: (b).

## Requirements issues

1. **History entries saved before this change still read "Look-Up Table".** The
   History panel shows the label stored in `editHistory`, and criterion 3 keeps
   stored data unchanged. New entries read "LUT". Options: (a) leave them: no
   cost; (b) swap the old English label when the panel shows it: a few lines and
   a string match on stored text; (c) a migration that rewrites the labels:
   makes the issue Hard. Recommendation: (a).

## Not filed

Nothing.
