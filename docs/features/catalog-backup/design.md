# Design: catalog backup and integrity check before migrations

Issue: #395
PRD: the issue's body (approved 2026-12-21)
Designer: apple-ui-designer, 2026-12-21

Text and placement only: no new window, sheet, setting, toolbar item or menu command. HIG pages read
for this, 2026-12-21: Alerts, Buttons (Help buttons), Offering help.

In the tables, ‹app› is `AppBranding.displayName` through a `%@` argument, never literal. Other
‹…› are arguments too. New strings go in `Localizable.xcstrings` by hand, with a comment that names
the arguments.

## 1. What appears where

| Case | PRD | Where | Help button | Scripted launch |
|---|---|---|---|---|
| A. Damaged, copies exist | R7, R8 | Launch alert, then quit | Yes | Standard error, exit status |
| B. Damaged, no copy | R7, R8 | Launch alert, then quit | Yes | Standard error, exit status |
| C. Copy before a migration couldn't be made | R11 | Launch alert, then quit | No | Standard error, exit status |
| D. Weekly check found damage | R10 | Alert on the library window, and a warning in Activity | Yes | Activity and standard error, no alert |
| E. Weekly copy couldn't be made | R12 | Warning in Activity only | No | Activity and standard error |

A weekly copy that succeeds says nothing, and a running one shows no Activity job: the person asked
for nothing and has nothing to do.

**"Copies exist"** (A, and D's first text) means at least one finished backup copy, weekly or
pre-migration, from any build. A replaced catalog (R18) doesn't count: it is often the damaged one.

**"Damaged"** (A, B, D) means the integrity check reported a problem, or SQLite says the file is
corrupt or not a database. A file that can't be read for another reason (permission, an I/O error,
an unplugged disk) is not called damaged: it keeps today's Can't Open the Library view. Telling
someone to restore over a sound catalog would cost them work.

## 2. Launch alerts (A, B, C)

They reuse the existing refusal alert (`AppLauncher.showAlert`): title **Can't Open the Library**, one
**Quit** button, default alert style, app icon, no caution symbol. The HIG says to avoid alerts at
startup; this is the same exception as #392's: no window exists and the app can't go on.

| | Message |
|---|---|
| A | The library's catalog is damaged. It is the file that holds your edits, ratings and albums; your photo files aren't in it. Nothing was changed. The newest backup copy is from ‹date›. The steps for restoring it are in ‹app› Help, under Data locations. |
| B | The library's catalog is damaged, and there is no backup copy of it. It is the file that holds your edits, ratings and albums; your photo files aren't in it. Nothing was changed. If you have a Time Machine or other backup of this Mac, restore the folder ‹folder› from it, then open ‹app› again. |
| C | This version of ‹app› needs to update the library, but it couldn't make a backup copy first (‹reason›). The library wasn't changed. Check that the disk has free space and that you can change files in ‹folder›, then open ‹app› again. |

- **"Catalog" is explained in place.** The person's first fear is for the photos, so the second
  sentence says what the file is and what it isn't. The text doesn't say the photos are fine: the
  app hasn't checked them, and a failing disk could have reached both.
- **‹date›** (A, D) is the newest copy's date and time in the person's format
  (`.abbreviated` date, `.shortened` time). It tells them how much a restore would cost.
- **‹folder›**: B, the library folder. C, `Backups` when it exists, otherwise the library folder, so
  that the folder named is the one to fix. Home folder abbreviated with a tilde, as in the
  can't-lock alert.
- **‹reason›** (C, E): the system's short reason, as the can't-lock alert does it ("Permission
  denied", "No space left on device"). SQLite's "full" and "read-only" results become the matching
  POSIX reason, so nobody reads "SQLite error 13". Anything else: the error's description without
  its final period. A copy that was made but failed its own check: `the copy didn't pass its check`
  (a new, localized string).

### The Help button

A and B have the standard Help button (`NSAlert.showsHelp`). #392's review ruled one out because it
would have repeated the message; here it opens steps too long for an alert. It also matters more than
usual: **the app won't open, so its Help menu is out of reach**, and this button is the only way from
the alert to the steps.

- It opens the guide's Data locations topic. The alert stays up; Help is a separate process, so it
  stays open after Quit.
- If the topic can't be opened directly, the button opens the book's contents page. That is why the
  message names the topic.
- It is left out when the bundle has no book (`HelpBookDeclaration.isDeclared()`), as in `swift run`.
- C has none: its message is the whole remedy.

What the code shows today: `HelpCommands` calls `NSApp.showHelp(nil)`, which opens the contents page
only. Nothing opens a topic. The book's pages carry no anchors, and `HelpIndexer` passes `hiutil` no
anchor option, so `NSHelpManager.openHelpAnchor` has nothing to find yet. Whether either call works
before `NSApplication.run()` I could not determine: see EQ1.

### Standard error

One line, not localized, in the form of `LibraryOpening.Refusal.diagnostic`: "Refusing to open the
library at ‹path›: ‹cause›." For these cases end it with "Nothing was changed; quitting.", since the
catalog was opened to check it. Causes:

- A, B: `its catalog is damaged (‹first problem SQLite reports›); ‹n› backup copies in ‹folder›`
- C: `a backup copy could not be made before updating its catalog (‹reason›)`

## 3. D: the weekly check found damage (R10)

**An alert, once per launch, attached to the library window, and a warning in Activity that stays.**

Activity alone is the app's rule for a failed save (#399), but it is too quiet here. Its badge is a
small triangle that is easy to leave unread, and each day of work after the damage is a day a restore
throws away. The HIG keeps alerts for critical information people can act on, and this is that. The
Activity row is the record once the alert is closed.

- **Title:** The library's catalog is damaged.
- **Button:** **OK**, the default. The alert only informs; the library stays open and usable, as ruled.
  No Quit button: quitting has its own rules while an import or export runs.
- **Help button**, as in section 2.
- No "don't show again" checkbox: R10 repeats the warning until the check passes.

| | Alert message |
|---|---|
| D1, copies exist | It is the file that holds your edits, ratings and albums; your photo files aren't in it. You can keep working, but what you do now may be lost. The newest backup copy is from ‹date›; restoring it loses changes made since. The steps are in ‹app› Help, under Data locations. |
| D2, no copy | It is the file that holds your edits, ratings and albums; your photo files aren't in it. You can keep working, but what you do now may be lost. There is no backup copy to restore. If you have a Time Machine or other backup of this Mac, quit ‹app› and restore the folder ‹folder› from it. |

Activity row, a warning, titled **Library Backup**:

| | Text |
|---|---|
| D1 | The library's catalog is damaged, so no backup copy was made. To restore an earlier one, see ‹app› Help, under Data locations. |
| D2 | The library's catalog is damaged, so no backup copy was made. There is no earlier one to restore. |

Behavior:

- The row is posted when the check fails. Use `postActivity` (no announcement) when the alert will
  show, since the alert is announced by itself; use `report` when it won't.
- The check ends at an unpredictable moment, so the alert waits for anything already up on the window,
  by the rule the publish results follow (`publishResultsMustWait`). It joins `LibraryModal` as a
  `.dialog`. It doesn't activate the app or bring the window forward. With no library window there is
  no alert, only the row.
- Preferred build: SwiftUI's `.alert` on `MainView`, with `HelpLink` among its actions (macOS 14 and
  later; the system places it).

## 4. E: a weekly copy couldn't be made (R12)

A warning in Activity, titled **Library Backup**, never an alert: the library is fine, nothing is
lost, and the app tries again by itself.

- Line 1: The weekly backup copy of the library couldn't be made. It will be tried again the next time you open ‹app›.
- Line 2: ‹reason›, capitalized as the system gives it.

Same form as the failed-save warning: `report(…, warning: true, announcing: line 1)`.

## 5. Scripted launches (`--debug-script`, `--benchmark-scroll`)

- A, B, C: no alert; the line on standard error, then the exit status, as today.
- D: never the alert, so a script can't hang on it. The Activity row is posted, and one line goes to
  standard error: `Library check: the catalog at ‹path› is damaged (‹first problem›).`
- E: the Activity row, and `Library backup: no copy could be made (‹reason›).` on standard error.
- Neither D nor E changes the exit status or ends a script.

## 6. `photocli`

Command names are a recommendation; they follow `mask list` and `query projects`:

- `photocli backup list` (`backup.list`)
- `photocli backup restore <name>` (`backup.restore`, the name positional), also for replaced catalogs.

The text goes in the JSON's `error` key, as for every command. Suggested codes in the first column.

| Code | Text |
|---|---|
| `damagedCatalog` | The library's catalog is damaged (‹first problem›). Nothing was changed. To go back to a backup copy, see backup list and backup restore. |
| `backupFailed` | The catalog has to be updated first, and a backup copy could not be made (‹reason›). Nothing was changed. Check the free space and the permissions of ‹folder›. |
| `damagedBackup` | The copy ‹name› is damaged and can't be restored. Nothing was changed. Choose another from backup list. |
| `incompatibleBackup` | The copy ‹name› was made by a newer version of the app (migrations ‹list› are unknown to this one). Nothing was changed. Restore it with the matching photocli. |
| `backupNotFound` | There is no copy named ‹name› in ‹folder›. Nothing was changed. See backup list. |
| `libraryLocked` | The existing message, unchanged: it already says to quit the app and that reading is allowed, which is true of `backup list`. |

A successful restore's `message`:

- Always: `The library now holds the copy ‹name›. The catalog it replaced is kept at ‹path›.` With no
  catalog before the restore, the first sentence only.
- For a copy from an older build, add: `The copy is from an older version of the app. A newer version updates it when it opens it; to go on with the older version, open it with that one.`

## 7. File names

A person restoring by hand sees only names in the Finder, so the name has to say enough:

- `catalog-2026-12-21-143005-weekly.sqlite`, `…-before-update.sqlite`: local time, no colons, sorts by
  date. Ending in `.sqlite` keeps the Finder from asking about a changed extension on renaming.
- A replaced catalog can have a `-wal` file that belongs to it. Keep it as a folder,
  `catalog-2026-12-21-143005-replaced`, holding the files under their own names, so nobody can
  restore one without the other.
- Don't lock copies or make them read-only: a pasted copy would inherit that and the app couldn't open it.

## 8. User guide

**Data locations** (`docs/USER_GUIDE.md`). Existing text stays. New `####` subheadings inside the
topic, in this order:

List at the top: add `Backups`, beside the catalog.

**#### Backup copies**
- What: the catalog, meaning projects, albums, ratings, keywords, edits, copies, history, masks,
  presets and publish records.
- When: before an update of the app changes the catalog, and when the app opens and the newest copy is
  more than a week old. An app left running for weeks makes none until it is opened again.
- Where: `Backups` in the library folder. The date and time are in each name.
- How many: the newest 5; older ones are deleted. Other files there are left alone.
- Room: up to five times the catalog's size.

**#### What the copies don't cover**
- Originals, sidecars, look-up table files, previews (made again), settings, server keys.
- They are on the same disk, so they don't help when the disk is lost. Keep a Time Machine or other backup.

**#### When the library is damaged**
- At an update: the app says so, changes nothing and quits. It also quits when it can't make the copy
  first; free some space or make the folder writable, then open it again.
- At the weekly check: the library opens and the app warns you, at each launch until it passes. Restore
  soon: what you do meanwhile may be lost.
- A weekly copy that couldn't be made is a warning in Activity.
- No copy at all: restore the whole library folder from another backup. Failing that, moving the
  catalog files away (step 3 below) starts an empty library; photos can be added again, with the
  ratings and keywords in their sidecars but without their edits.

**#### What a restore loses** (before the steps, on purpose)
- **The library goes back to the day of the copy.** Edits, imports and albums made since are gone from
  it. The photo files stay where they are and can be added again.
- Sidecars written since are newer than the library and may show under **Changed on Disk**.
- Photos published since are no longer known as published; publishing them again can make duplicates.

**#### Restoring a copy in the Finder**
- **Step 1.** Quit the app, and don't open it again before step 6: without a catalog it would start an
  empty library.
- **Step 2.** In the Finder choose **Go ▸ Go to Folder…** (⇧⌘G) and enter
  `~/Library/Application Support/‹app name›/Library`. (The Finder hides this Library folder otherwise.)
- **Step 3.** Make a new folder there, such as "Old catalog". Move `catalog.sqlite` into it, **and
  `catalog.sqlite-wal` and `catalog.sqlite-shm` if they are there**. They belong to the old catalog;
  left behind, they can damage the restored one. Leave everything else where it is.
- **Step 4.** Open `Backups` and select the copy you want. Choose **Edit ▸ Copy**, go back to the
  library folder and choose **Edit ▸ Paste**. Don't drag it: that takes the copy out of `Backups`.
- **Step 5.** Rename the pasted file to exactly `catalog.sqlite`.
- **Step 6.** Open the app. To go back to an earlier version of the app, install that version first: the
  newer one would update the catalog again.
- **Step 7.** Check your library. The app never deletes "Old catalog"; delete it when you no longer need
  it. To undo the restore, repeat the steps with the files in it.
- A catalog that a `photocli` restore replaced is a folder in `Backups`: paste all the files in it.

**#### Restoring a copy with `photocli`** (inside `<!-- book: not-in-book -->`: the download doesn't have it)
- Quit the app; `photocli backup list`; `photocli backup restore <name>`. It checks the copy first and
  keeps the replaced catalog in `Backups`, where the app never deletes it.

Notes for the engineer:
- The book has no numbered lists: lines starting `1.` would run together as one paragraph. Bullets with
  a bold **Step n.** work on GitHub and in the book with no parser change.
- `‹app name›` in step 2 is right only while the app's folder and display name are the same, as now. A
  one-line test should hold that.
- No link to Scripting from this topic inside the book: that chapter isn't in it, and the build fails.

**Scripting:** the two commands, what `backup list` gives for each copy (the PRD's R13), the codes of
section 6, and that write commands make a copy before they update an older library but no weekly ones.

**Development options:** the exit statuses for A/B and C beside 75, 73 and 65, and that D and E don't
end a scripted launch.

## 9. Questions

**For the owner**

- OQ1. When `catalog.sqlite` is missing but backup copies exist, the app starts an empty library, as it
  does today, and from then on makes weekly copies of that one. After about five weeks they have pushed
  out the good copies. The PRD doesn't cover this. Options: leave it, or refuse the launch and say so.
  **Recommendation: leave it for this issue.** An empty library is hard to miss for five weeks, step 1
  of the guide warns about it, and refusing would block someone who moved the catalog away on purpose.

**For the engineer**

- EQ1. Can the Help button open the book before `NSApplication.run()`, from a delegate method during
  `runModal()`? Try it from the bundle. If the contents page opens but not the topic, ship that. If
  nothing opens, come back to me: A then needs the steps some other way.
- EQ2. What does opening the topic itself take: an anchor in each page and an anchor option for
  `hiutil`, or something else? If it is more than a small change to `HelpBook`, use the contents page.
- EQ3. An existing `catalog.sqlite` of zero bytes looks new to SQLite. When copies exist, treat it as
  damaged (A). When none do, treat it as a catalog being created, as today. Is that practical?
- EQ4. Can `--benchmark-scroll` hold the weekly check and copy back until its run ends, so that they
  don't affect the figures?
