Issue: #401

# Smaller integrity items: design review

**Verdict: pass with changes.** The server alert, the export warning and the
"too large" reason are sound. The unreadable-folders alert must be split into a
title and a message before this ships.

Reviewed by reading only. The app was not launched or built, and there was no
shell, so the changes were found from `status.md` and the sources, not from
`git diff origin/develop..HEAD`.

## Against the Bug section (user-facing parts)

| Part | Requirement | Result |
|---|---|---|
| 1 | An unreadable sidecar is left alone and the write reported | Pass (existing plural string); D7 optional |
| 4 | The run stops, and one alert says why, what was kept and what to do | Pass with D3, D4 |
| 5 | A preset change that fails to save warns and shows what is saved | Pass; needs manual check (M4) |
| 6 | Unreadable folders are named before the import | Fail on presentation: D1, D2, D5 |
| 7 | A refused preset file or export gives a reason | Pass; D6 (guide) |

## Findings

### D1 (Must): the whole unreadable-folders report is the alert's title

`CardImportModel.reportUnreadable` joins the sentence, up to 10 paths and "And N
more." into `alertText`, and `ImportWindow` shows that with
`.alert(model.alertText ?? "")`, which is the title. There is no message. On the
Mac this is up to 12 lines of bold headline, long paths wrapping inside it.

The HIG (Alerts) asks for a short title that states the situation, with the
detail in the message. The other alerts that reach `alertText` are one sentence;
the server alert beside it already splits title and message.

**Fix.** Present this one as title and message, with a single **OK** button
(as `serverAlert` does; rename or generalize `ServerAlert` as you see fit).

- Title: `Some of “‹source›” can't be read`
- Message: `Anything listed below is left out of the import. Don't erase the originals until you have checked it.`
  then a blank line, the paths one per line, and `And ‹N› more.`

The weight is right: an alert, not only an Activity row, because the person may
erase a card on the belief that everything was copied. **OK** alone is right:
nothing is running, nothing needs cancelling, and the person can still import
what was read. Once per source is right.

### D2 (Should): "so photos in it are left out"

"It" reads as the whole source, as if nothing in it will be imported. D1's
message fixes the alert, and it also says what not to do, which the alert does
not say today. For the Activity row, which stays one string:

`Some of “‹source›” can't be read. Left out of the import:`

followed by the paths and `And ‹N› more.` as now. Both forms read correctly with
one path or many.

### D3 (Should): "leave it out" does not say how

The title is good for 408, 429 and 500 alike: all three were answered with an
error, repeatedly, and the code in parentheses matches the Activity failure
lines (`… could not provide the original (500).`). The message says what
happened and what was kept.

The last sentence is the weak one, and it matters most for a photo the server
always answers with 500. The app has no "leave out" command. After the stop the
server is read again with nothing selected (`keepingSelection: false`), so the
person selects again and has to clear that one check box. Use the window's own
words ("selected", **Deselect All**):

`‹N› photos were imported before the import stopped. The server could not send ‹photo› after several tries. Photos already imported are marked, so importing again later takes only the rest. If the same photo fails again, deselect it and import the others.`

Plurals are declared for both forms. "0 photos were imported" reads as the
neighboring server alerts do, and is left.

### D4 (Should): user guide, server back-off

"after 2, 10 and 30 seconds, or as long as the server asks up to a minute each
time" reads as if the server could shorten the wait; it can only lengthen it.
The paragraph also does not say how to get past a photo that always fails.
Replace the two sentences from "A server that answers a download…" to "…asks for
none of the rest." with:

> A server that
> answers a download with an error that may pass (too many requests, 429; a
> timeout, 408; an internal error, 500) is asked for that photo three more
> times, after 2, 10 and 30 seconds (longer, up to a minute, if the server asks
> for it). If it still fails, the import stops there too, names the photo and
> asks for none of the rest. If the same photo stops the import again, deselect
> it and import the others.

It is inside the library-only block, as it should be.

### D5 (Should): user guide, unreadable folders

The text says "card" and "folder" only, but a chosen folder is scanned the same
way and single files are named too. "Until you have looked at that folder" does
not say what to do. Replace with:

> If a folder or file in the source can't be read, an alert names it before you
> import. The photos there are not in the grid and are not copied, so don't
> erase the originals until you have copied them. If you can give yourself
> access to the folder in the Finder, rescan (⌘R) to include them.

It is outside any book marker, so both books carry it, and it reads correctly in
each.

### D6 (Nit): user guide, preset file limits

"set to the nearest one they do" does not parse, "unpacks to more" is unclear,
and the two sentences are run into the paragraph about Finder. Replace the last
three lines of **Managing presets** with a paragraph of their own:

> A preset file can hold up to 1 GB uncompressed, most of it look-up tables. A
> larger export is refused, so export fewer presets at a time, and a file that
> would be larger when opened is not imported. In an imported file, a value
> outside its slider's range is set to the nearest end of the range.

### D7 (Nit): user guide, XMP sidecars

After "Existing sidecars are edited in place and keep everything other apps put
in them." add, if wanted:

> A sidecar that can't be read is left as it is, and Activity says it could not
> be written.

## Checked and left as written

- Export warning: names the cause (look-up tables) and the action (fewer presets
  at a time), and matches its neighbor "Could not export the presets: …" in
  place and form. N does not appear in it.
- "too large": lowercase and unpunctuated like the other preset file reasons it
  sits with ("not a preset file"). The app never writes such a file, so the only
  person who sees it has a damaged or hand-made one, and there is nothing more
  for them to do than not use it.
- No new string names the product or borrows wording; the server is named by its
  connection's name, in curly quotes, as elsewhere.

## Manual checks

- **M1.** A folder with a locked subfolder (`chmod 000 <folder>/<sub>`), after
  D1: the title is one or two lines, the paths are readable in the message with a
  deep path wrapping cleanly, **OK** answers Return and Esc, and the import can
  still be started.
- **M2.** The same with more than 10 locked subfolders: the alert fits on a
  laptop screen with **OK** visible and ends "And N more."
- **M3.** Busy-server alert, if a server or proxy can be made to answer 429 or
  500: title and message wrap well with a long server name and file name.
- **M4.** Preset manager: rename, move and delete still show at once. A failed
  save cannot be seen behind the sheet until it is closed; check that Activity
  then shows the warning.

## Not filed

- A failed preset save shows #399's text, which speaks of photos and of Undo and
  Redo being cleared. True, but odd for a preset rename; it is the app-wide
  message for the write chain.
- Past 10, unreadable paths are not listed anywhere, as with export failures.
- A source whose only photos are in unreadable folders shows the usual empty
  grid once the alert is dismissed; Activity keeps the reason.
- "too large" appears in the pack import report beside full sentences ("Too large
  to read."), as the other preset file reasons already do.

## Second pass

**Verdict: pass with changes.** D1 to D7 are in as written. The one change worth
making in the app is the alert for two 500s in a row, which does not say that
two photos failed. The rest is user guide wording.

By reading only, as before: the app was not launched or built, and with no shell
there was no `git diff e641ae96..HEAD`. The sources, the catalog, `status.md`
and the guide were read.

### D1 to D7

| # | State |
|---|---|
| D1 | Done. Short title, paths in the message, one **OK** |
| D2 | Done, as written |
| D3 | Done, as written. It reads right for 408 and 429; for 500 see D8 |
| D4 | Done: the first sentence as written. The text added after it is D9 |
| D5 | Done, as written. One claim in it was mine and too wide: D11 |
| D6 | Done, as written, in a paragraph of its own |
| D7 | Done, as written |

### Findings

#### D8 (Should): after two 500s the alert does not say why it stopped

For 429 and 408 the present text is right: one photo was tried, tried again, and
the run stopped. For 500 the run stops only on the second photo in a row, but the
message names that one alone ("could not send ‹photo› after several tries"). A
person cannot tell that another photo failed just before it, or why one bad photo
stopped this run when another run listed one and went on. An alert should say
what happened (HIG, Alerts).

**Fix.** For status 500 only, use this message (title unchanged, plural on N as
now). The status is already at hand in `ServerText.alert`; no new data is needed:

`‹N› photos were imported before the import stopped. The server could not send two photos in a row, even after several tries; the last was ‹photo›. Photos already imported are marked, so importing again later takes only the rest. If the same photo fails again, deselect it and import the others.`

429 and 408 keep the present message. It does not say both are listed in
Activity on purpose: past 10 failures the last ones are only counted.

The advice holds with two broken photos side by side: with the named one
deselected, the other fails alone, the next one downloads, and the import
finishes.

#### D9 (Should): user guide, server import, bare status numbers

"If it still fails with 429 or 408" and "A 500 can be about one photo" read as
quantities to someone who does not know HTTP. The numbers are worth keeping once,
because the alert title and Activity show them; after that, use words. Replace
from "A server that answers a download…" to "…deselect it and import the
others." with:

> A server that answers a download with an error that may pass is asked for that
> photo three more times, after 2, 10 and 30 seconds (longer, up to a minute, if
> the server asks for it). These errors are too many requests (429), a timeout
> (408) and an internal error (500). If the server still says there are too many
> requests, or the request still times out, the import stops there too, names the
> photo and asks for none of the rest. An internal error can be about one photo,
> so that photo is listed as not imported and the import goes on; it stops only
> if the next photo it asks for ends in an internal error too. If the same photo
> stops the import again, deselect it and import the others.

#### D10 (Nit): user guide, adding without copying

Counting an unreadable folder as 1 under "Could not import" is acceptable. The
number of photos in it can't be known, and the path is named in the same Activity
row, so the row's text stays as it is. The guide should say what the 1 is, and
how to get the photos in afterwards. Replace "A subfolder that can't be read is
left out: …names it." with:

> A subfolder that can't be read is left out. Activity names it and counts it as
> one under "Could not import", however many photos it holds. To include them,
> give yourself access to it in the Finder and add the folder again; files
> already in the library are skipped.

#### D11 (Nit): user guide, "a folder or file"

The alert comes from the scan, which finds folders it can't open and files it
can't even look at. A file that is listed but may not be opened is not found
then; it fails during the import. So the D5 text, which was mine, promises too
much for files. Replace with:

> If a folder in the source can't be opened, an alert names it before you import.
> Its photos are not in the grid and are not copied, so don't erase the originals
> until you have copied them. If you can give yourself access to the folder in
> the Finder, rescan (⌘R) to include them.

### Checked and left as written

- A lone 500: the failure line "‹photo›: the server could not provide the
  original (500)." and the title "Imported ‹N› photos. 1 could not be imported."
  say what happened without anything new.
- The alert title `“‹name›” kept answering with an error (‹status›)` is right
  for all three.
- "If the same photo fails again, deselect it…" after 429 is unlikely to matter,
  and is conditional.
- The folder import's Activity text is D2's, with paths from the chosen folder.

### Manual checks still open

M1 to M5 are all open.

- **M1**, **M2**: as above (unreadable-folders alert).
- **M3**: as above; after D8, two 500s in a row if a server or proxy can be made
  to answer them.
- **M4**: as above (preset manager).
- **M5** (engineer's, `status.md`): the folder import's Activity row shows the
  counts, the sentence and each path on lines of their own, none cut off.

## Third pass: the Publish sheet (`0c06eb00`, `ab67aef5`)

**Verdict: pass with changes.** Turning the form off while saved choices load
is right, Cancel and Escape stay live, and no new wording is needed for the
wait. The one change worth making is for a server whose saved settings can't be
read, which the sheet shows as having no folder map (D12).

By reading only: `PublishSheet.swift`, `PublishModel.swift`, `WriteChain.swift`
and `status.md`. No shell, so `git diff 7767fbeb..HEAD` was not run, and the app
was not launched. Checked against the live HIG: Progress indicators, Loading,
Sheets, Feedback.

### The four questions

| # | Question | Ruling |
|---|---|---|
| 1 | "Checking “‹server›”…" while earlier changes are saved | Keep, no new string. See below |
| 1 | Bare spinner with no server chosen | Pass. HIG, Progress indicators, macOS: "Avoid labeling a spinning progress indicator." Cancel is beside it |
| 1 | Brief dim on each server pick | Keep the dim immediate. Check by eye (M6); D14 removes the one needless case |
| 2 | Folder map reads as none until loaded | Fix: D12 |
| 3 | A failed save is said in Activity only | Leave, no in-sheet line |
| 4 | Stop ends a waiting Retry Failed at once | Pass. HIG: let people halt processing |

**"Checking".** The sheet waits for saves in two places. At the opening it waits
before any server is chosen, so a first opening shows the bare spinner; only a
later opening shows the line, under the last opening's server (D13). On a server
pick the wait is for saves made since the opening, which already waited for the
rest: milliseconds, then the real check continues under the same line. A second
string and its timing are not worth that.

**The dim.** Do not delay it. The disabled state is what stops a late load
replacing a choice, and `.disabled` cannot block now and dim later, so a delay
would reopen C14 for its length. A pick of another server replaces the whole
form anyway, so a short dim there is fair feedback.

**Failed saves.** The warning's words are about photos and Undo, which is odd
for a preset, but it is true, it is the window's one message for a failed write
(#399), the preset manager does the same, and it takes a catalog that refuses
writes. What the sheet holds afterwards is what is saved (the preset still
listed, the map back to the saved one), so it does not lie. A line of its own
would need new state and wording for a case a person is unlikely ever to meet.

### Findings

#### D12 (Should): saved settings that can't be read look like none saved

The Folder map row reads "No folders" while the map is not loaded, and after a
failed read it stays so, with **Edit Folder Map…** dimmed and no reason. It can
be joined by "No original can be found yet: … and no folder is mapped.", which
the app does not know. A failed read also fills the form with first-run choices
without saying so, and **Publish** stays on: with **Stack with original**, the
photos of an external library can go up unstacked, which the app can't take
back. Retry Failed already refuses to run without the map. HIG, Feedback: "Show
people when a command can't be carried out and help them understand why."

**Fix.**

- While `folderMapServiceID != serviceID`: leave the Folder map row's count out
  (keep the label and the dimmed button) and don't show the
  "No original can be found yet" line.
- When the read failed, under **Destination**, as the sheet's other issues
  (`AnnouncedIssue`), with a **Try Again** button (existing string) that loads
  the server again:
  `The saved choices and folder map for “‹server›” couldn't be read.`
- While it shows and **Stack with original** is on, dim **Publish** and
  **Check Originals**; give Publish that line as its hint.

#### D13 (Could): a later opening shows the last opening's server

`begin()` keeps `serviceID` and `folderMap`, so the second opening shows the old
server's name and "Checking “‹old server›”…" while it is really waiting for
saves, and may then jump to another destination. This wait made a flash that was
there before last longer. Set `serviceID` to nil (with `folderMap` and
`folderMapServiceID`) in `begin()`: every opening then shows the spinner until
its destination is chosen, as the first does.

#### D14 (Could): the form dims on a recheck that replaces nothing

When a load keeps the person's choices (`keepingChoices` after its
`choicesServiceID` test: the server changed in the import window, or was edited
from here), there is nothing for a late load to replace. Leave the form on for
that load (`canPublish` and `canEditFolderMap` stay off as now). It avoids a
dim nobody asked for, and a **Description** being typed losing the keyboard.

### Keyboard

- **Cancel** and Escape: outside the disabled form in every state. Pass.
- Return: **Publish** is the default and is dimmed while loading, so Return does
  nothing. Pass.
- Focus after the form comes back: nothing restores it, and reading can't tell
  whether a disabled pop-up or field keeps it. Needs manual check (M7).

### Not filed

- A damaged stored folder map (bad JSON, not a failed read) still decodes as an
  empty one in `Catalog.publishSettings`, so it shows as **No folders** and can
  be saved over; "can't be read is not treated as empty" holds for a failed read
  only. Takes a damaged database.
- A failed folder map save that changes a path but not the number of folders
  puts the old map back with nothing to see in the sheet. Takes a catalog that
  refuses writes, where a run's own records would fail too.

The guide needs no change: it names nothing here that the sheet does differently.

### Manual checks

- **M6** (the dimmed form and the blink). In the sign-off copy, on a throwaway
  library with a few thousand photos and a server saved:
  1. **File ▸ Publish…**, choose the server, **Cancel**.
  2. **Edit ▸ Select All**, **File ▸ Duplicate** (⌘D), then at once ⌥⌘E. While
     the copies are being saved, the sheet shows the last server with its form
     dimmed and "Checking “‹server›”…" (after D13, a spinner alone).
     **Publish** is dimmed, Escape closes. The form then comes on by itself. If
     the copies are saved before you see any of this, that is a pass.
  3. With the sheet open, switch **Destination** between **Apple Photos** and
     the server a few times. The form should not visibly blink. Press
     **Cancel** (nothing is published), then **Edit ▸ Undo** to remove the
     copies.
- **M7** (keyboard). With **System Settings ▸ Keyboard ▸ Keyboard navigation**
  on, Tab to **Destination**, choose another server from the keyboard, and after
  the form comes on press Tab. The focus should carry on from the pop-up or near
  it, not vanish.

## Fourth pass: D12 to D14 as built (`8045fce2`)

**Verdict: pass with changes.** D12, D13 and D14 are built as written. Two
things should change: the unread line does not tell the person to look at
choices that may not be theirs (D15), and a Publish given up for an unsaved
folder map says nothing in the sheet (D16). No Must.

By reading only (`PublishSheet.swift`, `PublishModel.swift`, `PublishText.swift`,
`RemotePublications.swift`, `PublishSettings.swift`, the guide, `status.md`) and
the engineer's picture `d12-unread.png`. The app was not launched or built.
Checked against what this review already cites (HIG, Feedback).

### As built

| Requirement | Result |
|---|---|
| D12: no folder count and no "No original can be found yet" while the map isn't loaded; **Edit Folder Map…** dimmed | Pass |
| D12: the line under **Destination**, as written, with **Try Again** | Pass (picture) |
| D12: **Publish** and **Check Originals** off while stacking is on; the line is Publish's hint | Pass by reading; M8 for the dimmed look |
| D13: a later opening shows no old server | Pass; M6 |
| D14: the form stays on for a load that keeps the choices | Pass |

The picture reads well. The line has the same symbol, size and color as **Not
encrypted (http)** above it, and **Try Again** sits under it on the row's leading
edge, like the other issue-and-button blocks in the sheet. It does not show
whether stacking was on (the Stacking section is below the fold), and
**Publish 2 Photos** does not look dimmed in it: a picture of a window that is
not key is not proof either way. M8 settles it.

### The questions

| Question | Ruling |
|---|---|
| Damaged settings: is removing the server enough of a way out? | Yes, with no **Start Over**. Say it in the guide (D18), not in the sheet |
| First-run choices after a failed read | Keep **Publish** on without stacking; the line asks for a check (D15) |
| A Publish given up with nothing said in the sheet | Not acceptable after a press (D16) |
| Guide sentences | Correctly inside the library-only region; incomplete (D18) |

**Damaged settings.** A **Start Over** would be a destructive command, a
confirmation, a catalog write, strings and tests for a row that needs a damaged
catalog. Publishing without stacking still works. The sheet also cannot tell
damage from a read that failed once, so advice there to remove the server would
sometimes make a person drop a good folder map and their key.

**First-run choices.** Turning **Publish** off in every case would leave a
damaged row with no way to publish. First-run choices have stacking on, so
**Publish** is dimmed until the person turns stacking off, and what runs is what
the form shows. A second sentence that says "these are the defaults" would be
false when the choices were read earlier and only a later read failed. Asking
for a check is true in both cases.

### Findings

#### D15 (Should): the line doesn't say to look at the choices

A person who saved **Archive** sees **Timeline**, and may not connect that with
"couldn't be read". The metadata setting (so location too) can differ the same
way, since first-run choices take Export's current settings.

**Fix.** Change the one string (no new state):

`The saved choices and folder map for “‹server›” couldn't be read. Check the choices below before you publish.`

It is still the hint of **Publish** and of the **Destination** pop-up.

#### D16 (Should): a given-up Publish says nothing in the sheet

The person presses **Publish**, sees "Checking…", and then nothing: the sheet is
still there and the reason is in Activity, behind it. The general ruling that a
failed save is said in Activity was about saves the person did not ask to see
the end of. This is a command they gave, and it was refused (HIG, Feedback: show
why a command can't be carried out).

**Fix.** When `requestPublish` gives up because the press's map save failed, set
`startIssue`, which already shows and announces beside the buttons:

`The folder map couldn't be saved. Nothing was published.`

Not when the press was given up by **Cancel**. Choosing another destination
clears it (`choose` does not clear `startIssue` today). The Activity warning
stays as it is.

#### D17 (Could): the Stacking section doesn't say how to get on

With stacking on, **Edit Folder Map…** and **Check Originals** are dimmed there
and the reason is at the top of the sheet, maybe scrolled away.

**Fix.** While the saved settings are unread, under the **Folder map** row, an
`InfoLine` (where "No original can be found yet" goes):

`To publish without stacking, turn off Stack with original.`

#### D18 (Should): user guide

The two sentences are accurate as far as they go. They leave out that the
choices shown may not be the saved ones, that **Edit Folder Map…** is dimmed
too, and the way out when **Try Again** never works. Replace them ("If the
library can't read…" to "…the choices the sheet shows.") with:

> If the library
> can't read what it saved for the server, the sheet says **The saved choices
> and folder map for “‹server›” couldn't be read. Check the choices below before
> you publish.** with **Try Again**. The choices it shows may then be those of a
> first publish, not the ones you used last. Until **Try Again** works, **Edit
> Folder Map…** is dimmed, and so are **Publish** and **Check Originals** while
> **Stack with original** is on; without stacking you can publish with the
> choices the sheet shows. If **Try Again** keeps failing, what was saved may be
> damaged: choose **Remove Server…** in the import window and add the server
> again, with its API key and folder map (see
> [Importing from an Immich server](#importing-from-an-immich-server)).

The quoted line follows D15; if D15 is not taken, quote the line as it is. The
text stays inside the library-only region that holds the whole chapter section.

### Not filed

- If the server check fails while the settings are unread, the section has two
  **Try Again** buttons, each under its own line. Two faults at once.
- A **Try Again** that fails again takes the line away for a moment and brings it
  back, with "Checking “‹server›”…" meanwhile. That is enough to show the press
  was taken.

### Manual checks

**M6**, step 2, after D13 and D14, now reads: while the copies are being saved,
the sheet shows a spinner alone under **Publish ‹n› Photos**, **Publish** is
dimmed and Escape closes; the server and its form then appear by themselves. If
the copies are saved before you see it, that is a pass. Steps 1 and 3 are
unchanged, as is **M7**.

- **M8** (saved settings that can't be read). In the sign-off copy, on a
  throwaway library with a server saved:
  1. **File ▸ Publish…**, **Edit Folder Map…**, **Add Folder…**, pick any folder,
     type `/mnt/test` under **On the server**, **Done**, **Cancel**. Nothing is
     uploaded.
  2. In Terminal, with the throwaway library's folder in place of `LIBRARY`:

     ```
     sqlite3 "LIBRARY/Library/catalog.sqlite" "UPDATE remotePublishSettings SET choices = 'x';"
     ```

  3. **File ▸ Publish…**. The line and **Try Again** are under **Destination**
     and wrap cleanly; **Publish** is dimmed. Under **Stacking** there is no
     folder count, and **Edit Folder Map…** and **Check Originals** are dimmed.
  4. Turn **Stack with original** off: **Publish** comes on. Turn it on again:
     dimmed.
  5. With the sheet still open, run:

     ```
     sqlite3 "LIBRARY/Library/catalog.sqlite" "UPDATE remotePublishSettings SET choices = NULL;"
     ```

  6. **Try Again**. The line goes, the folder count is back and **Publish** comes
     on. **Cancel**.
