# Design: the Publish Results sheet opens when a run that made a share link ends

Issue: #326 · Slug: `publish-results-on-link` · Complexity: Routine · Designer: apple-ui-designer
PRD: the issue's body (approved 2026-12-02; owner ruling Q1: every run that made a link opens the sheet).

The sheet exists and does not change. This design decides only **when it comes up by
itself, over what, and what it must not disturb**. No new view, no new string, no new
setting.

## 1. What this supersedes

For a run that made a share link, and only for it:

- `publishing-engine/design.md` P9 (§1 table), "**no alert at the end**, whatever
  happened": the end of such a run now also brings up the Publish Results sheet. Still
  true: no alert, no notification, and the Activity row is posted as before.
- `publishing-engine/design.md` §10, first paragraph, "**No alert and no sheet appears
  by itself**, even when the run stopped on a fault": the clause "no sheet" no longer
  holds for a run that made a link. It still holds for every other ending (§2).
- `publish-share-links/design.md` §6.1, the sentence "The path from the end of a run is
  therefore: Activity row ▸ Show Results… ▸ Copy Link; or File ▸ Copy Share Link
  straight away. Judgment: two routes are enough." The sheet opening is now the first
  route; the two named stay (R6). The Activity row's "no Copy Link button" ruling stands:
  the sheet is where Copy Link lives.
- `publish-share-links/design.md` §6.3 and §6.4 are unchanged (Done default, Copy Link
  not the default, closing keeps the link, reopening resets **Copied**).

Why the house rule gave way here (judgment, not Apple policy): "no interruption" is the
right default for a job whose result needs nothing from the person. A share link is the
one result the person must act on, the action (Copy Link) is in the sheet, and the
sheet is the same one they would otherwise have to find through an Activity row that
disappears once read. The sheet is also not an alert: it blocks nothing the person was
not already free to leave, and Esc or Return closes it.

## 2. When it comes up

The sheet is requested **once, at the end of a run, when that ending made a link the run
did not have before**: `PublishModel.finish(_:)` after the run's row is stored, its slot
released and the Activity message posted (the sheet needs the run in `endedRuns`; the
message order is unchanged).

| Ending | Opens |
|---|---|
| Link made (https, external domain, or local-network/http with the warning line) | **Yes** |
| Option off | No |
| Stopped (Stop, File ▸ Stop Publishing, or a Stop that arrives while the link is made and the link is not) | No |
| Ended by a fault | No |
| No photo finished; album run and none was added | No |
| Link creation failed (answer came) | No: the Activity row is a warning row and says so |
| Answer lost ("may have been made") | No |
| **Retry Failed that ends** | **No**, even when the run it replaces already has a link |
| A link made from **Create Link…** | No (the person is in the sheet; PRD non-goal) |

**The Retry Failed row is the trap.** A retry ends through the same `finish(_:)` and
replaces the run in `runs` with its earlier link still attached, so a test of "the run
has a link" would reopen the sheet after every retry (the retry started from that sheet,
which closes at Retry). The test must be "this ending added a made link": compare the
made links of the stored run before it is replaced with those of the run being finished,
or count a new run's link only. This is PRD Assumption 3, made concrete. A test for it
is required (AC: a retry of a run with a link ends, no sheet).

The sheet is the one `File ▸ Publish Results…` shows, opened through the existing
`showResults(run.id)` path (`resultsRunID`, then `showsPublishResults`): same content,
**Done** the default button (`keyboardShortcut(.defaultAction)`), Esc closes it, Copy
Link is a plain button and is **not** the default (§6.3 of the share-links design: copying
a secret is deliberate). It opens on that run, whatever run the pop-up showed before.

## 3. Which window, and when it is "busy"

There is one library window (`Window(id: "library")`), and the sheet is the `.sheet` that
`MainView` already attaches to it. No second window, no panel, no Dock or menu-bar item.

The request is **deferred** while anything in this list is up. The list is the existing
"one sheet at a time" rule (`docs/UI_REDESIGN.md` §8, `LibraryModal`) plus two places it
does not yet cover:

1. Any `LibraryModal` that is up: Export, Merge, Copy Adjustments, look-up tables,
   the sidebar's sheets and deletion dialog, Remove from Library, the import-summary
   alert, **Publish** and its **Server** sheet. This includes the Publish sheet being
   set up for a new run (AC7).
2. **The preset manager** (`showsPresetSheet`). `otherModalIsUp` deliberately excludes
   it, and its sheet has no `onDismiss: modalDidClose()` today. Both must change for the
   queue to drain: it counts as busy for this request, and its dismissal calls
   `modalDidClose()`.
3. **A sheet or alert attached by AppKit** through `WindowModal` (open and save panels,
   `NSAlert`s). `LibraryModal` documents these as not covered. The engineer checks
   whether `window.attachedSheet != nil` can be read at the moment of the request and
   whether `WindowModal`'s completion can call `modalDidClose()`. If either is not
   possible, the request is **dropped** (not shown) when such a sheet is up, and the
   Activity message remains the route. That is a fallback for a rare overlap, to be
   recorded in `status.md`, not a design preference: showing over it is never allowed
   (R3).
4. **The ⌘K keyword panel** (`keywordEntry != nil`). It is a popover with a text field,
   and a sheet taking the window can end the field's editing and the popover with the
   typed words (judgment: the one in-window text entry whose input the sheet could
   discard). It counts as busy; closing it calls `modalDidClose()`. Other inline text
   (the search field, a sidebar rename) the engineer checks against the same question
   (does a sheet presenting end editing and lose the text?); where it does, treat that
   editing as busy too and say so in `status.md`. Typed text in a field that survives the
   sheet needs nothing.

Menus and the Activity popover are not "busy": a menu is closed by the system before a
run's end can be handled, and the Activity popover closes when the sheet comes up (it is
transient). Opening the popover has already marked the messages read, so nothing is lost.

**Waiting.** While busy, the model holds one waiting request (the run's ID). It is
released from `modalDidClose()` after the existing guards, with the same shape as
`presetSheetWaits`:

- `publish.sheetDidClose()` runs first and, when it returns true (the Server sheet is
  taking the Publish sheet's place, or the Publish sheet is coming back), nothing else
  opens: the window is not free yet.
- **Order when both wait:** the preset manager's report first (the existing rule), the
  results sheet when it closes. Deterministic, and one sheet at a time.
- The request opens only when none of §3's list is up. Nothing the person typed in the
  sheet it waited behind is touched: it is neither dismissed nor replaced (AC6).
- **A new publish while one waits (AC7).** Pressing **Publish** closes the Publish sheet
  and starts the run, so a waiting results sheet opens at that moment, while the new run
  proceeds in Activity. No special case: the person has just finished with the sheet it
  waited behind, and the earlier link is what they most need. (The alternative, waiting
  until the new run also ends, would hold a ready link for minutes and would need extra
  state.) **Cancel** closes the Publish sheet and the same happens.
- **Cleared** when the results sheet comes up by any route (Show Results…, File ▸
  Publish Results…), so it never reopens after the person has already seen it and
  pressed Done.
- **Replaced** by a newer link-making run's ID if one ends while another waits (PRD
  Assumption 1). The sheet then shows the newest run; the older one is in its Run
  pop-up. Both stay in Activity.
- **The results sheet is already up** when another run ends: nothing changes. The sheet
  keeps showing the run the person chose (`resultsRunID`), which the existing rule says a
  new run never replaces under them. The new run is in the Run pop-up and Activity. (The
  existing `readLaterPublications()` call in `finish` still runs.)

## 4. Focus, keyboard and the person's attention

- **R4, no stealing.** The request is a state change on the window's own sheet binding.
  It does not call `NSApp.activate`, `makeKeyAndOrderFront`, `orderFront`,
  `deminiaturize`, a notification or a Dock bounce, and the pasteboard is not touched
  (R7). The Activity message and its VoiceOver announcement are posted first, as today;
  the sheet's appearance is announced by the system like any sheet (R10, nothing added).
- **Away: app in the background, window minimized or not key.** The sheet attaches to the
  window and is there when the person brings the window forward (AppKit keeps a sheet on
  a miniaturized or inactive window). **No library window open** (it was closed):
  nothing is requested, nothing is held, and the Activity message and File ▸ Publish
  Results… are the routes (AC10). Judgment: a sheet that surprises the person after they
  reopen the window an hour later would be stale; the results are one menu command away.
- **If PRD Q3 is no** (presenting would activate the app, order the window forward or
  bounce the Dock): the request waits instead until the app is active **and** the window
  is key and not miniaturized, using what `LibraryWindowObserver` already reports (key
  state) plus the application's activation and the window's deminiaturize notifications,
  and then opens. The person sees the same thing on return, so only AC8's and AC9's
  wording changes ("the sheet comes up when the person brings the window forward", not
  "is on the window already"). Say which in `status.md`.
- **When the sheet opens while the person is working.** It is a normal sheet: it takes
  the keyboard. A key typed in the instant it appears (a rating digit in the grid) goes
  to the sheet and does nothing harmful: the sheet has no text field, Copy Link is not
  the default, and Return closes it. A lost keystroke is accepted as the cost of
  Q1's ruling (every run), not designed around. Review mode and the loupe are not special
  cases.
- **Default button and focus on appearance:** **Done** is the default (accent-filled
  while the window is key), initial focus is the system's, Tab reaches **Copy Link**,
  Esc closes. Unchanged from §6.3/§10.2; this design adds nothing.

## 5. The Activity message (R6)

Unchanged: posted exactly as today, with its text (**A share link was made. Copy it from
the results.**), its warning state and **Show Results…**. The sheet opening does not
mark it read or remove it. The text still reads right when the sheet has just opened
("Copy it from the results" points at what is on screen). It is not reworded.

## 6. PRD Q2: does the sheet say why it opened?

**No.** It is the same sheet, its title **Publish to “‹server›”** and the run's time are
already at the top, its first section is **Share Link** with **Copy Link**, and the person
started this job. A banner such as "Your run finished" would be a new element that
repeats the Activity line, and it would also appear when the sheet is reopened later from
the menu, where it would be wrong. A person who comes back later finds the time in the
header. The PRD's R5 ("nothing new is added to it") stands.

## 7. Strings, user guide, scope

- **Strings:** none. No catalog key is added and none changes.
- **`docs/USER_GUIDE.md`**, the publishing section, two places:
  - the paragraph beginning "When a run ends, Activity says what happened…" (about line
    1416): add that a run that made a share link also opens **Publish Results** on the
    library window when it ends, waiting for any sheet or alert that is up and not taking
    the keyboard from another app; every other ending only posts to Activity.
  - the **Share links** paragraph (about line 1458): "Activity says whether a link was
    made, and **Copy Link** in the results…" gains the sheet opening first; **Done**
    closes it and **File ▸ Publish Results…**, **Show Results…** and **File ▸ Copy Share
    Link** still reach the link.
- **`docs/SCOPE.md`** Publishing and share-link entries (Ship, product-manager): the
  "no alert, no sheet at the end" line and the share-link "Show Results…" route.
- **Review's terms check** reads **Publish Results**, **Copy Link**, **Done**, **Show
  Results…**, **File ▸ Copy Share Link**; no new term is introduced.

## 8. For the engineer

- Reuse the existing `LibraryModal.publishResults` and `MainView` sheet; add no case
  to `LibraryModal` (`LibraryModalTests` should not need a change), only the waiting
  request and its release in `modalDidClose()`.
- Add the preset manager's `onDismiss: { model.modalDidClose() }` and the keyword
  panel's close call (§3 items 2 and 4).
- Debug script: the waiting state should print (like `waits` for the preset sheet) so
  AC6, AC7 and AC14 are checkable; the link itself must never print (AC12). Whether the
  AppKit-attached cases in §3 item 3 can be tested by the script is for the engineer;
  otherwise they go to `qa.md`'s "For a person".
- Tests (PhotoApp-side model, no UI): each row of the table in §2 including the
  retry; waiting behind each `LibraryModal`, the preset manager and the Publish sheet
  (with its Server-sheet detour); the order with a waiting preset report; replacement by
  a newer run; clearing when the sheet is opened another way; no window means no
  request.

## 9. Requirements issues

None. The PRD is consistent with the HIG and with the existing window model. Two things it
leaves to the engineer are named above because they change behavior at the edges, and are
not scope: the AppKit-attached sheets (§3 item 3) and Q3 (§4). Assumption 3 is made
concrete in §2.

## 10. Checks the design review will make

- M1: with the app in front and idle, run a publish with **Create share link** on to a
  real or fake server; the sheet comes up by itself, Share Link section first, **Done**
  default, **Copy Link** works.
- M2: with another app in front, the sheet does not take the screen; switching to the
  app shows it.
- M3: with the library window minimized, the window stays in the Dock; restoring it
  shows the sheet.
- M4: Export sheet up when the run ends: it is not covered; the results come up after it
  closes, and what was typed in Export is intact.
- M5: ⌘K panel open with typed words when the run ends: the words are kept, the sheet
  waits.
- M6: Retry Failed from the results of a run that has a link: when the retry ends, no
  sheet opens by itself.
- Plus the accessibility tree through the debug script (R10), and the Reduce Transparency
  and Increase Contrast pass on the sheet (nothing changes, but it is now seen
  unprompted).
