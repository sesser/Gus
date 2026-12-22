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

See **Second pass** below.

# Second pass

Date: 2026-12-22. A fresh reviewer. Reviewed: `7e5f8689`..`4f111c0d` closely, the whole branch for context. Build and tests:
clean; full `swift test` 2,255 + 103 passed, 1 known issue (#346).

## Verdict

**Back to the engineer, for two small fixes.** C1 to C7 are closed and the owner's C3 ruling is built as ruled. No Must
finding: no ordering sends a finished upload twice. Two Should findings in what the fixes added, each a line or two: the
new account read is the run's only request not tried again (C8), and the new log line can write a photo's caption, path
and location to the open log (C9). QA can follow once those are in.

## First-pass findings

| # | State | Commit | Checked |
|---|---|---|---|
| C1 | Fixed | `ca6de153` | The owner is compared whether or not stacking is on; an attempt for another account is neither used nor removed. `ImmichAPI.swift` is byte-identical to `origin/develop`. Tests fail with the owner check broken, and with the two account checks broken together |
| C2 | Fixed | `ca6de153` | The write is in a detached task that nothing cancels, and the `defer` runs on a throw too. The job awaits that task, so no write can land after the job has ended. `stoppedWhileWriting` fails with the write back in the caller's task |
| C3 | Fixed, as ruled | `c7810e40` | See **The kept-upload line** |
| C4 | Fixed | `ca6de153` | See **Refusals** and **Long lists** |
| C5 | Fixed | `ca6de153` | `fullfsync` is on for that one write and put back. No test fails without it, as `status.md` says |
| C6 | Fixed | `ca6de153` | By reading, and `stoppedWhileWriting` asserts it |
| C7 | Fixed | `ca6de153` | The comment is right |

## New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C8 | Should | `PublishJob.swift:140` | `destination.account()` is called once, not through `retrying`, unlike the run's other reads. One 503, 429 or dropped connection leaves the account unknown for the whole run. | Probe (stacking off, two retries allowed): photo a has a lost upload, `GET /users/me` answers 503 once. The run then reaches the server normally and uploads b, but holds a with "The server answered 503". Retry Failed gets past it. This is likely just when this fix matters, as a server comes back. Uploads lost in that run are also stored without an account, and such a row stays for as long as the server doesn't list its file. With the call put through `retrying` in a scratch copy, a is found and the suite passes. Add a test. | R22: requests are tried again |
| C9 | Should | `PublishCatalogReads.swift:72` | `CatalogReason.text` logs `String(describing: error)` as public. That is safe for `DatabaseError` (SQL with `?`, no values), but the publish reads can also throw GRDB's `RowDecodingError`, whose description holds the whole row and the statement's arguments. | Probe: with one unreadable date in `image`, the logged text has the photo's path, file name and caption, and the row's latitude and longitude columns. `develop` logged nothing here. The result line is safe, but reads "(GRDB.RowDecodingError error 1.)." Log the description publicly only for a `DatabaseError`; for anything else log the type, or leave it private as `lookupFailed` does. The key is in neither. | Nothing sensitive in logs |
| C10 | Nit | `status.md`, Decisions; `ImmichPublishing.swift` (`UploadedSearchLimits`) | "At most 350 requests" holds only for a server that never ends its list. When halves do end, the others are still read. | Probe with small limits: 254 requests where the claim gives 14. At the real limits the bound is 6,350, which takes about 3 million photos in two days. Correct the text; no code change needed. | |
| C11 | Nit | `PublishJob.swift:801` | The rule that an attempt with no account is kept when the server doesn't list its file has no test. | Changing it to remove such attempts leaves all 25 tests passing. That would drop account A's attempt when publishing to B. | Tests |

## What was pressed on

- **A key without `user.read`.** Publishes as on `develop`: one extra `GET /users/me` per run (not per photo), its 403
  neither shown nor a stop, then the same uploads. Only a photo with a lost upload whose checksum is listed is held, and
  its line quotes the server naming `user.read`, which can be acted on.
- **Two accounts on one server.** A's attempt survives a publish to B, and A's next publish finds its upload, in either
  order. An attempt with no account is used once the key can read its account and the file is found; if the file isn't
  there it is kept and looked for on each later publish of that photo (documented).
- **Refusals.** None of the nine clearing codes is one Immich gives after keeping a file, as far as the engineer's summary
  and the code here show: access, quota and validation come first, and later faults are 5xx, which keep the attempt. From
  a proxy, 401, 403, 404, 405, 411, 413, 415 and 422 are given before the file is passed on. A proxy that rewrites a
  successful answer to a 4xx would defeat this; that is not a normal setup. One open answer among the tries keeps the attempt.
- **Long lists.** Ends: the span halves from 52 hours to 49 minutes, six times. No gap or overlap: the halves share one
  boundary, sent as the same text, with `gte` and `lt`. A dense hour ends as "too many", never as a loop, and the line
  says that Retry Failed won't help and what to do.
- **The kept-upload line.** "Only the setting differs" is never wrong when shown: the stored hash is matched with the
  values, name, date and visibility as they are now, so any other change gives the general line, which claims no change.
- **An ordinary publish sends the same.** The date, name and visibility come from the same functions with the same inputs,
  now computed before the render; the multipart writer is unchanged. Compared by reading, not by bytes.
- **Strings.** Four failure lines, two kept lines and a section title are in the catalog; the two settings use positional
  arguments. No plural is needed.
- **`PublishModel.retryJob`.** Still acceptable without a test, for the first pass's reason.

## The intermittent temporary-folder failure

Not seen here (the publishing suites and one full run). `PublishRulesTests.swift:543` and `PublishTemporaryFolders` are unchanged
on this branch. Parallel `swift test` processes can't touch each other's files: each test uses a folder with its own UUID,
and locks are per file. There is a real cause **within** one test process: when another test starts a subprocess
(ExifTool, for one), the child briefly holds a copy of every open descriptor before close-on-exec takes effect, so the
"quit" launch's lock is still held just after `close`, and its folder is kept. Shown two ways: a C program had the lock
still held in 0 of 5,000 tries alone and 1,524 of 5,000 with four threads spawning; `makeLaunch`, `close`,
`removeLeftovers` in a scratch test kept the folder in 96 of 2,000 with two threads spawning. A busy machine should widen
the window, so parallel builds can make it likelier. This is the likely cause, not a confirmed one: the failing output wasn't
available. The app is unaffected: a folder missed once goes at the next launch.

## What was run

| Run | Result |
|---|---|
| Publishing, Apple Photos, catalog, localization and branding suites | 144 + 3 passed |
| Full `swift test`, once | 2,255 + 103 passed, 1 known issue (#346) |
| Fixes broken one at a time (scratch copy), `PublishInterruptionTests` | Owner check, detached write, "earlier try" rule, halving, setting told from other changes: each fails, as claimed |
| The two account checks | Either one broken alone: passes (they overlap; see C11). Both: `anotherAccount` fails |
| `fullfsync` not asked for | Passes, as `status.md` says |
| Six probe tests (scratch copy, not committed) | C8, C9, C10, the request list of an ordinary run, the attempt with no account, the lock |

Not verified: a real Immich server (the live test was not run), Immich's upload source (the refusal list rests on the
engineer's summary), a real power cut, the Xcode 26.3 build, the app and Publish Results on screen.

## Not filed (second pass)

- The temporary-folder test's race: below the bar (seen once), and in code this branch doesn't touch. Retrying the
  cleanup for a moment in the test would close it.
- An attempt with no account that was account A's goes if account B already has the same file on record. It needs a key
  without `user.read`, two accounts and identical bytes.

# Third pass

Date: 2026-12-22. A fresh reviewer. Reviewed: `42f03c38`..`9b0034a1` closely, the whole branch for context. Build and tests:
clean; full `swift test` 2,258 + 105 passed, 1 known issue (#346).

## Verdict

**Ready for QA.** C8 to C11 are fixed, and D6 to D9 are built as the designer wrote them. No Must or Should finding. Two Nits
(C12, C13), one in a test and one in `status.md`, which the engineer can fix or drop without holding QA.

## Second-pass findings

All fixed in `fae33e0d`.

| # | State | Checked |
|---|---|---|
| C8 | Fixed | See **The account read**. With the retries taken out, `accountReadTriedAgain` fails |
| C9 | Fixed | The undecodable row gives only `GRDB.RowDecodingError` in public. With the whole error made public, `whatTheLogMaySay` fails. See **The open log** and C12 |
| C10 | Fixed | See **The 500-request cap**. With the cap taken out, `longLists` fails |
| C11 | Fixed | With the rule taken out, `attemptWithoutAccountStays` fails |

## New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C12 | Nit | `PublishInterruptionTests.swift`, `whatTheLogMaySay` | The database-error half proves nothing about values. `SELECT … FROM nowhere` fails before its arguments are attached to the error, so "At home" could not have been in it. | With `openText` changed to GRDB's `expandedDescription`, which includes the values, all 28 tests still pass. The code itself is right: a probe with a failing `INSERT` (a CHECK constraint) gives the statement with `?` and no value. An error of that kind in the test would close the gap. | Tests |
| C13 | Nit | `status.md`, "The opposite limits" | It names only the limit of 50,000 photos within about an hour. The cap adds a second one, and starts again with each try. | A lookup among 101,000 photos dated within three hours is now "too many", though no hour has 50,000. Add a sentence; no code change needed. | |

## What was pressed on

- **The account read.** One `GET /users/me` for a run of three photos, and none for a retry with only an album step left. A
  403 is asked once, never repeated, and the three uploads go as before. A server answering 503 throughout: four account
  reads, then four tries of the first upload, then the run stops as unreachable, 14.5 s in all against about 7 s before. That
  is fine: Activity shows it is waiting, and a Stop during the wait ended the run in 0.04 s with nothing else sent. A server that
  accepts connections and never answers costs more, up to 30 s for each of the three extra tries (by reading).
- **The 500-request cap.** It counts search requests in one lookup, that is one earlier upload of one photo. Retries are not
  counted together: a page that fails for a temporary reason starts the lookup again from its first page with a new 500, so
  the most is 2,000. Reaching the cap is not itself retried. By simulation of the halving, a lookup completes with up to
  200,000 photos spread over the 52 hours, about 184,000 in one day, or 100,000 within two or three hours, and always with
  up to 50,000. No ordinary library comes near this. At the cap nothing is sent, the attempt stays and the
  "too many photos" line shows (probe: exactly 7 requests at a cap of 7).
- **The open log.** The branch has two public fields: a catalog error's `openText` and a failed lookup's kind and
  status. Neither can hold a path, file name, caption, location, address or account id. Publishing's SQL binds its values,
  and GRDB leaves them out of `description`. The other new line with details (`PublishModel.retryJob`) is private by default.
- **On screen, a damaged row** reads "not published: the library's catalog couldn't be read. The operation couldn’t be
  completed. (GRDB.RowDecodingError error 1.)." Acceptable: the first sentence is plain and true, no value shows, and it needs a
  damaged catalog.
- **The location sentence.** It shows only when the copy was sent with All metadata and this publish uses another level, or
  when what changed isn't known and this publish leaves location out. All three other levels do leave it out. Both forms say
  "any location it had", so neither claims there is one. Naming it at every level makes a test fail.
- **D7 and D8 without a test: acceptable.** The number is tested (`leftAsSent`), and so is Activity's line. The row and the
  footer are one line of layout each. In a small grouped form built the same way, a zero count adds no blank row.
- **Strings.** Read in the built bundle: every new key is there, with positional arguments and both plural forms.
- **An ordinary publish** sends what `develop` sends, plus the one account read. `ImmichAPI.swift` and
  `RemoteHTTPSession.swift` are unchanged against `origin/develop`.

## What was run

| Run | Result |
|---|---|
| Publishing, Apple Photos, catalog, localization, branding and Help Book suites | 278 + 22 passed |
| Full `swift test`, once | 2,258 + 105 passed, 1 known issue (#346); no hang, and the temporary-folder test passed |
| Seven changes, one at a time (scratch copy), the two suites of this fix | C8, C9 (whole error), C10, C11, D6 and D9: each fails, as `status.md` claims. C9 with a statement's values: passes (C12) |
| Seven probe tests (scratch copy, not committed) | The account read, a server that is down, a Stop while waiting, the cap, the damaged row, the failing `INSERT` |

Not verified: a real Immich server (the live test was not run; M4 is open), a real power cut, the Xcode 26.3 build, the app
itself and Publish Results on screen (M1 to M3).

## Not filed (third pass)

- After a retried account read, progress says "rendering 0 of N" once before the first photo's step follows with nothing
  waited for in between. Too brief to be seen.
- One damaged row holds every photo of the run, since the photos are read together. Nothing is sent, which is the safe side.
