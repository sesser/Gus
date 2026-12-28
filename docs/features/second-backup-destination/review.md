Issue: #97 · Complexity: Hard

# Checked backup copy on card import: design review

Date: 2026-12-28. Branch `feature/second-backup-destination`.

Reviewed against `design.md`, the PRD and the HIG by reading the code, the
string catalog, the user guide and `status.md`. Nothing was run or seen:
"pass" means the code does what the design says, and anything that depends on
how it looks or takes keys is "manual".

## Verdict

**Changes required.** The window, alerts and summary follow the design closely.
Two findings here matter most: the whole-card sentence, which was my design's
error (F7, from code review C1), and "Backup complete" staying in the window's
subtitle over a different card (F1). The rest are small. Code review's C2 to C6
also need fixing; §16.9 to §16.11 say what the design requires of C2, C3 and C5.

## Findings for the engineer

### F7 (blocker, with code review C1): the summary speaks for the whole card (§16.8)

A card is read only below `DCIM` and only in the app's formats, so "Every photo
and video on “‹card›” is backed up" can be false, and people erase cards on it.
Apply the strings, the moved card sentence and the guide text of §16.8. The
proposed look through the rest of the card waits for RQ2.

### F1 (major): "Backup complete" stays over another card (§10)

The subtitle should last "until the selection or source changes". `doneText` is
cleared by `choose(_:)`, clicks and Select/Deselect All, but not when a card
mounts: `followCards` and the library's `volumeDidMount` assign `source` through
`refreshSources(preferring:)`, and `rescan` keeps `doneText`. So after card A,
inserting card B shows B's photos under "Imported 412 files · Backup complete".
A person can reasonably read that as B being safe and erase it (Feedback: a
status must describe what is on screen).

The same happens in one step with **Eject** on and a second card mounted:
`finish` moves `source` to it, and `showSummary` then sets `doneText`.

Fix:
- clear `doneText` when `source` becomes a different, non-nil source (a change
  to nil keeps it, so the line survives an eject);
- in `showSummary`, set `doneText` only when `source` is nil or `plan.source`.

Add a model test for both paths. The first also fixes the older "Imported N
files" line.

### F2 (minor): a server import keeps the old summary (§10)

**File ▸ Show Import Summary** is for the last import of the session, if it had
a backup. `startServerImport` (`ServerSource.swift`) clears `doneText` and the
alerts but does not call `discardImportSummary()`, so after a server import the
item reopens an earlier card's verdict. Call it there.

### F3 (minor): the "different file" reason needs a way out (§16.2)

Change the reason to **A different file with this name is already in the backup
folder. Move or rename it, or choose another backup folder.** The summary says
"import from it again", which alone never finishes this file.

### F4 (minor): the same-disk question can be swallowed (§4)

It is asked from `onChange(of: model.backupAlert)`. If `backupAlert` is left at
`.sharesDisk` with nobody to ask it (the library app's import window closed
while the folder was being checked), the next Import sets an equal value, no
change is seen, and the button appears dead. Read from the code, not
reproduced. Set `backupAlert = nil` at the start of `startBackupImport`, before
its task.

### F5 (nit): the cause line may truncate

In `ImportSummarySheet`, the verdict and detail lines have `fixedSize` but the
headline and cause do not. **The import ended early: %@** carries a system
message of any length. Give both `.fixedSize(horizontal: false, vertical:
true)`.

### F6 (minor): user guide (§15)

- "The summary at the end counts each one left out as a duplicate" (Importing
  from a card or folder) is not true of an import with a backup folder: its
  summary has no duplicate count, and "left out" now means something else there.
  Limit the sentence to imports without a backup folder.
- "or if one of those is inside the other" (Backing up during an import) does
  not say which. Suggest: "if it is the source or the destination folder, is
  inside one of them, or contains one of them."
- The same-disk paragraph names only **Import Anyway**. In the library book, add
  that it reads **Back Up Anyway** when there is nothing new to import.

- The "Erase a card only when …" sentences change as §16.8 says.

Otherwise the guide's terms match the UI: **Also copy to a backup folder**,
backup folder, destination folder, left out, **Back Up N Photos** and **File ▸
Show Import Summary**.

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
| §4, §16.7 | Same-disk titles and messages, asked every time, no default, Back Up Anyway | **Fail** (F4; code review C3, §16.10); keys and button order: M3 |
| §5 | What is covered; taken names | Pass (§16.2); reason: **Fail** (F3) |
| §6 | Button and menu titles, disabled state, "All N Photos" description, no second button | Pass; look: M8 |
| §7.1 | One bar for all work, source sizes in the text, "not backed up" with triangle, bar label | Pass; look: M7 |
| §7.2 | Stop dimmed, "Stopping after this photo…" in toolbar and Activity | Pass; M7 |
| §7.3 | Quit alert unchanged, wait while bytes move, no summary on quit | Pass |
| §8.1, §8.2 | Caption and the deletion message, in order | Pass; keys: M4 |
| §8.3 | Eject as before; summary after deletion and ejection | Pass |
| §9 | Summary ends every backup import and replaces the old alerts; waits for a closed window | Pass |
| §9.1 | 480 pt, List only with rows, all rows, two sections, path and reason, Done only | Pass (§16.3); height, keys, focus: M5, M6 |
| §9.2 | Symbol, headline, cause | Pass; cause wrapping: F5 |
| §9.3, §16.8 | Verdict lines, order and conditions, card sentence | **Fail** (F7; code review C2, §16.9). §16.1 pending RQ1 |
| §9.4, §9.5 | Counts, originals, ejection, reasons | Pass, except F3 |
| §10 | Subtitle | **Fail** (F1) |
| §10 | Show Import Summary enablement | **Fail** (F2) |
| §10 | Activity row, its order, warning state, announcement | Pass |
| §11 | Menu items, no new shortcuts | Pass. In the library app the item sits with the import window's File items, not beside Stop, which is shared with other jobs: accepted. M9 |
| §12 | Labels, "Warning" prefix, header, hidden symbol, row label and value, announcements | Pass from code |
| §13 | Truthfulness rules | **Fail** (code review C4 on rule 1; C5 on rule 4, §16.11) |
| §14 | Strings and plurals | Pass for those checked (§16.6) |
| §15 | Guide topics | **Fail** (F6, F7) |

Stop pressed during the last photo ends as a completed import, so the deletion
question can still follow. That is accepted: nothing was left to stop, the
summary is truthful, and nothing is deleted without the answer.

## Manual checks

QA scripts what it can; the rest is for the owner. No VoiceOver, macOS 15 or 26
or HDR checks.

- **M1** Backup section in both apps, with and without a warning line, at the
  narrowest inspector width: the warning wraps and is not cut off.
- **M2** A refusal alert: Return opens the folder panel (as a sheet, after the
  alert is gone), Esc cancels.
- **M3** The same-disk alert: Return does nothing, Esc cancels. Cancel is at the
  bottom of a stack (or leading in a row), not between the other two buttons; if
  it is in the middle, that is a finding.
- **M4** The deletion question after a backup import: Return does not delete
  (`import alert` prints each button's key). If Delete has Return, it does on
  `develop` too: raise it at once.
- **M5** The summary after a complete import, one with failures and one with
  photos left out: symbols, wrapping, the list with many rows, and the sheet's
  height on the built-in display with many lines at once. A file that reached
  neither folder shows in both sections, each with its own reason.
- **M6** On the summary, with and without a list: Return and Esc close it and
  start no other run; arrow keys scroll the list.
- **M7** During an import: the triangle with "not backed up"; Stop dimmed with
  "Stopping after this photo…" in the toolbar and in Activity (needs a large
  video).
- **M8** "All N Photos Are Already in the Library" with its description, all
  under the destination and mixed.
- **M9** The File menu in both apps with the import window in front: Show Import
  Summary, Back Up Photos, Stop Import.
- **M10** After F1: finish a backup import, then switch to or insert another
  card. The subtitle no longer says "Backup complete".
- **M11** (owner) A camera card and an external disk, the disk unplugged during
  an import; two volumes of one drive give the warning.
- **M12** (owner, optional) A network folder as the backup folder.
- **M13** A card with a JPEG and an unread format in `DCIM` and a video under
  `PRIVATE`: the summary speaks only of what the import can read in `DCIM`, and
  the sentence about other folders shows. If RQ2 adds the look-through, its
  line shows with a triangle, and the owner checks a real card with no videos
  does not show it.
- **M14** With the same-disk question up, mount a second card: it does not take
  over, and Import Anyway imports the first.

## What is working, keep it

- The statements are decided in `BackupSummary` and only worded in the UI, so
  "every photo and video is backed up" has one gate.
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

- No feedback while the backup folder is checked beyond the dimmed button; a
  sleeping disk could take seconds. The design asked for none; revisit if seen.
- The Activity row is not a warning when only ejecting or deleting failed (§10
  defines it that way); the summary says it.
- A second ⌘Q while Stop and Quit waits for a large file quits at once. A
  deliberate way out, if the wait is unwanted.
