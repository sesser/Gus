# Activity item that stays: design review

Owner: apple-ui-designer. Issue #327, slug `activity-item-persistent`, Complexity
Routine. Reviewed 2026-12-03 on branch `feature/activity-item-persistent`
(HEAD `7ba95d7`) against the PRD (the issue body), `design.md` and `status.md`.
Read: `ActivityToolbarItem.swift`, `ActivityAnchorProbe.swift`, `MainView.swift`
(`BrowserView`), `LibraryCommands.swift`, `LibraryMenuContext.swift`,
`LibraryModel.swift` (Activity functions), `ActivityLog.swift`, the
`activity` commands and `printState` in `DebugScript.swift`, the String Catalog
entries, `ActivityItemPersistenceTests.swift`, and `docs/USER_GUIDE.md`.
I did not build or run the app; the results the engineer reports in `status.md`
(script runs, `menuitems`) are taken as reported, and what only the real toolbar
can show is in the manual checks.

## Verdict

**Pass, with manual checks.** The implementation follows the design on every
point I can check from the code: the item is always present, the badge is a count
or a triangle and never relies on color, messages are read on open and kept,
Clear and Window ▸ Activity (⌘0) are where the design put them, and the
strings, help text and guide match. Both choices the engineer made inside the
design's room are accepted (rulings 1 and 2 below). No findings need a fix before
QA; four small points are listed as optional, and the look of the real toolbar
item (M1) is the one thing nobody can judge from a snapshot.

## Rulings on the engineer's two choices

### 1. Badge placement: accepted

The label reserves 10 pt trailing and 6 pt above and below the symbol, and the
badge (14 pt) overlaps the symbol's top trailing corner by about 4 pt. My offset
(6 pt right, 5 pt up) was a number written without drawing it, and the engineer
drew it (`activity badge`) and found the badge over the symbol's lines. Placing
a badge on a corner, not on the glyph's strokes, is the point of the design
(§3: "overlaps the symbol's top trailing corner", and the reserved-room rule). The
vertical reservation is symmetric, so the symbol stays on the toolbar's center
line, and the width is reserved at rest, so the badge appearing moves nothing
(design §2). Not moved inline: correct, because inline was only the fallback for a
clipped two-digit badge, and no clipping is shown.

Two things this does not settle, both for M1 on the real toolbar:

- The reserved 10 pt sits only on the trailing side, so at rest (no badge) the
  symbol is not centered in its capsule. The design accepted that cost in §2
  ("a trailing padding on the symbol"); whether it reads as lopsided next to
  Export and Publish is a look. If it does, the fix is to balance it (a smaller
  trailing reserve with the badge nearer the corner, or the same reserve split
  to both sides, which makes the item about 5 pt wider and moves the badge's
  corner out with it), not to remove the reserve.
- The 6 pt above and below must not make the item taller than its neighbors.

### 2. Fallback anchor at the top of the browser column: accepted

The design asked for the content area's center, under the toolbar. The engineer
reused the ⌘K popover's anchor in `BrowserView`, so it centers on the browser
column (the grid or loupe) and not on the whole window. I accept it, for
these reasons:

- The reasons in design §8 still hold: it appears at the top of the content, where
  the item usually sits, it covers the grid's first row and never the sidebar
  or inspector, and it does not depend on where AppKit puts an overflowed item.
  Centering on the column is, if anything, a better fit for the last point: the
  popover then sits over the content it belongs to, not half over a side pane
  when the sidebar and inspector have different widths.
- The difference from the window's center is at most half the width difference of
  the two side panes. In the 760 pt run the status reports the popover centered
  at 340 against the window's 380; in a wide window with both panes open it is
  inside the grid either way.
- It is a spot already proven to present a popover in this view (⌘K), including
  under `.allowsHitTesting(false)`.
- The arrow points up at the column's top edge, with nothing to point at. That
  was true of the design's anchor too; HIG Popovers' "point as directly as
  possible to the element that revealed it" cannot be met when the element is
  not on screen, and the next best thing is a stable, predictable spot.

Update to `design.md` §8 case 3 is not needed beyond this ruling: read "the top of
the browser column, horizontally centered" for "the window's content area". The
guide's "at the top of the window" is still true for a person.

One consequence to know: the engineer found that the status item did not overflow
even with 13 palette items in a 700 pt window, so the only reachable fallback today
is a hidden toolbar (`toolbar visible off`). That makes the fallback rarer than the
design assumed, not wrong. The fallback binding reset (design §8, last paragraph)
was not built and nothing needed it; agreed.

## Requirements table

| # | Requirement (PRD or design) | Result | Evidence |
|---|---|---|---|
| R1, AC1, AC2 | Item always in the toolbar; resting symbol is not the "i" | Pass | `ActivityToolbarItem` has no `.hidden`; `LibraryToolbar` change; symbol `list.bullet.rectangle`; `activity` output `itemOnScreen true` throughout (status AC1). The toolbar's other items not shifting: M1 |
| R2, AC3 | Job progress and title, Stop, delay, order unchanged | Pass | `jobs(_:)` body unchanged; the label shows the first job, no badge (design §2); held publish run in status |
| R3, AC4 | Unread indicator, warning state, not by color alone | Pass in code; look is M1 | `ActivityBadgeView`: capsule with digits or `exclamationmark.triangle.fill`; monochrome (`.primary` on `.background`); `ActivityLog.badge` unit test |
| R4, AC5 | Opening marks read, keeps every message | Pass | `setPopoverShown(true)` calls `markRead`; `post` under an open popover raises nothing; `openingThePopoverReadsTheMessagesAndKeepsThem` |
| R5, AC6 | Clear removes all messages, leaves jobs, empty text, no badge | Pass | `clear()` empties and zeroes unread, keeps `nextID`; button shown only with messages; "Nothing is running." when no job and no message; script click on Clear with a job running |
| R6, AC7 | 20 newest; repeat moves to the end | Pass | `post` unchanged in that part; `twentyOneDistinctMessagesKeepTwentyAndARepeatMovesToTheEnd` |
| R7, AC8 | Window ▸ Activity opens the popover, enabled with an empty log, one popover at a time | Pass by code and script; drawn menu is M3, M4 | `LibraryCommands` `windowCommands`; `canShowActivity = !otherModalIsUp && !showsPresetSheet && !isReviewing`; toggle closes an open popover; the two popover bindings are exclusive on `anchor` |
| R8 | ⌘0 | Pass | `.keyboardShortcut("0", modifiers: .command)`; the only other "0" is the bare rating key (`LibraryCommands` l.429) |
| R9, AC9 | Show Results… stays on the message | Pass | Row button unchanged, closes the popover then opens the sheet; the message stays (status AC9) |
| R10, AC10 | Memory only; no link, address or password anywhere | Pass | `ActivityLog` has no encoding, file, defaults or logging (`theLogNeverLeavesMemory`); the item's help and value come from the count only (`theItemNeverReadsAMessage…`); status shows 0 matches in output, library and preferences; a second launch starts at 0. The debug `print activity` line prints `last [title] text`, as before; messages never carry a link (#326 design §5) |
| R11, AC11 | Debug script updated | Pass | `open`, `close`, `toggle`, `window`, `clear`, `post`, `badge`, `snapshot`, `click`; `print activity` has item state, popover, anchor, on screen, `itemOnScreen`, count, last; the old `visible` field is gone |
| R12 | Help and accessibility label and value | Pass | Tooltip and value are `ActivityText.unread(badge)` or `Activity`; label `Activity`, or the job text while a job runs (design §9); the badge view is `accessibilityHidden`; plural variants for both keys, with comments (`theNewStringsHavePluralVariantsAndComments`) |
| D §2 | Symbol, capsule, no layout shift, no badge while a job runs | Pass in code; M1 | `ActivityRestLabel` reserves the room; `badge(jobsRunning:)` returns none for a job |
| D §3 | Count capsule or triangle, monochrome, 10 pt, locale count | Pass | `.caption2.weight(.semibold)`, `.monospacedDigit()`, `count.formatted()`; no hue named |
| D §5 | Read on open; A1 and A2 superseded; `showsItem` gone | Pass | `ActivityLog.swift`; `status.md` "Superseded rulings"; repository search finds `showsItem` only in history files and `docs/SCOPE.md` (the product manager's at Ship) |
| D §6 | Popover layout, Clear footer, hidden when empty, not the default button, stays open | Pass | `ActivityPopover`: jobs, divider, scroll list, divider, trailing `Clear` with tooltip `Remove all messages`; no `.keyboardShortcut`, no `.defaultAction` |
| D §6.3 | Long list scrolls under a cap, jobs and Clear pinned | Pass in code; M2 | `AppKitScrollView` (kept per CLAUDE.md, a defensible choice), height `min(listHeight, min(360, half the screen's visible height))`; clicks inside and outside it worked in the script |
| D §7 | Menu placement | Pass | Window ▸ Activity ⌘0 after Zoom, separator before it, before the window list (`menuitems`, status). See "Menu placement" |
| D §7 | Title stays `Activity`; toggles | Pass | static `Button("Activity")` calling `toggleActivityPopover()` |
| D §8 | Anchors | Pass, with ruling 2 | `ActivityAnchorProbe` (toolbar visible and the item in `visibleItems` with a visible view); `.item` else `.window`; script positions in status |
| D §10 | Strings | Pass | `%lld unread messages`, `… including a warning`, `Remove all messages` added with comments; `Activity` and `Clear` comments extended |
| D §13 | Tests | Pass | `ActivityLogTests` changed as the design listed; `ActivityItemPersistenceTests` new; the two tests that pinned the superseded rule removed |
| D §14 | Guide terms | Pass | See below |
| Non-goals | No change to message wording, the Publish Results sheet, #326's auto-open, the limit | Pass | Not touched in the files read |

## Menu placement

`CommandGroup(after: .windowSize)` with a `Divider()` then `Activity ⌘0` puts the
item in the Window menu after the system's Minimize and Zoom group, set apart by
a separator, ahead of the window list. That is where design §7 asked for it, and
it matches the one precedent on the Mac for this exact command (Mail's
Window ▸ Activity, ⌘0), which is why ⌘0 was a good choice and not only a free key.
The title is static and never `Show`/`Hide`, as ruled. I cannot see the drawn
menu from here; the order is the engineer's `menuitems` output, and the dimmed
look under a sheet and in Review is M3 and M4. The command is dimmed, not hidden,
whenever a sheet, alert, preset sheet or Review is up, which is the design.

Two small things about the command, neither a finding:

- `canShowActivity` does not test the ⌘K popover (`keywordEntry`). A menu choice
  closes a transient popover before it acts (the #56 check), and with ⌘K open
  its panel is the key window, so the focused value is probably absent and the
  command dims; either way two popovers cannot stack at that spot. M3 includes it.
- If ⌘0 turns out dead while the Activity popover itself is key (the engineer's
  open point), the design accepts it (§7, AC8); Escape or a click outside closes it.

## User guide against design §14

`docs/USER_GUIDE.md` ll. 300 to 311 (the Activity paragraph) and the publish
results paragraph (ll. 1425 to 1433):

| Design §14 term | In the guide | Result |
|---|---|---|
| **Activity**, the item and **Window ▸ Activity**, **⌘0**, always there, work in progress with **Stop** | "The toolbar's **Activity** item (also **Window ▸ Activity**, ⌘0) is always there. It shows imports, exports, merges and other work in progress, with **Stop**." | Pass |
| **unread messages**; a number, or a triangle with an exclamation mark for a warning; opening Activity reads them | "a number for the **unread messages**, or a triangle with an exclamation mark when one of them is a warning. Opening Activity reads them, and a message posted while it is open is read at once" | Pass. The word "badge" is not used; the description says the same thing, and "badge" elsewhere in the guide names other things, so I prefer it as written |
| keeps the latest 20 until **Clear** or quit; a repeat moves to the top; nothing saved | "The messages stay (the latest 20, a repeated one moves to the top) until you **Clear** them … or quit: nothing is saved between launches." | Pass |
| **Clear** removes all messages and leaves running work alone | "**Clear** them, which leaves running work alone" | Pass |
| **Show Results…** stays while the message is in Activity; **File ▸ Publish Results…** does not depend on it | l. 1427 and l. 1428 | Pass |
| Item not in view: **Window ▸ Activity** opens the list at the top of the window | "When the item is not in view (the toolbar is hidden), **Window ▸ Activity** opens the list at the top of the window; with it open, the command closes it." | Pass. The design's "narrow window" is left out, which is accurate: the engineer found the status item does not overflow |
| No "popover" for this feature | The words "list" and "open" are used; no "popover" in the new text | Pass (the two uses at ll. 320 and 1475 are the ⌘K keywords popover, older text) |

Also correct: "The command is dimmed while a sheet or alert is up and in Review."
Menu names match the code (`Activity`, `Clear`, `Show Results…`, `Publish Results…`).

## Findings

None that blocks QA. Optional, for the engineer's judgment, none a violation:

1. **Optional.** `ActivityAnchorProbe` finds the item by `itemIdentifier.rawValue
   .contains("activity")`. It works on the bundle (the status run shows
   `itemOnScreen true` and `false` as expected), but a substring match on a
   system-generated identifier would also match any future toolbar item with
   "activity" in its id. Prefer a hasSuffix or equality test on the form SwiftUI
   actually gives, if the engineer knows it; otherwise leave it.
2. **Optional.** `ActivityPopover` starts with `listHeight` 0 and fills it in
   from `onGeometryChange`, so on first show the list may be laid out at 0 pt and
   then grow, which can make the popover resize once as it opens. The status
   snapshots show the final size, which does not tell whether there is a visible
   step. M2 looks for it; if there is a jump, give the first pass the list's
   fitting height (or a nonzero estimate) instead of 0.
3. **Optional.** `status.md` says `activity buttons` was written and removed. Fine; no
   action, noted so QA does not look for it.
4. **Optional, doc only.** `docs/SCOPE.md` ll. 215 to 217 still describe
   `ActivityLog.showsItem` and the `isPopoverShown` binding. That is the product
   manager's at Ship, as `status.md` says; listed here so it is not missed.

## Improvements (judgment, not violations)

- The badge's count is dropped for a warning (a triangle only). That is the
  design's call (worst state wins, shape carries it), and the tooltip gives the
  count. If the owner finds that a warning among five unread loses too much, the
  alternative is the triangle with the count beside it. Not recommended now: a wider
  badge and a second thing to clip.
- Nothing about Clear needs a confirmation; keep it so.

## What's working, so it is not changed

- One place reads messages (`setPopoverShown(true)`), one place clears
  (`clear()`), and `nextID` is never reused.
- The two popover presentations are bound to the same state and exclusive by
  `anchor`, so a second popover cannot stack and nothing can be left "open" with
  no popover (the binding's setter ends false).
- The tooltip and value come only from the badge, never a message; a test pins it.
- Jobs show exactly as before; Stop and the popover rows are unchanged.
- The popover keeps `AppKitScrollView` for the list, per CLAUDE.md's rule, and the
  engineer proved clicks reach Show Results…, Clear and Stop on a copy of the
  bundle.

## Superseded ruling

`docs/features/ui-redesign/design.md` §10 (A1 and A2 of #56) is now marked as
superseded by this feature, with a one-line pointer added there (owed by me per
design §5).

## Manual checks for a person

Run the bundle (`Scripts/build-app.sh`) on a scratch library from `photobench`
with `--library-root`, never the real library. To get messages and a long list
without work, a debug script can post them (`activity post <text>`, `activity post
warning <text>`) and then wait. No VoiceOver check and no check specific to
one macOS release is asked for.

The engineer's M1 to M5 are kept (same intent) and extended here; QA lists them
for the owner.

- **M1. The look of the real toolbar item** (the toolbar's glass is blank in a
  snapshot). With no messages, with one information message (a 1 in a capsule),
  with ten or more (two digits), and with a warning (a triangle with an "!"), in
  Light and Dark, and with Increase Contrast and Reduce Transparency on:
  - the three states are different at a glance, without relying on color;
  - the badge is not clipped by the capsule's end, in particular with two digits;
  - the item's width does not change when the badge appears or goes;
  - the symbol at rest does not look off-center next to Export and Publish, and the
    item is not taller than its neighbors (ruling 1);
  - the other toolbar items do not move when a job starts and ends (AC2).
- **M2. The long list.** Post 20 messages (some long) in a laptop-size window: the
  list scrolls, Clear and any job's Stop stay in view, nothing is cut off at the
  screen's edge; the popover does not visibly resize or jump as it opens;
  Show Results… (when one is present), Clear and Stop respond to a real click;
  Clear leaves "Nothing is running." (with no job) and the badge is gone.
- **M3. ⌘0.** With the item visible: the popover opens under the item and ⌘0 with
  it open closes it, never a second one. With the toolbar hidden (View ▸ Hide
  Toolbar): the popover opens at the top of the content, under where the toolbar
  was, arrow pointing up. With the ⌘K keywords panel open: nothing stacks. If
  ⌘0 does nothing while the Activity popover has the keyboard, say so (accepted,
  design §7); Escape and a click outside must still close it and leave the badge
  and Window ▸ Activity working.
- **M4. The menu.** Window ▸ Activity ⌘0 is under Zoom, after a separator, and is
  enabled with an empty log; it is dimmed while a sheet is up (Export, Publish
  Results) and in review mode, and no popover is left open after entering review
  or a sheet.
- **M5. A link-making publish run, end to end with a real mouse.** The sheet opens
  by itself; after closing it the badge shows (the message was not read); open
  Activity and Show Results… opens the sheet again; Clear removes the message and
  File ▸ Publish Results… still works.
- **M6. Read on open.** With two messages unread, open Activity: the badge
  goes at once. Post a message while it is open (an export ending): it appears in
  the list and no badge appears after closing. Close and reopen: both messages
  are still there.
- **M7. Reduced chrome.** With Reduce Motion on, nothing about the item or popover
  needs motion (there is none to see); with Increase Contrast the badge's capsule
  edge and the triangle are still distinct from the symbol beside them.

## Requirements issues

None. The PRD's R7 mention of "removed by toolbar customization" cannot happen
(the item's customization is disabled, design §2); the design and the code
handle hidden and overflowed only, and the PRD needs no change.
