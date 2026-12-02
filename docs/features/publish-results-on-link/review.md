# Design review: Publish Results opens when a run made a share link

Issue: #326 · Slug: `publish-results-on-link` · Complexity: Routine · Reviewer: apple-ui-designer
Reviewed: branch `feature/publish-results-on-link` at 91da35d, against [design.md](design.md), the PRD (issue #326, owner ruling Q1) and the HIG. Method: read `status.md`, the model code (`PublishResultsRequest`, `LibraryModal`, `LibraryWindowObserver`, `KeywordActions`, `PublishModel.finish`, `MainView`), and the user guide's two places. I read the files, not a diff (no shell in this role), and I did not run the app; scripted results are the engineer's, taken from `status.md`. Code review is separate (`code-review.md`).

## Verdict

Passes the design with one finding to verify and fix (F1, a hidden app is not treated as having a window) and two small ones (F2, F3). The model follows the design's trap list: the Retry Failed test is "this ending added a link", the preset manager now drains the queue, nothing in the new code activates the app, orders the window or touches the pasteboard, no string and no view was added, and the sheet is the existing one. The engineer's two deviations are sound and I accept them (see Deviations). The rest is manual checks for a person.

## Findings for the engineer

**F1 (medium, verify first): an app hidden with ⌘H may be treated as "no library window", which drops the sheet.**
`hasLibraryWindow` is `window.isVisible || window.isMiniaturized`. A person who presses ⌘H, or Hide Others, has not closed the window; to them it is the same "app in the background" case as R4 and the Away scenario ("the sheet is waiting on the window when the person comes back"). AppKit orders a hidden app's windows out, and I expect `isVisible` to be false then (judgment from AppKit behavior; not verified here and not in the engineer's scripts: `publish window hide` is `orderOut` on the window, not `NSApp.hide`). If so, `requested(...)` returns nil with `windowIsOpen` false and holds nothing, so the person unhides the app and finds no sheet, which is the one failure the feature exists to remove. The same doubt applies to a window on another Space or full screen on another Space (review mode uses full screen). Why it matters: R1/R4 and AC8's "visible when the person switches to the app", and Mac users do hide apps while a job runs.
Fix: count the window as present when `NSApp.isHidden`, in addition to visible or miniaturized, so only a window that is gone (ordered out by the app, not by hiding) means "no window". Add a debug command or a line in `publish opening` that hides the app (`NSApp.hide`) so it can be scripted, and show that the sheet is up after unhide. If a hidden app turns out to keep `isVisible` true, record that in `status.md` and no change is needed. For other Spaces and full screen, say in `status.md` what `isVisible` reported, or leave it to M7 below.

**F2 (low, robustness): `publishResultsMustWait` does not read `presetSheetWaits`.**
The order "preset report first, results after its close" (design §3, "Order when both wait") holds today only because `onDismiss` (which opens the report) runs before `didEndSheetNotification` (which releases the results); `status.md` observed that order. If a release ever came first, the results would open ahead of the waiting report and the report would then wait behind them. Fix: add `presetSheetWaits` to `publishResultsMustWait`. No deadlock: `modalDidClose()` opens the report and then asks for the results again, which the open manager blocks. Add a unit case beside `presetManagerDrainsTheQueue`. If you prefer to leave it, say in `status.md` that the order rests on that observed event order.

**F3 (low, user guide terms).** Two terms in the **Share links** paragraph (`docs/USER_GUIDE.md`, about line 1463 to 1465) do not match the rest of the guide and the app:
- "⌘K keyword panel": the guide's Keywords section (line 311) calls it a popover. Write "the ⌘K keywords popover" (or the guide's own words there).
- "a file panel, a question": "a question" is not a term the app uses for a dialog. Name what it covers, for example "a confirmation or alert", matching "dialog or alert" in the rest of the guide.
Everything else checks out against the catalog: **Publish Results**, **Share Link** (the section), **Copy Link**, **Copied**, **Done**, **Create Link…**, **Show Results…**, **File ▸ Publish Results…**, **File ▸ Copy Share Link**, **Create share link**. The guide says Retry Failed does not open the sheet, that every link-making run does, that nothing is copied or notified, and that no window means nothing opens: all consistent with the build and the PRD. (Status notes that a closed library window quits the app, so "no library window open" is reachable mainly by a hidden or ordered-out window; the sentence is true but narrow, and it becomes accurate for hide only after F1.)

## Deviations from the design, ruled

- **Release on `didEndSheetNotification`, not `onDismiss` (design §3 item 3, §8).** Accepted. The design asked for a `WindowModal` completion or a read of `attachedSheet`; reading `attachedSheet` at the request and releasing on the window's own end-of-sheet notification covers SwiftUI sheets and AppKit panels and alerts with no hook in `WindowModal` and nothing shared with the importer. The `onDismiss` attempt failing (still `attachedSheet` set) is a good catch and is a platform fact, not a preference. Keep `modalDidClose()`'s calls to `openWaitingPublishResults()` as well: double calls are harmless because `released` clears the request.
- **Design fallback for PRD Q3 not needed.** Accepted: the sheet is a state change on the window's binding, and the engineer observed it attach to a visible, non-key window of an inactive app, and attach on restore after miniaturize. The Dock behavior is not observable by script and is M2 and M3.
- **AC7 not scriptable.** Accepted: `begin()` refuses while a run is going, so a Publish sheet cannot be up when a run ends, and the sheet is in the same predicate as Export (scripts C and F). One theoretical gap: the Server-sheet detour of a Publish sheet. A waiting results request cannot exist while that sheet is up (no run can be going), so the observer path skipping `publish.sheetDidClose()` cannot show over it. No change.
- **AC10 with the window ordered out.** Accepted as the reachable case, with F1 as its sibling.

## Requirements and design table

| Requirement | Result | Evidence |
|---|---|---|
| R1 / AC1: opens by itself for a link-making run, Share Link first, Copy Link, Done default | Pass; Done default and visual order need a person (M1) | `finish` calls `openPublishResultsWhenFree` after Activity message and `endedRuns`; opens through the existing `showResults(id)`; sheet unchanged |
| R2 / AC2 to AC5: only for a run that made a link | Pass | `endAddedLink` counts made attempts only; scripts G1 to G7, unit `noLink` |
| Retry Failed that ends does not open (design §2) | Pass | "added" compares stored run with ending; fails-without-fix shown in `status.md`; M6 for a person |
| R3 / AC6: waits behind any sheet, alert, preset manager, ⌘K panel; never covers or discards input | Pass; typed text in real Export fields and a real panel need a person (M4) | `publishResultsMustWait` = `otherModalIsUp`, `showsPresetSheet`, `keywordEntry`, `attachedSheet`; preset manager `onDismiss` added; scripts C, D, F, K, R. F2 is a robustness note |
| R3 order with a waiting preset report | Pass by observed event order; see F2 | `modalDidClose()` order |
| New publish while a request waits (design §3) | Pass by construction | Pressing Publish closes its sheet, which releases the wait |
| R4 / AC8, AC9: no activation, no ordering front, no deminiaturize | Pass in code and scripts; Dock and screen need a person (M2, M3); hidden app and other Space unverified (F1, M7) | no activate, order, deminiaturize, notification or pasteboard calls; `openingTakesNothing` reads the source; scripts B, B2 |
| AC10: no window, nothing opens, nothing held | Pass for an ordered-out window; see F1 | script H, unit `noWindow` |
| R5 / Q2: same sheet, nothing added, no string | Pass | no view, no catalog key, no `LibraryModal` case added |
| R6 / AC11: Activity message stays, File ▸ Copy Share Link works | Pass | Activity message posted before the request; script A and J |
| R7: no auto-copy, no notification | Pass | change count unchanged; no notification API in `Sources` |
| R8 / AC14: every run opens | Pass | script G6, unit `everyRun` |
| R9 / AC13: Done or Esc closes, reopen works, Copied reset | Pass for reopen; Copied reset is `@State` of #297's sheet, needs a person (M1) | script J |
| R10: nothing extra announced | Pass by absence of any announcement code; tree not re-read here | no new `NSAccessibility` post in the diff areas |
| AC12: no link or key anywhere | Pass per engineer's search; code reads: the request holds a run ID only, debug lines print state only | `PublishResultsRequest` holds `UUID?` |
| Design §7: user guide, two places | Pass with F3 | `docs/USER_GUIDE.md` |
| Design §8: preset manager `onDismiss`; keyword panel release; debug state | Pass | `MainView`, `endKeywordEntry`, `publish opening` |
| Chrome and materials | Pass: no custom chrome introduced; the standard sheet and its glass treatment are untouched | |

## What is working (do not change)

- A single waiting run ID with "newest replaces" and "cleared when the sheet comes up by any route"; it cannot reopen after the person pressed Done.
- Putting the decision in a PhotoCore value with no AppKit, and the Retry Failed rule as a named comparison.
- Counting the ⌘K popover as busy. A sheet taking the window would close it with typed words in it, and that is the one input the design said it could lose.
- Not adding a banner or reworded Activity text: the sheet's title, time and first section already say what it is (Q2).

## Manual checks for a person

Scratch library with a fake or throwaway Immich only, never the owner's library. No VoiceOver, no macOS 15 or 26 specific checks.

- M1: app in front and idle; publish with **Create share link** on. The sheet comes up by itself with **Share Link** first, **Done** accent-filled as the default, **Copy Link** copies and is not the default. After Done, **File ▸ Publish Results…** shows **Copy Link**, not **Copied**.
- M2: another app in front when the run ends. The sheet does not take the screen or the keyboard, the Dock icon does not bounce, and switching to the app shows the sheet.
- M3: library window minimized when the run ends. It stays in the Dock; restoring it shows the sheet.
- M4: Export up with words typed in its fields (and again with a real open panel) when the run ends. Neither is covered, dismissed or changed; the results come up after it closes.
- M5: ⌘K popover open with typed words when the run ends. The words are kept, the sheet waits and opens when the popover closes.
- M6: **Retry Failed** from the results of a run that has a link. When the retry ends no sheet opens by itself.
- M7 (after F1): press ⌘H while the run is going; unhide after it ends. The sheet is on the window. Repeat with the window full screen on its own Space while you are on another Space.
- M8: with the app in front, a sidebar rename field and the search field each holding typed text when the run ends. The text is kept (scripts could not make the window key).
- M9: Reduce Transparency and Increase Contrast on the sheet (unchanged, but now seen unprompted): Done and Copy Link remain distinguishable, and text is legible.
- M10: keystroke cost, a judgment check: with the grid in front, type a rating digit just as the sheet comes up. It goes to the sheet and does nothing harmful. Accepted by design §4; confirm it feels acceptable.

## Review fixes

Open: F1, F2, F3. The reviewer confirms each here after the engineer's fix.
