# A stopped card import, and duplicates in one import: code review

Owner: code-reviewer. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/card-import-cancel-uncatalogued`, `06ace366`..`f86d7f20`.
Build and tests: build clean; full `swift test` passed, 2,240 tests in 277
suites and 102 in 18, 1 known issue (#346), 2 min 41 s, no hang.

## Verdict

Back to the engineer, for C2: a small fix. The fix for #398 itself holds. At
every point where I stopped an import or made the catalog fail, the files on
disk, the catalog rows and the counts agreed.

C1 is a data loss that is already on `develop`, in lines this branch rewrites.
The owner should hear of it now and say whether it is fixed here.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C1 | Must (already on `develop`; the owner decides where) | `Sources/PhotoCore/CardImport/CopyImporter.swift:436`, `:283` | A source file that is itself the file at the destination counts as "already at the destination", so it is offered for deletion as verified. No copy of it exists. | Import a folder of photos the library doesn't have yet, lying where the destination and templates would put them, with "Delete originals" on. Example: the importer app filled `~/Pictures/2024/2024-05-01`, then the library app imports that folder with the same destination and templates. The question says "Every one of them was copied and checked"; Delete removes the only copy, and the catalog keeps a row for a missing file. Shown with and without a catalog, and through a symbolic link; the same on `develop`'s importer. | Copying imports: only verified copies' sources may be deleted |
| C2 | Must | `Sources/PhotoUI/Import/CardImportModel.swift:478` | The counter now goes on after a Stop in the standalone importer too. It has no catalog, so it relied on getting the same names again to see what it had already copied. | Importer, `{counter:3}`: Stop after the first 3 files, then import the same card again. Now the 3 are copied a second time under new numbers: 9 files, 6 distinct. With the counter left alone, as on `develop`: 6 files, 3 of them found in place. On a large card, everything copied before the Stop is doubled. | Regression |
| C3 | Nit | `Sources/PhotoCore/CardImport/CopyImporter.swift:325` | When another import catalogs the same content between `isKnown` and the insert, the copy always stays, also when the catalog's row is for a file elsewhere. No test reaches this branch. | A folder add catalogs `Other/x.DNG` while the pair's JPEG is being copied: `b.DNG` stays on disk with no row, and the summary counts it as not copied. Nothing is lost. It needs two imports of the same content within one shot's copy. | "No copy is left that the catalog does not know" |
| C4 | Nit | `Sources/PhotoUI/Import/CardImportModel.swift:505`, `:508` | The importer's quit question calls `filesDone` "Files copied and checked so far", which now includes left-out duplicates. The comment "the app quits before the copy reports" is no longer true either: the new wait lets the "Import cancelled" alert be set first. | A photo and its duplicate done, then ⌘Q: "2 of N" copied and checked, with 1 on disk. | Counts match the disk |

Suggested directions:

- **C1:** compare `fileResourceIdentifierKey` of the source and the
  destination. The same file is cataloged and counted as before but never goes
  into `verifiedSources`. Add a test with and without a catalog.
- **C2:** when `copiesOnly`, leave `counter` alone after an import that ended
  early. The cost is `0001-1` names if a different card comes next, as before
  this branch; nothing is copied twice. Add a model test that stops and imports
  again without a library.
- **C3:** remove the copy only if the catalog's row for that hash is at another
  path; otherwise keep it. Or drop this and soften the SCOPE sentence.

## Questions

**May a left-out duplicate be deleted with the originals?** What is built,
keeping it, is the safe answer and I would not change it. `isKnown` trusts the
catalog's row and doesn't check that the row's file still exists, so for
content the library already had, the file on the card may be the only one left.

## What I ran

Probes ran in a scratch copy of the tree; this worktree's sources were never
changed.

| Check | Result |
| --- | --- |
| Stop at each of the 33 progress reports, and the catalog failing from each, with `{counter:3}` and with `{name}` (132 runs), then import again | Disk, rows, `imported` and `verifiedSources` agreed after both imports; 6 of 6 files, no `-1` name, no `.partial` |
| 250 imports into a catalog on disk, cancelled from outside at 0 to 25 ms | 102 were stopped, 91 of them with something imported; the same checks held in all 250 |
| The new tests against `develop`'s `CopyImporter` and `SourceScanner` behind a wrapper | All 14 fail, 41 issues, as `status.md` says |
| Catalog step run inside the cancelled task | The three Stop tests fail, as `status.md` says |
| Pair shielding and both removals of copies taken out | The pair, failed-write, path-clash and model counter tests fail |
| One pair's insert and lookup (debug build) | 1.0 ms in an empty catalog, 1.6 ms with 100,000 masters |

About the wrapper: it can't return the result so far, so expectations on
`end.result` fail for that reason alone. Every one of the 14 also fails on
something the old code did return, or on the disk or the catalog.

Determinism: the importer tests trigger the Stop, the failure and the pulled
card from the progress callback, which runs synchronously on the import's own
task at a named file, with a folder and catalog of their own. That structure is
the evidence; no run count is claimed.

## Checked and fine

- **Deletion:** a source gets into `verifiedSources` only after its shot is
  cataloged. Left-out duplicates, copies taken away again and interrupted runs
  never offer anything for deletion. C1 is the one exception.
- **Removing copies:** only files this import moved into place (`isNew`) are
  removed, so a file found there already is never touched.
- **Staging:** the copy is verified under its hidden name, then moved.
  `moveItem` refuses an existing destination. A `.partial` left by a crash is
  skipped by the scanner as a hidden file and is not swept, as before.
- **Outside the cancellation:** an unstructured `Task` awaited by the import,
  holding the catalog strongly. No isolation problem.
- **The 10 s wait:** when it runs out, the app quits. A Stop takes effect
  within one 4 MB chunk, except in a pair's second file, so that needs a
  stalled disk or many preset sidecars.
- **Duplicates:** hashed while the hidden copy is written and dropped before it
  gets a name. A copy that failed doesn't make a later identical file a
  duplicate. Zero-byte files behave as any other content.
- **Pairs:** a half left out during the copy can't pair with a wrong RAW,
  because the free name was chosen for both files.
- **Preset sidecars:** existing ones are left alone, after a Stop too.
- **Strings and guide:** the plural entry is right, and the guide paragraph
  is accurate and renders as one paragraph in both Help Books.

## Not verified

- A crash or force quit in the middle of a shot. By reading: at most that
  shot's files are uncataloged, and the next import finds them in place.
- A Stop during the read-back has no test of its own. The random stops may have
  hit it, but I can't show that they did.
- The apps on screen, a pulled card and `Scripts/test-app.sh`: left to
  qa-tester.

## Not filed

- `{seq}` starts at 1 again after a Stop, so the rest of the card gets `001-1`
  names. As before, and `{seq}` is defined per import.
- A file found at the destination is compared through the file cache, not read
  around it. As before.
- An import that ends early doesn't list files that had failed before that.
  As before.

## Follow-up

See **Second pass**.

## Second pass

Owner: code-reviewer (a fresh one). Date: 2026-12-22.
Reviewed: `cc8f4fcd`..`691602aa`, with the whole branch for context.

**Verdict: back to the engineer, for C5.** C1 is fixed wherever the two paths
are on one volume. It still deletes the only copy when the same file is
reached through two mounts. Everything else holds.

### First-pass findings

| # | State |
| --- | --- |
| C1 | Fixed (`067fb691`), except across two mounts: C5 |
| C2 | Fixed (`bb4958e9`) |
| C3 | Withdrawn; agreed to drop. The row may be for that very file, so removing it risks a master. Keeping it loses nothing |
| C4 | Fixed (`bb4958e9`) |

### New findings

| # | Severity | Where | Finding | Failure |
| --- | --- | --- | --- | --- |
| C5 | Must (already on `develop`; the rest of C1) | `Sources/PhotoCore/CardImport/CopyImporter.swift:291`, `Sources/PhotoCore/Import/SameFile.swift` | The file identifier includes the mount. One file seen through two mounts compares as "different", so it is offered for deletion. | Source: a folder on a network mount. Destination: the same folder by its local path, or through a second share. "Delete originals" on. Run with a folder served over WebDAV and mounted: 2 files found in place, both offered, and deleting them left the folder empty. The likely real case is a NAS whose folder is reachable through two shares, or a Mac's own shared folder. |
| C6 | Nit | `Sources/PhotoUI/Import/CardImportModel.swift:467` | A pulled card doesn't end the import early: each unreadable file counts as failed, and the import finishes. So the importer's counter goes on, and C2's doubling is still there by this route. As on `develop`; nothing is lost. | Importer, `{counter:3}`, 4 photos, the last 2 unreadable: `001`, `002`. Card back, import again: `005` to `008`, so the first 2 are there twice. |

**C5, suggested direction.** Where a file is found in place, also treat it as
the source when the two are on different volumes and either volume is not local
(`volumeIsLocalKey`; it was false for the mount in my run). The price: when a
stopped import from a card to a NAS is run again, the files already in place
are kept on the card instead of offered. The status table and the SCOPE text
should say so. Put the volume facts behind a small function, so the rule can be
tested without a mount.

**C6** may be dropped. Leaving the counter alone after any failure would give
`001-1` names when the originals that did copy have been deleted.

### The questions asked

- **Is that the only place?** Yes. `verifiedSources` is appended to in one
  line, and `deleteSources` is called from one place, for both apps. An
  interrupted import never offers anything. Sidecars are neither copied nor
  deleted. A new copy is moved to a name that must be free, so it is another
  file.
- **Which way can the identifier fail?** Two mounts give a false "different",
  which is the unsafe way (C5). Reuse of an identifier gives a false "same",
  which only keeps a file.
- **`photocli render --out`:** unchanged. The helper's body is the same and
  "can't compare" still means "different".
- **No alert after Stop and Quit:** right. In the library app it only skips a
  message and an Activity row in an app that is about to quit; the catalog and
  the counter are already saved.
- **Counts:** the summary and the question match the disk and the catalog. The
  alerts for an early end give no numbers.
- **The proposed sentence for files already in the destination:** worth
  adding, not required for safety in the app. Without it, someone who asked
  for the originals to be deleted reads "Imported 3 files", sees them still
  there, and may delete them by hand; they are the only copies. The case where
  no question appears matters most.

### What I ran

In a scratch copy; this worktree's sources and tests were not changed.

| Check | Result |
| --- | --- |
| 2,000 random folder trees, two imports each, deleting everything offered: source inside destination and the reverse, linked folders and files, hard links, names differing in case, pairs, equal content, with and without a catalog, about half of them stopped at a random point (what an interrupted import had verified was deleted too) | 5,390 files deleted; no content lost, no row without its file, no `.partial` |
| The same with C1's check taken out (300 trees) | 23 losses, so the check above does find them |
| C1's tests with its check taken out; "can't compare" answered "different" | All 7 fail; `aSourceThatCannotBeComparedIsNotDeletable` fails |
| File identity on FAT32, exFAT, HFS+ and APFS images | Same for another case and through a link; different for another file. On APFS also same through `/private` and `/System/Volumes/Data` and for a hard link, different for a clone |
| A real Stop in the model after 1, 3 and 5 files, then import again; 8 files with 2 pairs; `{counter:3}` and `{seq:3}`; both apps | 8 distinct files every time. The importer's counter stayed at 1; the library app's went on |
| C2's fix taken out | `theImporterFindsWhatAnEndedImportCopied` and my Stop check fail |
| "Can't compare" answered "same" in `RenderCommands` | Render tests fail |
| Full `swift test` in the copy | 2,247 tests in 277 suites and 105 in 18; 1 known issue (#346) and 1 failure that comes from the copy: a Help Book test asks git what is ignored, and the copy has no repository. That suite passes in this worktree (26 tests). No hang |

### Not verified

- C5 on a real SMB or NFS share; it was shown with WebDAV.
- The apps on screen, `Scripts/test-app.sh` and a real pulled card: left to
  qa-tester.
- Stop and Quit during the very last file with "Delete originals" on: by
  reading, the import then ends normally, and the deletion question may come up
  while the app is quitting. Nothing is deleted without an answer.

## Third pass

Owner: code-reviewer (a fresh one). Date: 2026-12-22.
Reviewed: `81289c31`..`9ce0c6c7`, with the whole branch for context.

**Verdict: ready for QA.** C5 and C6 are fixed. One new data loss, C7, is
already on `develop`, in the deletion question's own code, which this branch
does not change. The owner should hear of it now and say whether it is fixed
here (then: engineer, a short second pass, QA) or in an issue of its own.

### Earlier findings

| # | State |
| --- | --- |
| C5 | Fixed (`6c9d4bfc`) |
| C6 | Fixed (`6c9d4bfc`), for a pulled card. No name can be reused over a file: a name is taken only if free or if the same content is there, and the move refuses an existing file |

### New findings

| # | Severity | Where | Finding | Failure |
| --- | --- | --- | --- | --- |
| C7 | Must (already on `develop`; the owner decides where) | `Sources/PhotoUI/Import/CardImportModel.swift:523`, `Sources/PhotoCore/CardImport/CopyImporter.swift:391` | The deletion question holds paths only. It stays when the card is pulled, and **Delete** then removes whatever has those paths. | Card A is imported with "Delete originals" on and the question is left up. A is pulled and card B, with the same volume name and file names, goes in. The question now names card B. Delete removed all 3 of B's photos, never copied, with no message. Run in the model with two FAT32 images, calling what the mount notifications call. Two cards from one camera model have one volume name, and file numbers repeat. |
| C8 | Nit | `docs/USER_GUIDE.md:85` | The new guide sentence is right for a card and a network drive, but too wide in two places. (1) With source and destination on the *same* network drive, files are compared and can be deleted. (2) In the library app, importing again after **Stop** never offers the earlier files, on a local drive either: they are in the library. | A library app reader concludes that with a local destination a second import deletes the rest from the card. It offered 2 of 4; the importer offered 4 of 4. |

**C7, suggested direction.** Just before removing a file, compare its size and
modification date with what was imported (`SourceFile` has both). One that
differs is kept and counted in "could not be deleted". Dropping the question
when its source unmounts is a good addition, not a replacement. Test: replace
the files while the question is pending, then confirm.

**C8** could be: "When only one of the two is on a network drive, or they are
on two different ones, …", with the example in the importer's variant only.
The words are the designer's.

### The questions asked

- **Every way to `verifiedSources`:** still one line. The rule covers every
  file found in place. A file copied in this run doesn't go through it.
- **Two network mounts, one share mounted twice, a link into a mount:** kept,
  on real mounts. Volume facts are read from the resolved path.
- **A destination that doesn't exist yet:** it is then a new copy.
- **A volume that goes away mid-import:** if facts or identifiers can't be
  read, the file is kept. Facts are read after the content was compared. A
  different share mounted at the same path in between is not covered; I see no
  realistic way to it.
- **What counts as local:** seen here: APFS, a FAT32 image and iCloud Drive's
  folder are local, WebDAV is not. By their documented mount flag, SMB, NFS and
  AFP are not; not checked. USB disks, real cards, Time Machine and other cloud
  folders: not checked.
- **A file system that calls itself local but shows another folder:** an
  acceptable limit. It takes a FUSE mount with a "local" option, and the
  original's own folder as destination. The paths macOS itself doubles
  (`/System/Volumes/Data`) are handled. I know no cheap test for the rest.
- **The cost:** confirmed, on real mounts. Card to network drive, second run:
  2 found in place and kept, 2 copied and offered. Card to local disk: all 4
  offered. The cost is the importer's; in the library app the earlier files
  are in the library and stay on the card whatever the drive.
- **The narrower rules rejected:** agreed, all four.
- **D6 counts:** right. In every import run, offered plus kept equals
  imported.
- **D8:** right, and nothing `develop` showed is lost. There, the importer quit
  without waiting, and the library app raised the alert as it quit. A copy that
  failed is never offered for deletion, so its original stays. In the importer
  an error in that moment is not shown anywhere; single failed files are in the
  system log.

### What I ran

Probes and changed code ran in a scratch copy.

| Check | Result |
| --- | --- |
| A folder served over WebDAV and mounted twice through two addresses. 1,410 random imports from and to: the local path, both mounts, a link into one, and (1,250 of them) `/System/Volumes/Data`. Everything offered was deleted | 2,095 files deleted, 328 of 346 found in place kept, no content lost |
| 250 of the same with C5's rule replaced by C1's check | 29 contents lost, so the check above does find them |
| Import 2 of 4, then all 4: FAT32 image and local folder, to local disk and both mounts | As under "The cost" |
| C7's swap | Card B emptied |
| C5, C6, D6 and D8 taken out together | `twoMountsMayShowOneFileUnlessBothAreLocal` fails (15 issues), and the C6, D6 and D8 model tests fail (1 each) |
| Full `swift test` in this worktree | 2,249 tests in 277 suites and 108 in 18, passed; 1 known issue (#346); no hang, no retry |

Determinism of the new tests: by structure. Mounts are passed in, the card is
removed before the import starts, and the one shared flag (`allowsQuit`) is set
only in a serialized suite, the only one that makes this model run.

All mounts, images and the web server were removed.

### Not verified

- A real SMB, NFS or AFP server.
- C7 on screen: that the alert is still up after the swap is by reading (its
  state is). With the library app's import window closed during the copy, the
  question should first appear when the next card opens the window, which would
  make C7 likelier; also by reading.
- The apps on screen and `Scripts/test-app.sh`: left to qa-tester.

### Not filed

- If the app doesn't quit after Stop and Quit (AppKit refuses while a sheet is
  up, and one could be opened during the 10 s wait), `allowsQuit` stays set and
  this window's alerts and deletion question stay off until it is restarted.
  Nothing is deleted. By reading, and remote.
- The pulled-card check asks the file system on the main thread, so a stalled
  network source could hold the window for a moment, only after failures.
- A server import's failure alert isn't held back on Stop and Quit. As before.

### Proposed issue, if C7 is not fixed here

- **Title:** Delete originals can delete another card's photos after a card swap
- **Type:** Bug
- **Body:** Import a card with "Delete originals" on and leave the question up.
  Pull the card and insert another with the same volume name and file names.
  Delete removes the second card's files, which were never copied. Expected:
  only files that are still the ones imported are deleted.
- **Why:** lost originals, on `develop` today.

## Fourth pass

Owner: code-reviewer (a fresh one). Date: 2026-12-22.
Reviewed: `e54a2ee6`..`8faa12b3`, with the whole branch for context.

**Verdict: ready for QA.** C7 is fixed: every swap I tried left the other
card's files alone. C9 asks for one test and no code change. Add it before QA;
it needs no further review pass.

### Earlier findings

| # | State |
| --- | --- |
| C7 | Fixed (`b6902172`, `9982275d`) |
| C8 | Fixed (`e54a2ee6`) |

### New findings

| # | Severity | Where | Finding | Failure |
| --- | --- | --- | --- | --- |
| C9 | Should (test only) | `Sources/PhotoCore/CardImport/CopyImporter.swift:241` | The facts must be read *before* the content, and no test holds that. The code is right today. | I moved the reading to after the copy: all the branch's tests pass, and a photo replaced while it was being copied is deleted, though only the earlier version was copied. |
| C10 | Nit | `status.md`, Known limits; the new sentence | FAT32 stores local time, and macOS converts it with the Mac's *current* offset from UTC. After a change of time zone or of daylight saving time, a card put back has other dates, so every file is kept. The alert then says they "are no longer the ones that were copied", which is untrue. The same happens to a card without a UUID. | Safe, but confusing. It takes a card pulled while the question is up and put back after the change. I moved the date on a FAT32 image by one hour: the file was kept and counted as changed. |

**C9, suggested test.** From the progress callback, when `currentName` is
`a.JPG` and `bytesDone` is above 0, write other bytes of the same length to the
source. Then `deleteSources` must keep it. No sleep is needed.

**C10, suggested direction.** Add a line to Known limits. If the designer wants
to change the sentence, "don't match what was copied" would be true in every
case. Don't loosen the date comparison for this.

### The questions asked

- **A change between the facts and the hash:** it makes the record older than
  the content, so the file is kept. That is the safe side. Reading the facts
  from the open file as well would add nothing: any later change shows at
  Delete, except one that keeps the size and the exact date (the known limit).
- **Every deletion path:** `deleteSources` is the only one that can reach a
  source, with one caller for both apps. It takes only `VerifiedSource`, which
  code outside PhotoCore can't make from a path. `CopyImporter`'s other
  removals are of its own new copies and hidden partial files.
- **Check and removal:** next to each other, file by file. Between them there
  is only the time of a system call or two.
- **A link or a folder at the path:** kept, and so is what is behind it. The
  link itself is examined, not its target. The scanner takes regular files only.
- **The volume:** two FAT32 images and two exFAT images named CAMERA had
  different UUIDs, and one of each kind, put back, kept its own. With serial number 0
  there is no UUID; the mount's identifier was then new at every mount, so
  neither another card nor the same one matches. Two images given one serial
  number had one UUID.
- **Is size and date enough for cards with one serial number?** Agreed. It
  would take the same file name, size and date to 2 s as well. A card cloned
  by imaging holds the same photos up to the cloning, and later ones differ in
  date. I could not check what serial numbers real cameras write.
- **The question stays when the card is pulled:** agreed. In the library app
  with the window closed it is held in the model with its own source, so the
  next card can't change what it is about.
- **Eject:** another card in the place stays mounted, and the card put back is
  ejected, in both apps' variants.
- **Earlier guarantees:** C1, C5, left-out duplicates and the counter are
  untouched by this change, and their tests pass. The sentences after Delete
  match what is left.
- **The tests:** as `status.md` says, also about the two cases that pass either
  way. The two-image test is skipped where `hdiutil` can't attach an image, and
  detaches in a `defer`. It mounts in its own temporary folder, hidden from the
  Finder, with no `DCIM` folder.
- **`Scripts/test-app.sh` and `DCIM`:** the script uses neither `DCIM` nor disk
  images, so there is nothing to find. Only the runs by hand in `status.md`
  used one. QA's own card images need `DCIM`, and will open the import window
  of any copy of the app that is running.
- **Strings:** both plural forms are right. The catalog is the one both apps
  share.

### What I ran

Probes and changed code ran in a scratch copy.

| Check | Result |
| --- | --- |
| The check before removal taken out | 10 issues in three tests, as `status.md` says |
| Only the volume left out | The two-image test fails (2 issues) |
| Facts read after the copy | The branch's tests pass; my probe loses the replaced photo (C9) |
| Source replaced or overwritten during the copy (same length); a link or a folder in its place at Delete | Kept, all four |
| UUIDs and identifiers of FAT32 and exFAT images: put back, serial 0, equal serials | As above |
| Delete and eject in the model on real FAT32 mounts, both variants, card A back or card B in its place | A: emptied and ejected. B: both files there, still mounted, the new sentence |
| Full `swift test` in this worktree | 2,251 tests in 277 suites and 109 in 18, passed; 1 known issue (#346); no hang, no retry |
| The three C7 tests, 10 more times | Passed every time |

Determinism of the new tests: by structure (each change is made between two
awaited steps). The ten runs are a check, not the evidence.

All images are detached.

### Not verified

- A real card, and a real change of time zone.
- The apps on screen and `Scripts/test-app.sh`: left to qa-tester.
- C7's sentence in the built apps; `status.md` records seeing it in both.

### Not filed

- At Delete nothing checks that the *copy* still exists. As before; the
  question can now wait longer, but someone would have to remove the copy
  themselves in between.
- In the library app, with the import window closed, nothing says that a
  question is waiting. As before.

## Fifth pass

Owner: code-reviewer (a fresh one). Date: 2026-12-22.
Reviewed: `7d092583`..`f427ce97` (`91e4206c` code and tests, `f427ce97` status).

**Verdict: ready for QA.** No new findings, so C11 is not used.

### Earlier findings

| # | State |
| --- | --- |
| C9 | Fixed (`91e4206c`), test only |
| C10 | Fixed: the sentence is true in every case, and Known limits names it |
| D11, D12, D13 | In the code, the catalog and the guide as `status.md` says |

### The questions asked

- **The new exit only skips.** It comes before `deleteSources`, which is
  unchanged and is still the only way to a source. A card swapped after the
  volume check still meets the check of each file.
- **Nothing is left behind.** The question is cleared before the check, so a
  second press does nothing, also with the first card back. The files were held
  only in the question; after it, `finish` uses the result for its counts, the
  project and the eject. A later import scans again and asks again.
- **Two unknown volumes are equal,** and the files are then checked one by one.
  Without a volume a file has no facts: unknown at Delete, it "could not be
  deleted"; unknown at the import, it is kept as changed. Nothing is deleted on
  a guess.
- **A folder still there** is on the same volume, so its files are checked one
  by one. One replaced by a folder of the same name on that volume keeps its
  files.
- **Eject:** another card stays mounted, and the same card put back is ejected.
- **Strictness:** the only change in `VerifiedSource.swift` is that `identity`
  went from private to internal. The comparison of size, date and volume is
  as it was.
- **The seam is honest.** `volumeOf` defaults to `SourceVolume.of`, and no
  source file sets it. It is internal to PhotoUI, so neither app can. PhotoUI
  can't make a `SourceVolume` either, since its initializer is internal to
  PhotoCore. If it did lie, the check of each file does not use it.
- **Strings:** compiled, both plural forms are right. The old sentence is gone
  from the sources, the catalog and the guide. The new one has its entry.
- **The guide** matches what the app does.
- **C9's test can't flake, by structure.** The progress callback runs inside
  the copy loop, after the photo's only chunk was read (chunks are 4 MB) and
  before its copy is in place. The replacement has the same size and a later
  date. There is no sleep. Ten more runs passed; they are a check, not the
  evidence.

### What I ran

Probes and changed code ran in a scratch copy.

| Check | Result |
| --- | --- |
| `CopyImportTests`, `CardImportModelTests`, `LocalizationTests` and the Help Book tests, in this worktree | 63 and 9 tests, passed; no retry. The two-image test ran, not skipped |
| The two changed tests, 10 more times | Passed every time |
| Facts read after the copy | `aSourceReplacedWhileItIsCopiedIsNotDeleted` fails: the replaced photo is deleted |
| The volume check at Delete taken out | `deleteAfterTheSourceWentAway` fails in its four cases, both variants (8 issues), as `status.md` says |
| The model with the real volume function on FAT32 images, both variants: no card, another card with the same or other names, the same card back | D11's sentence and nothing deleted for the first three; the last emptied and ejected, no alert |
| After the refused Delete, the first card back: Delete again, then import again | Nothing deleted. The importer asks a new question; the library app has the photos and offers none |
| The volume unknown both times; files the same, or replaced | Deleted; kept with D12's sentence |

All images are detached (`hdiutil info`).

### Not verified

- A full `swift test`: the engineer's run on `91e4206c` is in `status.md`.
- The apps on screen, `Scripts/test-app.sh`, and a real card: qa-tester, and M6.

## Sixth pass

Owner: code-reviewer (a fresh one). Date: 2026-12-22.
Reviewed: `40df482f`..`1f6b737c` (`7c08acc3` code and tests, `1f6b737c` status), the fix for QA's Q1.

**Verdict: back to the engineer for C11, then the QA recheck.** Q1 itself, a
pulled card, is fixed in every case I tried. C11 is the same fault for a
destination drive. It takes one line and one test, and needs no further review
pass if it is fixed as suggested.

### New findings

| # | Severity | Where | Finding | Failure |
| --- | --- | --- | --- | --- |
| C11 | Should | `Sources/PhotoCore/CardImport/CopyImporter.swift:303` | `status.md` and the comment on `wasCutOff` say that a destination that has gone holds the counter too. Only the *source's* volume is compared, and the errors of a lost destination are often not in `isLost`. `createFile` failing becomes "no permission" with no cause attached, and setting the date on the partial copy fails with "no such file". | Importer, RAW+JPEG, destination on a disk image, forced off during the last shot: `wasCutOff` is false and the counter moves on. With the drive back, the second import copies everything again: 6 or 7 files, 4 distinct, 12 of 12 (FAT32, exFAT and APFS, in `/Volumes` and on a folder). |

**C11, how likely and how bad.** Only the last shot counts. Earlier, the next
shot can't make its folder, the import ends early and the counter stays (seen
in `/Volumes`). Nothing is lost. `develop` always moves the counter on.

**C11, suggested fix.** Note `SourceVolume.of(options.destination)` when the
import begins and compare it at each failure, as for the source. With that line
in the copy, the same 12 cases gave 4 files, all distinct, and the 24 others
stayed right. A test can force a destination image off from the progress
callback during a pair's first file.

### The questions asked

- **How errors arrive:** `read` and `write` give a `POSIXError`. `FileHandle`
  and `FileManager` give a `CocoaError` with the POSIX one underneath, which
  `isLost` unwraps, at any depth. `NSURLErrorDomain` doesn't occur: only files are read.
- **A pulled card:** I saw `EIO` as well as `ENXIO` for the read under way, then
  "no such file", which the volume check catches. Both halves of the rule are
  needed, and tests hold each.
- **A network source that drops:** a WebDAV server killed part way was
  unmounted by the system (mounted with `-S`, which does that at once) and the
  import counted as cut off. By reading, a share that
  stays mounted relies on the error list. `ENETUNREACH` is not in it; I could
  not produce it.
- **A full destination:** `ENOSPC` arrives as such, and the counter moves on. No
  worse than `develop`, which always moves it. Including it would have been
  reasonable: importing again otherwise copies the first files again onto a
  disk that was just full. It would not be complete, since a small last file
  may still fit. Not required here; the known limit is stated correctly.
- **"Last file tried":** clear. Files are copied one at a time, in one loop, and
  a pair's two files in turn. A preset's sidecar is written to the destination
  and doesn't touch the flag. A Stop ends the import as interrupted, which
  keeps the importer's counter anyway; pressed during the last file's failure,
  the import ends normally and the flag decides.
- **What `wasCutOff` changes:** the importer's counter and nothing else. It is read
  in one place. Cataloging, `verifiedSources`, the counts, the texts and
  Activity don't use it, and `deleteSources` is not in the diff.
- **The case that can't be told apart:** nothing is overwritten. `freeNames`
  takes a name only if it is free or holds the same content, and the final move
  refuses an existing file. A clash shows as `0001-1`.
- **The library app:** agreed. It never reads the flag. The second import takes only
  the photos it doesn't have, and the gap in the numbers is as on `develop`.
- **The seams:** `openSource` and `makeImporter` are internal, and no source file
  sets them.
- **The tests can't flake on timing.** In `aCardForcedOffCutsTheImportOff` the
  progress callback waits for the detach before the import goes on. It detaches
  in a `defer`, has no `DCIM` folder and is skipped where `hdiutil` can't
  attach. The other two inject their errors. No sleeps. The evidence is this
  structure; ten more runs are a check.

### What I ran

Probes and changed code ran in a scratch copy.

| Check | Result |
| --- | --- |
| `CopyImportTests`, `CardImportModelTests`, in this worktree | 34 and 10 tests, passed; no retry |
| The three new tests, 10 more times | Passed every time, none skipped |
| The old folder check back | All three fail; the third in the importer's variant, as `status.md` says |
| Only the volume check, or only the error list | Tests fail both ways |
| Source image forced off at a fixed moment, put back, imported again (3 file systems, single files and pairs, `/Volumes` and a folder) | 18 of 18: every photo once |
| Source image forced off at a random moment, the import still running (APFS; on FAT32 and exFAT the import was always done first) | 15 of 15: every photo once. In 7 of them C11's line was in |
| Destination image forced off during the last shot | Single files 6 of 6 right; pairs 12 of 12 copied again (C11) |
| Full destination, FAT32 and APFS | `ENOSPC`, counter moves on |
| WebDAV server killed part way | Source: cut off |

All images are detached (`hdiutil info`), and the web server is stopped.

### Not verified

- A full `swift test`: the engineer's run on `7c08acc3` is in `status.md`.
- A real card or drive, and a real SMB, NFS or AFP server.
- The built apps and `Scripts/test-app.sh`: qa-tester.

### Not filed

- With "Delete originals" on, a card pulled part way, put back while the
  question is up and then cleared leaves the counter where it was, so the rest
  of the card gets `0001-1` names. The second pass named this cost; nothing is lost.
- A card that fails for a while and then reads its last file still moves the
  counter on. As before.

## Merge with develop after #401 (`9005a378`)

Owner: code-reviewer (a fresh one). Date: 2026-12-23.
Reviewed: the merge of `origin/develop` (`4bf04a52`, with #401) into this
branch (`71912907`), only where the two meet. The coordinator's full
`swift test`, both bundles and `Scripts/test-app.sh` were not repeated.

**Verdict: the merge is sound; the pull request can be opened.** One nit, in a
sentence of `SCOPE.md`, which can be dropped.

### New findings

| # | Severity | Where | Finding | Failure |
| --- | --- | --- | --- | --- |
| C12 | Nit | `docs/SCOPE.md`, "Deleting originals" ("nothing is deleted and one message says so") | True of the alert, no longer of Activity. Since #401 a source that is gone is an error, not an empty source, so the scan after the import adds a row. | Rename the source folder while the question is up, then Delete: one alert ("No files were deleted. …"), but two Activity warnings, the second "Could not read ren: The folder “ren” doesn’t exist." Both are true, and the grid now says why it is empty. "One alert says so" would be right. No code change needed. |

### The questions asked

- **Can the alerts hide one another?** No. The delete question, `alertText` and
  `serverAlert` are three states with an alert each. When two are set, the
  second comes up after the first is answered. Seen in both apps: another
  source with a locked folder chosen while the question is up; a folder locked
  while the question is up; a folder locked during the copy.
- **`pendingDeletion`:** the unreadable-folder alert neither sets nor clears it.
  With another source chosen meanwhile, the question still named the first
  folder, and Delete emptied only that one.
- **Is the question right after an unreadable folder?** Yes. What can't be read
  is never in the shots, so it is never copied, verified or offered. Files that
  become unreadable during the copy are failures and stay (12 files, 2 copied:
  the question said 2, and 10 stayed).
- **`wasCutOff` and the counter:** unchanged. The scan's list never reaches
  `CopyImporter`, and a refused permission is not in `isLost`. In the importer a
  folder locked during the copy moves the counter on, as "other failures" do.
- **Can #401 let a source be deleted that #398 keeps?** No. `CopyImporter`,
  `VerifiedSource` and `SameFile` are the same as before the merge. The scan
  gives the same file URLs; only the paths in the failure list are respelled.
  The path in the sort order, which decides which of two identical files is
  copied, survived the merge.
- **The hand-resolved debug line:** right for both sides. `.files.count` fits
  this branch's type and `serverAlert?.title` is #401's. If both alerts are
  waiting it prints `alertText`; `import alert` reads the sheet on screen.
  `Scripts/test-app.sh` doesn't use the import window. The QA scripts of both
  features print these fields and never `expect` them.
- **Strings:** valid JSON, no duplicate key. 2,128 keys in the base, 5 added
  here and 10 by #401: 2,143. No entry of either side is missing or changed.
- **Guide:** the import chapter reads in order (what can't be opened, choosing,
  Stop, duplicates, deleting), and its book markers are balanced.
- **`SCOPE.md` and `_inventory.md`:** both sides' edits are there. Nothing
  contradicts apart from C12.

### What I ran

Copies of the built development bundles with identifiers of their own, on
scratch libraries and folders.

| Check | Result |
| --- | --- |
| A folder with two photos, a copy of one in a subfolder and a locked subfolder, Delete originals on, both apps | The alert names the folder before the import. "Delete 2 files …? … 1 duplicate was not copied and is not deleted." The two are deleted; the duplicate and both files in the locked folder stay. "Imported 2 files. 1 duplicate was not copied." |
| Another source with a locked folder chosen while the question is up, both apps | Question first, then the alert; only the first source's 3 files deleted |
| A folder locked while the question is up, then Delete, both apps | "1 file could not be deleted …", then the unreadable-folder alert; the locked file stays |
| A folder locked during the copy: library app with Delete on, importer with `{counter:4}` | As above; both alerts shown, one after the other |
| The source folder renamed while the question is up, library app | Nothing deleted; C12 |
| `CopyImportTests`, `CardImportModelTests`, `UnreadableFolderTests`, `UnreadableSourceTests`, `ServerImportTextTests`, `LocalizationTests` | 42 and 14 tests, passed |

### Not verified

- A card (`DCIM`), a disk image or a network source: folders only. That a card
  mounting while the question is up behaves like a source chosen by the script
  is from the code (`refreshSources` sets the same property).
- "Eject when done" together with an unreadable folder: read, not run.
- The look of the alerts; and a server import, beyond its tests.

### Not filed

- When a folder becomes unreadable after its photos were copied, the second
  alert still says that what it lists "is left out of the import". It errs on
  the safe side, and #401 alone does the same.
