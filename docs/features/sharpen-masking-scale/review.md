# Sharpening masking at reduced scale (#72): designer review

Owner: apple-ui-designer. Date: 2026-12-06. Step 4 of `docs/WORKFLOW.md`, a bug
fix that changes what the sharpening map shows during a change. Reviewed:
branch `bug/sharpen-masking-scale`, through `b17a842`, against the **Bug**
section and ruling of [`status.md`](status.md) (DQ1, option 2a), the revised
[`../sharpen-mask-preview/design.md`](../sharpen-mask-preview/design.md) (§5
and §16 of 2026-12-06) and the HIG. Code and the guide were read, not run, and
nothing was built. I could not run `git diff` here (no shell), so I read the
Sharpening Map topic as it stands, not as a diff. The tests and the
debug-script figures quoted are the engineer's, from `status.md`.

## Verdict

**Passes the design, with one recommended fix and one wording fix, plus the
manual checks below.** Where the exact map is on screen and only Sharpening
(or Grain) changes, the frames are the same graph over the same kept pixels
at the same size and color space as the refinement, so there is no change of
look at the switch and none on release. No UI was added: no indicator, no
string, no control. The weak point is the over-budget fallback (F1): one
slow frame sends the map back to the estimate for the rest of that zoom, so
the original bug returns silently on large masters and busy or slower Macs,
and the switch itself happens in the middle of a drag.

## After the code review (2026-12-06)

The engineer applied F1 and F2 together with the code review's C3 (the guide's
"below 100%" qualifier, which is wrong for the map: its estimate is the
reduced decode at every zoom). design.md §5 and §16 carry the same
correction. This review stays as written; the confirmation follows.

## Confirmation of F1 and F2 (2026-12-06, fixes in `8c82688`)

Read, not run: the code in the worktree, the tests' text and the guide. The
test results are the engineer's (`status.md`).

| # | Result | Evidence |
|---|---|---|
| F1 | **Confirmed** | `KeptFrames` (`SharpeningMapLiveFrame.swift`): `usesKeptInput` is `overBudgetRun < 3`. A kept frame over budget adds to the run, an in-budget one resets it to 0 while the switch is still on, estimates and kept frames of another zoom neither break nor extend it, and once three in a row have gone over, a late quick frame does not undo it. The editor resets it only where the zoom changes (`loupeIsZoomed`), the photo changes, or the map ends (`leaveSharpeningMap`, so it is on again when the map is next shown); a refinement does not touch it, as asked. Test `overBudgetRun` covers two-then-quick, estimates in between, the third in a row, the late quick frame, and `reset`. A single stall no longer changes the map's look. The flag still times only the mask render, not the layer commit of a whole-size frame, so M4 stays a manual check |
| F2 | **Confirmed** | Guide, Sharpening Map topic (lines 892–899): "(or Grain's)" is gone, "Sharpening's controls" is used, the estimate is defined in the sentence before, and "On a very large photo, or while your Mac is busy, the estimate may show while you change Sharpening's controls too" is added. The promise "doesn't change when you let go" now carries its exception. Terms match the UI (Sharpening Map, Masking, Esc, Adjust ▸ …) |
| C3 | **Confirmed** | The guide says the estimate shows smooth, noisy areas as less sharpened with no zoom qualifier. design.md §5 and §16 already say "at every zoom" (line 517) |

One note, not a finding: the guide says "while your Mac is busy" and a slow
Mac does fall back only after three slow frames in a row, then stays on the
estimate for the rest of that zoom, which the guide's sentence does not say.
That is acceptable for a user-facing topic; the stickiness is recorded in
`status.md`. No new findings. The review has no open findings; what remains is
the manual checks below and qa-tester.

## Design checks

| # | Requirement | Result | Notes |
|---|---|---|---|
| 1 | Bug section: during a Sharpening change at fit, the map agrees with the full-size result, so release doesn't jump | **Pass (test, per status.md)** | `SharpeningMapDragTests.dragMatchesFullSize` (Masking 30, 45) failed without the fix and passes with it; 24 MP measurement: kept-frame mean 0.927 = refined 0.927, estimate 0.504. `AdjustmentEditor.swift:1674–1688` routes every map frame through `SharpeningMapLiveFrame.render` |
| 2 | Ruling: the estimate still shows before the first refinement, while other controls change, and over budget | **Pass in code** | `renderFromKeptInput` returns nil with no input, after another control (key = decode settings + render hash without Sharpening and Grain), after purge; `keptMapFramesOverBudget` flips it. Never decodes. Test `fallsBackToTheEstimate` |
| 3 | Design §5 (revised): same cadence, no indicator during the change | **Pass in code; cadence needs a manual check** | No new UI. Kept frames measured 0.036 s at fit and 0.048 s whole on a 24 MP raw (M4 Pro), inside the 0.1 s budget. Larger masters and slower Macs: see F1, M4 |
| 4 | No flash or change of look at the switch | **Pass for exact to exact; one expected case needs a look (M3)** | The kept frame and the refinement are the same mask graph (`mapFrame`), the same `sharpeningMapDisplay` mapping, the display color space and the same size (`session.longEdge` at fit, whole when zoomed); `zoomedIsWhole` shows worst difference 0. Estimate to exact is unchanged from the original design (§5, "Input has paused"). One new moment: a refinement cancelled by a drag keeps its input when it was already rendered, so the next frame can switch from estimate to exact in the middle of a drag (the map whitens once, toward the truth). That is the ruling working, not a defect, but it is visible |
| 5 | No refinement and no spinner after a full-size frame | **Pass in code** | `AdjustmentEditor.swift:1717–1721`: `stopMapRefinement()` cancels the pending refinement and clears `isRefiningSharpeningMap`; an estimate frame still schedules one (1722–1724). Design DR7 now says so |
| 6 | Zoomed in: whole frame, same as the refinement | **Pass** | `loupeIsZoomed` passes `longEdge: nil`; the over-budget flag resets on a zoom change and the refinement for the new zoom is rescheduled (lines 425–431) |
| 7 | Undo, Redo, hover previews of a preset that changes only Sharpening | **Pass in code** | Non-interactive renders and preview values go through the same call; a hover that also changes another control falls back to the estimate and refines on pause, as D-Q1 (a) says |
| 8 | Photo frames, histogram, thumbnails, previews, export untouched | **Pass (per status.md)** | The photo branch of the render is the old call; kept frames carry no histogram and are not photo frames. Pipeline version 14 and goldens unchanged (status.md; not re-checked here) |
| 9 | Accessibility and appearance | **Pass, nothing new** | No new element, color, motion or string. The VoiceOver value, badge, legend and Esc behavior are the preview feature's and unchanged. Increase Contrast and Reduce Motion: nothing to add. The map's frames carry no state a person must perceive, so the missing indicator is fine (HIG Accessibility: nothing conveyed by motion or color alone) |
| 10 | design.md records the ruling | **Done** | §5 rows and DR7 revised, §16 Revisions added, dated 2026-12-06, #72 |
| 11 | Guide wording and terms | **Pass with F2** | Uses Sharpening Map, sharpening map, Masking, Esc, "choose Adjust ▸ …", "click the toggle". One term to drop and one case to add (F2) |

## Findings for the engineer

**F1. The over-budget fallback is a one-strike, sticky switch (recommended;
judgment, not a violation of the ruling). Confirmed fixed, see above.** (Text
below is the finding as raised: one strike; it is now three in a row.)
`AdjustmentEditor.swift:1719` sets `keptMapFramesOverBudget` when a single
kept frame takes more than 0.1 s, and it stays set until the zoom or photo
changes or the map is shown anew (lines 429, 663, 941).

- Why it matters on this platform: direct manipulation means the picture must
  not change character under the hand. The frame that trips the flag is
  drawn exact and every later frame of that drag is the estimate, so the map
  darkens in the middle of the drag, then whitens again after the pause
  (the original bug, in two steps). It then happens on every later drag at
  that zoom without any sign why.
- How likely: 0.036 s (fit) and 0.048 s (whole) at 24 MP on an M4 Pro. The
  cost scales with pixels, so a 61 MP master is about 0.09 to 0.12 s there,
  and an 8 GB or older Mac is slower than the M4 Pro at any size. One stall
  from another app, an export or an import running in the background, or a
  first frame at a new zoom is enough. The guide and the badge say nothing
  when it happens.
- Suggested fix: trip only after a short run of over-budget frames (for
  example three in a row), so a single stall does not change the map's
  look. Keep the rest of the rule. A rule that clears the flag on every
  refinement would make a slow Mac flip exact to estimate at the start of
  every drag, which is worse; do not do that.
- If you decide to keep it as is, record the limit in `status.md` and in the
  guide (F2), so it is a known tradeoff and not a surprise. Say which in the
  report.

**F2. USER_GUIDE.md, Sharpening Map topic, lines 894–898. Confirmed fixed,
see above.**
- Remove "(or Grain's)". Grain sits after sharpening, so the map does not
  change with it. Naming it in a topic about the map makes a reader look for
  an effect that is not there. The code rule can keep covering Grain.
- Add the case where the estimate shows even for Sharpening's controls, in
  one clause, for example: "On a very large photo, or while your Mac is busy,
  the estimate may show during these changes too." Without it the guide's
  "doesn't change when you let go" is a promise the fallback can break.
- "Estimate" is not a word the interface uses. It is acceptable as plain
  English here, since the sentence defines it ("a quicker estimate ... until
  you pause"). Do not add it to a badge or tooltip.

No other findings. No violation of the HIG, the preview feature's design or
the ruling.

## What's working

- The ruling is built as ruled: no pipeline bump, no golden, no change to any
  export, the map's controls and strings untouched.
- Kept frames reuse the refinement's own mask path, which is why the switch
  is invisible and why the engineer's tolerance test is meaningful.
- The estimate remains the first frame after the map is turned on, so the
  loupe is still never blank.
- The spinner means only "a refinement is running", still true.
- The Esc, menu, VoiceOver, hover and undo behavior of the preview feature
  is untouched.

## Manual checks (a person at the app)

Only on a build of the bundle with a scratch library or a copy of photos; do
not use the real library. The checks marked (script) can also be run by the
engineer with `print sharpenmap`, which shows the frame's source, the
kept-frame count and the over-budget flag.

- **M1, the bug (fit).** On a noisy high-ISO raw with Amount above 0, show the
  sharpening map, wait for it to settle, drag Masking slowly to about 30 and
  release. The map must not change on release, and no spinner may appear.
  Repeat with the arrow keys and a typed value.
- **M2, other controls.** Drag Exposure, release, and start dragging Masking
  right away. The first frames may be the estimate (darker in smooth areas);
  after the pause the exact map replaces it. Then drag Masking again: exact
  throughout.
- **M3, the switch inside a drag.** Turn the map on and drag Masking at once
  (before the first refinement ends), keep dragging for about a second, on a
  compressed raw at least 24 MP. Expect estimate frames, and at most one
  step toward whiter if the interrupted refinement finishes its input
  mid-drag. Confirm that step is not a flash: no blank frame, no change of
  size, position or tone other than the mask value.
- **M4, large master or slower Mac (F1; script).** On the largest raw at hand
  (45 MP or more) and, if one is available, a base-model or older Mac: drag
  Masking at fit and at 100% and 400%. Check `overBudget` and whether the
  drag stays as smooth as the photo's own frames, including the layer's
  commit of a whole-size frame, which the budget does not time. The flag now
  trips only after three kept frames in a row over 0.1 s; if it does, say
  where, and whether the map darkens mid-drag (once, for the rest of that
  zoom).
- **M5, a busy Mac (F1).** Start an export or an import, then drag Masking at
  fit. A short stall should not change the map. If the map drops to the
  estimate partway through a drag (three slow frames), it stays there for
  later drags at that zoom until the zoom or photo changes or the map is
  turned off and on; say whether the Mac was slow enough to expect that.
- **M6, zoom.** At 100% and 400%, drag Masking, pan, and release. The whole
  map stays put and does not change on release.
- **M7, hover and undo.** With the map shown, hover a preset that changes
  only Sharpening, then one that changes Exposure, then undo and redo a
  Masking change. The map follows each, returns on hover end, and no
  spinner appears after the Sharpening-only ones.
- **M8, the guide.** Read the topic in the built Help Book (F2 is in the
  source; the built page was not opened here) and confirm it says what a
  person will see in M1 to M5, including that the estimate may show during
  Sharpening's controls on a very large photo or a busy Mac.
