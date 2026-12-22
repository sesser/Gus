Issue: #396 · Complexity: Hard

# Older builds strip newer parameters inside a known adjustment: status

Owner: swift-macos-engineer. Branch `bug/adjustment-unknown-keys`, from
`origin/develop` at `06ace366`.

**Status: Done** (code review's C1 to C5 fixed; see Review findings).
Next: code-reviewer's short third pass, then qa-tester. No UI was changed, so there
is no design review. Three questions for the owner below; none blocks.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce.** Give a photo a stack whose adjustment holds a
parameter this build has no name for, as a newer build would (`tone` with
`contrast` and `laterAmount`). Open the photo, move any slider, and read the
stack back.

**Expected** (owner's ruling, 2026-12-22). The older build keeps the parameter
and writes it back untouched. It can edit the photo and renders without it, as
it already does for whole adjustments it doesn't know.

**Actual** (`origin/develop`). `laterAmount` is gone after the save, whatever
was edited. `photocli develop` did the same, and so did renaming a preset.

**Root cause.** `Adjustments` read each operation of a known kind into typed
values (`Adjustments.read`) and `editStack` built a new operation from those
values. A name no module asked for was never looked at, so nothing noticed
it. Only whole operations (an unknown kind or a newer `kindVersion`) had
somewhere to go (`preserved`).

`machineLearning` on noise reduction was added this way: commit `35fa3061`
(2026-11-05) added it to kind `noiseReduction` with no new `kindVersion`. A
build from before that commit strips it. Nothing here can change those builds.

**Tests that fail without the fix.** `UnknownParameterTests` and
`AdjustmentEditorTests/aLaterBuildsParameterSurvivesEveryEdit`; see Tests.

## What changed

- `Edits/Adjustments.swift`: `unknownParameters`, the parameters of each known
  kind this build has no name for, read with the stack and merged back by
  `editStack`. It is held on `Adjustments`, not in the modules, so code that
  replaces a whole module (`values.tone = Tone()`) can't lose it. Known names
  come from the existing `parameterDescriptions` (`knownParameterNames`).
- `Edits/AdjustmentEdits.swift`: `--reset kind` and `--reset all` keep them.
- `Edits/AdjustmentPresets.swift`: a stored preset keeps its own when it is
  saved again or exported.
- `Edits/Adjustments.swift`, `LensCorrections.swift`: `ParameterValues` can
  report which names a module asks for, for the rule's test.
- `docs/USER_GUIDE.md`: a paragraph under the Adjust tab's presets topic.

No migration, no pipeline version bump, no golden changed.

## Decisions

The rule: **an unknown parameter belongs to the photo it is on.** Nothing this
build does removes it, changes it or copies it to another photo. That is
already the rule for unknown operations (`preserved`).

| Case | What happens | Why |
|---|---|---|
| Edit of the same or another adjustment, undo, redo, History | Kept | The ruling. Undo and History restore the stored stack |
| Group turned off and on | Kept, and off or on with the group | The operation has one `isEnabled` |
| Reset of a heading, Reset All Adjustments, `photocli --reset` | Kept; everything known goes to its default | As Reset All already keeps unknown operations. See Q1 |
| Reset of a group that is **off** | Kept, and stays off | Turned on, it would start to apply in the newer build. Using a control of the group turns it on, as always |
| Group left with only unknown parameters | The inspector shows it as unedited: no check box, no reset, not dimmed | Nothing here can be seen or changed |
| Paste, or a preset applied | The target keeps its own; the source's are not brought | This build can't tell whether one makes sense on another photo. See Q1 |
| A paste or preset with no values for a group | As a reset: off stays off | Same reason |
| New preset from a photo | Leaves them out | A copy between photos |
| Stored preset renamed, moved, regrouped, exported or imported | Keeps its own, for the groups it carries | It is the preset's own data |
| A video's look replaced or removed | Go with the look | A look is replaced whole (video looks R10); a module left without its look makes the video uneditable |
| Masks, spots, video trim, look header and sound | No change: an unknown key already makes the stack unreadable, never written over | Existing strict readers; nothing is lost |
| Camera profile reference | No change: its parameters are kept whole, and Reset All removes it | Existing rule; no build writes one |

**Render hash.** Unknown parameters are in it, as unknown operations are.
`EditStack.renderHash` is unchanged and always hashed every stored parameter,
so no existing stack's hash changes, with or without unknown ones. A change
that changes nothing keeps the stored stack as it is (see Behavior notes). Leaving
them out would have changed the hash of stacks that have them. A side effect:
such a photo, once opened, has the hash the catalog holds; before, the editor
computed another one.

**`photocli develop --reset all`** used to write an empty stack, which also
dropped whole operations of a newer build. It now leaves what Reset All
Adjustments leaves. For a stack this build understands the result is the same
as before (empty), videos included.

**`--reset all` on a video:**

| The video has | What is left |
|---|---|
| Only edits this build knows | Nothing, as before |
| This build's look, with unknown parameters in its modules | Nothing: a look goes whole |
| A look (of any version), and any operation this build doesn't know other than a trim or sound: a newer `videoLook`, an unknown adjustment, a newer version of a known one | The look and every adjustment, unchanged. Nothing tells which belong to the look, and neither can be stored without the other (C1, C4). This build's trim and sound go |
| No look, and a trim or sound this build doesn't know | That trim or sound |

The cost: an unknown operation that has nothing to do with the look keeps the
look too. A stack that already broke the rule (an adjustment and no look)
keeps only what this build doesn't know, so it can still break it.

A video left with something this build doesn't know stays uneditable here, as
it was before the command. The old result, the empty stack, made it editable
by deleting the later build's edits. Naming an adjustment (`--reset tone`)
still resets it, in a later build's look too: that is what was asked for.

## Review findings

`code-review.md` (`17f36740`).

| # | State |
|---|---|
| C1 (Should): `--reset all` kept a later build's video look without its modules | Fixed: the look stays whole (`EditStack.unknownContent`). Test: "photocli develop --reset all keeps a later build's look whole…", through `EditStack.applying`. |
| C2 (Nit): `--reset all --set` could store a value turned off and report success | Fixed: after a reset of a module or of everything, a value set is compared with the reset module, not with the photo before. This also fixes `--reset tone --set …`, which did the same on `develop` without unknown parameters. Test: "After a reset, setting the value a turned-off module had turns it on…". |
| C3 (Nit): the rule test missed a parameter read only as a fallback | Fixed: each module is also read with no parameters. |
| C4 (Should): C1's split still happened when the later build left the look's own operation at version 1 | Fixed as suggested. Tests: "--reset all keeps a look whole beside an adjustment this build doesn't know" (an unknown kind, and a newer version of a known one), and "--reset all never leaves a video an adjustment without its look…", which tries all 324 mixes of look, trim, sound, known and unknown adjustments: every stack that follows the look rule still does after the reset, and no operation this build doesn't know is lost. |
| C5 (Nit): with an old machine learning decoder choice, a value set after a reset could stay off | Fixed, not as suggested: a module given a value after a reset is now turned on by name, not by a comparison. Comparing typed values would have brought back the 8 cases below, because an old decoder choice reads as machine learning on until `rawDecode` is reset. Test: "With an old machine learning decoder choice too…". |

With the tests in place and the sources of `17f36740`, both new tests failed
(4 issues, 18 tests run). With the reviewer's example in `Grain` (`size` falling
back to `scale`), the rule test now fails; the review records that it passed
before.

For the second pass, the four new tests (22 run in all) failed on the sources of
`27acafa3` with 82 issues.

### Behavior notes

From the reviewer's comparison of 40,000 random cases with `develop`:

- **Better than `develop`.** In 8 cases with an old machine learning decoder
  choice and Noise Reduction off, resetting `rawDecode` turned Noise Reduction
  on. It now stays off, and the C5 test checks it.
- **`--reset all` with nothing to reset rewrote the stack in another order, so
  its render hash changed.** New on this branch for `--reset all`: `develop`
  stored the empty stack there. Resets of one module, and batch changes in the
  grid, went through the same reordering on `develop`. Fixed for all of them
  (`EditStack.unlessOnlyReordered`): a change whose result holds the same
  operations in another order keeps the stored stack, ids included.
  `photocli develop` then says `changed` and `written` false, also for a `--set`
  that changes nothing; it used to say true (from reading the command, which
  compares the two stacks; setting Color Alignment builds its stack again and
  still says true). Test: "A reset with nothing to
  reset leaves the stored stack as it is…", for `photocli` and the grid.

## Tests

`Tests/PhotoCoreTests/UnknownParameterTests.swift` (18; 12 before review), one in
`Tests/PhotoAppTests/AdjustmentEditorTests.swift`, and
`Tests/PhotoCoreTests/UnknownParameterRuleTests.swift` (4), which enforces the
rule from now on.

**Fail without the fix.** `Sources/` put back to `06ace366`, the rule tests
moved aside (they use the new code), before review: 11 of the 12 and the app test failed
(331 and 6 issues). The one that passed, "They render nothing", guards
against a change in rendering and should pass on both.

**The rule tests**, and the finer decisions, by breaking the fixed code:

| Change | Failing tests |
|---|---|
| Sharpening reads a parameter that is not described | "Every parameter a module reads is one it is known to have". The existing `AdjustmentParameterTests` passed |
| A new module that nothing reads or describes | "Every adjustment is read value by value…", "A parameter this build does not know is written back…" |
| One kind written without its unknown parameters | 4, "A parameter this build does not know is written back…" among them |
| Grain left out of `moduleDescriptions` | 5, 3 of them rule tests |
| A reset turns them on | "Resetting a heading…" |
| `enableModules` turns them on | 3 |
| A paste turns them on | "A paste keeps the target's…" |
| `isDefault` counts them | "Resetting a heading…" |

The rule tests find the kinds by reflecting on `Adjustments`, so a new stored
property fails until it is covered. They call pure functions: no timing,
shared state or order. The app test waits on observed state only.

## Build and test

Baseline on the untouched branch: `swift build --build-tests` clean.

| Command | Result (2026-12-22) |
|---|---|
| `swift test`, after the second pass's fixes | 2251 tests in 279 suites passed, 1 known issue (#346); then 101 tests in 17 suites passed. Goldens and the edit stack corpus included. The reviewer's one failure (`PublishRulesTests.swift:543`) did not occur |
| `swift test`, after the first pass's fixes | 2247 tests in 279 suites passed, 1 known issue (#346); then 101 tests in 17 suites passed. Goldens and the edit stack corpus included |
| `swift test`, before review | 2245 tests in 279 suites passed, 1 known issue (#346); then 101 tests in 17 suites passed |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Clean, run again after the second pass's fixes; one warning, in `VirtualCopiesTests.swift`, which this branch doesn't touch |

An earlier run stopped at my own new app test, which waited on a property that
is not observed. The wait was wrong, not the code, and is fixed.

Not run: the app bundle and `Scripts/test-app.sh`, and a real older build
against a real newer one (the newer build is simulated by its stacks). The
review fixes were tested through `EditStack.applying`, the call `develop`
makes, not through the `photocli` executable.

## Open questions for the owner

**Q1. Reset and paste.** The ruling says keep; it doesn't say what a person
sees later in the newer build. After Reset All here, the newer build still
shows its own setting applied. After a paste or preset here, the target lacks
the source's newer setting. Recommendation: leave both as built. The other
choice, letting a reset clear them and a paste carry them, acts on settings
this build can't show.

**Q2. Cached previews.** If both builds use the same library and preview
cache, a preview the older build made has no trace of the newer setting, and
the newer build finds it under the same key. The grid can then show the photo
without the setting until the photo is edited or the cache is deleted. This
was already so for unknown operations, and for these photos when only browsed;
it now also covers photos edited in the older build. #397's degraded renders
are never cached and could cover it, but the older build would then render
these photos every time, and exports need a ruling. Recommendation: a
follow-up issue (below).

**Q3. New values of an existing parameter.** A parameter this build knows,
holding a value it doesn't (a new white balance mode, say), still reads as the
default and is dropped by a save. Keeping it is ambiguous: choosing the
default and not understanding the value look the same. Recommendation: no code;
a new value for an existing choice gets a new `kindVersion`.

## Known limits

- Builds from before this fix still strip unknown parameters.
- Q2 and Q3 above.

## Proposed issues

- **Previews an older build made can hide a newer build's setting** (Bug).
  Q2. Reason: the grid shows a wrong picture with nothing to say so.
- **Saving a newer build's preset in an older one drops its newer groups and
  adjustments** (Bug). `saveAdjustmentPresets` clears `preserved`, and
  `decodeGroups` ignores group names it doesn't know, so renaming such a
  preset loses them. Reason: the same data loss as this bug, one level up.

## Not filed

- A video look with a module turned off loses that module on the next trim
  or sound edit (`VideoEdits` reads the look's `effective` values). No build
  writes such a stack.

## Proposed text

`docs/SCOPE.md`, after the paragraph on Phase 3:

> **A newer build's edits.** An older build keeps what it doesn't understand
> in a photo's edit stack and renders without it: whole operations, and (since
> #396) parameters inside an adjustment it knows. Editing, resets, undo,
> History and `photocli develop` leave them on the photo; pastes and presets
> neither remove them nor copy them to another photo. Limits: builds from
> before #396 drop such parameters; a new value of an existing parameter is
> read as its default; a preview an older build made doesn't show them.

`CLAUDE.md`, Edit stack, after "unknown operations kept":

> , and so are unknown parameters inside a known kind
> (`Adjustments.unknownParameters`, #396): a new parameter needs a
> `parameterDescriptions` entry, a new meaning or a new value of an existing
> one a new `kindVersion` (`UnknownParameterRuleTests`)

## README

Nothing.
