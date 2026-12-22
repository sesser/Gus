# Older builds strip newer parameters inside a known adjustment: code review

Owner: code-reviewer. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/adjustment-unknown-keys`, `06ace366..607346c4` (#396).
Build and tests: `swift test` passed, 2245 tests in 279 suites with 1 known
issue (#346), then 101 tests in 17 suites.

## Verdict

Back to the engineer for one small fix (C1), then QA. The fix does what the
owner ruled for photos: I found no photo write path that drops an unknown
parameter, and no change to any render hash. C1 is a side effect of the new
`photocli develop --reset all` on videos.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should | `Sources/PhotoCore/Edits/AdjustmentEdits.swift:199` (`unknownContent`) | `--reset all` splits a later build's video look. It keeps a `videoLook` operation of a newer `kindVersion` but strips the known modules that belong to it. The code handles the reverse case (`hasLook`: modules never stay without their look), only for version 1. | A stack of `videoLook` version 2, `tone` and `exposure`: `applying([.resetAll])`, the call `develop` makes, leaves the `videoLook` alone. The look's values are gone and its header stays. Under this build's own rule (`VideoTrim.swift:175`) a look without modules is invalid, so a build that keeps that rule could not edit the video. Before this branch the result was the empty stack. | Owner's ruling: what this build doesn't know is kept untouched |
| C2 | Nit | `Sources/PhotoCore/Edits/AdjustmentEdits.swift:132` | `--reset all --set …` can leave the value turned off. The kept operation stays off, and `enableModules` compares with the photo before the reset, so setting the value it already had counts as no change. | `tone` off with `contrast` 20 and an unknown parameter; `--reset all --set tone.contrast=20` stores contrast 20, still off, and reports success. Without the unknown parameter the same command gives it turned on. `--reset tone --set …` already did this on `develop`. | `applying`: "Changing a module that is turned off turns it back on" |
| C3 | Nit | `Tests/PhotoCoreTests/UnknownParameterRuleTests.swift:81` (`everyParameterReadIsKnown`) | The test reads each module only with every parameter present, so it never sees a name that is read as a fallback. | `size = values.optionalNumber("size") ?? values.number("scale", default: 1)` in `Grain`, with `scale` not described: all rule tests pass. `scale` would then be both read and kept as unknown, so a reset of Size would not stick. Reading a second time with no parameters and joining the two sets catches it. | Issue #396: the rule is enforced |

For C1, either keep the look's modules whole when the stack holds a
`videoLook` this build can't read, or drop the look whole. The first follows
the ruling.

## The engineer's open questions and proposed issues

| Item | Blocker? | Why |
|---|---|---|
| Q1, reset and paste | No | As built it matches the ruling and the existing rule for whole operations. The owner should still see it at sign-off: after Reset All here, the newer build still applies its setting |
| Q2, cached previews | No | From reading the code: the hash of these stacks always held the unknown parameters, so browsing in the older build already had this effect |
| Q3, new values of a known parameter | No | The ruling is about parameters, and a new `kindVersion` covers it |
| Issue: an older build's previews hide a newer setting | No | Clears the bar narrowly: a wrong picture, but only when two builds share a library and cache |
| Issue: saving a newer build's preset drops its groups and operations | No | Clears the bar: lost catalog data. Not one for this branch, since keeping unknown group names changes how presets are stored |

## Checked and fine

- **Write paths.** Every caller of `setEditStack`, `setEditStacks` and
  `changeEditStacks`: editor, batch edits, paste, presets, Auto Tone, undo,
  History, video edits, `develop` and the mask commands.
- **`--reset all` on photos.** Same result as Reset All Adjustments for all 20
  kinds, on and off, with known, unknown and both sorts of parameter. With
  known ones only it gives the identity hash.
- **Render hash.** `EditStack.swift` is not in the diff, and `renderHash`
  always hashed every stored parameter. No golden or pipeline version changed.
- **`effective`, `isDefault`.** Unknown parameters render nothing. A turned-off
  module's are left out of `effective`, and the hash already skipped it.
- **Upgrade.** A name the newer build knows is read into its typed value and
  written once. Turning it off removes it; nothing stale comes back.
- **Retired names.** The history of `Sources/PhotoCore/Edits` shows no
  parameter name that was once written and is now unknown, so no old photo
  keeps leftovers after a reset.
- **Unreadable stacks.** Masks, spots, trim, look header and sound still refuse
  unknown keys, and the catalog still refuses to write over such a stack.
- **Preset check mark.** `isApplied` compares after applying, so unknown
  parameters on either side don't change it.
- **Concurrency and cost.** The new state is plain value data. A live frame
  adds one set lookup per stored parameter (read, not measured).
- **User guide.** The paragraph is accurate; both Help Books build.

### What I ran

| Check | Result |
|---|---|
| `swift test`, whole suite, once | Passed, as above |
| Affected suites (filter) | 347 tests in 69 suites and 16 in 4 passed |
| New tests on `origin/develop`'s sources | 11 of 12 core tests fail (331 issues), and the app test (6 issues), as `status.md` says |
| A parameter added to `Grain`, read and written, not described | Rule test fails, as it should |
| The same, described (how `machineLearning` was added) | Passes, rightly: older builds now write it back |
| `editStack` no longer merges unknown parameters | Rule test fails, 20 issues |
| Probes for C1, C2, `--reset all` and the upgrade | As described above |

The changed-source runs and probes used a copy of the branch in the scratch
folder. The rule tests call pure functions with no timing or shared state, so
the claim that they are deterministic holds by structure.

### Not verified

- A real older build against a real newer one; the newer one is simulated.
- The app bundle, `Scripts/test-app.sh` and the Xcode 26.3 build.
- Q2's stale preview, and C1 through the `photocli` executable.

## Not filed

- `develop --reset` of a look's only value on a video leaves a look without
  values, which makes the video uneditable. Same on `develop`.
- A video look with a turned-off module (`status.md`, Not filed): agreed, no
  build writes one.

## Follow-up

None yet.
