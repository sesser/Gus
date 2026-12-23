Issue: #398 · Complexity: Hard

# A stopped card import leaves copies the catalog doesn't know; the same content twice is miscounted: status

Owner: swift-macos-engineer. Branch `bug/card-import-cancel-uncatalogued`,
from `origin/develop` at `06ace366`.

**Status: Done.** Next: qa-tester checks Q1 again. C7 was
already on `develop`; fixing it here goes to the owner at sign-off. No parser of outside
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
- Files that were already in place, only with "Delete originals" on (D6): "1
  file was already in the destination folder and is not deleted." / "%lld files
  were already in the destination folder and are not deleted." Last in the
  question; when no question appears, after the summary in an alert.
- The guide's text on files already at the destination, under Import options,
  with a variant for each book, is the designer's (D9).
- After Delete, when the imported card or folder is gone or another is in its
  place (D11): "No files were deleted. “%@” was removed or replaced after the
  import."
- After Delete, for files kept one by one (D12 and C10, the coordinator's
  wording): "1 file no longer matches what was copied and was not deleted." /
  "%lld files no longer match what was copied and were not deleted." It follows
  "%lld files could not be deleted from %@." when both apply.
- The guide's sentence on both is the designer's (D13), with its first half
  adjusted to the wording above.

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
| C5 | One file reached through two mounts has two identities, so it was still offered | Fixed with the reviewer's rule. See below |
| C6 | A pulled card doesn't end the import early, so the importer's counter moved on | Fixed for a pulled card, the second time after Q1: see "C6 and Q1". Other failures move the counter on, as before: the originals that did copy may be deleted, and the rest would get `001-1` names |
| Q1 (QA) | The counter still moved on when few files were left: the card's folder outlives the card for a moment | Fixed. See "C6 and Q1" |
| C11 | A destination that has gone didn't hold the counter when a pair was the last shot | Fixed as suggested: the destination's volume is compared at each failure. See "C6 and Q1" |
| D6 | Say why files already in place are not deleted | As written: `CopyImportResult.keptInPlace`. `aFileKeptInPlaceIsNamedOnce`, `importingTheImportersFolderInPlaceOffersNothingForDeletion` |
| D7 | The guide says so too | The designer's sentence |
| D8 | No delete question after Stop and Quit | Fixed, and the same for the alerts, which D6 would have added to: they go to Activity only. `nothingIsAskedOrSaidWhileQuitting` |
| C7 | The delete question holds paths only: after a card swap it can delete another card's files (already on `develop`) | Fixed here. See below |
| C9 | No test held that a source is identified before its content is read | Test only: `aSourceReplacedWhileItIsCopiedIsNotDeleted` |
| C10, D12 | After a time zone change a card put back has other dates; "no longer the ones that were copied" is untrue then | "No longer match what was copied" is true in every case. The date comparison is as strict as before. Under Known limits |
| D11 | Another card usually has other file names, and then the alert spoke of files that "could not be deleted" | As written: with the imported volume or folder gone, nothing is deleted and one sentence says so. `deleteAfterTheSourceWentAway` |
| D13 | The guide's sentence | The designer's, see Wording |
| C8, D9 | The guide's sentence on network drives was too wide, and gave no next step | The designer's text, unchanged. Checked against the code: files on one network drive are compared, and in the library app photos already in the library are never offered |
| D10 | The record put C5's price on both apps | The designer's paragraph; the open question and the SCOPE text follow it |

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

### C5: one file through two mounts

A file identifier holds within one mount. `SameFile.isPossible` therefore
takes a file found in place for the source when the two are on different
mounts and either is not local, or when a volume can't be read. Otherwise it
compares identifiers as before. Only `CopyImporter` asks it; `photocli render`
keeps `SameFile.check`.

| Source and destination | Offered for deletion |
| --- | --- |
| Same mount, local or network, two files | yes |
| Two local mounts (a card and this Mac's disk) | yes |
| One local, one network, either way round | no |
| Two network mounts | no |
| Either volume can't be read | no |
| One file, whatever the mounts say | no |

Tests: `twoMountsMayShowOneFileUnlessBothAreLocal`, `oneFileIsNeverTwo`.

Also run once on a real second mount: a folder with 3 photos, served by macOS's
own web server over WebDAV on localhost and mounted back. The same photo had
file number 60688511 on one side and 5 on the other. The bundled importer, in
place with "Delete originals" on, once from the mount to the local path and
once the other way: 3 imported, no question, the alert of D6, all 3 still there.
A real SMB or NFS server was not tried.

**The price** falls mostly on the standalone importer: when a stopped import
from a card to a network drive is run again, the files already there stay on
the card. The library app leaves them there on any drive, because they are In
Library and are not imported again.

**Narrower rules looked at, and not taken:**
- *A source on a removable or ejectable local volume can't be the network
  drive.* It can: any disk of this Mac, a card too, can be shared from it and
  be mounted back, or be re-shared by a server that mounts it. "Removable" is
  also true of the external disk a library lives on.
- *Compare the servers' addresses.* One server has several (name, Bonjour
  name, IP address, VPN), and two shares can overlap. Different addresses
  prove nothing.
- *Compare volume UUIDs.* Network mounts often have none, and a share's need
  not be the UUID of the disk behind it.
- *Compare date, size or inode number.* Two copies can agree and one file can
  differ between protocols. Writing to one and looking at the other would
  settle it, but originals are never written.

**Limits:** a file system that calls itself local while showing another
folder (some FUSE mounts) is believed. Within one network mount the server's
own file numbers are believed.

**Hard links:** two names for one file are one file, so the card's name is
kept. Deleting it would leave the other name, but there is no second copy, and
the question says that everything in it was copied.

### C6 and Q1: the importer's counter when a card is pulled

**The rule.** In the standalone importer the counter stays when the import was
cut off: the *last* file it tried failed, and at that failure one of these held
(`CopyImportResult.wasCutOff`):

- the source folder or the destination folder was missing, or on another volume
  than when the import began (`SourceVolume`), or
- the error says that a device or server doesn't answer (`ENXIO`, `EIO`,
  `ENODEV`, `ESTALE`, `ETIMEDOUT` and the like, `isLost`).

The volume is needed for a destination that has gone (C11): its errors are often
"no permission" or "no such file". Until C11 only the source's was compared, so
with a RAW+JPEG pair as the last shot the counter moved on.

A file that gets through after a failure proves that both are there and clears
it. There is no check after the import.

**Why the old check failed.** Measured on a FAT32 image forced off during reads,
4 of 4: the read under way fails with `ENXIO`, the next files with "no such
file", and at the first failure the empty mount folder still exists but already
lies on the Mac's own volume.

**An ordinary unreadable file** (no permission, or removed) doesn't hold the
counter, also when it is the last. A damaged spot on a card (`EIO`) doesn't
either if any file after it is read. If the very last file has one, it looks
the same as a card pulled at that moment, and the counter stays: the next card
then gets `0001-1` names. Nothing is lost.

**Why not simply count the files written.** The importer knows an earlier copy
only by finding it under the name it would give again. Started after the last
file written, the second import would name the whole card from there and copy
the first files again. Keeping the counter finds them in place and goes on from
the last one.

**The library app** doesn't have the fault: what it copied is In Library and is
not imported again. Its counter also passes the files that failed, so the
numbers have a gap, as before.

Tests: `anImportIsCutOffOnlyWhenItsLastReadsFindNoCard` (which reads fail and
how, folder there all the time), `aCardForcedOffCutsTheImportOff` (a real FAT32
image forced off after its first photo; its folder stays),
`aDestinationForcedOffCutsTheImportOff` (the destination image forced off during
a pair's first file; fails without its line),
`aCardPulledPartWayIsImportedOnceInAll` (both apps' variants, the second import
too), and the earlier `aPulledCardKeepsTheImportersCounter`. With the old check
back, `aCardForcedOffCutsTheImportOff` and `aCardPulledPartWayIsImportedOnceInAll` fail (the latter in the importer's variant); reads are made to fail in the importer or from
its progress callback, with no sleep.

**QA's case in the built importer**, `{counter:4}`, 39 files of 23 MB on a FAT32
image, forced off part way, attached again and imported again:

| Mounted | Runs | In place when it was pulled | After the second import |
| --- | --- | --- | --- |
| In `/Volumes`, as a card is | 6 | 15 to 27 | 39 files, all distinct, `0001` to `0039`, 6 of 6 |
| On a folder that stays | 6 | 21 to 26 | the same, 6 of 6 |

Before the fix QA got 55 files with 39 distinct, 7 of 7.

### C7: another card in the imported one's place

**What identifies a file** (`VerifiedSource`): its path, size, modification
date and volume, taken just before its content is read. The volume is known by
its UUID, or without one by the identifier of that mount. `deleteSources`
takes only these, not paths, and reads all of it again right before each
removal. Any difference keeps the file.

- **Not hashed again.** That reads the whole card a second time (at 100 MB/s,
  about 11 minutes for 64 GB) while the person waits for Delete.
- **Why this is enough for a swap.** Two photos of one camera can share name
  and size (uncompressed raws are all one size), and on FAT, which keeps dates
  to 2 s, now and then the date. The volume UUID, which FAT derives from the
  serial number written when a card is formatted, tells the cards apart. If a
  camera gave two cards one serial number, size and date would have to match
  as well.
- **Not the file's identifier.** Two FAT32 images gave their first file the same
  number, and one image gave its file another identifier at every mount.
- **A card without a UUID** that is put back counts as another card and is kept.

**When the card is pulled, the question stays.** Withdrawing it would leave
someone whose card slipped out with no way to clear it: the library app never
offers those photos again. The question keeps its own source, so its title
names the card it was asked for (before, it took the name of whatever was
chosen since, and with nothing chosen its buttons did nothing). The case of a
closed import window is the same state: the question is kept until a window
shows it.

**At Delete the source's volume is checked first** (`SourceVolume.of` for the
card or folder). It gives nothing for a path that isn't there, and the volume a
folder lies on for a folder, so a folder that was removed or renamed counts as
gone. Only if it is the volume that was imported are the files checked one by
one.

| At Delete | Result | Test |
| --- | --- | --- |
| Another card, with the same file names or others | nothing deleted; "No files were deleted. “CAMERA” was removed or replaced after the import." | `deleteAfterTheSourceWentAway` |
| No card; the imported folder removed or renamed | the same | the same test |
| The same card, put back | deleted (and ejected, with that option) | the same test |
| A file edited or replaced, on the same volume | kept, "… no longer match what was copied …"; the others deleted | `aSourceThatChangedAfterItsCopyIsNotDeleted`, `deleteAfterTheSourceWentAway` |
| A file replaced while it was being copied | the same | `aSourceReplacedWhileItIsCopiedIsNotDeleted` |
| A file already gone, its card or folder still there | "could not be deleted"; the others deleted | `aSourceThatChangedAfterItsCopyIsNotDeleted` |
| Nothing changed | deleted, no alert | the existing deletion tests |

The model test runs in both apps' variants; its other card is a folder said to
be on another volume. Below the model, `deleteSources` itself keeps every file
of another card, with the same names, sizes and dates, on two real FAT32
images: `aCardPutInPlaceOfTheImportedOneIsNotTouched`.

**Run in both bundled apps** with FAT32 images named CAMERA with 3 photos each,
"Delete originals" and "Eject" on; the images were changed while the question
waited, and the question's own Delete button was pressed.

| Card at Delete, in each app | Result |
| --- | --- |
| Another card with the same file names | D11's sentence; its 3 photos there, still mounted |
| Another card with other file names | the same |
| None | D11's sentence |
| The same card, put back | its 3 photos deleted, no alert, ejected |

An earlier run had the library app's import window closed: no question was on
screen until the second card went in and opened the window, as the reviewer had
read. The question then was still the first card's, and nothing was deleted.

These runs found a fault of this fix, now corrected: the kept source's URL
still meant the mount from before the pull, so a card put back was not ejected
(4 of 4 runs, none since). It has no unit test; ejecting needs a real volume.

"Eject when done" now leaves a card alone that isn't the one imported, and a
pulled card no longer gives "could not be ejected".

## Tests

27 new tests in `CopyImportTests` and 10 in `CardImportModelTests` (new file).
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

C7, with the check before deletion taken out: the card test, the edited and
replaced files, and the model's swap in both apps' variants fail (10 issues).
With only the volume left out of the comparison, the card test still fails.
With the question depending on the chosen source, as before, the model test
for a pulled card fails. A removed file and the card put back pass either way.
These runs were made before D11.

C9 and D11, in a scratch copy of the code: with the facts read after the copy,
`aSourceReplacedWhileItIsCopiedIsNotDeleted` fails (the replaced photo is
deleted). With the volume check at Delete taken out, `deleteAfterTheSourceWentAway`
fails in its four cases where the source is gone or another, in both variants
(8 issues). The change during the copy is made from the progress callback, once
the bytes are read; no sleep.

C5, C6, D6 and D8 were taken out together: the two-mount test fails for its
five combinations that keep the file (15 issues), and four model tests fail
(two for D6, one each for C6 and D8). `oneFileIsNeverTwo` pins the helper and
was not run against a broken one. D8's alert taken out alone fails its in-place case. The
three combinations that offer the file pass either way; they pin that the rule
isn't wider than needed.

Structure, for determinism: Stop, the pulled card and the failing catalog are
triggered from the importer's own progress callback, on its task, at a named
file. No sleeps or clocks.

## Runs

| Run | Result |
| --- | --- |
| Baseline `swift build` at `06ace366` | clean |
| `swift test`, full, with C11 and `develop` (#396, #400) merged in (`53df8b12`) | 2,306 tests in 280 suites and 116 in 19, passed, 1 known issue (#346), no retry |
| `Scripts/test-app.sh` | 9 passed, 0 failed |
| Xcode 26.3 (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`) | Build complete, exit 0 |
| `Scripts/build-app.sh all` | both bundles and their Help Books built, again with C11 (`53df8b12`); each book holds only its own variant of the Import options text |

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

No `.partial` file was left in any of them (the runs above the last review round
were not repeated for it, apart from the mount run under C5).

Cost of cataloging per file: at most 1.4 ms (2,000 files of 200 KB, 3.7 to
4.1 s with the catalog step and 1.3 s with none at all).

## Known limits

- If Stop and Quit takes more than 10 s, preset sidecars not yet written are
  skipped; the metadata is in the library.
- A left-out file whose folder template gives it a folder of its own (`{name}`
  in the folder) leaves that folder empty.
- A file that conflicts with a path the library knows is reported as not
  copied each time, until the naming changes or that photo is removed.
- In the standalone importer, importing a card to a network drive again leaves
  the files already there on the card (C5).
- In the standalone importer, an error at the moment of Stop and Quit is shown
  nowhere; single files that failed are only in the system log. The designer's
  judgment: nothing is deleted then, and the next import copies what is
  missing and reports a failure that happens again.
- FAT32 keeps local time, which macOS converts with the Mac's current offset. If
  the time zone or daylight saving time changes while the card is out and the
  question is up, all dates on it shift: every file is kept, with "… no longer
  match what was copied …" (C10).
- A card without a UUID (serial number 0) that is put back can't be told from
  another card: nothing is deleted, with "… was removed or replaced …".
- An edit made while the question is up that keeps a file's size and its exact
  date is not noticed, and the file is deleted; its copy is the version before
  the edit (C7).

- In the standalone importer, a full destination disk still moves the counter on
  when the import ends with files that didn't fit, so importing the card again
  with `{counter}` names copies the first ones again. As before.

## Open manual checks

- M1: the subtitle is not cut off at the window's default size.
- M2: the question before deleting reads as one message.
- M3: the two Help Books show their own variant of the text, also at the end of
  the Import options paragraph, never both.
- M4: nothing to delete, in both apps: one alert with both sentences, no
  question, the subtitle "Imported 3 files", the files still there.
- M5: the longest question, in the library app: source and destination the same
  folder, no subfolder template, `{name}`, one photo, a second copy of it, and
  another photo in a subfolder.
- M6: a real card, either app, with "Delete originals" on; stop at the question
  each time.
  - (a) Put in another card of the same camera with the same volume name and
    press Delete: "No files were deleted. “CAMERA” was removed or replaced after
    the import.", and nothing is gone from that card.
  - (b) Pull the card and press Delete with the slot empty: the same sentence.
  - (c) Pull it, put it back and press Delete: no alert, the files are deleted,
    and the card is ejected with that option on.
  - (d) With the card in, change one file on it in the Finder or an editor, then
    press Delete: "1 file no longer matches what was copied and was not
    deleted.", and only that file is left.

## Open questions, for the owner

- **Is C5's price acceptable?** Mostly the standalone importer's: after a
  stopped import from a card to a network drive, the files already there stay
  on the card when it is run again. In the library app they stay on any drive,
  as before.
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
> the file found there: when the two are on different volumes and at least one
> is a network drive, a file already at the destination is taken for the source.
> The cost is mostly the standalone importer's: a card imported again to a
> network drive after a Stop keeps the files copied the first time. (The library
> app leaves those on the card on any drive, because they are in the library.)
> The question before deleting, or an alert when there is nothing to delete,
> gives the number of files already in place. Before each deletion the file's size,
> date and volume are compared with what was copied, so a changed file, or
> another card in the imported one's place, is left alone; when the imported
> card or folder is gone, nothing is deleted. The standalone importer treats
> duplicates the same way within one import.

`CLAUDE.md`, "Copying imports", could add: "each shot is cataloged as soon as
it is in place, outside the import's cancellation; a source is deleted only
while its size, date and volume are those of the file that was verified".

## README

Nothing.
