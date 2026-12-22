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
