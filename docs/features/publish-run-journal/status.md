Issue: #400 · Complexity: Hard

# Publish runs lost on a crash, and catalog read errors shown as "removed from library": status

Owner: swift-macos-engineer. Branch `bug/publish-run-journal`, cut from `develop` at `06ace366`.

**Status: Done.** Not checked against a real Immich server (see **Not verified**).

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**1. An interrupted publish can upload a finished photo again.**

- *Steps:* publish several photos to Immich. End the app (crash, kill, power cut) after the server has taken a file and
  before the app has recorded it; or lose the connection there; or have the record's write fail and then quit. Change
  the photo's caption, or just relaunch (#302: the same photo can export to different bytes). Publish the photos again.
- *Expected:* the photo on the server is not uploaded again (owner's ruling, 2026-12-22: never repeat an upload; no
  resume offer, no new UI).
- *Actual:* it is uploaded again. If its bytes differ, the server keeps a second copy.
- *Root cause:* the catalog learned of an upload only from the server's answer. The issue's wording is broader than the
  code was: accepted uploads were already recorded one by one, not at the end of the run. What was missing is any trace
  of an upload **sent and not yet answered**, so nothing could tell a later publish to look for it.
- *Test that fails without the fix:* `PublishInterruptionTests.crashAfterUpload`.

**2. A catalog that can't be read is reported as "removed from the library".**

- *Steps:* publish (to Immich or Apple Photos) while a catalog read fails, or stop an Immich run during a photo's read.
- *Expected:* a read error is reported as a read error, and the photo can be retried.
- *Actual:* "it was removed from the library before it was published."
- *Root cause:* `try?` turned a failed read into an empty answer in both jobs. The same `try?` on "did a later run
  already send this?" made Retry Failed send a photo again when that read failed.
- *Tests that fail without the fix:* `unreadableForServer`, `unreadableForPhotos`, `retryWithUnreadableRecords`,
  `unreadableSources`.

## What is recorded, and when

| Moment | Before | Now |
|---|---|---|
| Run starts | `remotePublishSettings` (remembered choices only) | The same |
| File rendered, about to be sent | Nothing | **A `remoteUploadAttempt` row, committed and synced. If it can't be written, the file isn't sent** |
| Server answers "created" or "duplicate" | A `remotePublication` row, at once, even while the run is stopping | The same row, and the attempt goes in the same transaction |
| That write fails | Kept in memory for Retry Failed; lost at quit | The attempt is still in the catalog |
| No answer (crash, lost connection, the 10 s wait after a Stop ran out) | Nothing | The attempt is still in the catalog |
| Album and stack steps | Memory only | The same (not in this fix's scope) |

`remoteLink` is the import side's and is not written by publishing.

**What a later publish does with an attempt left behind** (a new run or Retry Failed; `settleEarlierUploads`): before it
renders the photo, it asks the server for its photos dated within 26 hours of the date sent, and looks for the file's
checksum among them.

- *There, and the picture is what this run would send:* it is recorded and treated as the server's own "duplicate"
  answer, so it is checked for trash and hidden, then filed and stacked. Nothing is sent.
- *There, but the photo or the file settings changed since:* the earlier upload is recorded; the photo goes as it is now.
- *Not there:* the photo is sent; the old attempt goes as the new one is written.
- *The server can't say:* nothing is sent, the photo fails with "the upload didn't finish", and the attempt stays.

## What remains

The window is closed for a crash, a quit, a lost answer and a failed record. A photo can still be uploaded twice when:

1. **The server lists the file under a date more than 26 hours from the one sent**, or in the locked folder (never
   listed). It then reads as "not there". The date is the capture's, in the file and in the upload alike, so this needs
   the date to be changed on the server.
2. **The server is still taking in the file when it is asked**, which needs a new publish within moments of the crash.
3. **The photo is edited, the file settings change, or an update changes the rendering** between the two publishes: it
   is a different picture and is sent, without the Skip or New Copy question. A changed caption, name or description
   alone does not count: the copy already there is kept, with its old caption.

The opposite limit: with more than 50,000 photos within those days the lookup gives up, and the photo is not sent.

In 1 and 2 an identical file is still answered "duplicate" by the server, as before. A crash before the attempt is
written has sent nothing.

## Decisions

- **No new request.** The lookup is `POST /search/metadata`, already on the allowlist, with the import listing's date
  filter and order (`asset.read`, which publishing already requires). `RemoteRequestAllowlist` is unchanged. It is a new
  *use* of that request by publishing, and its body leaves out the listing's type, visibility and trash filters, so
  that an archived or trashed upload is found. **For the security review and the owner to confirm.** Checksums are
  compared in the app; the photo's checksum is not sent.
- **When the server can't say, don't send.** A copy sent twice can't be taken back; a photo not sent can be retried.
- **The attempt's commit is synced** (`synchronous = FULL` for that one write). The catalog's other writes can lose
  their last few commits to a power cut; if a record is lost and its attempt isn't, the next publish finds the upload.
- **One helper for both jobs** (`PublishCatalogReads`): a photo is "removed" only when the catalog was read and doesn't
  have it. An unreadable catalog uploads nothing. A photo whose turn comes during a Stop is "not published".
- `PublishModel.retryJob` calls the retry off when the folder map can't be read. It used an empty map, so photos
  would have been marked "no original", which Retry Failed does not cover.

## Apple Photos

Bug 2 is fixed there too. Bug 1 exists there but is not the same fix: each add is recorded at once, and the window
between Photos accepting it and the record remains. The app may only add, so it can't ask Photos whether the photo
arrived. An attempt row could at best bring up the Skip or New Copy question for a photo that may not be there, which
changes what "published before" means. Reported, not built.

## Migration v19

`remoteUploadAttempt`: `id`, `provider`, `address`, `versionId` (indexed, references `version`, `ON DELETE CASCADE`),
`pictureDigest`, `metadataDigest`, `fileDigest` (SHA-256), `checksum` (as the server lists it: base64 SHA-1),
`fileDate`, `startedAt`. It only adds a table. The test opens a v18 catalog with rows through `LibraryOpening`: the backup
copy is made first and is at v18, the rows are kept, foreign keys check clean.

## Tests

`Tests/PhotoCoreTests/PublishInterruptionTests.swift`, 17 tests. With both job files put back to their `develop`
versions (everything else kept), 13 fail. In `crashAfterUpload` the third photo is then sent a second time.

| Test | Without the fix |
|---|---|
| `crashAfterUpload`: the catalog copied at the moment the server has file 3 of 4; the next publish sends only file 4 | Fails |
| `stoppedRunForgotten`: stopped with an answer outstanding, the run dropped | Fails |
| `retryAfterLostAnswer`, `recordFailedThenGone`, `foundWhereverItIs` (archive, trash) | Fail |
| `editedSince`, `neverArrived`, `serverCannotSay`, `attemptNotWritten` | Fail |
| `unreadableForServer`, `unreadableForPhotos`, `retryWithUnreadableRecords`, `unreadableSources` | Fail |
| `lookup`, `cancelledRead`, `migration` | New code; no earlier version to fail |
| `removed`: a photo really removed is still said to be | Passes both ways (a guard) |

The upload tests change the caption between the two publishes, so the server's check for identical bytes can't hide a
second upload.

Not covered by a test: `PublishModel.retryJob`'s read failure (the app's publish tests have no Immich harness).

## Runs

| Run | Result |
|---|---|
| Baseline `swift build --build-tests` | Clean |
| `swift test` (full) | 2,247 + 100 tests passed, 1 known issue (#346) |
| `PublishInterruptionTests`, 5 more times | 17 of 17 each time |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Clean |
| `Scripts/test-app.sh backup refusal launch` | 3 passed, 0 failed (the bundle built first) |

## Not verified

- **The lookup against a real Immich server.** Its fields come from the API check of #271 (OpenAPI of 3.2.0 and 3.4.2),
  and `FakeImmichServer` answers as recorded there. `PublishLiveTests.findsAnUpload` checks it on a throwaway server
  (opt-in, as the other live test); it has not been run.
- A real power cut.

## Wording for the designer

Two new sentences in Publish Results, each followed by the system's reason:

- "not published: the library's catalog couldn't be read."
- "not published: the library's catalog couldn't be written to, so nothing was sent."

## Open questions for the owner

1. The lookup's new use of the search request (see **Decisions**): is it accepted?
2. An alternative that needs approval: Immich can be asked for a checksum directly, with a request that is not on the
   allowlist. It would close remaining cases 1 and part of 2, and read one answer instead of a day's list. Its exact
   shape was not checked.

## Proposed text

**CLAUDE.md**, Catalog tables, after `remotePublishSettings` (migration v18): "`remoteUploadAttempt` (migration v19: an
upload written down before it is sent, removed with its answer's record)".

**`.claude/rules/network.md`**, after the sentence on album creates: "An upload is written to `remoteUploadAttempt`
before it is sent and removed in the transaction that records its answer. A publish that finds one looks for the file
on the server first (the search POST, by date, checksums compared in the app) and sends nothing when the server can't
say."

**docs/SCOPE.md**, Publish to Immich: replace "an upload whose answer is lost as a run ends leaves a photo with no
record" with "an upload whose answer is lost (a crash, a Stop, a lost connection) is found on the server and recorded by
the next publish of that photo, unless its date was changed there or it was locked; one edited since is sent as a new
photo without being asked about (#400)". Publish to Apple Photos: remove "an Immich publish stopped during a photo's
catalog read reports it removed from the library"; "`PublishJob`, … otherwise untouched" is no longer true.

## Not filed

- The publish sheet's own reads (`PublishModel.choose`) still use `try?`: a failed read opens it with first-run
  choices and no folder map.
- Unfinished album and stack steps are not kept after quitting (a known limit, unchanged).
