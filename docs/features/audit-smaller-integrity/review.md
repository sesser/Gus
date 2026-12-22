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
