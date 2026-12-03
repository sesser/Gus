Issue: #326 · Complexity: Routine

# Publish Results opens when a run made a share link: status

Owner: swift-macos-engineer. Branch `feature/publish-results-on-link` (off `develop`).
Spec: the PRD (issue #326, approved 2026-12-02, owner ruling Q1: every run that
made a link opens the sheet) and [design.md](design.md).

**State: Done** (2026-12-02; review fixes C1 to C3 and F1 to F3 done the same
day, see **Review fixes**). Every acceptance criterion is built and mapped
below to a test, a scripted check or a check for a person; nothing is blocked.
No Design questions and no Requirements issues. PRD Q3 is answered below.
Next: code-reviewer's and the designer's confirmation of the fixes, then
qa-tester. Open for others: the checks under **For a person**.

## Build and test

- Baseline before any change: `swift build` clean on the branch (3e80a63).
- `swift build` after the change: clean, no new warning.
- `swift test` (full): **1778 tests in 239 suites passed** (1765 before; 13 new:
  10 in `PublishResultsRequestTests`, 3 in `LibraryModalTests`). After the review
  fixes: **1780 tests in 239 suites passed** (2 more in `PublishResultsRequestTests`).
- Fails without the fix: with `endAddedLink` returning `made(ended) > 0` (a run
  "has a link") instead of `made(ended) > made(previous)` ("this ending added
  one"), `A Retry Failed that ends does not ask, though its run already has a
  link` failed (1 issue); restored, all pass.
- `Scripts/build-app.sh`: built and signed `build/Gus.app` (used for the
  scripted checks below, on a copy).
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (Xcode_26.3.app is
  there): **Build complete**. The only warnings are the existing
  `VirtualCopiesTests.swift:170` `#require` ones; none in a file this change
  touches (checked by touching and rebuilding them). Repeated after the review
  fixes (touched files rebuilt): Build complete, no warning.
- No golden changed, no dependency added, no string added (the design says
  none), no migration. `PreviewCacheKey.currentPipelineVersion` untouched.

## What was built

- `PhotoCore/Remote/PublishResultsRequest.swift` (new, no AppKit): the rules.
  `endAddedLink(replacing:with:)` is "this ending added a made link" (the made
  links of the run as stored before the ending, against the run ending), which
  keeps Retry Failed out (design §2). The value holds the one waiting run ID:
  `requested` (open now, wait, or nothing: no window, results already up),
  `released` (a sheet closed), `resultsOpened`. It holds no link.
- `PublishModel.finish(_:)`: reads `addedLink` before the run is replaced, and
  after the Activity message, `endedRuns` and the `readLaterPublications()` call
  asks `library.openPublishResultsWhenFree(run.id)`.
- `LibraryModal.swift` (`LibraryModel` extension): `publishResultsMustWait`
  (any `LibraryModal`, the preset manager and its waiting report, the ⌘K
  popover `keywordEntry`, or the window's `attachedSheet`), `hasLibraryWindow`
  (visible, miniaturized, or the app hidden; both are thin calls into
  `PublishResultsRequest.mustWait` and `.hasWindow`),
  `openPublishResultsWhenFree`, `openWaitingPublishResults`. `modalDidClose()`
  opens the preset report first (existing rule), then the waiting results.
  The request opens through the existing `publish.showResults(id)`; no new
  `LibraryModal` case.
- `LibraryModel`: `publishResultsRequest` stored; `showsPublishResults.didSet`
  clears the request when the sheet comes up by any route;
  `windowObserver.onDidEndSheet` wired to `openWaitingPublishResults`.
- `LibraryWindowObserver`: observes `NSWindow.didEndSheetNotification` on the
  library window (`onDidEndSheet`).
- `MainView`: the preset manager's `.sheet` gains `onDismiss: { model.modalDidClose() }`.
- `KeywordActions.endKeywordEntry`: calls `openWaitingPublishResults()`.
- Debug script (docs in `DebugPublishCommands`' header): `publish opening`,
  `publish window miniaturize|deminiaturize|hide|show|alert|endalert`,
  `publish pasteboard` (with the change count), and `preset close manager`.
  None prints a link, key or address.
- `docs/USER_GUIDE.md`: the two places the design names (the paragraph "When a
  run ends…" and **Share links**).

No call in the new code activates the app, orders the window, deminiaturizes,
notifies or touches the pasteboard (`LibraryModalTests.openingTakesNothing`
reads the source for each).

## PRD Q3: can a sheet be presented on a minimized or non-key window without activating the app?

**Yes. The design's fallback (wait for an active, key, non-miniaturized window)
is not needed.** Observed with `publish opening` in scripted launches (the
process is never active and its window never key, which is the AC8 and AC9
situation itself):

- App inactive, window visible, run ends: the sheet is up (`up true`,
  `attachedSheet true`) while `appActive false`, `appFrontmost false`,
  `key false`. The scripted process never became active in any run.
- Window minimized (`miniaturize`), run ends: `showsPublishResults` is true,
  the window stays `miniaturized true`, `visible false`, `attachedSheet false`,
  the app inactive. After `deminiaturize` the sheet is attached
  (`attachedSheet true`), with the app still inactive and the window not key.
  So SwiftUI holds the presentation until the window is on screen and
  nothing in our code restores it.
- Not observable from a script: a Dock bounce or the Dock thumbnail. The code
  never calls `requestUserAttention`, and an AppKit sheet on a parent window
  does not bounce the Dock, but I did not watch the Dock. It is in **For a
  person** (M2, M3 of the design's §10).

## Where the design's traps landed

- **Retry Failed** does not reopen the sheet: `endAddedLink` compares the made
  links of the stored run with the ending's. Unit test (fails without the fix,
  above) and script G5 (run with a link, sheet closed, retry ends: no sheet, the
  retry's Activity message posted).
- **Preset manager** counts as busy and drains the wait: its `.sheet` has
  `onDismiss: { model.modalDidClose() }` and `publishResultsMustWait` includes
  `showsPresetSheet`. `LibraryModalTests.presetManagerDrainsTheQueue` reads
  both; script D.
- **AppKit sheets (`WindowModal`): no fallback needed, and `onDismiss` is not
  enough.** `window.attachedSheet` can be read at the request, and the release
  is the window's `didEndSheetNotification`, which fires after `attachedSheet`
  has cleared. First try was `modalDidClose()` from SwiftUI's `onDismiss`: in
  script C the Export sheet closed and the results stayed waiting with nothing
  blocking, because `onDismiss` runs while `attachedSheet` is still set and
  nothing would ever ask again. The notification fixes that for SwiftUI's
  sheets and for `WindowModal`'s panels and alerts alike, so `WindowModal` is
  unchanged (no hook, nothing shared with the importer). Script F runs an
  `NSAlert` through `WindowModal.run`.
- **⌘K panel**: counts as busy (a transient popover a sheet would close with
  the typed words); `endKeywordEntry` releases the wait. Script K: words typed
  into the field editor, run ends, the panel stays with `waiting run 1`;
  Escape closes it and the results open.
- **Other inline text**: the sidebar rename field editor, checked: script R
  (`renameproject; text Zed`, then a sheet opens and closes) keeps the field,
  its text and the rename. The search field's text is the model's `searchText`
  as typed. Neither is treated as busy. Limit: the scripted process is never
  active, so its window was not key to begin with; with the app in front the
  same check is in **For a person**.

## Acceptance criteria

Scripts run as the bundle's executable on a copy with its own identifier
(`me.sesser.gus.debugtest326`, ad hoc signed), `--library-root` on a scratch
library from `photobench` (4 JPEGs), never activated, never `open`: `Gus --library-root
<copy of lib> --debug-script "<script>"`. The fake server (`import server fake
start`) was the only server. Common prefix `P`: `wait 3; sidebar all; search;
wait 1; selectall; print selection; import server fake start 2; import server
fake fault permissions all; publish sheet; publish serversheet add; publish
serversheet field name Home; publish serversheet field address fake; publish
serversheet field key fake; publish serversheet confirm on; publish serversheet
submit; wait 2; publish stacking off`. `H` = `import server fake fault hold on;
publish press; wait 1` (a run held for a moment so the script can act while it
runs; `hold off` ends it). `publish opening` prints `up` (the results sheet),
`waiting`, `blockedBy`, the app's and the window's state, never a link.

| AC | Test or check | Result |
|---|---|---|
| AC1 | Script A: `P; publish link on; publish start; publish wait; publish opening` gave `up true`, the Share Link section and Copy Link printed by `publish results link`. Unit `opensNow`. Done as default button: unchanged sheet (`keyboardShortcut(.defaultAction)`), a person checks it (M1). | Pass, M1 for a person |
| AC2 | Script G1 (no option): `up false`, the Activity message posted. Unit `noLink`. | Pass |
| AC3 | Script G2 (`publish stopatsent` with the option on): "No share link was made: publishing was stopped.", `up false`. A fault ending takes the same path (`.stopped(fault)`, no attempt); unit `noLink` has a `.stopped` ending, no separate fault script. | Pass |
| AC4 | Script G3 (`fault answer POST /shared-links 403 1`) and G4 (`fault lose POST /shared-links 1`): warning rows "No share link was made." and "A share link may have been made.", `up false`; the results' text and Create Link… are #297's, unchanged. Unit `noLink` (`notMade`, `mayExist`). | Pass |
| AC5 | Script G7 (`fault answer POST /assets 400 9`): "No share link was made: no photo was published.", `up false`. The album case (`nothingFiled`) is the unit `noLink` only. | Pass |
| AC6 | Scripts C (Export up), D (preset manager up), F (an `NSAlert` through `WindowModal`), K (⌘K panel): each `waiting run 1`, `up false`, with `blockedBy` naming it; the run's Activity message posted; when it closed the results opened (`up true`). The other sheet was not dismissed: `export print` after the run's end still printed the sheet's settings, and the sidebar rename kept its text (script R). Text typed in Export's own fields and the real panel: a person (M4). Unit `waits`. | Pass, M4 for a person |
| AC7 | **Not reachable by a script.** `PublishModel.begin()` refuses while a run is going, so the Publish sheet cannot be up when a run ends; it is in `LibraryModal` and so in `otherModalIsUp`, the same predicate scripts C and F exercise. The Server-sheet detour is `publish.sheetDidClose()` running first in `modalDidClose()`, unchanged. Unit `waits`. | Pass by the shared predicate |
| AC8 | Every script ran in a process that never became active: after the sheet came up `appActive false`, `appFrontmost false`. No activation call in the code (`openingTakesNothing`). The screen and keyboard of another app: a person (M2). | Pass, M2 for a person |
| AC9 | Scripts B and B2 (see Q3): minimized window stays minimized, the sheet attaches on restore. Window not key: every script. | Pass |
| AC10 | Script H: the library window ordered out with the import window still open (a closed library window quits the app, so a hidden window with another window open is the reachable case): run ends, `windowOpen false`, `up false`, `waiting -`; after `show` still `up false`; Activity message present; `publish results` opens the sheet. Unit `noWindow`. | Pass |
| AC11 | Scripts A and J: after the sheet opened and closed, the Activity message is still listed (`messages 1`), `copyShareLink enabled`. The pasteboard change count was 368 before and after the run's end (scripts B and J, `publish pasteboard`). No user notification: no `UNUserNotification` or `NSUserNotification` in `Sources` and `openingTakesNothing`. | Pass |
| AC12 | After all runs: no `/share/` (every link address has it) in any script output (0 matches in 18 outputs), none in the unified log of the process (37,632 lines), none in the scratch catalogs (`catalog.sqlite`, `-wal`, `-shm` of three libraries) or the copy's preferences, and no 60-character token in any output. The new debug lines print state only. | Pass |
| AC13 | Script J: `publish results close`, then `publish results` opens the same run's sheet again. **Copied** resetting is `@State` in `PublishResultsSheet` (#297, unchanged) and not scriptable: a person (M1). | Pass, M1 for a person |
| AC14 | Script G6: first run opens, `publish results close`, a second run to the same server (New Copy) ended with `up true`. Unit `everyRun`. | Pass |

Other requirements: R3 order with a waiting preset report (report first, results
after its close) is `modalDidClose()`'s order, checked by `presetManagerDrainsTheQueue`
reading the source; a real waiting report needs a preset pack import and was
not scripted. Assumption 1 (a newer run replaces the waiting one) is unit
`replaced`. "Results already up when another run ends: nothing changes" is unit
`alreadyUp`; it is not reachable by a script for the same reason as AC7.

## For a person

On the bundled app, with a scratch library and a fake or throwaway Immich
(never the owner's library):

- M1 (design §10): idle in front, publish with **Create share link** on: the
  sheet comes up by itself, Share Link first, **Done** accent-filled as the
  default, **Copy Link** copies; after Done, File ▸ Publish Results… shows
  **Copy Link**, not **Copied**.
- M2: another app in front when the run ends: the sheet does not take the
  screen or the keyboard and the Dock icon does not bounce; switching to the app
  shows it.
- M3: window minimized when the run ends: it stays in the Dock; restoring it
  shows the sheet.
- M4: Export up with words typed in its fields (and a real open panel) when the
  run ends: neither is covered or changed; the results come up after it closes.
- M5: ⌘K panel open with typed words when the run ends: words kept, sheet waits.
- M6: Retry Failed from the results of a run that has a link: no sheet when the
  retry ends.
- M7 (review F1): ⌘H while the run is going; unhide after it ends: the sheet is
  on the window (scripted with `NSApp.hide`; a person confirms with ⌘H and the
  Dock). Repeat with the window full screen on its own Space while you are on
  another Space (not checked by script).
- Inline text with the app in front: a sidebar rename or the search field with
  typed text when the run ends: the text is kept.
- Reduce Transparency and Increase Contrast on the sheet (unchanged, now seen
  unprompted).

## Review fixes

Round 1 (code-review.md C1 to C3, review.md F1 to F3), fixed on 2026-12-02.

- **C1 / F1 (a hidden app dropped the sheet): fixed.** Cause as the reviewers
  found: `hasLibraryWindow` was `isVisible || isMiniaturized`, and ⌘H
  (`NSApp.hide`) orders every window out, so `isVisible` is false and the
  request (or one already waiting) was dropped as "no window". The rule is now
  `PublishResultsRequest.hasWindow(exists:isVisible:isMiniaturized:appIsHidden:)`
  in PhotoCore, true when the window exists and is visible, miniaturized or the
  app is hidden; `LibraryModel.hasLibraryWindow` passes `NSApp.isHidden`.
  - Test: `PublishResultsRequestTests.hiddenAppHasItsWindow` (the truth table,
    then a run ending, and one waiting behind a sheet, while the app is hidden).
    Fails without the fix: with `appIsHidden` left out of `hasWindow`, it failed
    3 expectations (`hasWindow(hidden)`, the immediate open and the release);
    restored, all pass.
  - Debug script: `publish window hideapp` (`NSApp.hide(nil)`) and
    `publish window unhideapp` (`NSApp.unhideWithoutActivation()`: plain
    `unhide` activates the app, which would defeat the check); `publish opening`
    now prints `appHidden`. Scripted runs (copy of the bundle, scratch library,
    never activated), all with `appActive false`, `appFrontmost false` and
    `key false` at every line:
    - run ends while hidden (`appHidden true visible false`): `windowOpen true`,
      `up true`, `attachedSheet false`; after `unhideapp`: `visible true`,
      `attachedSheet true`. SwiftUI holds the sheet and attaches it on unhide, as
      on deminiaturize. Pasteboard change count the same before and after
      (371).
    - run ends while hidden with Export up: `waiting run 1`, `up false`; Export
      closed while still hidden: `up true`, `waiting -`; after `unhideapp` the
      sheet is attached. So a request waiting at the hide is kept and released.
    - minimized and hidden together, then unhide and deminiaturize: the sheet is
      attached once the window is back on screen.
    - No link, address or key in any output (0 `/share/` matches in 5 outputs).
  - **Other Spaces and full screen: not checked.** Reaching them from a script
    means switching the owner's Space (a full-screen window takes the screen), which
    I did not do. Reading of the API, not an observation: a window on another
    Space stays ordered in, so `isVisible` is expected to stay true and the
    request is neither dropped nor does it need `appIsHidden`. M7 (below) is
    the check; if `isVisible` turns out false there, the fix is another term in
    `hasWindow`, covered by the same test shape.
- **F2 (order of the waiting preset report): fixed in code.** `presetSheetWaits`
  is now an input of `publishResultsMustWait` (as `presetReportWaits` to the new
  `PublishResultsRequest.mustWait`), so the report opens first whichever of
  `onDismiss` and `didEndSheetNotification` arrives first; the results are
  released by `modalDidClose()` after the report is up (which then blocks
  them). No deadlock: `presetSheetWaits` is only ever set while another modal is
  up, and `modalDidClose()` clears it. Unit `eachBlockerWaits` (each of the five
  inputs alone keeps the results waiting); `presetManagerDrainsTheQueue` reads
  that the model passes each one.
- **F3 (user guide terms): fixed.** "⌘K keywords popover", "a confirmation or
  alert". The same paragraph now also says "or hidden (⌘H)" beside "in the
  background".
- **C2 (source-reading tests): fixed.** `openingTakesNothing` now checks the
  results section of `LibraryModal.swift`, the whole of `PublishModel.finish` and
  `showResults`, `endKeywordEntry` and the whole `LibraryWindowObserver.swift`,
  against one list (`activate(`, `makeKey`, `orderFront`, `deminiaturize`,
  `orderBack`, `orderWindow`, `unhide(`, `requestUserAttention`, both
  notification APIs, `NSPasteboard`). Shown to catch: `NSApp.activate()` added
  to `showResults` failed it (restored). `publishResultsMustWait` and
  `hasLibraryWindow` are now thin wrappers over pure functions in PhotoCore with
  behavioral tests (`eachBlockerWaits`, `hiddenAppHasItsWindow`); the source
  tests only check the wrappers pass each input.
  The formatting-pinned lines (`onDismiss: { model.modalDidClose() }`, the
  observer assignment) are left as they were: PhotoApp has no test target, and
  the wiring is what they are for.
- **C3 (menucopy writes the pasteboard): fixed.** The command list in
  `DebugPublishCommands`' header says `publish menucopy` (and `publish results
  copy`, which does the same) writes the real general pasteboard. Not run
  again in these checks; `publish pasteboard` only reads. For qa-tester:
  neither command belongs in a check that does not need the clipboard.

Determinism: the new unit tests are pure functions over booleans and values (no
clock, no shared state, no ordering): structural argument, no run count needed.
The scripted checks use no test sleeps; the script's own waits are in
the debug commands.

## README

Nothing: no requirement, build command or layout change (the new file is under
`Sources/PhotoCore/Remote`, which `CLAUDE.md` already describes).

## Notes for others

- `docs/SCOPE.md` (Publishing and share-link entries) and `design.md`'s
  superseded lines are for the product manager at Ship.
- The scripted checks wrote to the real general pasteboard once: script A's
  `publish menucopy` (a fake-server link, host `127.0.0.1`, marked concealed)
  replaced the owner's clipboard on this Mac. The feature itself never writes
  it.
