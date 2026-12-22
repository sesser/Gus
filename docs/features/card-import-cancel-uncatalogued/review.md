Issue: #398 · Complexity: Hard

# Design review: a stopped card import, and the same content twice

Reviewed by reading `git diff origin/develop..HEAD`; the app was not launched.
This is a bug fix with no `design.md`, so it is checked against the **Bug**
section of `status.md`, the import window's existing strings and the HIG
(Writing, Alerts).

## Verdict

**Pass with changes.** Three Should findings (D1 to D3) and two Nits. No Must:
nothing risks a file, since a left-out duplicate is always kept.

| Requirement | Result |
| --- | --- |
| Summary says a second copy of the same content was left out | Fail in the library app (D1); pass in the importer |
| Plural handling, numerals, sentence case | Pass |
| Delete confirmation is truthful | Pass, but incomplete (D2) |
| Stop alert: "Photos copied so far are in the library / destination folder." | Pass; the fix is what makes it true |
| User guide describes the behavior | Fail as raw Markdown (D3); wording (D4) |
| Summary is readable in the window subtitle | Needs manual check (M1) |
| Clean room and naming | Pass |

## Findings

### D1 (Should): "already in the library" is the wrong sentence for this case

`CardImportModel.summary`, library branch.

The scan marks every file whose content the library already has
(`SourceScanner.markDuplicates`), and marked files are never handed to the
importer or counted. So in a card or folder import, `result.duplicates` is
non-zero almost only for a second file of the **same** import (the other way,
content that reaches the library between the scan and the copy, is a race).
On a first import into an empty library the person reads "Imported 3 files. 1
was already in the library." They had none of it before, so they will look for
an older copy that does not exist. It is only true in the sense that the first
of the two files had just been added.

Use the importer's sentence in both apps. It is true in both cases, it matches
the ruling ("counts it as a duplicate") and the guide can name it.

Replace the `if duplicates > 0` block with:

```swift
if duplicates > 0 {
    sentences.append(String(localized: "\(duplicates) duplicates were not copied.",
                            comment: "Card or folder import report: files left out because another file has the same content"))
}
```

Result: "Imported 3 files. 1 duplicate was not copied."

That leaves `copiesOnly` unused in `summary`, so drop the parameter and the
last sentence of its doc comment ("The importer knows no library…"). Update
the catalog entry's `comment` to the text above, and
`CardImportModelTests` to expect "Imported 2 files. 1 duplicates were not
copied." for both arguments. "%lld were already in the library." stays for the
server import, where it is accurate; change its comment (`ServerText.swift`
and the catalog) to "Server import report".

### D2 (Should): the delete confirmation does not account for left-out files

`ImportWindow.swift`, the deletion alert.

"Every one of them was copied and checked." is still true: "them" is the count
in the title, and a left-out file is not in it. But the person decides here,
and the summary that mentions duplicates appears only after they answer. With
four files imported they are asked "Delete 3 files from …?" with no reason for
the missing one, and the importer's message says nothing about anything staying
behind. An alert should give what is needed to make the choice (HIG, Alerts).

When there are duplicates, add one sentence to both apps' message:

- "1 duplicate was not copied and is not deleted."
- "%lld duplicates were not copied and are not deleted."

So the importer shows "Every one of them was copied and checked. 1 duplicate
was not copied and is not deleted.", and the library app "Every one of them
was copied and checked. Photos that were already in the library are not
deleted. 1 duplicate was not copied and is not deleted." With no duplicates,
both messages stay as they are. "Not deleted" rather than "stays on the card",
because the source can be a folder.

In `CardImportModel`:

```swift
/// The deletion question's message.
var deletionMessage: String {
    var sentences = [copiesOnly
        ? String(localized: "Every one of them was copied and checked.")
        : String(localized: "Every one of them was copied and checked. Photos that were already in the library are not deleted.")]
    if let duplicates = lastResult?.duplicates, duplicates > 0 {
        sentences.append(String(localized: "\(duplicates) duplicates were not copied and are not deleted.",
                                comment: "Delete-from-card confirmation: files left out because another file has the same content"))
    }
    return sentences.joined(separator: " ")
}
```

The alert's message becomes `Text(model.deletionMessage)`. Add the new key to
the catalog with `one` and `other` variations, and a test of the message with
and without a duplicate. Keep the two existing keys' catalog comments.

On the open question in `status.md` (may a left-out duplicate be deleted with
the originals?): keeping it, as built, is the right default. Deleting is
irreversible and the person was never shown that file as copied. The owner
decides.

### D3 (Should): the guide's two book variants run together outside the Help Books

`docs/USER_GUIDE.md`, the new paragraph. The `book:` markers are HTML
comments, so on GitHub both variants show: "…so far; it is in the library, so
importing the card again takes only the rest. it stays in the destination
folder." Each variant has to be a whole sentence. The Stop sentences also
belong with the sentence about Stop above, not under duplicates. Fixed by the
text in D4.

### D4 (Nit): guide wording

"The copy left out" uses "copy" for a source file, in a guide where a copy is
what an import or Duplicate makes. "Counted in the summary" does not say as
what. The pair behavior on Stop is new and visible (one more file arrives
after Stop) and is not mentioned.

Replace from "RAW+JPEG pairs are one tile." to the end of the new paragraph
with this (it assumes D1):

```markdown
RAW+JPEG pairs are one tile. **Import N Photos** in the toolbar
(or Return) starts; it becomes **Stop** (⌘.) while copying, with progress
beside it. Every copy is read back and compared by hash before it counts.
**Stop** keeps everything copied and checked so far; if one file of a RAW+JPEG
pair is done, the other is copied before the import stops.
<!-- book: library-only -->
Those files are in the library, so importing the card again takes only the
rest.
<!-- /book -->
<!-- book: importer-only -->
They stay in the destination folder.
<!-- /book -->

Files with the same content are copied only once in an import. The summary at
the end counts each one left out as a duplicate, not as an imported file, and
it is not deleted even if you have the originals deleted.
```

### D5 (Nit): the quit question counts left-out files as copied

The importer's quit alert says "Files copied and checked so far: 4 of 4."
with `progress.filesDone`, which now includes duplicates as well as failures.
It is on screen only while the copy runs and the number is off by the few left
out. Drop it unless the engineer is in that code anyway; no new string is
wanted.

## Manual checks

For a person at the bundled apps, with a folder holding three photos and a
second copy of one of them.

- **M1. Subtitle, both apps.** After the import, at the window's default size
  the subtitle shows the whole of "Imported 3 files. 1 duplicate was not
  copied." with no ellipsis. Then narrow the window toward its minimum and
  note what is cut. The duplicate sentence is last, so it goes first, and the
  importer has no Activity item to read it in. Truncation only in a very
  narrow window is acceptable; truncation at the default size is a finding.
- **M2. Delete confirmation, both apps** (after D2). With "delete the
  originals" on, the three sentences in the library app wrap cleanly, the
  alert reads as one message, and the number in the title plus the duplicate
  matches what is in the folder.
- **M3. Help, both apps** (after D4). Help ▸ the importing topic: the Stop
  paragraph ends with the library sentence in the library app's book and the
  destination-folder sentence in the importer's, never both.

## Not filed

- "Import failed: ‹reason›" does not say that the files copied before the
  failure were kept, unlike the Stop alert. Existing string, rare path.
- A folder add and a server import report same-content files within one run
  as "already in the library" too. Outside this fix.
- Stop inside a pair shows no "Stopping…" state: the wait is one file.

## Second pass

By reading the files on the branch, C1 included; no shell for
`git diff cc8f4fcd..HEAD`, and the app was not launched.

**Verdict: pass with changes.** D1 to D5 are done. One Should (D6) and two
Nits (D7, D8). No Must: every gap left errs toward keeping the file.

| Finding | State |
| --- | --- |
| D1 | Done. "%lld duplicates were not copied." with `one` and `other` in both apps' card and folder summary; "already in the library" is the server import's only, comment updated |
| D2 | Done. `deletionMessage` and the plural key as written, tested with and without a duplicate |
| D3 | Done. Hidden comments end the paragraph in raw Markdown, so each variant shows as its own whole sentence, and the two do not contradict each other |
| D4 | Done. The guide has the replacement text word for word |
| D5 | Done. The importer's quit question uses `filesImported`: in place and verified, without failures or duplicates |

**Stop and Quit no longer raises "Import cancelled": right.** It is what
`QuitGuard` already promises ("After Stop and Quit nothing more is said"). The
person has just read what stopping means and confirmed it; an alert raised into
a terminating app reports their own choice back and cannot be read. The
Activity row lost with it is not kept between launches anyway. A plain Stop and
a real failure still alert.

### D6 (Should, this branch): say why originals that were asked for stay

Not silent. "Delete originals" is chosen for each import, so the person has
just asked for it, and C1 (this branch) now declines for some files. Nothing is
lost by the refusal, but silence invites a loss: someone who sees the files
still there may delete the folder by hand, and here those files are the only
copies, in the library app the masters. An app should report the outcome of
what it was asked to do (feedback).

**Wording.** One change to the proposal: "was already", not "is already". After
an import every file is in the destination folder, so the present tense does
not tell these apart; the past tense does, and matches "1 duplicate was not
copied and is not deleted."

- "1 file was already in the destination folder and is not deleted."
- "%lld files were already in the destination folder and are not deleted."

**Where: one place per import, never both.**

1. **A question appears** (some files can be deleted): the last sentence of its
   message, after the duplicate sentence. The summary afterwards does not
   repeat it: after **Keep Them**, "2 files … are not deleted" would suggest
   the others were.
2. **No question appears** (delete on, nothing to delete, at least one kept in
   place): the summary plus the sentence, **as an alert**, and in Activity. The
   subtitle keeps today's short text. The person expects a confirmation here; a
   subtitle change is easy to miss, this text would truncate there, and the
   importer has no Activity item. HIG, Alerts, warns against alerts that only
   inform; this one reports that a requested action did not happen, as "could
   not be ejected" does (my judgment).

Result: "Imported 3 files. 3 files were already in the destination folder and
are not deleted."

**With duplicates.** Keep the two sentences; no combined string. It would need
two plural counts in one key, for a case that needs a folder that is its own
destination, holds a second copy and has delete on. The longest message is
then, in the library app: "Every one of them was copied and checked. Photos
that were already in the library are not deleted. 1 duplicate was not copied
and is not deleted. 1 file was already in the destination folder and is not
deleted." Four short sentences, only in that corner.

**"Imported 3 files" stays.** In the library app it is true: import adds to the
library, and they were added. In the importer it means the files are in the
destination, checked, which is also true and is what a second run of a card
already says. The added sentence carries the difference.

**Sketch.** `CopyImportResult.keptInPlace`, counted in the `else` of the
`SameFile.check` branch in `CopyImporter.copy`. In `CardImportModel`:

```swift
private static func keptInPlaceSentence(_ count: Int) -> String {
    String(localized: "\(count) files were already in the destination folder and are not deleted.",
           comment: "Delete originals: files left alone because each is already where the import puts it")
}
```

`deletionMessage` appends it when `keptInPlace > 0`. In `finish`, when
`deletesOriginals && result.verifiedSources.isEmpty && result.keptInPlace > 0`,
call `alert(summary + " " + sentence, …)` with `warning` only if there are
failures, in place of the plain `report` or failure alert; `doneText` is set as
today. Tests: `importingTheImportersFolderInPlaceOffersNothingForDeletion` also
expects the alert; one file in place beside one copied puts the sentence in the
question and not in the summary; with delete off there is no alert.

### D7 (Nit): the guide does not say it

Under **Import options**, after "…are deleted from the card (after a
confirmation) and the card is ejected.", add:

> A file that was already where the import would put it, as can happen when you
> import a folder inside the destination, is not deleted.

### D8 (Nit): the deletion question can still flash during Stop and Quit

If Stop and Quit is confirmed while the last shot is being copied, the import
ends normally, so with delete on the question is raised while the app waits to
quit. Nothing is deleted. The same rule as for the alert applies:

```swift
if deletesOriginals, !result.verifiedSources.isEmpty, !QuitGuard.allowsQuit {
```

### Manual checks

M1 to M3 stand (the library app's deletion question has not been seen in the
app). Added, after D6:

- **M4. Nothing to delete, both apps.** Import a folder in place with delete
  on: one alert with both sentences, on the import window and in front, no
  confirmation, the subtitle "Imported 3 files", and the files still there.
- **M5. Longest question, library app.** Destination and source the same
  folder, no subfolder template, file name `{name}`, delete on. In it: one
  photo, a second copy of it under another name, and another photo in a
  subfolder (that one is copied). The four sentences wrap cleanly and read as
  one message.

## Third pass

Wording only, by reading; the app was not launched.

**Verdict: pass with changes.** D6 to D8 are done. One Should (D9, the guide)
and one Nit (D10, the record). No app string changes.

| Finding | State |
| --- | --- |
| D6 | Done. Both plural forms as written; last in `deletionMessage`; with no question, after the summary in an alert and in Activity, the subtitle unchanged |
| D7 | Done. The sentence is in the guide as written; D9 replaces it |
| D8 | Done. No deletion question once Stop and Quit is confirmed, and no alert |

### The sentence, for files the app can't be sure about

"1 file was already in the destination folder and is not deleted." stays as it
is. It is true of every file counted: each was found at the destination and was
not copied. It says what happened without claiming the two are one file. The
reason is too long for an alert that may already hold four sentences, so it
belongs in the guide (my judgment).

### Alerts held back after Stop and Quit

Right, errors included, and the importer should say it nowhere. The person has
chosen to quit: an alert raised then either cannot be read or stands in the way
of quitting (HIG, Alerts: do not interrupt without something the person can act
on). Nothing is lost by the silence, because D8 deletes nothing at that point:
the originals are still on the card, and the next import copies what is missing
and reports a failure that happens again. No message at the next launch.

### D9 (Should): the network sentence is wrong for the library book and gives no next step

`docs/USER_GUIDE.md`, Import options.

- In the library app, photos copied before a Stop are In Library and are never
  handed to the importer again, so they stay on the card on **any** drive. The
  example suggests that with a local drive they would be deleted.
- It does not say what the person can do about the photos left on the card.
- My D7 sentence, "A file that was already where the import would put it", can
  be read as "a file already copied there", which the standalone importer does
  delete on a local drive.

Replace everything from "A file that was already where the import would put it"
to "that are already copied." with:

```markdown
A file you are importing that already lies where the import would put it, as
can happen when you import a folder inside the destination, is not deleted,
because it and the imported photo are one file. When the source and the
destination are on different drives and one of them is a network drive, the app
can't always tell a second copy at the destination from the same file reached
another way, so when it finds a file already there it does not delete the one
on the source.
<!-- book: library-only -->
Photos already in the library are not imported again, so they are not deleted
either: after **Stop**, importing the card again leaves on the card the photos
that the first import copied.
<!-- /book -->
<!-- book: importer-only -->
If you **Stop** an import from a card to a network drive and run it again, the
photos copied the first time stay on the card. Once you have opened them on the
drive, you can delete them from the card yourself. If the source is a folder
rather than a card, first make sure that it and the destination really are two
folders: a network drive can show one folder in two places.
<!-- /book -->
```

### D10 (Nit): the record puts C5's price on both apps

`status.md`, "The price" under C5, and the open question for the owner. The
extra cost falls on the standalone importer (and on a library import that finds
files at the destination that the library does not have). After a Stop the
library app leaves the copied photos on the card on any drive, as before. Text
for "The price":

> **The price** falls mostly on the standalone importer: when a stopped import
> from a card to a network drive is run again, the files already there stay on
> the card. The library app leaves them there on any drive, because they are In
> Library and are not imported again.

### Manual checks

M1 to M5 are all open. M3 now also covers **Import options** (after D9): each
app's book ends the paragraph with its own variant, never both.

### Not filed

- In the importer, an eject that fails right after the D6 alert replaces its
  text with the eject message. It needs delete on, nothing to delete and a
  busy card, and nothing is deleted.
