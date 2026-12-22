# Design review: catalog backup and integrity check before migrations (#395)

Reviewer: apple-ui-designer, 2026-12-21. Reviewed: `032c0f62` against `design.md`, by reading the source,
the String Catalog, the guide and `status.md`. Nothing was launched, and I had no diff to compare with.

## Verdict

**Pass with changes.** Every string in the app is the design's, character for character, and each is used
where the design puts it. The changes are three small wording fixes (D1 to D3) and one optional comment
(D4). One thing no reading can settle: nobody has seen the launch alert's Help button open anything (M1).
That check decides whether alert A does its job, so do it before sign-off.

## Findings

| # | Severity | Where |
|---|---|---|
| D1 | Should fix | Guide: a copy locked in the Finder |
| D2 | Should fix | Guide: step 7, undoing a restore |
| D3 | Minor | `photocli`: a restore that fails |
| D4 | Nit | String Catalog comments |

**D1. The guide says nothing about a locked copy** (see answer 3). Locking a copy is a natural way to try to
keep it, and it changes two things the guide states: that only 5 are kept, and that a pasted copy is ready
to use.

- **How many**, replace the bullet with:

  > - **How many:** the newest 5, of both kinds together. Older ones are deleted
  >   once a new one is complete, except one you locked in the Finder: it stays
  >   until you unlock it. Other files in `Backups` are left alone.

- **Step 5**, replace the bullet with:

  > - **Step 5.** Rename the pasted file to exactly `catalog.sqlite`. If you had
  >   locked the copy in the Finder, first select the pasted file, choose **File ▸
  >   Get Info** and turn off **Locked**: the app has to write to it.

**D2. Step 7's undo can lose the last changes.** "Do these steps again with the files in it" leaves the person
to work out that step 4's `Backups` and step 5's renaming don't apply, and doesn't say that all the files must
come along. Someone who takes only `catalog.sqlite` leaves behind the changes in its `-wal` file. My outline had
the same gap. Replace the bullet with:

> - **Step 7.** Check your library. The app never deletes "Old catalog": delete
>   it when you no longer need it. To undo the restore, quit the app, move the
>   catalog's files into another new folder as in step 3, then copy **all** the
>   files in "Old catalog" back to the library folder and open the app.

**D3. The failed-restore message is wrong when there was no catalog.** A restore also works over a missing
catalog, and then "The library still has the catalog it had" makes no sense. Replacement, in `BackupCommands`:

`The copy ‹name› could not be restored (‹reason›). The library is as it was.`

In the guide's Scripting chapter, for the same reason: "When it stops with one of these codes, the library is as
it was:".

**D4. Two comments are out of date.** "Can't Open the Library" and "Quit" list the alerts they serve, for a
translator, and leave out the damaged catalog and the copy that couldn't be made. Add "is damaged, or can't be
backed up before an update" to each, in the catalog and at every use. Fix it or drop it.

## Design requirements

| Design | Result |
|---|---|
| §2 A, B, C: text, title, Quit, default style | Pass. Arguments are in the right order; date, tilde folder and short system reason as designed. |
| §2 C: names `Backups` when it exists, otherwise the library folder | Pass (`folderToFix`) |
| §2 Help button on A and B only, absent without a book | Pass in code. **Needs a manual check** (M1). |
| §2 Standard error lines | Pass. "1 backup copy" in the singular is a good addition. |
| §1 "Copies exist" leaves out replaced catalogs; "damaged" means corrupt only | Pass (`copies()`, `CatalogFile.isDamage`) |
| §3 D: title, both messages, OK, Help, no suppression checkbox | Pass in code. **Needs a manual check** (M2). |
| §3 D: waits for the window, `LibraryModal` dialog, no activation, row only without a window | Pass. It goes ahead of waiting publish results, which is the right order. |
| §3 D: Activity rows; announced once | Pass (`postActivity` with the alert, `report` without) |
| §4 E: Activity only, two lines, first line announced | Pass |
| §5 Scripted launches | Pass. No alert; the row and the line on standard error. |
| §6 `photocli` names, codes, texts, success message | Pass, except D3 |
| §7 File names | Pass. `-2` for a second copy in the same second is fine. |
| §8 Guide: Data locations, Scripting, Development options | Pass, except D1 and D2. Terms match the alerts. The status table reads better than the paragraph it replaces. |

## Answers to the engineer

**1 (DQ-1). The two `photocli` messages.**
- Another command is reading: **approved as built.** "Another command is reading the library. Nothing was
  changed. Wait for it to finish, then restore the copy again."
- Fails for the system's reason: use D3's text.

**2 (DQ-2). The note about replaced catalogs is outside the in-app book: approved.** Someone who restores by hand
loses nothing by it. Only `photocli` makes those folders, and people with the download don't have it; their own
replaced catalog is in "Old catalog", which step 7 covers. Someone who has `photocli` built it from the
repository, where the guide has the note.

**3. A locked copy.** The guide needs the two lines in D1. I can't tell whether a file pasted in the Finder keeps
the Locked setting, and it doesn't have to be settled: the line applies only to someone who locked the copy, and
is harmless if the paste came out unlocked. So it is not a required hand check. `Backups` holding more than 5
because someone locked a copy is right: the app shouldn't override a lock the person set. Say so in
`status.md` as a known exception to R5.

**EQ1, EQ2: `AHGotoPage`.** Fine as an approach, and it avoids changing the book. One weakness: its result only
says that the request was sent. If the page isn't found, the contents-page fallback never runs and Help may show
an error or nothing. Hence M1.

**Ruling in advance, if M1 fails.** So that it needn't come back to me:
- The topic doesn't open but the contents page can: call `NSApp.showHelp(nil)` only. The message names the topic.
- Nothing opens before the app runs: have the button open the book's own `data-locations.html`, from the app's
  bundle, in the browser with `NSWorkspace`. It is a local file and needs no network. The messages stay as they are.
- In both cases the library window's alert uses the same action, so the two buttons behave alike.

## What's working

- One place holds all the alert and Activity text, and a test pins it whole.
- The launch alert is still one alert for every refusal, with Help added only where there are steps to read.
- The guide puts what a restore loses before the steps, and gives the reason for each step that is easy to skip.

## Manual checks

`Scripts/test-app.sh --keep backup` leaves libraries to use: `damaged`, `weekly` and `nocopy`. Open each with
`--library-root` and no `--debug-script`.

- **M1. First, and it decides EQ1.** Put a copy in the `damaged` library: make `damaged/Library/Backups` and copy
  the file in `weekly/Library/Backups` into it. Open `damaged`. The alert gives the copy's date. Press the Help
  button: Help opens at Data locations, and is still there after Quit. The contents page is acceptable; an error page
  or nothing is not.
- **M2.** Open `weekly`. After a moment the library window shows "The library's catalog is damaged." with OK and a
  Help button, which opens the same page as in M1. Activity has a Library Backup warning. Open it once more
  with a sheet up (Export, say) as soon as the window appears: the alert waits until the sheet closes.
- **M3.** The other two launch alerts read well and nothing is cut off: `damaged` without its `Backups` folder (has a
  Help button), and `nocopy` with `Backups` made read-only (`chmod 555`; has none).
- **M4.** Follow the guide's steps 1 to 7 in the Finder on a scratch library. In step 2 enter that library's folder
  instead of the one in the guide.

## Not filed

- Nothing.
