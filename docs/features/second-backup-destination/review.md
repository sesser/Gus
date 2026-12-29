Issue: #97 · Complexity: Hard

# Checked backup copy on card import: design review

Branch `feature/second-backup-destination`. All passes were made by reading the
code, the string catalog, the user guide, the tests and `status.md`. Nothing was
run or seen: "pass" means the code does what the design says, and anything that
depends on how it looks or takes keys is "manual". First pass 2026-12-28;
second pass 2026-12-28, after commits `cdd62065` and `72170549`; third pass
2026-12-28, after `078e73e7` and `2fd4abec`; fourth pass 2026-12-28, on R17 and
R18 (`cff8dde3`); fifth pass 2026-12-28, on DQ9 (`247b02e4`). The **Fifth
pass** section holds the current verdict. The design requirements table and the
manual checks below are kept current; the findings of earlier passes are left as
written.

## Fifth pass

### Verdict

**F11 and F12 are in** (`247b02e4`): `isWarning` includes parts that can't be
read, and the Photos library sentence is in both books, where §16.15 put it.
Code review is confirming the commit.

**DQ9 is ruled** (design §16.17). The 60 s stands. The deletion question still
comes up after it, as built. A Stop that asks, deletes and ejects nothing, also
with every file already copied, is right (§8.2). One thing changes what is
built: F13. The design review **closes when F13 is in**; code review can confirm
it, and I don't need another pass.

The other change of `247b02e4` to what a person sees, the library showing what a
stopped or failed import copied (code review C12), is right: it is what a
finished import does, and the selection stays when nothing was copied.

### F13 (minor): the wait for the look shows a full bar with no word of why (§16.17)

From the end of the copying until the look answers, the toolbar and Activity
keep the last file count over a full bar, for up to 60 s. It reads as done or
stuck, and a person may pull the card, unplug the backup disk, or press Stop,
which now costs the deletion, the eject and a complete summary. HIG Progress
indicators: keep them moving, and when a process stalls help people understand
why.

Fix: while the end of an import waits and the look has no answer,
`progressDetail` reads **Looking for other photos and videos…** (a new catalog
string; `isStopping` still comes first). The bar doesn't change. It needs a
value the view observes, since `backupPlan` isn't. Assert the line where
`theLookThroughTheCardDoesNotHoldUpTheCopy` holds the look.

## Fourth pass

### Verdict

**R17 and R18 are built as designed.** Two small items are left, neither in the
new lines themselves: F11, a gap in my own §10, and F12, one guide sentence that
comes with the DQ8 ruling. The design review **closes when both are in**; code
review can confirm them, and I don't need another pass.

DQ8 is ruled as built (design §16.15): the look does not open a Photos library
and says nothing about it. `hif` is recorded in §16.8 among the other formats,
as added by the main session.

F10 of the third pass is in the code: the open window looks again on every
mount, and after a dropped Import.

### Findings for the engineer

**F11 (minor): parts that can't be read don't make the Activity row a warning
(§10, §16.16).** `BackupSummary.isWarning` leaves out `hasUnreadableParts`. When
only the look finds such a part (the scan names its own in a warning row, the
look raises none, §16.8), the sheet has a triangle and line 6 while the library
app's lasting row reads as an ordinary one. §10 listed the warning cases without
line 6; that was my omission. Fix: add `hasUnreadableParts` to `isWarning`, and
assert it where `BackupSummaryTests` already sets the flag.

**F12 (minor): the guide doesn't say that a Photos library is not looked into
(§15, §16.15).** "If the import sees photos or videos that it doesn't list … the
summary says so" lets a person expect a warning for one. Add, in both books,
directly after "…so no warning doesn't mean that there is nothing else.": "The
import never looks inside a Photos library, so what is in one is neither copied
nor warned about."

### R17 and R18 against the design

| Item | Result | From the code and the catalog |
|---|---|---|
| Line 6a, words (§9.3, §14.1) | Pass | Exactly as ruled, curly quotes and apostrophe included; the card's or folder's name; no number |
| Line 6a, place and condition | Pass | After line 6 and before lines 7 and 8; on a card the sentence about other folders still comes last. It removes line 7 and **Backup complete**, gives the triangle and leaves the headline |
| R17 line, words (§16.1) | Pass | Exactly as ruled, without the importer's advice |
| R17 line, place and condition | Pass | Directly under **Don’t erase…**; library app only, a template token in use, and at least one file in **Not copied to the destination** that is not in **Not backed up**. The importer's line and condition are unchanged. Sheet only |
| Subtitle with line 6a (§10) | Pass | Alone, "Imported N files", with no suffix; with a failure "· N not backed up"; with left-out or elsewhere files "· N others not backed up", which leaves the unlisted out |
| Activity with line 6a (§10) | Pass | The line comes after lines 4, 5 and 6; the row is a warning; no line 7 |
| Headline with line 6a (§9.2) | Pass | **All N files in this import are backed up**, under a triangle |
| Nothing complete before the look ends (§13 rule 8) | Pass | Starting the copy clears the subtitle and the old summary. A finished and an interrupted import both wait for the look before the deletion question, ejecting, subtitle, Activity and sheet. A summary with no answer from the look counts as unreadable, so it fails closed |
| What counts (§16.8) | Pass | Listed formats outside `DCIM` on a card, the other formats everywhere, packages opened, hidden files and links left alone, a folder that can't be listed or a cancelled look reported as line 6 |
| Guide, R17 | Pass | §15's text exactly, in the library book only; the importer's block is unchanged |
| Guide, R18 | Pass, but see F12 | §15's text exactly, in both books, between the sentence on other folders and the advice on erasing |

## Third pass

### Verdict

**One small fix left.** F1, F8 and F9 are fixed, and §16.13 and §16.14 are built
as ruled. F10 is new: a path to F1's harm that I did not list last pass. The
design review **is not closed**. With F10 in, it is closed apart from RQ1 and
RQ2, and I don't need another pass for it: code review can confirm the two
calls, and M10 checks it in the app.

| Item | Result | From the code |
|---|---|---|
| F1 | **Fixed** as filed | `rescan` treats another volume at the source's place as a new source (line cleared, nothing left out carried over), `showCardInPlace` scans it from `refreshSources` and after Cancel, and `say` puts no line over it. Thumbnails are keyed by path, size and date |
| F8 | **Fixed** | `ImportMenuState.canImport` is false for as long as the source is held, the question included. The Return key itself is not tested: M3 |
| F9 | **Fixed** | `BackupText.subtitle` returns **No files were backed up** alone when the run covered no file |
| §16.13 | **Pass** | After the eject and the refresh, the line names the ejected card only when another source came up, and only after a run without a backup or failures. It is built from **Imported %lld files.**, **%lld duplicates were not copied.** and **“%@” was ejected.**; no new string |
| §16.14 | **Pass** | Turning the backup off, or another backup or destination folder, drops the Import and its hold at once; the late answer is ignored; the same folder written another way drops nothing. These controls are enabled during the check |
| Guide, §16.14 | **Pass** | "Turning the backup off, or choosing another backup or destination folder, during that check cancels the import." uses the UI's **backup folder** and **destination folder**, and is in both books |

### F10 (minor): with the card setting off, a swapped card keeps "Backup complete" (§10)

Library app with **Open the import window when a card is inserted** off, and the
import window left open: card A is imported and pulled, card B of the same name
goes in. Nothing calls `showCardInPlace`, because `ImportWindow`'s mount and
unmount receivers and its became-key receiver only call `refreshBackup`. The
window keeps A's photos and **Imported 412 files · Backup complete** until it is
opened again or rescanned. `status.md` lists the stale grid under **Not filed**
as `develop` behavior, but the line over it is this branch's, and it is the line
a person erases a card by. The setting is about opening the window, so an open
window looking again doesn't go against it.

Fix, both in `PhotoUI`:

- call `model.showCardInPlace()` in `ImportWindow`'s `didMount` receiver (it
  already does nothing while the source is held, or with no other volume there);
- where §16.14 drops an Import (`makesBackup`'s `didSet` and
  `dropBackupCheck`), look again as Cancel does. A card swapped during a long
  check is otherwise skipped when the hold is released. Not inside
  `dropBackupStart`, which `rescan` calls.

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
| §4, §16.7 | Same-disk titles and messages, asked every time, no default, Back Up Anyway | Pass (F8 fixed); keys and button order: needs manual check, M3 |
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
| §9.3, §16.8 | Verdict lines, order and conditions, card sentence | Pass |
| §16.1 | The library app's second-copy line (R17) | Pass; look: M17 |
| §16.8, §16.15 | The look through the rest of the source and its line (R18) | Pass; look: M13, M16 |
| §9.4, §9.5 | Counts, originals, ejection, reasons | Pass |
| §10, §16.12 | Subtitle: text, suffixes, goes when the selection or source changes | Pass (F10 built) |
| §10 | Show Import Summary enablement | Pass |
| §10, §16.16 | Activity row, its order, warning state, announcement | Pass (F11 fixed) |
| §16.17 | The wait for the look: 60 s, Stop, the deletion question | Pass |
| §16.17 | The status line during that wait | **Fail** (F13) |
| §11 | Menu items, no new shortcuts | Pass. In the library app the item sits with the import window's File items, not beside Stop, which is shared with other jobs: accepted. M9 |
| §12 | Labels, "Warning" prefix, header, hidden symbol, row label and value, announcements | Pass from code |
| §13 | Truthfulness rules | Rules 4 (§16.11) and 8 pass. Rule 1 (C4) is for code review's second pass |
| §14 | Strings and plurals | Pass for those checked (§16.6, and the R17 and R18 lines) |
| §15, §16.15 | Guide topics | Pass (F12 fixed) |
| §16.9 | A run that covers no file: triangle, headline, no line 1 or 7, no Backup complete, Activity warning | Pass |
| §16.10 | An Import belongs to what was on screen | Pass, see above |
| §16.11 | The importer's counter stays when a file lacks either copy | Pass |
| §16.13 | After an eject brings up another source, the line names the ejected card | Pass; not cut off: M15 |
| §16.14 | Changing the backup choice, folder or destination drops a pending Import | Pass |

With a backup folder, a Stop during the last photo or the wait for the look is a
Stop like any other: no question, nothing deleted or ejected (§16.17). This
replaces what earlier passes accepted, that the deletion question could still
follow.

## Manual checks

Current after the fourth pass. QA scripts what it can; the rest is for the owner.
No VoiceOver, macOS 15 or 26 or HDR checks. None has been done by eye; where the
engineer's scripted runs covered part of one, it says so.

- **M1** Backup section in both apps, with and without a warning line, at the
  narrowest inspector width: the warning wraps and is not cut off.
- **M2** A refusal alert: Return opens the folder panel (as a sheet, after the
  alert is gone), Esc cancels. The refusals themselves were scripted, not the
  keys.
- **M3** The same-disk alert, with real key presses: Return does nothing, Esc
  cancels. After pressing Return, one click of Import Anyway imports and no
  second question appears (F8). Only the menu item's dimmed state has been
  tested, not the Return key. Cancel is at the bottom of a stack (or leading in
  a row), not between the other two buttons; if it is in the middle, that is a
  finding.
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
  (or disk images) of the same name, pulling the first, with **Open the import
  window when a card is inserted** on and then off: each time the open window
  shows the second card's photos and pictures, without the line (F1, F10). Both
  runs were scripted, the one with the setting off after F10.
- **M11** (owner) A camera card and an external disk, the disk unplugged during
  an import; two volumes of one drive give the warning.
- **M12** (owner, optional) A network folder as the backup folder. If the check
  before the import takes long enough to see, choose another backup folder
  during it: the Import button comes back at once and nothing is copied
  (§16.14).
- **M13** (owner) A real card straight from a camera, holding only photos the
  import lists, with the camera's own settings and index files: the summary has
  a checkmark and no line about photos the import doesn't list. A line here is a
  false alarm; note which files outside `DCIM`, or in an unread format, caused
  it. Made-up cards were scripted, a real one was not.
- **M14** With the same-disk question up, mount a second card: it does not take
  over, and Import Anyway imports the first (scripted in the importer). Again,
  pulling the first card before answering: nothing is copied and no further
  alert appears.
- **M15** Importer, no backup folder, Eject on, with a second card or an
  ejectable disk connected: after the import the subtitle reads "Imported N
  files. “‹card›” was ejected." and is not cut off, also with the duplicates
  sentence and a long card name, at the narrowest window (§16.13). The text was
  scripted.
- **M16** The summary with the line on unlisted photos: a card (a disk image
  will do) with photos under `DCIM` and an `.mp4` under `PRIVATE`, one photo
  left out, the backup on another disk. Triangle; then, in this order, the
  left-out line, "“‹card›” also holds photos or videos that the import doesn’t
  list. They are not backed up.", and the sentence about files outside `DCIM`,
  each wrapped in full and reading as separate paragraphs. The subtitle ends
  "1 other not backed up", never "Backup complete". The line, symbol, subtitle
  and Activity warning were scripted with nothing left out.
- **M17** (library app) The second-copy line. In a scratch library, set the
  subfolder template to the word `locked` and the file name to `{seq:3}`, make a
  folder `locked` in the destination folder and set it to Read only in Finder's
  Get Info, then import with a backup folder. Expected: "N files were not copied
  to the destination"; "Don’t erase the originals…" and directly under it "Your
  templates can name files differently next time, so the backup folder may get a
  second copy of some files.", both wrapped in full, above the list. Set the
  folder back afterwards. Not tried: the tests make the failure another way.

## What is working, keep it

- The statements are decided in `BackupSummary` and only worded in the UI, so
  "every photo and video the import can read" has one gate.
- One property, `holdsSource`, dims every control that would change what an
  Import is about, and an answer counts only for its own press.
- Three symbols of different shapes, and no state carried by color.
- The system's sheet, `List` and alerts throughout; no custom chrome.

## Requirements

RQ1 and RQ2 are closed by the owner's rulings (PRD R17 and R18). One small item
is left for the product manager, and it blocks nothing:

- **RQ3**: R18 looks through "the rest of the source" and names no exception,
  but a Photos library is never opened (design §16.15). Default, one sentence in
  R18: "It does not look inside a Photos library, which the app never reads."

## Proposed issue

The DCIM-only bug (videos a camera records outside `DCIM` are not listed) was
filed as #440.

Proposed; the owner declined it on 2026-12-29, so it is not filed:

- **Title:** Card import does not list `.HIF` stills. **Type:** Bug.
  **Body:** "Several cameras write HEIF stills with the extension `.HIF`. The
  app takes HEIF only as `.heic` or `.heif`, so a card or folder import never
  shows, copies or catalogs a `.HIF` file. Without a backup folder nothing says
  so; with one (#97), every such import only warns that the source holds photos
  or videos the import doesn't list. A person who erases the card after
  importing loses these stills. Expected: `.HIF` stills are listed and imported
  like other HEIF files, and `hif` leaves the list of other formats in
  `docs/features/second-backup-destination/design.md` §16.8."
  **Reason:** lost data in normal use, already true on `develop`.

## Not filed

- In a chosen folder without `DCIM`, photos in the app's own formats inside a
  package are neither listed nor warned about (`status.md`, Known limits;
  §16.8's folder row leaves it so). A rare source, and line 7 speaks only of
  what the import can read.
- A look ended by the 60 s or by a Stop drops what it had already found, so the
  summary says only that some of the source can't be read, not that it holds
  photos the import doesn't list. It still warns and says nothing is complete,
  and it takes a very slow source.

- A backup folder changed during a slow check can show the old folder's status
  line until the new folder has been looked at; it corrects itself.
- No feedback while the backup folder is checked beyond the dimmed controls. On
  a network folder that stops answering they stay dimmed until the system gives
  up or, once §16.14 is built, the person changes where the copies go; Quit
  still works. The design asked for no feedback; revisit if seen.
- The Activity row is not a warning when only ejecting or deleting failed (§10
  defines it that way); the summary says it.
- A second ⌘Q while Stop and Quit waits for a large file quits at once. A
  deliberate way out, if the wait is unwanted.
