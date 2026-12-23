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

See Second pass.

## Second pass

Date: 2026-12-22. Reviewed: `9cd7be93` (`git diff 17f36740..HEAD`), with the
whole branch for context.

### Verdict

Back to the engineer for one small fix (C4), then QA. C2 and C3 are fixed. C1
is fixed for the case it named, but the same split still happens when the
later build left the look's own operation at version 1.

### C1 to C3

| # | State | Notes |
|---|---|---|
| C1 | Fixed in `9cd7be93` for a `videoLook` of a newer version | The look and every adjustment stay with the same values, and this build's trim and sound go. The rest of the case is C4 |
| C2 | Fixed in `9cd7be93` | Right on photos without unknown parameters too. One corner got worse: C5 |
| C3 | Fixed in `9cd7be93` | The rule test fails for `size` falling back to `scale`, and for my own case, a second name read only when `strength` is missing |

- **C1 and the app.** The app has no Reset All for videos: the batch command
  leaves them unchanged. So there is no app behavior to match.
- **C1, what is left.** This build can't read the stack for videos, before or
  after, so the app keeps editing off. A later build with this build's rule
  could read it.
- **C2, the case left as is.** Acceptable. After `--reset all` on a later
  look, setting a turned-off adjustment to the value it has changes nothing.
  No build writes a look with a turned-off adjustment.

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C4 | Should | `Sources/PhotoCore/Edits/AdjustmentEdits.swift:213` (`hasLaterLook`) | A later build's look is recognized only by a newer `videoLook` version. A later build can also extend a look without that, by adding an adjustment this build doesn't know or a newer version of one it does. `--reset all` then removes the look's own operation and its known adjustments, and keeps the unknown one alone. | `videoLook` 1, `tone` 1 and `presence` 2, or `videoLook` 1, `tone` 1 and an unknown `haze`: `photocli develop --reset all` stores only `presence` 2, or only `haze`, and reports success. By the rule in `VideoTrim.swift:175` an adjustment without a look is invalid, so the later build can't edit the video either. On `develop` the result was the empty stack, which both can edit. | Owner's ruling; same fault as C1 |
| C5 | Nit | `Sources/PhotoCore/Edits/AdjustmentEdits.swift:153` | The reset baseline is a stack, and reading a stack with an old machine learning decoder choice turns `noiseReduction.machineLearning` on again. Setting it after the reset then counts as no change. | `rawDecode.decoderVersion` 9 with Noise Reduction off (`color` 37.5): `--reset noiseReduction --set noiseReduction.machineLearning=true` stores it turned off and reports success. `develop` turned it on. | As C2 |

For C4, the rule C1 uses fits here too: when a video has a look and any
operation this build doesn't understand other than a trim or sound, keep the
look and all its adjustments. The cost is that an unknown operation unrelated
to the look also keeps the look. For C5, comparing with typed values
(`Adjustments`, the module reset there) instead of a stack avoids it.

### `photocli` on videos

Run as the built executable on a scratch library of six synthetic videos.

| Stack | `develop --reset all` |
|---|---|
| Later look (version 2), two adjustments, trim, sound | Exit 0, `written` true. Look and adjustments stored, trim and sound gone |
| Later look and one adjustment, nothing to reset | Exit 0, `written` true. Same content, the look's operation now last, so the render hash changes |
| Version 1 look, `tone`, and `haze` or `presence` 2 | Exit 0, `written` true. Split: C4 |
| Version 1 look, `tone` with an unknown parameter, trim | Empty stack |
| Version 1 look with an unknown parameter of its own | Exit 1, `unreadableEditStack`, "Version 6's edits cannot be read; they are left unchanged." Nothing written |

The command doesn't say that something was kept; the `editStack` it prints
shows it. That is also how it treats a photo with unknown operations.

### What I ran

| Check | Result |
|---|---|
| `swift test`, whole suite, once | 2247 tests in 279 suites: 1 failed, plus the known issue (#346). 101 tests in 17 suites passed |
| The failing suite alone (`PublishRules`) | Passed 5 of 5 runs. See Not filed |
| `UnknownParameter` suites on `17f36740`'s `AdjustmentEdits.swift` | Both new tests fail, 4 issues, as `status.md` says |
| The same `applying` calls on `develop` and on the branch, 40,000 random stacks and edits without unknown parameters | Stored-stack render hashes equal in all. 178 results differ, all only in whether an adjustment is on |
| The same with unknown parameters, 20,000 cases | None lost; known values and on/off as without them; `--reset all` equals Reset All Adjustments in every case applied |

Of the 178 differences, 168 are C2's fix. The other 10 have an old machine
learning decoder choice: one is C5, one is C2's fix through that choice, and
in 8 `develop` turned Noise Reduction on because `rawDecode` was reset, and
the branch leaves it off. That is better, and `status.md` doesn't mention it.
In 41 more cases both refuse the edit but name a different parameter, because
the check goes through a dictionary; that is the same code on both.

No golden, pipeline version or `EditStack.swift` change. The new tests call
pure functions with no timing or shared state, so they are deterministic by
structure.

### Not verified

- A real later build: C4 was judged by this build's own rule, with the
  unknown operation replaced by one it knows.
- The app bundle, `Scripts/test-app.sh` and the Xcode 26.3 build.

### Not filed (second pass)

- "A launch removes only the temporary folders of launches that have ended"
  (`PublishRulesTests.swift:543`) failed once in my full run. The branch
  touches nothing it uses. A subprocess started by another test may briefly
  hold the lock it checks; I did not prove that. One failure is too little to
  call it flaky, but it would stop a push.
- `develop` reports `changed` and `written` true even when only operation ids
  or their order changed: it compares ids. Same on `develop`.
- The rule test can't see a parameter read only for one value of another (I
  tried one: it passes). No module does this today.

## Third pass

Date: 2026-12-22. Reviewed: `cb81a891` and `185ae993`
(`git diff 27acafa3..HEAD`), with the whole branch for context.

### Verdict

Ready for QA. C4 and C5 are fixed. The wider change ("only reordered" keeps
the stored stack) is correct where it is applied. It misses one path of
`photocli develop` (C6, a Nit). The owner should see the wider change at
sign-off, because it goes beyond the issue.

### C4 and C5

| # | State | Notes |
|---|---|---|
| C4 | Fixed in `cb81a891` | 37,498 random video stacks that follow the look rule: `--reset all` never split a look from its adjustments and lost no unknown operation. All 10,330 that this build could edit before, it can edit after |
| C5 | Fixed in `cb81a891` | With an old machine learning decoder choice, `--reset noiseReduction --set noiseReduction.machineLearning=true` stores it on |

- **C4's two limits are acceptable.** A stack with an adjustment and no look
  was already uneditable in both builds, and no build writes one. An unrelated
  unknown operation that keeps the look loses nothing, and the command then
  reports `changed` false if nothing else went.
- **C5, the engineer's reasoning holds.** Resetting `rawDecode` on such a
  photo turned Noise Reduction on in `develop` and leaves it off here.
- **A `--set` without a reset of that adjustment** gives the same result as
  `develop`, except when `rawDecode` is reset in the same command. Then
  `--set noiseReduction.machineLearning=true` turns Noise Reduction on; on
  `develop` it stayed off.

### New finding

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C6 | Nit | `Sources/PhotoCore/Commands/LibraryCommands.swift:180` (`alignColors`) | Setting any `colorAlignment` parameter builds the stack again after `applying`, so the new rule is lost. | Stored: an unknown operation, then `tone`. `photocli develop --set colorAlignment.automatic=false`, with no alignment there to remove, writes them in the other order, changes the render hash, adds a History entry and reports `changed` true. On an ordinary photo, setting `colorAlignment.red=1` twice reports `written` true the second time. | `status.md`: a change that changes nothing keeps the stored stack |

C6 behaves as on `develop`, so it is not a regression. The fix is one line:
apply `unlessOnlyReordered(from: before)` to what `alignColors` returns. It
does not hold up QA.

### The wider change

- **How it decides.** Same number of operations, and for each kind the same
  operations with the same version, on/off state and parameters, in the same
  order. It agreed with a simple reference in 200,000 random cases.
- **Masks and spots.** Each is one operation holding a list, so their order is
  inside the parameters. Swapping two masks or two spots counts as a change
  (tested).
- **Render hash.** The hash does depend on operation order. Keeping the stored
  stack keeps its hash and previews. The picture is the same, because this
  build renders in a fixed order.
- **The loupe.** Not affected: `AdjustmentEditor` doesn't use it. A gesture
  that ends where it began is still not saved and leaves no undo step.
- **Grid batches.** Undo is as on `develop`: one step for the batch, even when
  nothing changed. Photos that don't change are still written (same stack, new
  `modifiedAt`, which nothing reads) and still counted. They no longer get a
  new hash or a History entry for a new order.
- **Sidecars, presets, paste.** Edits are not in sidecars and no trigger
  watches the stack. Stored presets don't use the new code.

**`photocli` output**, from the built executables on scratch libraries. "Yes"
means `changed` and `written` both true; with `--dry-run`, `written` is always
false and `changed` follows the same rule.

| Command | `develop` | Branch |
|---|---|---|
| `--reset tone` on an unedited photo | No | No |
| `--set tone.contrast=20`, first time | Yes | Yes |
| The same again | Yes | No |
| `--reset grain` with no grain set | Yes | No |
| `--reset tone --set tone.contrast=20`, already 20 | Yes | No |
| `--set colorAlignment.red=1`, again | Yes | Yes (C6) |
| `mask set` to the value it has | Yes | Yes |

The only place that documents these keys is one example in
`docs/archive/PHASE5_PLAN.md`, which is still right. No help text or test
covers the case where nothing changes through the command. The new answer is
the better one, but `mask set` and Color Alignment now disagree with it.

**Did it belong in this round?** Partly. For `--reset all` it did: this branch
introduced the reordering there. Single resets, `--set` and grid batches were
long-standing behavior. Extending the rule to them touches a risk area (the
edit stack and its hash), and `docs/WORKFLOW.md` asks for such things to be
raised first. I would keep it: it is one small function used in three places,
and I found no case where it is wrong. The owner decides. Taking it out means
dropping it from the two grid paths and limiting it to `--reset all`.

### What I ran

| Check | Result |
|---|---|
| `swift test`, whole suite, once | 2251 tests in 279 suites and 101 in 17 passed, 1 known issue (#346) |
| `UnknownParameter` suites on the sources of `27acafa3` | 82 issues in 22 tests, as `status.md` says |
| `applying` on `develop` and on the branch, 60,000 random stacks and edits without unknown parameters | See below; no other differences |
| Probes for C4, C5, the comparison and a grid batch | As described above |

| The 60,000 cases | Count |
|---|---|
| Same content and same hash | 55,106 |
| Both refuse the edit | 2,594 |
| Only the order differs: the branch keeps the stored stack and hash | 2,016 |
| An adjustment set after its reset is on; `develop` left it off (C2, C5) | 276 |
| Noise Reduction stays off after a reset of `rawDecode` | 8 |

None of the 2,016 started from a stack in the order this build writes. In
7,298 cases the branch returned the stored stack, ids included, where `develop`
made new ids. Known values never differed. The probes used copies in the
scratch folder. No golden, pipeline version or `EditStack.swift` change. The
new tests have no timing or shared state, so they are deterministic by
structure.

### Not verified

- A real later build; its stacks are simulated.
- The app bundle, `Scripts/test-app.sh` and the Xcode 26.3 build. The loupe and
  the grid's undo were checked by reading the code.

### Not filed (third pass)

- `photocli mask set` to the same value reports `written` true and rewrites the
  stack. Same on `develop`; the branch doesn't touch that file.
- `--reset noiseReduction` alone, on a photo with an old machine learning
  decoder choice and Noise Reduction off, turns machine learning on. Same on
  `develop`.
- A stack with a newer version of a kind stored before version 1 of the same
  kind is still reordered by a change that changes nothing. No build is known
  to write both.
- Undo in the loupe writes the stack in this build's order, so a later build's
  order is not restored. Same on `develop`; from reading the code.
