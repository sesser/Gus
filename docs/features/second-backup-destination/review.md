Issue: #97 · Complexity: Hard

# Checked backup copy on card import: design review

Branch `feature/second-backup-destination`. Both passes were made by reading the
code, the string catalog, the user guide, the tests and `status.md`. Nothing was
run or seen: "pass" means the code does what the design says, and anything that
depends on how it looks or takes keys is "manual". First pass 2026-12-28;
second pass 2026-12-28, after commits `cdd62065` and `72170549`.

## Verdict (second pass)

**Changes required**, all small. F2 to F7 are fixed. **F1 is reopened**: in the
library app a card swapped for another with the same name is still taken for
the same card, so "Backup complete" can stand over a card that was never
imported. F8 is new and minor. F9 is the ruling on DQ7. Code review's second
pass adds C7 and C8; the design's answers are §16.14 and §16.13.

## First-pass findings

| Finding | Was | Now |
|---|---|---|
| F1 | "Backup complete" stays over another card | **Reopened**, below |
| F2 | A server import keeps the old summary | Fixed: `startServerImport` discards it |
| F3 | The "different file" reason has no way out | Fixed: the §16.2 sentence, in code and catalog |
| F4 | The same-disk question can be swallowed | Fixed: a new press clears it, and the question is told apart by its Import, also on a window that opens later. Its side effect is F8 |
| F5 | The cause line may truncate | Fixed: headline and cause both wrap. Look: M5 |
| F6 | User guide | Fixed: all three passages and the "Erase a card only when …" text |
| F7 | The summary speaks for the whole card | Fixed: the two §16.8 sentences and the card sentence are exactly as ruled, the card sentence directly under the verdict lines in the same style; `Every photo and video on “%@” is backed up.` and the old footnote are gone from the code and the catalog; the guide text is the ruled text |

## Findings for the engineer

### F1 (major, reopened): a card with the same name is not a new source (§10)

The two paths of the first pass are fixed. One is left, in the library app.

It does not refresh the import sources when a volume unmounts
(`LibraryModel.observeVolumes`), so after card A is pulled the window still has
A as its source. Cards formatted by one camera usually share a name, so card B
mounts at the same path and `ImportSource.describe` gives an equal value.
`refreshSources(preferring:)` assigns it, `source.didSet` returns early, and
nothing is scanned: the app brings the window forward for card B showing A's
photos and **Imported 412 files · Backup complete**. ⌘R then shows B's photos,
and the line stays, because `rescan` keeps `doneText`. This is the second card
of a wedding, and the person can erase it. The grid left stale is older than
this branch; the verdict over it is new.

`scannedVolume` already tells the two apart, as `check` uses it. Fix:

- in `rescan`, clear `doneText` when the source's volume is not the one scanned
  before;
- in `refreshSources`, when the source is unchanged but its volume is not the
  scanned one, and nothing is being copied, `rescan(keepingPicks: false)`;
- in `say`, set `doneText` over a source only when the scanned volume is the one
  the import read. A card can be swapped while the deletion question is up.

Model test: the same URL, `volumeOf` giving another identity, then
`refreshSources(preferring:)`: the line is gone and the shots are B's. While
there: `SourceThumbnails` is keyed by URL alone, so a file of B with the name of
one of A would show A's picture after the new scan.

### F8 (minor): Return may start a second Import behind the same-disk question (§4)

File ▸ Import Selected Photos owns Return and is dimmed while the folder is
checked, not while the question is up (`ImportCommands`: only `isCheckingBackup`).
The alert has no default button, so an unused Return may reach the menu. That
would start a second Import: the answer to the alert on screen is then ignored
(its Import is no longer the current one) and a second, identical question
follows. Nothing is copied without an answer, but Import Anyway looks dead.
Read from the code, not reproduced. Disable the item with `holdsSource` in place
of `isImporting` and `isCheckingBackup`; the model, and F4's test, stay as they
are.

### F9 (minor): the subtitle of a run that covered no file (§16.12, DQ7)

It reads **No files were backed up**, alone. In `BackupText.subtitle`, when
`report.covered` is 0, return the headline's string with no count and no suffix.

## The hold from Import to copying (§16.10)

Confirmed from code. What the person sees is sensible:

- **While the folder is checked**, normally a fraction of a second: the main
  button, the Source pop-up, Rescan, Show Videos and the selection commands are
  dimmed, in the toolbar, menus and the grid's context menu, and a click on a
  tile does nothing (the cell draws the check box, so it can't flip on its own).
  The title of the button and the grid don't move. This is the state the window
  has during the import that follows, so it reads as "started". No status line
  is needed for that long.
- **While a refusal or the question is up**, the alert is window-modal. A card
  that mounts is listed and not selected, so the question stays about what is on
  screen. After Cancel the first card is still shown and the new one is one
  choice away in the Source pop-up. That is right: Cancel should not move the
  window.
- **A card pulled meanwhile**: the importer shows the change at once; the
  library app shows it when the question is answered. Either way nothing is
  copied and no second alert follows.

The options stay editable during the check, but today changing them does not
release the hold: turning the backup off, or choosing another folder, takes
effect only when the running check returns (code review C7). §16.14 rules that
it drops that Import at once.

## Design requirements

| Design | Requirement | Result |
|---|---|---|
| §2 | Backup section after Destination, hidden for a server, both apps | Pass; look: M1 |
| §2.1 | Checkbox, off at first, folder remembered, section disabled while importing, no panel on check | Pass |
| §2.2 | Folder row, head truncation, tooltip, panel as sheet with its prompt and message | Pass |
| §2.3 | Status line: only when unusable or shared, 11 pt, triangle, wraps, refreshed on the listed events | Pass; wrapping: M1 |
| §2.4 | Captions and counts for each app | Pass |
| §3 | Order of refusals, titles, messages, path in message and tooltip, button stays enabled | Pass |
| §3 | Choose Folder… is default, Cancel on Esc, choosing does not start the import | Pass; keys and panel after alert: M2 |
| §4, §16.7 | Same-disk titles and messages, asked every time, no default, Back Up Anyway | Pass, except F8; keys and button order: M3 |
| §5, §16.2 | What is covered; taken names and their reason | Pass |
| §6 | Button and menu titles, disabled state, "All N Photos" description, no second button | Pass; look: M8 |
| §7.1 | One bar for all work, source sizes in the text, "not backed up" with triangle, bar label | Pass; look: M7 |
| §7.2 | Stop dimmed, "Stopping after this photo…" in toolbar and Activity | Pass; M7 |
| §7.3 | Quit alert unchanged, wait while bytes move, no summary on quit | Pass |
| §8.1, §8.2 | Caption and the deletion message, in order | Pass; keys: M4 |
| §8.3 | Eject as before; summary after deletion and ejection | Pass |
| §9 | Summary ends every backup import and replaces the old alerts; waits for a closed window | Pass |
| §9.1 | 480 pt, List only with rows, all rows, two sections, path and reason, Done only | Pass (§16.3); height, keys, focus: M5, M6 |
| §9.2 | Symbol, headline, cause, wrapping | Pass |
| §9.3, §16.8 | Verdict lines, order and conditions, card sentence | Pass. §16.1 pending RQ1, the look through the card pending RQ2 |
| §9.4, §9.5 | Counts, originals, ejection, reasons | Pass |
| §10 | Subtitle | **Fail** (F1, F9, §16.13) |
| §10 | Show Import Summary enablement | Pass |
| §10 | Activity row, its order, warning state, announcement | Pass |
| §11 | Menu items, no new shortcuts | Pass. In the library app the item sits with the import window's File items, not beside Stop, which is shared with other jobs: accepted. M9 |
| §12 | Labels, "Warning" prefix, header, hidden symbol, row label and value, announcements | Pass from code |
| §13 | Truthfulness rules | Rule 4 pass (§16.11). Rule 1 (C4) is for code review's second pass |
| §14 | Strings and plurals | Pass for those checked (§16.6) |
| §15 | Guide topics | Pass |
| §16.9 | A run that covers no file: triangle, headline, no line 1 or 7, no Backup complete, Activity warning | Pass |
| §16.10 | An Import belongs to what was on screen | Pass, see above |
| §16.11 | The importer's counter stays when a file lacks either copy | Pass |
| §16.13 | After an eject brings up another source, the line names the ejected card | **Fail**: not built (code review C8) |
| §16.14 | Changing the backup choice, folder or destination drops a pending Import | **Fail**: not built (code review C7) |

Stop pressed during the last photo ends as a completed import, so the deletion
question can still follow. That is accepted: nothing was left to stop, the
summary is truthful, and nothing is deleted without the answer.

## Manual checks

QA scripts what it can; the rest is for the owner. No VoiceOver, macOS 15 or 26
or HDR checks. M3, M5, M10 and M14 changed in the second pass.

- **M1** Backup section in both apps, with and without a warning line, at the
  narrowest inspector width: the warning wraps and is not cut off.
- **M2** A refusal alert: Return opens the folder panel (as a sheet, after the
  alert is gone), Esc cancels.
- **M3** The same-disk alert: Return does nothing, Esc cancels. After pressing
  Return, one click of Import Anyway imports and no second question appears
  (F8). Cancel is at the bottom of a stack (or leading in a row), not between
  the other two buttons; if it is in the middle, that is a finding.
- **M4** The deletion question after a backup import: Return does not delete
  (`import alert` prints each button's key). If Delete has Return, it does on
  `develop` too: raise it at once.
- **M5** The summary after a complete import, one with failures and one with
  photos left out: symbols, wrapping (a long cause line too), the list with many
  rows, and the sheet's height on the built-in display with many lines at once.
  A file that reached neither folder shows in both sections, each with its own
  reason.
- **M6** On the summary, with and without a list: Return and Esc close it and
  start no other run; arrow keys scroll the list.
- **M7** During an import: the triangle with "not backed up"; Stop dimmed with
  "Stopping after this photo…" in the toolbar and in Activity (needs a large
  video).
- **M8** "All N Photos Are Already in the Library" with its description, all
  under the destination and mixed.
- **M9** The File menu in both apps with the import window in front: Show Import
  Summary, Back Up Photos, Stop Import.
- **M10** Finish a backup import, then insert another card: the subtitle no
  longer says "Backup complete". In the library app do it also with two cards
  (or disk images) of the same name, pulling the first: the window shows the
  second card's photos and pictures, without the line (F1).
- **M11** (owner) A camera card and an external disk, the disk unplugged during
  an import; two volumes of one drive give the warning.
- **M12** (owner, optional) A network folder as the backup folder.
- **M13** A card with a JPEG and an unread format in `DCIM` and a video under
  `PRIVATE`: the summary speaks only of what the import can read in `DCIM`, and
  the sentence about other folders shows. If RQ2 adds the look-through, its
  line shows with a triangle, and the owner checks a real card with no videos
  does not show it.
- **M14** With the same-disk question up, mount a second card: it does not take
  over, and Import Anyway imports the first. Again, pulling the first card
  before answering: nothing is copied and no further alert appears.
- **M15** Importer, no backup folder, Eject on, with a second card or an
  ejectable disk connected: after the import the subtitle reads "Imported N
  files. “‹card›” was ejected." and is not cut off (§16.13).

## What is working, keep it

- The statements are decided in `BackupSummary` and only worded in the UI, so
  "every photo and video the import can read" has one gate.
- One property, `holdsSource`, dims every control that would change what an
  Import is about, and an answer counts only for its own press.
- Three symbols of different shapes, and no state carried by color.
- The system's sheet, `List` and alerts throughout; no custom chrome.

## Requirements

Both are open, for the product manager.

- **RQ1** (`status.md`): R10 when a destination copy failed. §16.1 depends on it.
- **RQ2**: the PRD takes files the import doesn't list to be camera support
  files, but they can be photos and videos (Non-goals, R7), and its goal says
  the summary alone tells whether the card can be erased. It can't. Default:
  the goal and non-goal say the summary speaks for what the import reads, and
  R7 adds the look through the rest of the card (§16.8, proposed).

## Proposed issue

Held: the owner asked for no separate issues yet.

- **Bug: Card import does not list videos a camera records outside `DCIM`.**
  Body: "Some cameras, Sony among them, record video under `PRIVATE`, not
  `DCIM`. The import window reads only `DCIM` on a card, so those videos are
  never shown, copied or backed up, and nothing says so. A person who erases
  the card after importing loses them."
  Reason: lost data in normal use, already true on `develop`.

## Not filed

- No feedback while the backup folder is checked beyond the dimmed controls. On
  a network folder that stops answering they stay dimmed until the system gives
  up or, once §16.14 is built, the person changes where the copies go; Quit
  still works. The design asked for no feedback; revisit if seen.
- The Activity row is not a warning when only ejecting or deleting failed (§10
  defines it that way); the summary says it.
- A second ⌘Q while Stop and Quit waits for a large file quits at once. A
  deliberate way out, if the wait is unwanted.
