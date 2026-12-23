Issue: #432 · Complexity: Routine

# Say LUT, not look-up table, in everything a person reads: status

Owner: swift-macos-engineer. Branch `feature/lut-labels`, from `origin/develop`
at `9834e247`. The issue's body is the requirement; there is no PRD or
`design.md`.

**Status: Done** (criteria 1 to 4; criterion 5 is the product manager's, at
Ship). The owner's finding at sign-off is fixed (below). It changes the UI after
the reviews, so it goes back to the designer, code-reviewer and qa-tester. No
risk area: wording and one inspector row.

States: Not started · In progress · Done · Blocked · Deferred.

## What changed

- `Localizable.xcstrings`: 34 keys renamed, with their English values (four of
  them plural), in place; no old key is left. The Swift literals that are those
  keys changed with them (`Sources/PhotoApp`). The `Table` key is deleted (F1):
  its menu label now uses the `LUT` key.
- `photocli`: the `render` command's summary and its `notRenderedAsEdited`
  message. Debug script: the "no LUT named …" lines, `lutwindow page`
  (`page LUTs`, `page import (N of M LUTs)`), and two `lutwindow` errors.
- `docs/USER_GUIDE.md`: the topic is `### LUTs` (`#luts`), it opens "A LUT
  (look-up table, a `.cube` file) …", and every other mention says LUT.
- Bare "table" meaning a LUT follows, button and placeholder titles included:
  **Add LUTs…** (was Add Tables…), **LUT name**, **Not a readable LUT**
  (confirmed by the designer), and the Adjust group's menu label, **LUT** (was
  Table).

Not changed: identifiers, stored data, edit-stack keys, catalog, goldens,
pipeline version, code comments, String Catalog comments (but the `LUT` key's,
widened as the designer asked), `Logger` messages, test and suite names.

## Review findings

Code review (`code-review.md`): no findings.

Terms review (`review.md`):

| Finding | State | What was done |
|---------|-------|---------------|
| F1 menu label `Table` | Done | Both `LabeledPopUp` titles in `EffectsControls.swift` are `LUT`; the `Table` key is deleted; the `LUT` key's comment covers both uses. No new key (the first version of this file expected one; `LUT` already existed). Nothing else used the key, and no debug-script command, `test-app.sh` scenario or test addressed the menu by that label |
| F2 guide, LUTs topic | Done | "the **LUT** menu lists the LUTs by collection" |
| F3 guide, missing copy | Done | "a note under the **LUT** menu says so, naming the LUT"; the guide has no other "**Table** menu" |

The review's manual checks M1 to M6 are open for a person. M1 was written with
the **LUT** heading still there; see the finding below.

## Owner's finding at sign-off (2026-12-23)

**Finding:** in Effects, the **LUT** heading directly above the "LUT [None]
[Browse…]" row looks odd. **Ruling:** the heading row goes away, and the group's
on/off check box moves onto the LUT menu row. **Done:**

- `EffectsControls.swift`: no `GroupLabel(.lookTable)`. `GroupToggle` ends the
  menu's line, in the headings' check box column (`checkSlot`, then the
  `resetSlot` spacer), in both `ViewThatFits` arrangements; when stacked it stays
  on the menu's line. It is outside `showsTurnedOff`, as before. The row has no
  extra space above it: other sections' first controls sit straight under their
  headings too.
- The row's content takes all the width the check box leaves (not a `Spacer`,
  which would have truncated LUT names that fit).
- `AdjustText.title(.lookTable)` is still "LUT", so undo names, History, the
  check box's VoiceOver label and its tooltips are unchanged. No debug-script
  command or test read the heading.
- Guide: the Adjust tab's paragraph on check boxes and the LUTs topic say where
  the box is.
- No test: layout only, and there is no view-test seam.

Checked with scripted launches on a scratch library (`buttons` positions, in the
current design): the box is in the same column as Vignette's, Grain's and the
Effects heading's, level with the menu; hidden with no LUT; a `click` on it turns
the group off ("Turn on LUT") and on again; a very long LUT name truncates and
leaves the box in place. A copy of the bundle marked as built with the macOS 15
SDK, which `snapshot` can draw, showed the section with no LUT, with Warm, and
with a long name turned off. That is the earlier design, not the one the owner
runs.

**Browse… and the inspector's width.** The box takes 40 pt of the row, so
Browse… drops under the menu sooner. At the default width: with overlay scroll
bars, **None** and **Warm** stay on one row and "Teal and Orange" stacks; with a
scroll bar that takes space (what scripted launches on this Mac get), **None**
and **Warm** stack too. See Design questions.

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

## Build and tests (2026-12-23, after the owner's finding)

- Baseline: `swift build` on the untouched branch, complete.
- `swift test`: 2354 tests in 285 suites passed (1 known issue), and 163 tests
  in 23 suites passed.
- `Scripts/build-app.sh all`: exit 0; 59 help topics (library book), 3
  (importer book).
- `Scripts/test-app.sh --bundle build/Gus.app`: 9 passed, 0 failed.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (Swift 6.2.4),
  `Build complete!`. The first, fuller build's warnings were in test files this
  branch doesn't change.

## Debug-script check

A copy of the development bundle with its own identifier
(`me.sesser.gus.lutcheck`), on a three-photo scratch library, with one readable
and one unreadable `.cube`. Exit 0. Run at `cc74b24a`, before F1 to F3, which
change nothing it read.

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

- Adjust tab ▸ Effects: no **LUT** heading; the row reads **LUT**, menu,
  **Browse…** (beside or under), with the check box at the right once a LUT is
  applied, lined up with Vignette's and Grain's. The row does not crowd the
  **Effects** heading. Turned off, the label and Intensity go gray and the box
  still works. The three tooltips say LUT (`review.md` M1, M2).
- **Adjust** menu: **Import LUTs…**, **Browse LUTs…**.
- A video's **Look** section: **Choose LUT…** and its tooltip.
- **Help**: search "look-up table" and "LUT"; both should find the LUTs topic.

## README

For the product manager at Ship: `README.md` (about lines 76 and 139) and
`docs/SCOPE.md` say "look-up table" for current behavior. Build commands,
requirements and layout are unchanged.

## Design questions

1. **Browse… now sits under the menu more often** (owner's finding, above).
   (a) Accept it: no change; widening the inspector puts it back beside the
   menu. (b) Always put Browse… under the menu: a few lines, and the same
   layout at every width and name. (c) Keep it beside the menu by truncating
   the menu: at the default width with a space-taking scroll bar even "None"
   would be cut. Recommendation: (a).

The Table menu label was ruled **LUT** (`review.md`, F1).

## Requirements issues

1. **History entries saved before this change still read "Look-Up Table".** The
   History panel shows the label stored in `editHistory`, and criterion 3 keeps
   stored data unchanged. New entries read "LUT". Options: (a) leave them: no
   cost; (b) swap the old English label when the panel shows it: a few lines and
   a string match on stored text; (c) a migration that rewrites the labels:
   makes the issue Hard. Recommendation: (a), as the designer's too. With the
   owner.

## Not filed

Nothing.
