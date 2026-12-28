# Design: checked backup copy on card import

Issue: #97. PRD: the issue body. Both apps (library app and standalone
importer) share the import window, so everything here applies to both unless a
line says otherwise. Nothing here applies to a server source. The rulings this
design rests on are in §16.

## 1. Shape of the feature

| Moment | Surface | Component |
|---|---|---|
| Choose | options inspector, new **Backup** section | checkbox, folder row, one status line, captions |
| Start | window-modal alert, only for a refusal or a same-disk warning | alert |
| Run | the existing toolbar status, Stop, Activity | unchanged components, two added states |
| Delete originals | the existing deletion alert, new message | alert |
| End | **import summary** sheet on the import window | system sheet, `List`, **Done** |
| Later | **File ▸ Show Import Summary**, subtitle, Activity row (library app) | menu item, text |

Why this shape:

- The backup is one more "where the copies go" decision, so it sits with the
  other options, next to Destination. Nothing is added to the toolbar or the
  grid, so a later loupe or culling tools in the grid area do not move it.
- The end verdict decides whether a card is erased. A window subtitle is too
  weak for that, and an alert cannot hold a list of files (HIG Alerts: avoid
  alerts that only inform; avoid alerts that scroll). A sheet can, and both
  apps have it, including the importer, which has no Activity (HIG Feedback:
  match the delivery to how much the information matters).
- All components are the system's. No custom chrome.

With the checkbox off, the window looks and behaves as it does today.

Two terms used below (library app):

- A **library file** is a file on the source that is already in the library.
  It is **under the destination** when its library copy lies inside the current
  destination folder (by the catalog's path, whether or not that file is
  reachable now), and **elsewhere** when it does not.
- A **covered file** is one this run sets out to back up: a chosen new file,
  or a library file under the destination.

## 2. The Backup section (R1, R3, R11, R12, R14)

A grouped-`Form` section headed **Backup**, directly after **Destination** and
before **Project** (**Job** in the importer). Absent for a server source.

```
Destination
  Folder          …/Pictures            [Choose Folder…]
  Subfolders      [ template ]
  File names      [ template ]
  example
Backup
  [x] Also copy to a backup folder
  Folder          …/Volumes/Archive     [Choose Folder…]
  (!) status line, only when there is something to say
  captions
Project / Job
Metadata
After Import
```

### 2.1 The checkbox

- `Toggle` in `.checkbox` style, label **Also copy to a backup folder**. Off
  by default (HIG Toggles: a checkbox for one on/off setting; the same style
  as After Import).
- Off: the section holds the checkbox alone. No folder, caption or warning.
- On: the folder row, status line and captions appear.
- The folder is remembered while the box is off and comes back when it is
  turned on again. Checkbox state and folder persist like the other options
  (keys `import.backupEnabled`, `import.backupFolder`). Each app keeps its own.
- The whole section is disabled while an import runs, so that unchecking it
  can't be read as cancelling the backup in progress.

Turning the box on does **not** open a panel by itself. With no folder yet, the
row reads **None** and the person presses **Choose Folder…**.

### 2.2 The folder row

`LabeledContent("Folder")` built like the Destination row: path in one line,
head-truncated, full path as tooltip, **Choose Folder…**. The open panel is a
sheet on the import window, directories only, `canCreateDirectories`, prompt
**Choose Folder**, message **Choose a folder for a second copy of the imported
files.**

### 2.3 Status line

One line under the folder row, 11 pt, `exclamationmark.triangle` plus text.
It is present only when the folder can't be used (§3) or is on the same disk
as the source or destination (§4). It wraps; it is never truncated. It never
relies on color.

Recompute it off the main thread when: the backup folder, destination folder
or source changes; a volume mounts or unmounts; the window becomes key.

### 2.4 Captions

- Library app: **Each copy is checked and uses the same subfolders and file
  names. Sidecar files stay in the destination folder, and the backup folder
  isn’t added to the library.**
- Importer: **Each copy is checked and uses the same subfolders and file
  names. Sidecar files stay in the destination folder.**
- Library app, when the source holds library files under the destination:
  **%lld photos already in the library are backed up too.**
- Library app, when it holds library files elsewhere: **%lld photos already in
  the library are stored outside the destination folder and aren’t backed up.**
  (R15). Saying it before the run gives the person the chance to choose
  another destination first.

Both counts are shots, count only what their sentence says, and follow a change
of destination at once, without a rescan.

## 3. Refusals before an import starts (R4)

Pressing the primary button (or Return) checks the backup folder again. If it
can't be used, nothing is copied, no project is made, and a window-modal alert
appears on the import window. The primary button is **not** disabled for a bad
folder: a dimmed button cannot say why, and the inspector may be hidden (HIG
Feedback: show why a command can't be carried out).

"Source" means the whole card or the chosen folder, not only its `DCIM`
folder. Compare real locations, not path strings (symbolic links, letter case,
a folder reached by two mounts). Check in the order below and report the first
that applies. The alert message and the inspector's status line are the same
string.

| Case | Alert title | Message and status line |
|---|---|---|
| No folder chosen | Choose a Backup Folder | No backup folder is chosen. |
| Missing, not a folder, or its disk is not connected | Can’t Back Up to “%@” | The folder can’t be found. Connect its disk, or choose another folder. |
| A test write fails | same | Files can’t be written to this folder. Check its permissions, or choose another folder. |
| Is the source | same | This is the folder you are importing from. |
| Inside the source | same | This folder is inside “%@”, which you are importing from. |
| Contains the source | same | “%@”, which you are importing from, is inside this folder. |
| Is the destination | same | This is the destination folder. |
| Inside the destination | same | This folder is inside the destination folder. |
| Contains the destination | same | The destination folder is inside this folder. |
| Library app: holds a library photo | same | This folder holds photos that are in the library. |

`%@` in the title is the folder's name; the full path is the status line's
tooltip and the last paragraph of the alert message.

"Holds a library photo" means the catalog refers to a photo or video file
anywhere inside the folder, on a connected disk or not. It does not mean a copy
with the same content as a library photo: every backup holds those, and a
second run must not be refused.

Buttons: **Choose Folder…** (default) and **Cancel**. Choosing a folder does
not start the import; the person presses Import again and sees the result of
their choice first.

"Writable" is tested by writing and removing a small hidden file, not by
reading permission bits, which network and FAT volumes report unreliably.

## 4. Same disk: warn, then allow (R5)

"Disk" means the physical drive, where the system can tell (two volumes of one
drive fail together). If it can't tell, the same volume counts; two network
shares that can't be related get no warning.

Two levels, the worse one wins when both apply:

| Case | Alert title and status line | Alert message |
|---|---|---|
| Same disk as the source | The backup folder is on the same disk as “%@” | Erasing that disk erases the backup too. |
| Same disk as the destination | The backup folder is on the same disk as the destination folder | If that disk fails, both copies are lost. |

The inspector's status line shows the title and the message together, all the
time. On every import the alert also appears, after the checks of §3 pass and
before anything is copied. There is no way to silence it (owner's ruling): the
risk is the same each time and the fix is one click.

Buttons: **Choose Folder…**, **Cancel**, **Import Anyway** (**Back Up
Anyway** when the run imports nothing, §6). **No button is the default**, so
the Return that started the import cannot confirm it by reflex; Esc cancels
(HIG Alerts: make no button the default when the text should be read). This is
the pattern of the Remove Server alert.

## 5. What a backup import covers (R2, R3, R10, R15)

A file counts as backed up only after it is read back from the backup folder,
around the file cache, and matches the source's hash. That includes a file
found already there.

| On the source | Copied to destination | Copied to backup |
|---|---|---|
| Chosen shot, new | yes | yes |
| Shot left out, new | no | no, counted as left out |
| Video hidden by Show Videos off, new | no | no, counted as left out |
| Library file under the destination, hidden or not | no | yes, at its library copy's path |
| Library file elsewhere | no | no, counted with its reason |
| Two identical new files in one import | once | once; both count as backed up |

Library files are covered whether or not the card was imported before, have no
check box, and are never "left out". That includes library videos while Show
Videos is off. Which rows apply is decided per file, so the two files of a pair
can differ.

A different file already at a backup path is never replaced. For a new file,
pick the name (and the `-1` suffix) that is free in **both** folders, so the
two copies keep the same path (AC1). A library file's path is fixed, so it is
not backed up and its reason says so. A library file elsewhere gets no path
made up from the templates.

## 6. Running a card again (R10)

With backup on, library files are work to do although they have no check box.

Primary button (toolbar, prominent, Return), and the File menu item. "Library
shots" below counts only shots with a library file under the destination.

| Chosen new shots | Library shots, backup on | Button | Menu item |
|---|---|---|---|
| 1 or more | any | Import %lld Photos | Import Selected Photos |
| 0 | 1 or more | Back Up %lld Photos | Back Up Photos |
| 0 | 0 | Import 0 Photos, disabled | Import Selected Photos, disabled |

With backup off, the button and item are as today.

The existing state **All %lld Photos Are Already in the Library** keeps **Show
Them** and, with backup on, gains a description. Its action is the toolbar's
button; don't add a second one.

| Where those photos are stored | Description |
|---|---|
| All under the destination | Back them up to copy any that are missing from the backup folder. |
| Some elsewhere | the sentence above, then the "stored outside" caption of §2.4 |
| All elsewhere (button disabled) | They are stored outside the destination folder, so they aren’t backed up. To back them up, choose a destination folder that contains them. |

- A run that imports nothing makes no project and no import run, asks no
  deletion question, and ends with the same summary.
- There is no pre-scan of the backup folder and no "missing" count before the
  run: only a full read proves a file is there. The run does that read, copies
  what is missing, and the summary says how many were already there.
- The importer has no library, so its shots stay checkable as today. Running
  again finds identical files in both folders and copies only what is missing,
  when the names come out the same (R16, §9.3 line 2).

## 7. Progress, Stop, quit (R9, R13)

### 7.1 Progress

Same toolbar item and Activity job as today.

- The **bar** covers all the work: both copies of every new file, and library
  files that only go to the backup.
- The **text** keeps the card's own numbers, **File 12 of 412 · 1.2 of 18
  GB**. A file is one file however many copies it gets, and the sizes are
  source sizes, so 18 GB never reads as 36. Its bytes advance in step with the
  bar (half per copy for a new file), so the bar never stands still while the
  second copy is written (HIG Progress indicators: be accurate, keep it
  moving).
- From the first file that fails to reach the backup folder, the text becomes
  **File 212 of 412 · 3 not backed up** with `exclamationmark.triangle`. The
  import goes on and the primary copies are made (R8). No alert interrupts a
  running import; the person can press Stop.
- Accessibility label of the bar: **Copying to the destination and backup
  folders**.

### 7.2 Stop

Stop (button, ⌘., File ▸ Stop Import, Activity's Stop) finishes both copies of
every file of the shot in progress, then ends. With backup on, this includes
the shot's first file (today that file can be cancelled mid-copy; without a
backup it still can).

A large video can take minutes, so a pressed Stop must show:

- the toolbar button is disabled and its title stays **Stop**;
- the status text reads **Stopping after this photo…** (the bar keeps moving);
- the Activity row shows the same line.

A partly written file stays under its hidden temporary name and is removed
(R13).

### 7.3 Quit and close

The quit alert and its words are unchanged. After **Stop and Quit**, the app
waits for the current shot's copies for as long as bytes are still being
written, and gives up after 10 s with no progress (today: 10 s in all, which
would break R9 on a slow backup disk). No summary sheet appears on a quit.

## 8. Deleting originals and ejecting (R6, R8)

A source file is deleted only when both its copies were verified. Every other
rule stays: changed files are kept, photos already in the library are never
deleted, a file that is or may be its own copy is kept.

### 8.1 Inspector caption (backup on)

**Originals are deleted only after both copies are checked, and you’re asked
first.**

### 8.2 The deletion question

Same alert, same title (**Delete %lld files from %@?**), same buttons
(**Delete**, destructive; **Keep Them**, cancel). The count is the files with
both copies. Message, with backup on:

1. **Each one was copied to the destination and backup folders and checked.**
2. **%lld files don’t have both copies and are not deleted.** (when any)
3. **Photos that were already in the library are not deleted.** (library app)
4. The existing sentences for duplicates and for files already in the
   destination folder.

When no file has both copies there is no question; the summary says why.

The question comes first and the summary second, one modal at a time (HIG
Sheets). As today, a stopped import asks nothing and deletes nothing.

### 8.3 Eject

**Eject** works as today, also when some files were not backed up (owner's
ruling). The summary appears after deletion and ejection have been tried and
reports both (§9.4), so no second alert stacks on it.

## 9. The import summary (R7, R8, R15)

Every import that had a backup on and got past the start checks ends with this
sheet on the import window: after success as much as after a failure, a Stop or
a cut-off (owner's ruling). It replaces the alerts today's import would show at
the end (cancelled, failed, could not be ejected, files not deleted): their
content becomes lines in the sheet. An import without a backup is unchanged.

In the library app, if the import window is closed, the sheet is waiting when
the window next opens. A newly mounted card does not replace it; the sheet
keeps the names of its own source.

### 9.1 Anatomy

Width about 480 pt, height fitting the content.

```
 (symbol)  Headline
           Cause line, only when the import ended early or the backup failed

 Verdict lines about the card, ending with the
 card sentence (cards only)
 Counts
 What happened to the originals and the card

 ┌ Not backed up ──────────────────────────────────┐
 │ DCIM/100MSDCF/DSC00412.ARW                      │
 │ The backup folder is not available.             │
 └─────────────────────────────────────────────────┘
                                            [ Done ]
```

- The list is a SwiftUI `List`, about 180 pt high, present only when it has
  rows, holding **all** of them (not the first ten). Two sections when both
  apply: **Not backed up** and **Not copied to the destination**. It lists
  covered files that failed or were not reached; left-out files and library
  files elsewhere are counted, not listed. Each row: the path relative to the
  source (middle-truncated, full path as tooltip) and the reason beneath in
  secondary text. A `List` in a sheet is not under the toolbar, so the scroll
  view rule does not apply.
- **Done** is the only button, the default, and Esc also closes. Nothing here
  is being confirmed, so there is no Cancel.

### 9.2 Headline and symbol

First match wins. The three symbols differ in shape, so color is never the
only signal.

| State | Symbol | Headline |
|---|---|---|
| Any covered file has no backup (failed, or not reached) | `exclamationmark.triangle` | %lld files are not backed up |
| All backed up, but a destination copy failed | `exclamationmark.triangle` | %lld files were not copied to the destination |
| The run covers no file (§16.9) | `exclamationmark.triangle` | No files were backed up |
| All backed up, but there are library files elsewhere, parts of the source can't be read, the source holds photos or videos the import doesn't list (R18), or the backup is on the source's disk | `exclamationmark.triangle` | All %lld files in this import are backed up |
| All backed up, some files left out | `info.circle` | All %lld files in this import are backed up |
| Every photo and video the import can read there is backed up, and the look of §16.8 found nothing else | `checkmark.circle` | All %lld files in this import are backed up |

A triangle is not used for files the person chose to leave out: that is normal
after a shoot, and a warning every time stops being read (HIG Alerts: use the
caution symbol sparingly). Library files elsewhere and files the import doesn't
list get one, because the person did not choose that.

The wording is "in this import" and "left out", never "picked" or "checked"
for the person's choice: Pick is already a culling flag in this app.

Cause line, when one applies: **You stopped the import.** / **The backup
folder became unavailable.** / **The backup disk is full.** / **The import
ended early: %@**

### 9.3 Verdict lines about the card, in this order

`%@` is the source's name. A line appears only when it applies. All the lines,
the card sentence included, are one block in the same text style (body, primary
label color), one paragraph each. None is a footnote, a caption or secondary
text, and none has a symbol of its own: the sheet's one symbol is the
headline's.

1. A covered file lacks a backup or destination copy: **Don’t erase the
   originals in “%@” yet. To finish, import from it again.**
2. Templates line, directly under line 1. It needs the folder or the file name
   template to use `{seq}`, `{counter}`, `{import:…}` or `{job}`, so with the
   default templates it never shows. A held counter needs no line of its own.
   Each app has its own condition and string:
   - Importer (R16), when line 1 shows: **Your templates can name files
     differently next time, which makes second copies. To avoid that, import
     the same photos with the same job code, on the same day.**
   - Library app (R17, §16.1), only when at least one file has a checked backup
     copy and no destination copy: **Your templates can name files differently
     next time, so the backup folder may get a second copy of some files.**
3. Backup on the source's disk: **The backup folder is on the same disk as
   “%@”. Erasing that disk erases the backup too.**
4. Library files elsewhere (R15): **%lld files on “%@” are in the library
   outside the destination folder, so they are not backed up. To back them up,
   choose a destination folder that contains them and import again.**
5. Files left out: **%lld files on “%@” were left out of this import and are
   not backed up.** Count photo and video files, including new videos hidden
   by Show Videos; when there are hidden ones add **%lld of them are videos
   that Show Videos is hiding.**
6. Parts unreadable: **Some of “%@” can’t be read. Nothing there is backed
   up.**

   6a. The source holds photos or videos the import doesn't list (R18, §16.8):
   **“%@” also holds photos or videos that the import doesn’t list. They are
   not backed up.** No number.
7. None of 1 and 3 to 6a, and the run covers a file. Card: **Every photo and
   video the import can read in the DCIM folder of “%@” is backed up.** Folder:
   **Every photo and video the import can read in “%@” is backed up.**
8. Backup on the destination's disk: **The backup folder is on the same disk
   as the destination folder. If that disk fails, both copies are lost.**

Line 7 is the only sentence that says everything the import can read is backed
up, and no sentence speaks for the whole card (§16.8). It is never shown with
line 1 or any of lines 3 to 6a.

Card sources only, always, last in the block (under line 8 when that shows):
**Files outside the DCIM folder, where some cameras record video, and files in
formats the import can’t read are not copied.** It shows with line 6a too.

A **card**, here and in §16.8, is what the import window already treats as one:
a source with a `DCIM` folder, whether a mounted disk or a chosen folder. Every
other source is a folder, and gets the folder form of line 7 and no card
sentence.

### 9.4 Counts, originals and ejecting

Lines with a zero count are omitted.

- **%lld files were copied to the backup folder.**
- **%lld files were already in the backup folder.**
- **%lld originals were deleted from “%@”.**
- **No originals were deleted.** (deletion was on and nothing was deleted,
  including **Keep Them**)
- **%lld originals were kept.** (some deleted, some not)
- The existing sentences for files that could not be deleted, changed since
  copying, or already in the destination folder.
- When the source was ejected: **“%@” was ejected.** If verdict line 1 shows,
  instead: **“%@” was ejected. Connect it again to finish the backup.**
- When it could not be: the existing **%@ could not be ejected. It may still be
  in use.**

### 9.5 Reasons in the list

Plain sentences, not raw error descriptions.

| Cause | Reason |
|---|---|
| Backup folder gone or unreachable | The backup folder is not available. |
| No space | There is no room left on the disk. |
| Hash mismatch | The copy does not match the original. |
| Name taken by other content (§5) | A different file with this name is already in the backup folder. Move or rename it, or choose another backup folder. (§16.2) |
| Source unreadable | The original can’t be read. |
| Not reached after Stop or cut-off | The import ended before this file. |
| Anything else | The copy failed: %@ (the system's text) |

A file whose destination copy failed is still tried in the backup folder (R2:
every chosen file is copied there). If it arrives, it appears only under **Not
copied to the destination**.

## 10. After the sheet

- **Subtitle** (until the selection or source changes): today's text
  (**Imported %lld files**; for a run that only backed up, **Backed up %lld
  files**) plus at most one of:
  - **· Backup complete**, only when verdict line 7 applies;
  - **· %lld not backed up**, when covered files lack a backup;
  - **· %lld others not backed up**, when only left-out files or library files
    elsewhere lack one (singular: **· 1 other not backed up**, §16.6).
  - A run that covers no file reads **No files were backed up** alone (§16.12).

  Files the import doesn't list (§9.3 line 6a) have no number and add no
  suffix of their own. When line 6a shows, the subtitle is:

  | Also true | Subtitle, for a run that imported 412 files |
  |---|---|
  | nothing else is missing | Imported 412 files |
  | covered files lack a backup | Imported 412 files · 3 not backed up |
  | only left-out files or library files elsewhere | Imported 412 files · 3 others not backed up |

  It never reads **Backup complete**. The count of "others" leaves the unlisted
  files out. A run that only backed up starts **Backed up %lld files** in the
  same way. A bare line makes no claim about the backup; the summary does.
- **File ▸ Show Import Summary** reopens the sheet. Enabled when the last
  import of this window's session had a backup and no import is running;
  otherwise disabled. No shortcut. A new import or a quit discards the
  summary. In the importer this is the only way back to the list.
- **Activity** (library app), title **Import from “%@”** as today. The message
  is one line each, when it applies, in this order: **Imported %lld files.**
  (not for a run that only backed up); **%lld files are backed up.** or **%lld
  files are not backed up.** (or **No files were backed up.**, §16.9); verdict
  lines 4, 5, 6 and 6a, word for word; the originals lines; then up to 10
  failures as **name: reason** and the existing **And %lld more.** Lines 1 to
  3, 7, 8 and the card sentence are the sheet's only. It is a warning row when
  anything covered is not backed up or not copied, a library file is
  elsewhere, nothing was covered, or line 6 or 6a applies (§16.16). VoiceOver
  hears the headline and the first verdict line.
- With only line 6a to report, a library app's row reads, as a warning:
  **Imported 412 files.** / **412 files are backed up.** / **“CARD” also holds
  photos or videos that the import doesn’t list. They are not backed up.** /
  then any originals lines. The count speaks for the files of this import, and
  the line after it says what it leaves out. The row never carries line 7 or
  **Backup complete**.

## 11. Menu bar and keyboard

| Command | Where | Shortcut |
|---|---|---|
| Import Selected Photos / Back Up Photos | File | Return, as today |
| Stop Import | File | ⌘., as today |
| Show Import Summary (new) | File, after Stop Import, both apps | none |

The checkbox and folder are options, like Destination, Delete originals and
Eject, and get no menu items. All of the section, the alerts and the sheet
work with full keyboard access; the sheet takes focus on the list when it has
one, else on Done.

## 12. Accessibility

- Checkbox: its label. Folder row: label **Backup folder**, value the path or
  None. Its button: **Choose backup folder**, so it is told apart from the
  destination's and the source's **Choose Folder…**.
- Status line: read as text with **Warning** before it; announce it when it
  appears after the person chooses a folder.
- Sheet: the headline is a header; its symbol is hidden from VoiceOver and the
  headline carries the meaning. Each list row reads file name, then reason.
- Announce the headline when the sheet appears.
- No motion or color carries meaning on its own.

## 13. Rules that keep the summary truthful

Not UI, but each sentence above depends on them.

1. One physical file never counts as two copies: not through a symbolic or
   hard link, nor one folder reached through two mounts.
2. The app never re-creates the chosen backup folder during a run. If it is
   gone, or another volume is in its place, the rest are not backed up.
   Creating it again could write to the startup disk while the sheet says the
   files are on the external one.
3. A file found already in the backup folder counts only after an uncached
   read matches the source.
4. Importer (R16): a run with covered files not backed up does not advance
   `{counter}`, also when it reaches its end (see also §16.11). In the library
   app, the one case where a name may not repeat is R10's exception, and §9.3
   line 2 says so.
5. A scan counts the new videos it hides and finds the library files among
   hidden videos (§5).
6. A file found during the run to have entered the library since the scan is
   treated as a library file (§5), not dropped as a duplicate.
7. Library files take no `{seq}` or `{counter}` number.
8. The look of §16.8 has ended before anything says the backup is complete. No
   line 7, checkmark or **Backup complete** rests on a look that is still
   running or did not finish.

## 14. Strings

All go in `Localizable.xcstrings` by hand. None names the product, so none
needs the `%@` product argument. Every string with a `%lld` that counts
something needs singular and plural variations. The singular of the "All %lld
files…" headline is **The file in this import is backed up**. Curly quotes and
apostrophes as written. The list below includes the strings ruled in §16.

### 14.1 New

Inspector, panel, grid state:

- `Backup`
- `Also copy to a backup folder`
- `Choose a folder for a second copy of the imported files.`
- `Each copy is checked and uses the same subfolders and file names. Sidecar files stay in the destination folder, and the backup folder isn’t added to the library.`
- `Each copy is checked and uses the same subfolders and file names. Sidecar files stay in the destination folder.`
- `%lld photos already in the library are backed up too.`
- `%lld photos already in the library are stored outside the destination folder and aren’t backed up.`
- `Back them up to copy any that are missing from the backup folder.`
- `They are stored outside the destination folder, so they aren’t backed up. To back them up, choose a destination folder that contains them.`
- `Originals are deleted only after both copies are checked, and you’re asked first.`
- `Backup folder`
- `Choose backup folder`
- `Warning`

Alerts:

- `Choose a Backup Folder`
- `Can’t Back Up to “%@”`
- `No backup folder is chosen.`
- `The folder can’t be found. Connect its disk, or choose another folder.`
- `Files can’t be written to this folder. Check its permissions, or choose another folder.`
- `This is the folder you are importing from.`
- `This folder is inside “%@”, which you are importing from.`
- `“%@”, which you are importing from, is inside this folder.`
- `This is the destination folder.`
- `This folder is inside the destination folder.`
- `The destination folder is inside this folder.`
- `This folder holds photos that are in the library.`
- `The backup folder is on the same disk as “%@”`
- `Erasing that disk erases the backup too.`
- `The backup folder is on the same disk as the destination folder`
- `If that disk fails, both copies are lost.`
- `Import Anyway`
- `Back Up Anyway`

Button, menu, progress:

- `Back Up %lld Photos`
- `Back Up Photos`
- `Show Import Summary`
- `File %lld of %lld · %lld not backed up`
- `Stopping after this photo…`
- `Looking for other photos and videos…` (§16.17)
- `Copying to the destination and backup folders`

Deletion question:

- `Each one was copied to the destination and backup folders and checked.`
- `%lld files don’t have both copies and are not deleted.`
- `Photos that were already in the library are not deleted.`

Summary headlines and cause lines:

- `%lld files are not backed up`
- `%lld files were not copied to the destination`
- `All %lld files in this import are backed up`
- `You stopped the import.`
- `The backup folder became unavailable.`
- `The backup disk is full.`
- `The import ended early: %@`
- `No files were backed up` (headline and subtitle)

Summary lines:

- `Don’t erase the originals in “%@” yet. To finish, import from it again.`
- `Your templates can name files differently next time, which makes second copies. To avoid that, import the same photos with the same job code, on the same day.` (importer)
- `Your templates can name files differently next time, so the backup folder may get a second copy of some files.` (library app, R17)
- `The backup folder is on the same disk as “%@”. Erasing that disk erases the backup too.`
- `%lld files on “%@” are in the library outside the destination folder, so they are not backed up. To back them up, choose a destination folder that contains them and import again.`
- `%lld files on “%@” were left out of this import and are not backed up.`
- `%lld of them are videos that Show Videos is hiding.`
- `Some of “%@” can’t be read. Nothing there is backed up.`
- `“%@” also holds photos or videos that the import doesn’t list. They are not backed up.` (R18)
- `Every photo and video the import can read in the DCIM folder of “%@” is backed up.`
- `Every photo and video the import can read in “%@” is backed up.`
- `The backup folder is on the same disk as the destination folder. If that disk fails, both copies are lost.`
- `Files outside the DCIM folder, where some cameras record video, and files in formats the import can’t read are not copied.`
- `%lld files were copied to the backup folder.`
- `%lld files were already in the backup folder.`
- `%lld originals were deleted from “%@”.`
- `No originals were deleted.`
- `%lld originals were kept.`
- `“%@” was ejected.`
- `“%@” was ejected. Connect it again to finish the backup.`

List:

- `Not backed up`
- `Not copied to the destination`
- `The backup folder is not available.`
- `There is no room left on the disk.`
- `The copy does not match the original.`
- `A different file with this name is already in the backup folder. Move or rename it, or choose another backup folder.`
- `The original can’t be read.`
- `The import ended before this file.`
- `The copy failed: %@`

Subtitle and Activity (`%@` in the first three is the existing subtitle text):

- `%@ · Backup complete`
- `%@ · %lld not backed up`
- `%@ · %lld others not backed up`, and its singular `%@ · %lld other not backed up`
- `Backed up %lld files`
- `%lld files are backed up.`
- `%lld files are not backed up.`
- `No files were backed up.`

### 14.2 Existing, reused

`Choose Folder`, `Choose Folder…`, `None`, `Cancel`, `Done`, `Delete`, `Keep
Them`, `Delete %lld files from %@?`, `Import %lld Photos`, `Imported %lld
files`, `Imported %lld files.`, `All %lld Photos Are Already in the Library`,
`Show Them`, `Import from “%@”`, `And %lld more.`, `%@ could not be ejected. It
may still be in use.`, and the deletion sentences for duplicates, files already
in the destination folder, files that could not be deleted and files that
changed.

## 15. User guide topics to change (not edited here)

In `docs/USER_GUIDE.md`, chapter Importing:

- **About the importer** (importer book): it can make a second, checked copy;
  when running a card again can make second copies (R16).
- **Importing from a card or folder**: what Stop finishes with a backup,
  running a card again, the summary, File ▸ Show Import Summary. The sentence
  that photos already in the library are not imported again needs the backup
  case.
- **Import options**: the Backup choice, refusals, the same-disk warning, no
  sidecars there, deleting originals needs both copies.
- A new `###` topic for backing up during an import is worth having in both
  books, linked from the three above. Library photos stored outside the
  destination folder belong in it (library book).
- The keyboard shortcuts table needs no change. The terms to use are
  **backup folder**, **destination folder**, **left out**.

In the topic **Backing up during an import**:

- R17, library book only (`<!-- book: library-only -->`), in the block about
  running the same card again. The importer's own sentences stay as they are:
  "There is one exception. If a new photo reaches the backup folder but its
  copy in the destination folder fails, and your subfolders or file names use a
  sequence number, a counter, the import date or a job code, the next import
  can name it differently. The backup folder then gets a second copy of it. The
  summary warns you when this can happen."
- R18, both books, in the paragraph on the summary, after "…and the import does
  not copy it." and before the advice on erasing: "If the import sees photos or
  videos that it doesn't list, on the card or in the folder, the summary says
  so. They are not backed up: copy them yourself. It knows these files by their
  names and only for certain formats, so no warning doesn't mean that there is
  nothing else."
- DQ8 (§16.15), both books, directly after the sentences above: "The import
  never looks inside a Photos library, so what is in one is neither copied nor
  warned about."

## 16. Rulings

All ruled 2026-12-28. The PRD's Revisions list records the requirement changes.

| Item | Question | Ruling | Sections |
|---|---|---|---|
| RI-1 | Library photos have no check box; are they backed up, and can such a run start? | With backup on, photos on the card already in the library are backed up automatically, even on a first run of a card holding an earlier shoot. A run can start with nothing new and then makes no project. | §5, §6 |
| RI-2 | Where does the backup go when the library copy is not under the destination? | A library photo's backup mirrors its library copy's path only when that copy is under the current destination folder. One stored elsewhere is not backed up; the summary counts it with the reason and never says the whole card is backed up. No fallback to the templates. Button and caption counts include only photos under the destination. | §2.4, §5, §6, §9 |
| RI-3 | May the backup folder hold library photos? | No. The library app refuses it, with its reason. | §3 |
| R16 | Second runs in the standalone importer | Second copies are possible when file names change. A run that leaves files not backed up does not advance `{counter}`. | §9.3, §13 |
| RQ1 | In the library app, a new photo whose backup copy arrived but whose destination copy failed may be named differently next time. | Accepted, with no workaround. The library app's summary says so (R10, R17, AC13). | §9.3, §16.1 |
| RQ2 | The import may not list photos and videos the source holds. | It looks through the rest of the source by file name and warns (R7, R18, AC14, AC15). The PRD's goal no longer says the summary tells whether the card can be erased. | §9.3, §16.8 |
| Owner 1 | Summary after a fully successful backup import? | Yes. | §9 |
| Owner 2 | Same-disk warning every time? | Yes, with no way to silence it. | §4 |
| Owner 3 | Eject when some files were not backed up? | Yes, and the summary says so. | §8.3, §9.4 |

### Design review rulings (2026-12-28)

Answers to the engineer's design questions in `status.md`. Where one differs
from a section above, the ruling wins.

#### 16.1 DQ1: the templates line in the library app (§9.3 line 2)

Ruled 2026-12-28 (RQ1, owner): the second copy is accepted, with no
workaround, and the summary says so. PRD R10, R17, AC13.

- The library app shows a line too, in the importer's place (after line 1), and
  only when it is true: a template token of §9.3 line 2 is in use **and** at
  least one file has a checked backup copy and no destination copy (it is in
  **Not copied to the destination** and not in **Not backed up**). Every other
  file is either in the library, so it repeats its path exactly, or is not yet
  in the backup folder. A file that was already in the backup folder and whose
  destination copy failed counts.
- It takes its own string, without the importer's advice: **Your templates can
  name files differently next time, so the backup folder may get a second copy
  of some files.** The library app's counter moves on even after a failure, and
  `{seq}` counts only what is still new, so "the same job code, on the same
  day" would not be enough there.
- The line is the sheet's only: not in Activity, not in the subtitle. It
  changes no symbol and no headline, which a failed destination copy already
  sets.
- The importer keeps its line and condition unchanged. The library book of the
  guide carries the same caveat (§15).

#### 16.2 DQ2: identical at the destination, different in the backup (§5)

Accepted as built: keep the name, report the file as not backed up. A `-1` name
would make a second copy at the destination, or give the two copies different
paths (R3). Importing again can't finish such a file, so its reason must say
what can. The reason in §9.5 and §14.1 becomes: **A different file with this
name is already in the backup folder. Move or rename it, or choose another
backup folder.**

#### 16.3 DQ3: a file that reached neither folder (§9.1)

Accepted: it is listed in both sections, each with its own reason. Each section
answers its own question, and the headline still counts it once. Activity
names it once.

#### 16.4 DQ4: a backup path that leads to the original (§9.5)

Accepted: "Anything else" covers it (**The copy failed: %@**). It takes a link
someone made inside the backup folder, the original is kept either way, and a
string of its own is not worth another failure case.

#### 16.5 DQ5: ⌘Q with the summary open (§10)

Leave it. It is the system's default for a window-modal sheet and what the
app's other sheets do. This sheet holds the verdict that decides whether a card
is erased, so closing it on purpose (Return or Esc), then quitting, is right.

#### 16.6 DQ6: the singular of "others not backed up" (§14)

Accepted: two keys. The count is the second argument of the string, and English
reads the same either way. Revisit only if a language with more plural forms is
added.

#### 16.7 The same-disk question as an `NSAlert` (§4)

Confirmed. It is the system alert, window-modal, with the titles, messages and
buttons of §4, no default button and Esc for Cancel. AppKit is justified here:
SwiftUI's alert gave its first button the Return key, which §4 forbids.

#### 16.8 CQ1: what the summary may say about a card (§9.2, §9.3)

The import reads a card only below `DCIM`, and only the formats the app reads.
**No sentence speaks for the whole card.** PRD R7.

| §9.3 and §14.1 had | Now |
|---|---|
| `Every photo and video on “%@” is backed up.` | Removed. Line 7, card: **Every photo and video the import can read in the DCIM folder of “%@” is backed up.** Folder: **Every photo and video the import can read in “%@” is backed up.** |
| Footnote `Files the import doesn’t list, such as camera settings, are not copied.` | Removed. Card only, directly under the verdict lines in the same text style, not as a gray footnote: **Files outside the DCIM folder, where some cameras record video, and files in formats the import can’t read are not copied.** |

- These two sentences alone change no condition of line 7, no symbol, headline,
  `%@ · Backup complete` or Activity line: each already speaks of this import.
  The look below does.
- Guide (§15): replace "Erase a card only when … are not copied." with: "The
  summary speaks only for what the import can read: from a card, the photos and
  videos in its `DCIM` folder, in formats the app reads. Some cameras record
  video in other folders, and the import does not copy it. Erase a card only
  when the summary says that every photo and video the import can read is
  backed up, and you know the card holds nothing else you want."

**The look through the rest of the source.** Ruled 2026-12-28 (RQ2, owner).
PRD R18, AC14, AC15. A fixed sentence is easy to read past, so the summary also
says when there is something there.

With a backup folder chosen, in both apps, the import looks through the whole
source by file name, opening no file, for photos and videos it does not list.
The source is what was chosen: the whole card, not only its `DCIM` folder; or
the chosen folder and what is in it, never anything above it.

| Source | What counts as found |
|---|---|
| Card | a listed format anywhere outside the `DCIM` folder the scan read; an other format anywhere, `DCIM` included |
| Folder | an other format anywhere in it. Its listed formats are the scan's business |

- **Listed formats** (the app's own, `SupportedFormats.allExtensions`, so the
  two can't drift): `cr3`, `cr2`, `nef`, `arw`, `dng`, `raf`, `orf`, `rw2`,
  `jpg`, `jpeg`, `heic`, `heif`, `tif`, `tiff`, `png`, `mov`, `mp4`, `m4v`.
- **Other formats**, used by this look only: `pef`, `srw`, `x3f`, `3fr`, `fff`,
  `iiq`, `rwl`, `nrw`, `srf`, `sr2`, `kdc`, `dcr`, `mrw`, `erf`, `mef`, `mos`,
  `gpr`, `insp`, `hif`, `mts`, `m2ts`, `avi`, `mxf`, `braw`, `crm`, `r3d`,
  `insv`. `hif` (the HEIF stills of some cameras, which the app doesn't read)
  was added by the main session on 2026-12-28; the owner may overrule it.
- A file counts by its extension alone, in any letter case, whatever its size
  or folder. No folder is left out by its name. Only a regular file counts; a
  symbolic link is neither counted nor followed.
- **Support files** are every file in neither list, camera settings, clip
  indexes, `thm` thumbnails and `lrv` proxies among them. They never count. A
  camera's `jpg` thumbnail outside `DCIM` has a listed format, so it does; the
  line gives no number for that reason.
- **Hidden files** don't count: a name that starts with a dot, or a file the
  disk marks hidden, and everything inside a hidden folder. This is the scan's
  own rule, and it covers `._` files and the trash of a card.
- **Packages are looked into**, unlike in the scan: a folder that macOS shows
  as one file can hold a camera's videos, and AC14 must hold for them.
- **A Photos library is the one folder the look does not open** (`.photoslibrary`,
  and the older `.photolibrary` and `.migratedphotolibrary`): the app never
  reads a Photos library. Nothing is said about one, neither line 6 nor line 6a,
  and no triangle (§16.15).
- **Show Videos** changes nothing here. A video under `DCIM` that it hides is
  counted as left out (§9.3 line 5), not by this look; an unlisted one counts
  whether Show Videos is on or off.
- The look sees the source as scanned, before the import writes anything, and
  a rescan or another source starts it again. It runs off the main thread and
  does not hold back the grid. The summary waits for it (§13 rule 8), within
  the limit of §16.17. Its
  answer is there for every import with a backup, also when the box was
  checked only after the scan.
- A folder that is not hidden and can't be listed, or a look that can't finish,
  is a part of the source that can't be read: §9.3 line 6, with its triangle,
  and no line 7. It raises no alert of its own at the scan.
- It copies and deletes nothing. What it finds gets no row in the list, no
  count and no part in the deletion question. Nothing is said before the run.

What it says:

- A verdict line after line 6: **“%@” also holds photos or videos that the
  import doesn’t list. They are not backed up.** No number: camera thumbnails
  and proxy videos would inflate it.
- It counts like lines 3 to 6: the triangle, no line 7, no **Backup complete**,
  and it appears in the Activity message, which is then a warning (§10). The
  headline stays what §9.2 gives: it speaks of the files in this import.
- It adds to the sentences above and replaces none. A list of formats is never
  complete, so the whole-card sentence does not come back. No warning does not
  mean that the source holds nothing else.

#### 16.9 A run that covers no file (§9, code review C2)

It never says anything is backed up: triangle, headline **No files were backed
up**, no line 1 or 7, no **Backup complete**. The other verdict lines apply as
usual. Activity says **No files were backed up.** and is a warning.

#### 16.10 An Import belongs to what was on screen (§3, §4, code review C3)

- While the backup folder is being checked, and while a refusal or the
  same-disk question is up, the source stays as during an import: the Source
  pop-up, Rescan, Show Videos and selection changes are disabled, and a card
  that mounts is listed but not selected.
- If the source or its files change anyway (the card is pulled), that Import is
  dropped: nothing is copied, and answering the question does nothing. The
  window already shows the change, so there is no further alert.
- **Import Anyway** never carries over to another source or another press.

#### 16.11 The importer's counter and copies not made (§13 rule 4, code review C5)

Rule 4 also holds the counter when a covered file has no destination copy, not
only when one lacks a backup. The sheet says "import from it again", and §9.3
line 2 gives advice that only works if the counter has not moved.

C4 needs no new rule: §13 rule 1 covers library files too, and the reason shown
is §16.4's.

#### 16.12 DQ7: the subtitle of a run that covered no file (§10, §16.9)

The subtitle reads **No files were backed up**, and nothing else. It takes the
place of **Imported %lld files** or **Backed up %lld files**, and gets no
suffix: with nothing backed up, "%lld others not backed up" has no "others" to
speak of, and the summary (**File ▸ Show Import Summary**) gives the counts.
"Backed up 0 files" reads as something that was done. No import count is lost,
since a run that covers no file has imported none. It is the headline's string,
without a period and without a new key.

#### 16.13 CQ2: the importer's line when an eject brings up another source (§10, code review C8)

An import **without** a backup folder ejects its source, and the app itself then
selects another one (a second card, or any ejectable disk). The subtitle names
what was ejected:

**Imported 412 files. “NIKON Z 6” was ejected.**

- It is the import's own sentences (**Imported %lld files.**, with **%lld
  duplicates were not copied.** when there are any), a space, then **“%@” was
  ejected.** All exist in the catalog; no new string.
- It replaces the line only in this case, and only where there would be a line
  at all (no failures). With no other source, **Imported %lld files** stays as
  today.
- Set it after the eject and the refresh of the sources: the unmount
  notification can move the source before the import resumes, so a line set
  earlier is cleared.
- It goes when the selection or the source next changes. A card that is inserted
  or chosen still clears it.
- Both apps, since the model is shared.
- A backup import's line is still cleared, with or without a suffix. Its message
  is the summary sheet, which says the source was ejected, and **File ▸ Show
  Import Summary**.

Why: the line was the importer's only message, so it can't just go. The bare
"Imported 412 files" over another card's photos reads as if that card had been
imported. A card's name alone doesn't tell two cards of one camera apart, but
"was ejected" does: the card on screen is not ejected.

#### 16.14 Changing where the copies go drops a pending Import (§16.10, code review C7)

While the backup folder is being checked, turning the backup off, or choosing
another backup folder or destination folder, drops that Import and releases the
hold at once. Nothing is copied and there is no alert; what the check still
returns is ignored. The person presses Import again, as after **Choose
Folder…** in an alert (§3: choosing a folder does not start the import).

The check can wait as long as a sleeping disk or a network share does, and
these are the controls that answer it, so they must not wait for it. This takes
the place of checking again and going on with a folder that changed under the
press. Setting the same folder again drops nothing.

#### 16.15 DQ8: a Photos library inside the source (§16.8)

Ruled 2026-12-28: as built. The look does not open a Photos library and says
nothing about it.

- The app never reads in one, so its contents are not part of what the import
  can read, and every sentence stays true: line 7 says **the import can read**,
  and a card's last sentence says that files outside `DCIM` are not copied.
- Line 6 (**Some of “%@” can’t be read**) is the wording for a failure. It would
  put a triangle, with nothing to do about it, on every import from a folder
  that holds a library, Pictures among them, and a warning every time stops
  being read (§9.2).
- In a chosen folder this matches every other package: the app's own formats in
  it are the scan's business, and the scan passes over packages.
- The cost: a disk that holds a Photos library can end with a checkmark, and
  nothing of the library is copied. The guide says so (§15).
- Not taken: counting the library by its name, without opening it, so that line
  6a shows. It needs no read, but it goes beyond R18 for a chosen folder and
  would warn of an empty library. The owner can ask for it.

#### 16.16 Parts that can't be read make the Activity row a warning (§10)

§10's list of warning cases left out line 6. The sheet has a triangle for it,
and the look raises no alert of its own at the scan (§16.8), so the row is a
warning too.

#### 16.17 DQ9: how long the end of an import waits for the look (§13 rule 8, §16.8)

Ruled 2026-12-28. The HIG gives no number; the 60 s is a judgment.

- **60 s, counted from the end of the copying**, one constant. The look has had
  the scan and the whole copy before that, and the longest one measured took
  30 s in all. Running out is safe: it can only warn.
- A look with no answer by then is one that can't finish (§16.8): line 6, the
  triangle, no line 7 and no **Backup complete**. What it had found so far is
  not used.
- **The window says why it waits.** From the end of the copying, while the look
  has no answer, the status text in the toolbar and in the Activity row reads
  **Looking for other photos and videos…**, in place of the file count. The bar
  stays full. Nothing is shown when the look has already answered, and Stop's
  own line (§7.2) comes first. A full bar under **File 412 of 412** reads as
  done or stuck, and invites pulling the card (HIG Progress indicators: if a
  process stalls, help people understand it).
- **Without a Stop, the deletion question still comes up** for the files with
  both copies checked, and ejecting follows as usual. The look has no part in
  either (§16.8): it is about files the import never lists, which are never
  deleted, and the summary that follows says that they may be there.
- **Stop ends the wait at once.** It asks, deletes and ejects nothing (§8.2),
  also when every file was already copied, during the last photo or the wait.
  The summary says **You stopped the import.**

## 17. Requirement map

| Requirement | Sections | Acceptance criteria |
|---|---|---|
| R1 | §2 | AC1 |
| R2 | §5, §13 | AC1, AC4 |
| R3 | §5 | AC1, AC12 |
| R4 | §3 | AC2 |
| R5 | §4 | AC3 |
| R6 | §8 | AC4 |
| R7 | §9, §10 | AC5, AC12, AC15 |
| R8 | §7.1, §8, §9.5 | AC4 |
| R9 | §7.2, §7.3 | AC6 |
| R10 | §5, §6 | AC7, AC11, AC13 |
| R11 | §2.4, §3 | AC8 |
| R12 | §2.1 | AC9 |
| R13 | §7 | AC6 |
| R14 | §2.4, §13 | AC10 |
| R15 | §2.4, §5, §6, §9.3 | AC12 |
| R16 | §6, §9.3, §13 | AC7 |
| R17 | §9.3, §16.1 | AC13 |
| R18 | §9.2, §9.3, §10, §13, §16.8 | AC14, AC15 |

For scripted checks, the `import …` debug commands will need to set the backup
folder (and turn it off), and to print the primary button's title, the captions,
and the summary's headline, lines and rows.
