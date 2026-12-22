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

None yet.
