# Publish runs lost on a crash, and catalog read errors: code review

Owner: code-reviewer. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`. First pass, issue #400.
Reviewed: `bug/publish-run-journal`, `06ace366`..`c734b702`. Build and tests: clean; full `swift test` 2,247 + 100 passed,
1 known issue (#346).

## Verdict

**Back to the engineer.** The journal works: in every crash, Stop and lost-answer ordering checked, a finished upload is
found and not sent again, and nothing is sent unless its row was committed. No Must finding. Four Should findings, all
small: a lookup that can take another account's photo (C1), a Stop that changes the catalog's sync setting for the rest of
the session (C2), a changed metadata level that is ignored without saying so (C3), and a failed lookup that loses its
reason (C4).

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should | `PublishJob.swift:748`, `ImmichPublishing.swift:401`, `RemoteUploadAttempts.swift:70` | The account is known only with stacking on (`PublishModel.swift:946`, `readsAccount: stacking`). With it off, `ownerID` is nil and any owner's asset matches; the search also lists partners shown in the timeline (publishing-engine `status.md`, item 6). Attempts are kept by address, not account, and two connections, or a changed key, can share one address. | Probe, stacking off, only a partner's asset has the checksum: the photo is accepted as "duplicate", check usable, and never sent to this account. With stacking on the same case sends it. By reading: publishing to account B while an attempt for account A is left, with no partner sharing, reads "absent" and deletes A's attempt, so A can get a second copy. | The ruling; the protocol's own comment "another's asset is never taken" |
| C2 | Should | `RemoteUploadAttempts.swift:55-58` | The write runs in the run's task. When a Stop lands in it, GRDB refuses the `defer`'s `PRAGMA synchronous = 1` with `CancellationError`, and `try?` drops that. The next call then reads FULL as the value to restore. | Probe on a catalog file: `synchronous` was 2 instead of 1 after 354 cancelled calls. Every catalog commit is then synced until the app quits (slower, no data loss). Making the write outside the run's task, as `ItemContext.record` does, avoids it. It needs a test that cancels. | Swift 6 concurrency: cancellation; the comment "only the attempt's own commit is synced" |
| C3 | Should | `PublishJob.swift:766`, `docs/USER_GUIDE.md:2042`, `status.md` "What remains" 3 | `pictureDigest` leaves the metadata level out, so a changed level counts as the same picture. `status.md` and the code comment say changed file settings are sent. The guide says only that an edited photo is sent, and that Retry Failed "uploads no photo twice", without the remaining cases. | Probe: sent at All, answer lost, published again at None: "already on the server", nothing sent. A person who changed to No location is not told that the copy there still has its location. Correct the guide and `status.md`; the behavior is Q1. | Guide in step with behavior |
| C4 | Should | `PublishJob.swift:751-754`, `862-872` | Any lookup failure becomes `.uploadInterrupted`; its cause is neither shown nor logged. An upload the server refused with a 4xx also keeps its attempt, so it depends on the lookup too. | Probe: upload refused with 400, then the search refused with 400 on three retries: always "the upload didn't finish", no upload tried. Over the 50,000 cap, Retry Failed is offered and can never succeed, with no clue why. Log the cause at least, and drop the attempt on a definite refusal. | Errors a person would care about |
| C5 | Nit | `RemoteUploadAttempts.swift:57` | `synchronous = FULL` without `fullfsync` (read as 0 on the catalog's connection) uses `fsync`, which on macOS need not empty the drive's cache. `CatalogFile.flush` uses `F_FULLFSYNC` for this reason. | A power cut just after the send could lose the row. Add `PRAGMA fullfsync` for this write, or soften the comment and `status.md`. Not reproduced. | |
| C6 | Nit | `RemotePublications.swift:148` | `hasRecordsOrLinks` does not count attempts. | A first publish ends with only an attempt; editing the server's address shows no warning, and the next publish sends the file again. | #300, R26 |
| C7 | Nit | `PublishModel.swift:1335` | Stale comment: "A catalog that can't be read leaves nothing out, as the job does." The job now sends nothing then. | Misleads the next reader. | |

## Questions

- **Q1 (owner).** When only the metadata level changed since the lost upload, should the photo be kept as it is (now) or
  sent again? Sending leaves two copies, and the first still has its location. Suggested: keep, and say so in the guide.
- **Q2 (owner, known limit).** A photo edited since is sent without the Skip or New Copy question, which a recorded photo
  always gets, edited or not. The upload is not known when the question is asked. Acceptable without new UI.
- **Q3 (owner, known limit).** Apple Photos keeps the window between Photos accepting a photo and its record. Add-only
  access can't close it, but the ruling reads as covering every publish, so the owner should hear it at sign-off.

Remaining cases 1 and 2 in `status.md` (date changed or photo locked on the server; server still taking in the file) are
acceptable as known limits.

## Checked and fine

- **Orderings.** Crash before the row: nothing sent. Row, then crash, Stop, cut connection or the 10 s wait running out:
  the row stays and the next publish asks. Answer, then a failed record: the row stays. Record and row removal share one
  transaction. There is one call to `destination.upload`, after `beginUploadAttempt`. Retries within a run send the same
  bytes, which the server answers "duplicate".
- **Lookup.** SHA-1 of the rendered file in base64, as Immich lists uploads; external-library assets are left out. The
  26-hour window covers offsets up to 14 hours. Immich's search includes trashed assets unless filtered (immich-import
  `status.md`). Unreachable, 429 and 502 to 504 are retried and then stop the run; nothing is sent on any failure.
- **Allowlist.** `ImmichAPI.swift` is unchanged; no write, update or delete was added. The body holds dates, order, size
  and cursor only.
- **Rows.** They go with a removed photo (cascade). Rows for a removed server or an old address stay, unused, and apply
  again at the same address, as publication records do.
- **Migration v19.** Adds one table with generic names and an index on `versionId`; no earlier migration was edited. The
  test opens a v18 file through `LibraryOpening`, with the backup made first. `CLAUDE.md` was not edited; the text proposed
  for its table list is right.
- **Bug 2.** No `try?` on a catalog read is left in either job. A failed read keeps the photo in Retry Failed. Only
  `SystemPhotoLibrary.swift` imports `Photos`, and nothing there reads the library.
- **Secrets.** The key is in no new column, log line or error.
- **Tests.** With `develop`'s two job files in a scratch copy, 13 of 17 fail and the 4 named in `status.md` pass.
  `crashAfterUpload` proves its claim by request count: one upload request after the crash, more than one on the old job.
- **`PublishModel.retryJob`.** No test needed before merge: five lines, and a nil job already means "called off".

## What was run

| Run | Result |
|---|---|
| Publish, Apple Photos, catalog, localization and branding suites | 174 passed |
| Full `swift test`, once | 2,247 + 100 passed, 1 known issue (#346) |
| `PublishInterruptionTests`, 20 more times | 20 of 20 (rules out a flake above about 15%; no determinism claim is made) |
| The same suite on `develop`'s job files (scratch copy) | 13 failed, 4 passed |
| Five probe tests (scratch copy, not committed) | C1 to C4 as described |

Not verified: a real Immich server (the live test was not run), a real power cut, the Xcode 26.3 build, the app itself.

## Not filed

- The search pages by offset with no tie-breaker: with over 1,000 photos in the window and equal dates, one could be missed.
- `PublishModel.choose` still uses `try?` on its reads (also in `status.md`).
- A retry called off because the folder map can't be read says nothing on screen, as an unreadable check already does.

## Follow-up

None yet.
