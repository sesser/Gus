Issue: #398 · Complexity: Hard

# A stopped card import leaves copies the catalog doesn't know; the same content twice is miscounted: status

Owner: swift-macos-engineer. Branch `bug/card-import-cancel-uncatalogued`,
from `origin/develop` at `06ace366`.

**Status: Done.** Next: code-reviewer's second pass, the designer's check of D1
to D5 and of the question under Wording, then qa-tester. No parser of outside
files, subprocess or network code.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce.**
1. Import a card with the file name template `{counter:4}` and press Stop
   after a few photos. Look at the destination folder and the library.
2. Import a folder that holds one photo twice, under two names.

**Expected.** (1) Every file copied and verified is in the library when the
import ends. (2) Owner's ruling, 2026-12-22: the second file is not copied,
the summary counts it as a duplicate, and the imported count is what the
catalog got.

**Actual.** (1) Up to 63 verified copies lay on disk with no catalog row, and
the next import copied them again under new names. (2) Both were copied, one
had no row, and both counted as imported; with "delete the originals" both
were deleted.

**Root cause.** `CopyImporter.run` kept new masters in `pending` and inserted
them every 64 shots or after the last one. Every early end threw past that
insert. An insert after a Stop could not have worked anyway: GRDB refuses to
start an access in a cancelled task. For (2), `insertMasters` reports content
it already has in `duplicateHashes`, and the importer ignored that.

## The fix

`Sources/PhotoCore/CardImport/CopyImporter.swift`:

- **Cataloged shot by shot**, as soon as a shot's files are in place, in a
  task of its own that a Stop doesn't cancel. There is no pending batch.
- **Verified before it is renamed.** A copy is read back under its hidden
  `.partial` name and only then gets its own name (before: the other way
  round). A Stop during the check now leaves nothing.
- **A Stop inside a RAW+JPEG pair** takes effect after the pair's second
  file. Split, the JPEG would get another number in the next import and not
  pair up.
- **Duplicates.** A file's hash is known once it has been read. If this
  import already put that content in place, or the library has it, the hidden
  copy is dropped and the file is counted in `CopyImportResult.duplicates`.
  The source is read once either way; hashing first would read every file
  twice on a card of uncompressed raws, which are all one size.
- **A copy that gets no row** (the catalog write fails, or the library has
  another photo at that path whose file is gone) is taken away again and is
  not a verified source, so its original can't be deleted.
- `run` throws `CopyImportInterrupted` (the reason, and the result so far).

`SourceScanner`: equal dates and names sort by path, so which of two identical
files is imported is always the same. `CardImportModel`: the summary below;
with a catalog the counter goes on after a Stop (it was reset, so the rest of
the card got `0001-1.JPG` names), without one it stays (C2); the standalone importer waits up to 10 s for the running
shot on Stop and Quit, as the library app already did.

### Ways an import ends early

| End | Now | Checked by |
| --- | --- | --- |
| Stop (task cancelled) between shots | what was copied is cataloged | test, app |
| Stop inside a pair | the pair is finished and cataloged | test |
| Stop while a file is read or verified | nothing left of that file | test |
| Catalog write fails | this shot's copies removed, the earlier ones cataloged | test |
| Card pulled: files can't be read | each counts as failed, the rest cataloged | test, app (FAT32 image, forced detach) |
| Card pulled while comparing a name clash | ends with an error, the earlier ones cataloged | test |
| Stop and Quit, both apps | as Stop | app |
| Crash, force quit | at most the shot being put in place | by construction, not tested |

### What the ruling means for

- **RAW+JPEG pair:** compared file by file, as the scan's In Library check
  is. Only the known half is left out. In a folder with a loose copy of a
  pair's JPEG that sorts first, the RAW comes in without its JPEG; with
  `{name}` naming into one folder and the same file name they still pair. The
  catalog had the same outcome before.
- **Sidecars:** the importer doesn't copy `.xmp` files from a card, so none
  travel. A left-out file gets no preset sidecar.
- **Delete originals:** a left-out file is **not** counted as verified and is
  not deleted (see Open questions).
- **Standalone importer:** the same rule within one import; it needs no
  library. It still marks nothing in the grid and doesn't know what an earlier
  import copied. A pair whose RAW is left out still gets its JPEG's sidecar.
- **Numbers:** a shot left out whole takes no `{seq}` or `{counter}` number.

### #275

A stopped card or folder import now writes the preset's sidecars. Without it
this fix would have added cataloged photos with no sidecar. The Immich half
of #275 is in `RemoteImporter` and is untouched, so #275 stays open.

## Wording (the designer's, `review.md`)

- Summary, both apps: "Imported 3 files. 1 duplicate was not copied." / "%lld
  duplicates were not copied." In Activity, and in the window's subtitle when
  there are duplicates. With failures: "Imported 3 files. 1 could not be
  copied. 1 duplicate was not copied."
- Question before deleting, both apps, when there are duplicates: "1 duplicate
  was not copied and is not deleted." / "%lld duplicates were not copied and
  are not deleted." after the existing sentences.
- "… already in the library" stays the server import's.
- **For the designer, not built:** with "Delete originals" on, files that are
  their own destination are left out of the question's number without a word,
  and when all of them are, no question appears; the summary only says
  "Imported 3 files". Proposed, in the question and (when no question appears)
  the summary: "1 file is already in the destination folder and is not
  deleted." / "%lld files are already in the destination folder and are not
  deleted."

## Review findings

| # | Finding | Done |
| --- | --- | --- |
| C1 | A source that is itself the file at the destination counts as its own verified copy and can be deleted (already on `develop`) | Fixed here (owner's ruling, 2026-12-22). See below |
| C2 | The counter went on after a Stop in the importer too, so the next import copied everything again | Fixed: without a catalog it stays. `theImporterFindsWhatAnEndedImportCopied` |
| C3 | A copy stays without a row when another import catalogs the same content at that moment | Not changed: removing it safely needs a file identity check against the other row, or a master could be removed. The SCOPE text no longer promises it, and a comment says so |
| C4, D5 | The importer's quit question counted duplicates (and failures) as copied and checked; a stale comment | Fixed: `CopyImportProgress.filesImported`. Stop and Quit also no longer sets the "Import cancelled" alert during its wait |
| Not verified | No test for a Stop during the read-back check | Added: `aStopWhileACopyIsCheckedLeavesNothingOfIt` |
| D1 | "already in the library" is wrong for a second file of the same import | Fixed as written |
| D2 | The question before deleting doesn't mention duplicates | Fixed as written, `theDeletionQuestionNamesTheDuplicates` |
| D3, D4 | The guide's two variants run together as Markdown; wording | The designer's text |

**`{seq}` and C2.** In the importer `{seq}` is safe: it starts at 1 in every
import, so the next one finds the same names, before and after this fix (same
test). In the library app the rest of a stopped card starts at 1 again and
gets `001-1` names, as before.

### C1: a source that is its own destination

Only a file found "already at the destination" can be the source itself: a new
copy is moved to a free name, so it is always another file. That one place now
compares the two by identity (`SameFile`, moved out of `RenderCommands`), and
the source is not verified when they are one file **or can't be compared**.
The helper has no default for "can't be compared": `photocli render --out`
passes "different", as before, because its file is usually not there yet.
Cataloging, counts, names and sidecars are as before.

| Case | Offered for deletion | Test |
| --- | --- | --- |
| The folder is imported in place, with and without a catalog, directly and through a symbolic link | no | `aSourceThatIsItsOwnDestinationIsNeverDeletable` |
| The reviewer's example: importer fills a dated folder, library app imports it | no, and no question | `importingTheImportersFolderInPlaceOffersNothingForDeletion` |
| Found under a `-1` name after a clash | no | `aSourceFoundUnderAClashSuffixIsNotDeletable` |
| Names differ only in case, on a volume that ignores case | no | `aSourceWhoseNameDiffersOnlyInCaseIsNotDeletable` |
| Half of a pair is its own destination (a hard link) | the other half only | `aHardLinkedHalfOfAPairIsNotDeletable` |
| Can't be compared | no | `aSourceThatCannotBeComparedIsNotDeletable` |
| Two sources with the same content, one at the destination | never the one there, in either order | `theFileAtTheDestinationOutlivesItsTwin` |

**Hard links:** two names for one file are one file, so the card's name is
kept. Deleting it would leave the other name, but there is no second copy, and
the question says that everything in it was copied.

## Tests

19 new tests in `CopyImportTests` and 5 in `CardImportModelTests` (new file).
The first 14 were shown to fail by running them against `develop`'s `CopyImporter` and
`SourceScanner` (behind a small wrapper so that they compile): all failed,
41 issues. In `aPulledCardKeepsWhatWasCopied` only the name-clash case failed;
the plain one passes on the old code too and pins behavior that was right. `cancellingLeavesNoPartialFiles` was replaced by
`aStopWhileAFileIsReadLeavesNothingOfIt`, which also checks the catalog.
Running the catalog step inside the cancelled task makes the three Stop tests
fail.

The review's tests were run with each fix taken out. Counter moved in the
importer: the model test finds duplicate copies with `{counter:3}`. The new
sentence, the interruptible check and the imported count taken out: their
tests fail (8 issues in all). The model test ends its import with a
name clash it can't read, not a Stop: the counter rule is the same line for
both, and a Stop at a chosen file can't be timed from the model.

C1's 7 tests all fail with its check taken out (11 issues); with "can't be
compared" answered as "different", `aSourceThatCannotBeComparedIsNotDeletable`
fails. Two parts pass either way: the twin that comes before the file at the
destination, and the case test on a volume that tells case apart, where it is
skipped (it ran here). Answering "same" in `RenderCommands` fails 31
expectations of the render tests, so its answer is pinned too.

Structure, for determinism: Stop, the pulled card and the failing catalog are
triggered from the importer's own progress callback, on its task, at a named
file. No sleeps or clocks.

## Runs

| Run | Result |
| --- | --- |
| Baseline `swift build` at `06ace366` | clean |
| `swift test`, full, with C1 (`067fb691`) | 2,247 tests in 277 suites and 105 in 18, passed, 1 known issue (#346) |
| `Scripts/test-app.sh` | 9 passed, 0 failed |
| Xcode 26.3 (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`) | Build complete, exit 0 |
| `Scripts/build-app.sh all` | both bundles built (`bb4958e9`; C1 changes no string and no guide text) |

Bundles (copies with their own identifiers, scratch libraries, 60 files of
25 MB, `{counter:4}`):

| Check | Files on disk | Catalog rows |
| --- | --- | --- |
| Library app, Stop | 11 | 11 |
| Import again | 60, none with a `-1` suffix | 60 |
| Library app, Stop and Quit | 40 | 40 |
| 3 photos and a copy of one, originals deleted | 3; the copy stays on the source | 3 |
| FAT32 card pulled | 21 (19 reported as not copied) | 21 |
| Importer, 3 photos and a copy of one | 3 | none |
| Importer, Stop and Quit | 43 | none |

After the review fixes, the same way: the importer had
14 files after a Stop, and 60, all distinct, after importing again; its deletion question reads "Every one of them was
copied and checked. 1 duplicate was not copied and is not deleted."; Stop and
Quit ends the importer 3.5 s and the library app 4.1 s after its launch, with
no alert in the way. The library app's deletion question was not opened in
the app; its text is tested.

C1, the reviewer's example in both apps: the importer copied 3 photos to
`2023/2023-11-14`, and the library app imported that folder with the same
destination and "Delete originals" on. It imported 3 files, asked nothing, and
all 3 were still there.

No `.partial` file was left in any of them.

Cost of cataloging per file: at most 1.4 ms (2,000 files of 200 KB, 3.7 to
4.1 s with the catalog step and 1.3 s with none at all).

## Known limits

- If Stop and Quit takes more than 10 s, preset sidecars not yet written are
  skipped; the metadata is in the library.
- A left-out file whose folder template gives it a folder of its own (`{name}`
  in the folder) leaves that folder empty.
- A file that conflicts with a path the library knows is reported as not
  copied each time, until the naming changes or that photo is removed.

## Open questions, for the owner

- **May a left-out duplicate be deleted with the originals?** It is kept, and
  both reviewers agree: when the content came from the library, nothing checks
  that the library's file still exists, so the card's may be the only one.

## Not filed

- After a Stop the library window doesn't switch to the project, suggest
  keywords or warm previews, as an Immich import does. As before.
- `RemoteImporter.finish` removes its file when the catalog reports the
  content as a duplicate; if a folder add cataloged that very file in the same
  instant, this would remove its master. Needs a race of milliseconds.
- A rescan started while another runs clears "scanning" when the first one
  ends, so the window may briefly not say it is scanning. As before.

## Proposed SCOPE text

> Copying imports catalog each shot as soon as its files are verified and in
> place, so an import that ends early (Stop, quit, a pulled card, an error)
> keeps what it copied and the next one takes the rest. A Stop inside a RAW+JPEG pair takes
> effect after the pair. A file whose content is another file's of the same
> import, or came into the library since the scan, is not copied: the summary
> counts it apart and its original is never deleted. Nor is a source that
> already lies where the import would put it, or that can't be compared with
> the file found there. The standalone importer
> does the same within one import.

`CLAUDE.md`, "Copying imports", could add: "each shot is cataloged as soon as
it is in place, outside the import's cancellation".

## README

Nothing.
