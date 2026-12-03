Issue: #327 · Complexity: Routine

# Activity item that stays: implementation status

Owner: swift-macos-engineer. Branch `feature/activity-item-persistent`, from
`develop` at `0c2a2a7`; design at `20fe20b`. Spec: the issue body (PRD) and
`design.md` in this folder.

**Status: Done**, with the open checks below. Next: code-reviewer and the
designer, then qa-tester.

States: Not started · In progress · Done · Blocked · Deferred.

## Build and test

| What | Command | Result |
|---|---|---|
| Baseline, before the change | `swift build` | Build complete, no warnings |
| Full suite | `swift test` | 1796 tests in 241 suites passed (final run, see Final runs) |
| Bundles | `Scripts/build-app.sh all` | Gus.app and Gus Importer.app built and signed (final run) |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (Xcode_26.3.app is present on this Mac) |
| Goldens | not run with `UPDATE_GOLDENS`; none changed | `git status` shows no golden |

## What changed

- `Sources/PhotoCore/Browser/ActivityLog.swift`: messages are read when the
  popover **opens** (and a post under an open popover is read at once);
  `clear()`; `badge(jobsRunning:)` (`none`, `count(n)`, `warning(unread:)`);
  `Anchor` (`item`, `window`) and `togglePopover(opening:)`. `showsItem` is gone.
- `Sources/PhotoApp/Views/ActivityToolbarItem.swift`: always-present item with
  the `list.bullet.rectangle` symbol and the badge (`ActivityRestLabel`,
  `ActivityBadgeView`, `ActivityBadgeMetrics`); help and accessibility value
  from `ActivityText` (the count, never a message); `activityPopover` modifier;
  the popover with a scrolling message list, a Clear row and the job rows as
  before.
- `Sources/PhotoApp/Views/LibraryToolbar.swift`: the item loses `.hidden`.
- `Sources/PhotoApp/Views/MainView.swift`: the second popover, on a 1 pt
  anchor beside the ⌘K one at the top of the browser column.
- `Sources/PhotoApp/Views/ActivityAnchorProbe.swift` (new): is the item on
  screen (toolbar visible and the item in `NSToolbar.visibleItems`).
- `Sources/PhotoApp/Views/LibraryCommands.swift`, `LibraryMenuContext.swift`:
  Window ▸ Activity (⌘0) after Minimize and Zoom, with a separator before it;
  `canShowActivity`.
- `Sources/PhotoApp/Model/LibraryModel.swift`: `setActivityPopoverShown(_:anchor:)`,
  `toggleActivityPopover()`, `clearActivity()`.
- `Sources/PhotoApp/Model/DebugScript.swift`, `ActivityBadgeSheet.swift` (new):
  the `activity` commands (R11).
- `Sources/PhotoUI/Resources/Localizable.xcstrings`: three new keys, comments
  on `Activity` and `Clear`.
- `docs/USER_GUIDE.md`: the Activity paragraph and the publish results paragraph.
- Tests: `Tests/PhotoCoreTests/BrowserStateTests.swift` (`ActivityLogTests`)
  and `ActivityItemPersistenceTests.swift` (new).

`Scripts/build-app.sh` was not changed. No new dependency.

## Superseded rulings

- #56's **A1** ("read when the popover closes") is superseded by design §5:
  read on open. The test `openingThePopoverLeavesTheItemAndItsMessagesUntilItCloses`
  and `theItemStaysWhenItsJobEndsUnderAnOpenPopover` are removed;
  `openingThePopoverReadsTheMessagesAndKeepsThem` and
  `aMessagePostedUnderAnOpenPopoverIsReadAtOnce` replace them.
- #56's **A2** (an `info.circle` under an open popover whose job ended) is
  gone: the item shows the resting symbol.

## Acceptance criteria

`P` = the debug script on a copy of the bundle (identifier `<release id>.debugtest`,
ad hoc signed) with `--library-root` on a scratch library from `photobench`,
started from a shell, never activated, never `open`. The coordinates are those
of that run's window (760x532 points): the item at 410,26. Outputs are
`print activity` lines.

| AC | Test or check | Result |
|---|---|---|
| AC1 | P: fresh library, `print activity` → `item rest … itemOnScreen true messages 0`; `click 410 26` opens (`popover true on screen true`, the empty text "Nothing is running." at size 346x70), second click closes; `itemOnScreen true` throughout | Pass |
| AC2 | P: a held publish run (`import server fake fault hold on; publish press`) → `item job`, and after the run `item unread 1`; `itemOnScreen true` at each step; the toolbar's items are the same list (`toolbar`) | Pass for the item's presence; "the other items do not shift" is a look (M1) |
| AC3 | P: the held publish run: `item job jobs [Publish to “Home” (toolbar: …) \| Uploading 2 of 4]`; the popover snapshot shows the title, "Uploading 2 of 4", the bar and Stop; `activity click 292 39` stops it ("Stopping. Waiting for “Home” to answer…", then "Publishing stopped. Photos on the server: 2 of 4."). Same rows as before; not an export, since a 4-photo export ends too fast to hold | Pass |
| AC4 | Unit `theBadgeIsTheCountTheWarningOrNothing`. P: post info → `item unread 1 … help '1 unread message'`; post warning → `item warning 2 … help '2 unread messages, including a warning'`; `activity badge <file>` draws rest, 1, 12, 20 and warning in light and dark (capsule with digits, or triangle with "!"; no hue). The toolbar's glass is blank in a window snapshot, so the real item is a look (M1) | Pass; M1 |
| AC5 | Unit `openingThePopoverReadsTheMessagesAndKeepsThem`. P: two unread, `activity open` → `unseen 0 … messages 2`; `activity close`, `activity open` → `messages 2` | Pass |
| AC6 | Unit `clearRemovesTheMessagesAndTheUnreadStateAndNothingElse`. P: `activity clear` → `messages 0`, `item rest`, empty text; a click on Clear at 290,255 with a publish job running → `messages 0` and the job still listed, Stop (292,39) still works | Pass |
| AC7 | Unit `twentyOneDistinctMessagesKeepTwentyAndARepeatMovesToTheEnd`. P: 21 distinct posts then a repeat of `m5` → `messages 20`, `item unread 20` | Pass |
| AC8 | Unit `theToggleOpensOnTheAnchorAskedForAndClosesWhateverItIs`. P: `activity toggle` with an empty log, with messages, with a job running: opens (`anchor item`), a second `toggle` closes (no second popover). `menuitems`: `Window/Activity key cmd+"0"` after a separator, between Zoom and the window list. Enabled state: `print menustate` → `showActivity true`; with the Publish sheet up or in Review → `showActivity false`. The menu item itself reads disabled in a scripted launch (no key window), so the enabled look and ⌘0 pressed are M3, M4 | Pass by script; M3, M4 |
| AC9 | P: a link-making publish run (fake server, `publish link on`), `publish results close`, `activity open`; `activity click 105 138` on Show Results… → popover closed, `publish opening up true`, `messages 2` (the message stays) | Pass |
| AC10 | `ActivityItemPersistenceTests.theLogNeverLeavesMemory` (no encoding, file, defaults, Keychain, log or print in `ActivityLog.swift`) and `theItemNeverReadsAMessageForItsHelpOrItsValue`. P: a link run with a password: 28 output lines, 0 matches of `/share/` and of the password; `grep -a` of the scratch library and the copy's preferences for the messages' text: 0 files; the preferences hold only the app's usual keys (the toolbar configuration is the system's); a second launch on the same library: `messages 0` | Pass |
| AC11 | The `activity` commands: `open`, `close`, `toggle`, `window`, `clear`, `post`, `snapshot`, `click`, `badge`; `print activity`; `toolbar visible on|off`; `print menustate` | Pass |
| R12 | `ActivityText.unread` (tooltip and value) from the badge only; `theItemNeverReadsAMessage…` | Pass; no VoiceOver check requested |

Anchors (design §8): `toolbar visible off` → `itemOnScreen false`, `activity toggle`
→ `anchor window … at 167,42` (the top of the content, with the popover 346 wide in
a 760 wide window, centered on the browser column); toolbar on, `activity window` →
`at 167,62`, just under the toolbar; the item's popover `at 237,39`.

## Decisions and findings (the design's open points)

- **Scroll view (design §6.3): `AppKitScrollView`.** I did not try to prove a
  SwiftUI `ScrollView` takes clicks in the popover; the rule in CLAUDE.md says to
  keep `AppKitScrollView` unless that is proved. The check that matters passes
  with it: with 2 rows and with a long list (20 rows, scrolling at 360 pt, Clear
  pinned below), `activity click` on Show Results… (inside the scroll view),
  Clear and Stop (outside it) each did their action. The scroll area's height is
  the list's own, measured with `onGeometryChange` and capped at the smaller of
  360 pt and half the screen's visible height (`ActivityBadgeMetrics`).
- **Symbol:** `list.bullet.rectangle` draws (`activity badge` PNGs, read as
  images); no fallback needed.
- **Badge placement:** the design's offset (6 pt right, 5 up) put the badge over
  the symbol's lines and the triangle's "!" against them, so the label reserves
  10 pt trailing and 6 pt above and below the symbol (symmetric, so the symbol
  stays centered) and the badge sits in the top trailing corner overlapping
  about 4 pt. Not moved inline. Whether it clips at the capsule's end is M1.
- **Overflow detection:** `NSToolbar.visibleItems` contains the item (and
  `toolbar.isVisible` is true) when it can be pointed at. The status item sits
  next to the title, ahead of the trailing items, so it did not overflow even
  with 13 palette items added in a 700 wide window; the reachable out-of-reach
  case is a hidden toolbar (`toolbar visible off` → the window anchor). The
  design's fallback (binding reset to false) is not built: no case needed it.
- **Window anchor:** the same 1 pt anchor spot as the ⌘K keywords popover, at the
  top of the browser column (`BrowserView`), not the whole window's content, so it
  centers on the browser column (the sidebar's and inspector's width are
  outside it). It opens below with `arrowEdge: .bottom`, as the item's does.
- **⌘0 with the popover key: not verified.** Needs a key window (an activated
  launch, which the owner has not allowed). The command reads `@FocusedValue`
  and is dimmed unless the library window is key, so with the popover as the key
  window ⌘0 may be dead; Escape or a click outside closes it (AC8 allows
  either). Left as built; M3.
- **Design §6.3 click question** answered above; **§7 menu placement** confirmed
  from `menuitems`: Window ▸ Activity ⌘0, after Zoom, a separator before it.
- `activity buttons` was written and removed: SwiftUI buttons are not
  `NSButton`s, so it listed nothing; `activity snapshot` and `click` do the job.

## Open checks (a person)

- **M1** (designer): the badge in the real toolbar (a glass item, blank in a
  snapshot): one and two digits, the triangle, Light, Dark, Increase Contrast,
  Reduce Transparency; no clipping; the item's width does not change when the badge
  appears; it looks like its neighbors. `activity badge` draws the label alone.
- **M2**: the list with 20 messages on a laptop-size window: scrolls, Clear and
  Stop in view, nothing cut at the screen edge (script: it scrolls at 360 pt).
- **M3**: ⌘0 with the item visible, with the popover open (expected to close it,
  or be dead, see above), with the toolbar hidden.
- **M4**: Window ▸ Activity dims under a sheet and in review mode, enabled with an
  empty log (the state is scripted, the drawn menu is not).
- **M5**: a link-making run end to end with a real mouse.

## Design questions

None. The two points above (badge reservation, window anchor at the browser
column) are choices inside the design's room; the designer can overrule at review.

## Requirements issues

None.

## README

Nothing for the README: no change to requirements, build commands or layout.
`docs/SCOPE.md`'s Activity entries and `docs/UI_REDESIGN.md` l.279 are the
product manager's at Ship.

## Final runs

On commit `27e5ccf` (Dec 3, 2026): `swift test` 1796 tests in 241 suites passed, 0
failures; the CI toolchain build (`Xcode_26.3.app`, `--build-tests`, scratch path
`.build-xcode26.3`) Build complete; `Scripts/build-app.sh all` built both bundles
with no warnings; `git status` clean afterwards. The scripted checks above ran on a
bundle built from the same sources (the last source change was the Window menu's
separator, re-checked with `menuitems`).
