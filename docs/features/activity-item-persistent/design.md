# Activity item that stays: design

Owner: apple-ui-designer. Issue #327, slug `activity-item-persistent`, Complexity
Routine. Written 2026-12-03 against the approved PRD (the issue's body). Answers
the PRD's Q5. Verified against the HIG pages Toolbars and Popovers (read
2026-12-03, markdown versions). Code read: `ActivityToolbarItem.swift`,
`ActivityLog.swift`, `LibraryToolbar.swift`, `LibraryCommands.swift` (View menu
section), `ToolbarMetrics.swift`, the `activity` commands in `DebugScript.swift`,
`docs/features/activity-popover/` (#56), `docs/UI_REDESIGN.md` l.279 and
`docs/features/publish-results-on-link/design.md` §3 and §5 (#326).

## 0. Summary of the decisions

| Question | Decision |
|---|---|
| Resting symbol | `list.bullet.rectangle` (a log), never the "i" in a circle (§2) |
| Badge | A count, not a dot. Information: a monochrome capsule with the number. Warning: a monochrome triangle with an exclamation mark, no number. Drawn in the item's own view, not the system's badge (§3) |
| Warning, not by color alone | The badge changes shape and glyph (capsule with a digit, or triangle with "!"); no color carries any state (§3) |
| Unread moment | Messages are read when the popover **opens**, and anything posted while it is open is read at once. Supersedes the "read on close" ruling A1 of #56 (§5) |
| Clear | A bordered `Clear` button in a footer row at the bottom of the popover, trailing, under a divider; shown only while there are messages; the popover stays open (§6) |
| ⌘0 with the popover open | Closes it: Window ▸ Activity toggles, like a second click on the item. The menu title stays `Activity` (§7) |
| Anchor for the menu command | The item, when it is on screen; otherwise the top of the window's content area, horizontally centered, just under the toolbar (§8) |
| Help and accessibility | Label `Activity`; unread count as the value and the tooltip (§9) |
| Tall list | The messages scroll under a height cap; jobs and Clear stay put (§6.3). Not in the PRD: a consequence of R4 and R6 |

## 1. What the person is doing

The person wants a place to go back to. Activity is a log with a state (anything
new?), one housekeeping action (Clear) and a front door that exists in three
forms: the toolbar item (pointer), Window ▸ Activity (menu), ⌘0 (keyboard).
Everything below serves that, and nothing changes in which events post a
message, in message wording, or in how jobs show (PRD Non-goals).

Serves: HIG Toolbars, macOS: "Make every toolbar item available as a command in
the menu bar. Because people can customize the toolbar or hide it, it can't be
the only place that presents a command."

## 2. The item at rest

- Always in the toolbar (R1). `ToolbarItem(id: "activity", placement: .status)`
  loses its `.hidden(!isVisible)`. It keeps `.customizationBehavior(.disabled)`:
  the item is now the permanent front door, and a person who removed it could no
  longer see that something is unread. (So "removed by toolbar customization" in
  the PRD's R7 cannot happen on the library window's toolbar; View ▸ Hide Toolbar
  and a narrow window still can, see §8.)
- Symbol: **`list.bullet.rectangle`**, monochrome, the toolbar's default symbol
  size and weight (same as the Export and Publish items' symbols). Why this one:
  it reads as a list of entries, which is what the popover is, and it matches no
  neighbor (Export is `square.and.arrow.up`, Publish `paperplane`). Rejected:
  `bell` (promises notifications, which are a Non-goal, and Notification Center's
  vocabulary), `tray`/`tray.full` (reads as import/inbox, and `tray.and.arrow.down`
  is the common Import symbol), `clock.arrow.circlepath` (reads as the undo
  History, which this app also has), anything in a circle (HIG Toolbars: "Prefer
  system-provided symbols without borders", and it was the "i" problem again).
  Whether `list.bullet.rectangle` is in the system's symbol set on macOS 26 is
  known to me from the symbol catalog, but I have not rendered it here: the
  engineer confirms it draws and tells me if not (fallback in order:
  `list.bullet.clipboard`, `text.justify.left`).
- Capsule: as today (`toolbarCapsuleInset`, `ToolbarMetrics.capsuleInset`, 8 pt);
  nothing in `ToolbarMetrics` changes. The glass capsule is the system's; no
  custom background.
- **No layout shift.** The item's resting width is the same with and without a
  badge: the label reserves the badge's room (§3) so the badge appearing does not
  move the symbol or its neighbors. A running job still makes the item wider, as
  today (R2); no change to jobs.
- While a job runs the item shows the job (progress and title) and **no badge**.
  There is no room for both without making an already wide item wider, and the
  messages posted meanwhile are one click away. The badge shows when the job
  ends, if anything is unread then. Unchanged from today, where unread was
  shown only while idle.

## 3. The unread indicator (R3, R12)

**Count, not a dot.** A dot says "something", a count says how much, and the
count costs the same space. The log holds at most 20, so the badge never needs
"99+": two digits is the widest.

Not the system's badge. macOS 26 has one on `NSToolbarItem` (AppKit; a thread on
the developer forums reports it with a fixed red fill, from the beta; I could not
verify what shipped). SwiftUI's `ToolbarItem` has no badge modifier that I could
find, and reaching the `NSToolbarItem` behind a SwiftUI toolbar means walking the
window's `NSToolbar`, which SwiftUI rebuilds. That makes a custom badge the
smaller risk. Custom chrome justification (WORKFLOW rule): a 14 pt capsule and a
triangle, drawn with SF Symbols and standard shape styles inside the item's
label, no custom background, no blur; it forfeits only the system's badge
placement, which SwiftUI does not offer.

| State | Badge (top trailing corner of the symbol) |
|---|---|
| Nothing unread | none |
| Unread, no warning among them | A capsule, filled `.primary`, with the count in `.background` (the inverse of the fill), `caption2` semibold (10 pt, the smallest the HIG recommends), monospaced digits, minimum width equal to its height (14 pt, a circle for one digit) |
| Unread, at least one a warning | The symbol `exclamationmark.triangle.fill`, filled `.primary`, about 14 pt, no number. The "!" is the symbol's own knockout |

- **Not color alone.** The three states differ in the badge's existence, shape
  (rounded capsule with a digit, or a triangle with "!") and glyph. No state uses
  a hue. Monochrome is also the HIG's preference for the toolbar ("Reduce the use
  of toolbar backgrounds and tinted controls"; Liquid Glass keeps tint for the
  primary action), it ignores the person's accent color (a yellow accent would
  fail white-on-accent contrast), and `.primary` on `.background` is the
  strongest pairing the system gives, so Increase Contrast needs no special case.
  Judgment, not Apple policy: a red or orange badge is the common convention, but
  neither survives every appearance with 4.5:1 text, and the warning is already
  carried by shape.
- A warning drops the count. The tooltip and the accessibility value carry it
  (§9). "Worst state wins" is how the old icon swap worked too.
- Placement: the badge overlaps the symbol's top trailing corner (offset about
  6 pt right and 5 pt up). The label reserves that room (a trailing padding on
  the symbol, not an offset that escapes the label's frame) so the capsule's
  rounded end does not clip it. If a two-digit badge still clips at the capsule's
  end on the bundle, the engineer moves the badge inline, after the symbol,
  with the same reserved width, and says so in `status.md`; do not shrink the
  text below 10 pt.
- No animation on the badge's appearance (nothing needs it). With Reduce Motion
  nothing changes.
- The count formats with the locale (`count.formatted()`), not a string key.

## 4. While a job runs (R2)

Unchanged: progress bar or spinner and the fitted title (`toolbarTitle`), Stop
and the job rows in the popover, the 5-second delay for previews and keyword
suggestions, multi-job order. The item's `.help` while a job runs stays
`Activity`.

## 5. When messages count as read (R4): ruling

**Read when the popover opens. A message posted while the popover is open is
read at once.** `unseenCount` and `unseenHasWarning` are 0 whenever the popover
is open, and `post` does not raise them then.

Why this differs from #56's A1 ("read on close", `docs/features/ui-redesign/design.md`
§10): A1 existed because reading hid the item, and the hidden item was the
popover's anchor (A2 kept an `info.circle` under the open popover for the same
reason). With an item that never hides, the reason is gone, and the PRD (R4, AC5)
asks for the indicator to clear on open. Reading on open is also what the person
sees: the list is in front of them, new rows included, so a badge under an open
popover would count what they are looking at. The A2 state ("the popover is open
and its job ended with nothing unread, so show an `info.circle`") disappears: the
item then shows the resting symbol, no badge.

Consequences for the model: `setPopoverShown(true)` marks everything read;
`isPopoverShown` stays on the log because the toggle (§7) and the anchor (§8)
need it; `showsItem(jobsRunning:)` goes. The engineer ends with one place that
reads messages, as #56's code review wanted, now on open. The engineer records in
`status.md` that A1 and A2 are superseded; `ui-redesign/design.md` §10 gets a
one-line pointer from its owner (me) on the next design pass, not in this change.

No per-row "new" marker. Marks clear on open, so the list cannot say which rows
were new; each row's age (`Text(date, style: .relative)`) already does that job.

## 6. The popover (R5, R6, R9)

### 6.1 Layout, top to bottom

1. Job rows (unchanged: title, detail, bar or spinner, Stop).
2. A `Divider` when there are jobs and messages (unchanged).
3. The message rows, newest first (unchanged: symbol, title, text, age, Show
   Results… where the message has it). Rows keep their per-row `info.circle` and
   `exclamationmark.triangle` symbols: they describe the message, not the item.
4. When there is at least one message: a `Divider`, then one row with a
   trailing-aligned **`Clear`** button.
5. With no job and no message: `Nothing is running.` (existing key), no divider,
   no Clear.

### 6.2 Clear

- **Label `Clear`** (existing key; the PRD's name). Tooltip `Remove all messages`
  (new key). It says what it does to the log and, by saying "messages", that
  running jobs are untouched. No ellipsis (no further input), no confirmation: the
  messages are in memory, already read, and the results of a publish run stay
  reachable through File ▸ Publish Results… (PRD, Fit with #326). Not undoable;
  Undo is for catalog changes in this app, and a log is not one.
- **Style:** the default bordered button, the same as Stop and Show Results… in
  the same popover. Not the default button (no Return binding: Return must never
  wipe the log by accident), no keyboard shortcut. Tab reaches it. It is
  `.controlSize` regular like its neighbors; a plain-text link would look like
  more message text.
- **Why the bottom:** the jobs are the urgent part and sit on top; Clear acts on
  the list above it and ends the scan the way a list's footer action does. It
  stays pinned when the list scrolls (§6.3).
- **Hidden, not dimmed, with no messages.** Convention is to dim unavailable
  menu items so they stay findable; an in-content button for an empty list is
  noise, and `Nothing is running.` already says there is nothing to do. (Show
  Results… is shown only where it applies, on the same reasoning.)
- **After Clear:** the popover stays open (a popover closes when the person picks
  something that ends their task, HIG Popovers; here they may want to see the
  empty state, and AC6 expects it). The list is empty, `Nothing is running.` shows
  with no job, a running job's row and its Stop stay, and the item shows no badge.
- `ActivityLog` gets one `clear()` that removes the messages and zeroes the
  unread state and nothing else; it does not reset `nextID` (ids stay unique so
  SwiftUI diffing stays right).

### 6.3 A long list (judgment; not in the PRD)

Before this feature the list rarely held more than a few rows, because reading
removed them. Now it will often hold 20, and each row is two to four lines: well
over a screen tall on a laptop. A popover too tall for the screen gets clipped or
pushed, and Clear would be off screen. So: the message rows go in a scroll area
whose height is its content's, up to **about 360 pt**; jobs stay above it and the
Clear row below it, both pinned. 360 pt shows about five rows and is an estimate;
the engineer may adjust it to fit rows on the bundle, and the cap must never push
the popover past the screen's visible height (use the smaller of the two). Popover
width stays 320 pt.

`CLAUDE.md`'s "No SwiftUI `ScrollView` under the toolbar" rule is about the
inspector under the toolbar; a popover is a window of its own. The engineer still
checks on the bundle that clicks reach Show Results…, Clear and Stop inside it
(the debug script's `activity click`), and uses `AppKitScrollView` if they do
not. The row's accessibility grouping (`.combine` or `.contain` by `actionID`) is
kept.

## 7. Window ▸ Activity and ⌘0 (R7, R8)

- Menu: **Window ▸ Activity**, shortcut **⌘0**. A `CommandGroup` in
  `LibraryCommands` placed in the Window menu (`.windowSize`/`.windowList`
  placements, after Minimize and Zoom, before the window list and Bring All to
  Front); the engineer confirms on the bundle that it lands in the Window menu, in
  the system's grouping, and not at its top or in another menu. Bare `0` is the
  rating shortcut; ⌘0 is a different key equivalent and does not collide.
- **Title stays `Activity`**, never `Show Activity` / `Hide Activity`. Menu names
  are stable (HIG Menus: a command keeps one name), and a dynamic title would
  hardly ever be seen as "Hide": a menu opening closes a transient popover first
  (#56 manual check M6), so a person choosing the item from the menu always finds
  it closed. (The app's other toggles, Show Grid / Show Loupe, name a state the
  person can see while the menu is open. This one cannot.) No checkmark.
- **Toggles.** With the popover open, ⌘0 closes it, the same as a second click on
  the item (#56 S2) and as Show/Hide Toolbar. It never stacks a second popover
  (HIG Popovers: "Show one popover at a time"). Chosen from the menu with the pointer
  it opens the popover, since the menu has already closed it; that is the
  expected result and not a defect. Engineer check: with the popover key,
  confirm ⌘0 still reaches the command. The command reads `@FocusedValue`
  (`LibraryMenuContext`), and a popover is its own window, so the focused value may
  not resolve while the popover has the keyboard and the item would dim. If so, the
  fallback is that ⌘0 is dead while the popover is up and Escape or a click outside
  closes it (AC8 allows either); say so in `status.md`.
- **Enabled** whenever the library window is key and can show a popover; with
  an empty log, nothing unread and no job it is enabled (R7). **Disabled** while a
  sheet or alert is up on the library window (`otherModalIsUp`, the same test Show
  Results… uses), while a preset or other sheet is up (`showsPresetSheet`, as
  `CopyAdjustmentsActions` does), and in review mode (`isReviewing`): HIG
  Popovers, "Don't show another view over a popover", and a sheet blocks the
  window anyway; review mode removes the window's chrome on purpose, and #56
  already found that entering it closes the popover. Disabled, not hidden, as for
  every command (the menu is how people learn what exists).
- No Activity command in the standalone importer: it has no Activity item.
- No toolbar item to add: the item exists; the command completes it.

## 8. Where the popover anchors (Q5)

Three forms of "the item is not there to point at": a narrow window moved it into
the toolbar's overflow menu, View ▸ Hide Toolbar, and the toolbar auto-hiding in
full screen. (Customization cannot remove it, §2.) HIG Popovers: "Make sure a
popover's arrow points as directly as possible to the element that revealed it."

1. **A click on the item**: anchors to the item. Always.
2. **Window ▸ Activity / ⌘0 with the item on screen**: anchors to the item, so the
   arrow points at the element the command stands for. Same `arrowEdge` as today,
   so the popover opens below the item.
3. **Window ▸ Activity / ⌘0 with the item not on screen** (overflowed, toolbar
   hidden): anchors to a fixed, invisible, 1 pt anchor in the **window's content
   area, horizontally centered, directly under the toolbar's bottom edge** (at the
   very top of the content when the toolbar is hidden), opening downward with the
   arrow pointing up. Why there: it is where the item sits in a wide window and
   where the person's eyes go for window-level status, so the popover appears
   where Activity usually is; it covers the least content (the grid's first row,
   not the sidebar or inspector); and it is stable, so it does not depend on
   AppKit exposing where an overflowed item would be. Engineer: if the shipped
   bundle shows the status item sitting somewhere other than the center, center
   the fallback on that spot instead and say so in `status.md`.

Implementation boundary, for the engineer. There are two popover presentations
(one on the item, one on the fallback anchor in the content view), and exactly one
is ever bound to `isPopoverShown`: the model records which anchor the open popover
uses (a small `item` / `window` value next to the open state), set by who opened
it. The command picks the anchor by asking whether the item's view is in a window
and visible (`window != nil`, not `isHiddenOrHasHiddenAncestor`, and its frame
within the toolbar's visible bounds). I have not verified how SwiftUI's
bridged toolbar reports an overflowed item's view, so the check is the engineer's
to make and record. If that test is unreliable, fall back to what #56 learned:
when SwiftUI cannot present a popover from a view that is not on screen it sets
the binding back to false. The command may therefore present on the item, and if
the binding is reset to false in the next update, present on the fallback
instead. If a popover is open and the window then changes under it (resize into
overflow, full screen, review), it closes and `isPopoverShown` ends false (the
binding's setter, as #56 built it); nothing may end with the state true and no
popover.

## 9. Help text and accessibility (R12)

The label is a name, the unread count is a value: label `Activity` always, value
the count. (No VoiceOver check is requested; this is the specification.)

| State | Tooltip (`.help`) | Accessibility label | Accessibility value |
|---|---|---|---|
| Idle, nothing unread | `Activity` (existing key) | `Activity` | none |
| Idle, unread, no warning | `1 unread message` / `N unread messages` | `Activity` | the same |
| Idle, unread, a warning among them | `1 unread message, including a warning` / `N unread messages, including a warning` | `Activity` | the same |
| A job is running | `Activity` | the visible job text, as today | none |

The old tooltip and label showed the newest message's text. They no longer do:
once messages persist, "the newest message" is often old and read, which is
review item I1 of #56, and each new message is already announced when it is posted
(`LibraryModel` announces with medium priority). A count answers "is there
anything new" without opening the popover, and no message text, and so nothing
from a link-making run, reaches a tooltip (R10).

## 10. Strings (CLAUDE.md, Naming rules)

All through `Sources/PhotoUI/Resources/Localizable.xcstrings`, by hand; none holds
the product name.

| Key | Use | New |
|---|---|---|
| `Activity` | menu item, tooltip, accessibility label | no (exists) |
| `Clear` | popover button | no (exists at line 6936; the engineer confirms its translation is a verb that fits "clear the log") |
| `Remove all messages` | Clear's tooltip | yes |
| `%lld unread messages` | tooltip and value; plural variants `one` ("1 unread message") and `other` | yes |
| `%lld unread messages, including a warning` | same, with a warning; plural variants `one` and `other` | yes |
| `Nothing is running.` | empty text | no (unchanged) |

Comments on each new key say where it appears. `LocalizationTests` fails on a UI
literal with no entry, so the table above is the complete list.

## 11. Fit with #326 (Publish Results on a link-making run)

- A link-making run posts the same message, with the same text (it never carries
  the link) and its **Show Results…** button, as `publish-results-on-link/design.md`
  §5 says. Nothing in this design touches that message, the sheet, or its auto-open.
- The sheet opening does not mark the message read (owner ruling in the PRD): the
  badge shows (a warning's triangle if the message is a warning, else the count)
  after the sheet closes, because the popover was not open. Opening the popover
  reads it, as any message.
- Show Results… closes the popover, then opens the sheet, as today. The message
  stays in the log (R9). Clear removes it like any other; File ▸ Publish Results…
  and File ▸ Copy Share Link do not depend on the log.
- #326's rule that "the Activity popover closes when the sheet comes up (it is
  transient)" holds, and its sentence "opening the popover has already marked the
  messages read, so nothing is lost" is now true by §5's rule where it was only
  half true before: any message in the list when the popover closed was read.
- Window ▸ Activity is disabled while that sheet is up (§7).

## 12. Debug script (R11)

Updated so every state above can be checked without a person. The names are the
engineer's to choose where I give none; each observable below is required.

- `activity open` no longer refuses: the item is always present. `activity open`
  and `activity close` set the open state on the item's anchor.
- New: `activity toggle` (what ⌘0 does, on the anchor §8 chooses), `activity clear`
  (what Clear does), and `activity window` to open on the fallback anchor even
  with the item visible, so §8's third case can be snapshotted. `menupress
  Activity` already runs the menu command.
- `print activity` reports: the item's state (`rest`, `job`, `unread N`,
  `warning N`), the popover's state and which anchor it uses (`item` / `window`),
  whether an AppKit popover window is on screen, the message count, and the last
  message. The old `visible` field goes (it would always be true); `unseen`
  stays as the count.
- `print menu` (or the existing `menuitems Activity`) reports the command's
  enabled state, to check §7's dimming.
- `activity snapshot` stays. The glass panes (toolbar items, sidebar) come out
  blank in a snapshot under the current design, as `CLAUDE.md` says: the item's
  badge is checked with `buttons` / `hit` / `print` and the badge's shapes with a
  view-level render of the item's label if the engineer can make one cheaply; if
  not, the badge is a manual check (M1 below), not a gap in the criteria.

## 13. Tests (for the engineer, PhotoCore)

`ActivityLogTests` (Swift Testing) gains cases for: opening reads everything;
a post while open stays read; `clear()` leaves jobs alone (jobs are not in the
log) and zeroes unread; messages beyond 20 and the repeated message still
behave (AC7); `showsItem` gone, the tests that pinned it removed or rewritten
(`openingThePopoverLeavesTheItemAndItsMessagesUntilItCloses` and
`theItemStaysWhenItsJobEndsUnderAnOpenPopover` pin the superseded rule). The
tooltip and value choice is a pure function of (count, has-warning, job running)
and goes in PhotoCore or the app next to the item with a test if it can be
reached; the strings' plural variants are covered by `LocalizationTests`.

## 14. Terms the user guide needs (`docs/USER_GUIDE.md`)

The guide's one sentence (about line 301: "The toolbar's Activity item shows
imports, exports, merges and other work in progress, with Stop, and the latest
messages.") becomes true again only with these terms, used exactly:

- **Activity** (the toolbar item, and the menu command **Window ▸ Activity**,
  **⌘0**): always in the toolbar; it shows work in progress with **Stop**.
- **unread messages**, and the badge on the item: a number for unread
  messages, and a triangle with an exclamation mark when one of them is a
  warning. Opening Activity reads them.
- Activity **keeps the messages** (the latest 20) until you **Clear** them or
  quit; a repeated message moves to the top; nothing is saved between launches.
- **Clear** removes all messages and leaves running work alone.
- **Show Results…** stays on a publish run's message while the message is in
  Activity; **File ▸ Publish Results…** does not depend on it.
- When the item is not in view (narrow window, hidden toolbar), **Window ▸
  Activity** opens the list at the top of the window.

Avoid "popover" in the guide (HIG Popovers, help documentation). The designer
checks these at review.

## 15. For the review (the designer's manual checks, listed now so QA can plan)

- M1. The look: badge for one and for two digits, the triangle, in Light, Dark,
  Increase Contrast and Reduce Transparency; no clipping at the capsule's end; the
  item's width does not change when the badge appears; the item looks like its
  neighbors (symbol weight, capsule).
- M2. The popover with 20 messages on a laptop-size window: it scrolls, Clear and
  Stop stay in view, nothing is cut off at the screen's edge.
- M3. ⌘0 with the item visible, with the popover open, with the toolbar hidden,
  and with the window narrowed into overflow: where the arrow points, nothing
  stacked, and nothing stuck open afterwards.
- M4. Window ▸ Activity dims under a sheet and in review mode, and is enabled
  with an empty log.
- M5. A link-making run (#326) end to end: sheet, badge after Done, popover with
  Show Results…, Clear.

## 16. Requirements issues

None. Three points the product manager may want to see, none of which needs a
ruling to proceed: (1) the PRD's R7 mentions the item removed by customization;
it cannot be on this toolbar (§2), so the design handles hide and overflow only;
(2) R4's "opening marks messages read" supersedes the #56 "read on close" ruling,
which the PRD's Assumptions left to the designer, and §5 says why; (3) §6.3's
scrolling cap is new behavior implied by keeping 20 messages visible, and adds no
visible term.
