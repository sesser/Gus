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
| The server refuses the file before keeping it (400, 401, 403, 404, 405, 411, 413, 415, 422 on every try) | Nothing | The attempt is removed |
| No definite answer (crash, lost connection, the 10 s wait after a Stop ran out) | Nothing | The attempt is still in the catalog |
| Album and stack steps | Memory only | The same (not in this fix's scope) |

`remoteLink` is the import side's and is not written by publishing.

**What a later publish does with an attempt left behind** (a new run or Retry Failed; `settleEarlierUploads`): before it
renders the photo, it asks the server for its photos dated within 26 hours of the date sent, and looks for the file's
checksum among those of the key's own account. An attempt made for another account of the same server is left alone.

- *There, and the picture is what this run would send:* it is recorded and treated as the server's own "duplicate"
  answer, so it is checked for trash and hidden, then filed and stacked. Nothing is sent.
  A caption, title, keywords or metadata level changed since does not reach that copy, and the results say so (owner's
  ruling, 2026-12-22; review C3).
- *There, but the picture was edited, or the size, format or quality changed, since:* the earlier upload is recorded; the photo goes as it is now.
- *Not there:* the photo is sent; the old attempt goes as the new one is written, if both are known to be of one account.
- *The server can't say:* nothing is sent, the photo fails with "the app couldn't tell whether the server already has
  it" and the cause, and the attempt stays.
- *The key can't read its account (`user.read`), and a file with that checksum is listed:* it may be a partner's, so the
  photo is held the same way. With no such file listed, the photo is sent.

## What remains

The window is closed for a crash, a quit, a lost answer and a failed record. A photo can still be uploaded twice when:

1. **The server lists the file under a date more than 26 hours from the one sent**, or in the locked folder (never
   listed). It then reads as "not there". The date is the capture's, in the file and in the upload alike, so this needs
   the date to be changed on the server.
2. **The server is still taking in the file when it is asked**, which needs a new publish within moments of the crash.
3. **The picture is edited, its size, format or quality changes, or an update changes the rendering** between the two
   publishes: it is a different picture and is sent, without the Skip or New Copy question. A changed caption, title,
   keywords or **metadata level** does not count: the copy already there is kept as it was sent. Someone who changed All
   metadata to All except location in between still has any location that was sent. **Owner's ruling, 2026-12-22: keep
   it, send no second copy, and say so in the results and the guide.**

The opposite limits, where a photo is not sent though the server may lack it: more than 50,000 photos within about an
hour of the photo's date (its own line in the results; Retry Failed can't get past it), and a key without `user.read`
when someone's file with that checksum is listed (giving the key `user.read` gets past it).

One lookup also stops at 500 search requests. That covers up to about 200,000 photos spread over the 52 hours, or about
100,000 dated within two to three hours of the photo, so a lookup can end there though no single hour has 50,000. A
temporary failure starts the lookup again with a new 500, so at most 2,000. Past the cap nothing is sent, the attempt is
kept, and the results show the "too many photos" line.

**A server that can't be reached.** The account's read is tried again before the first photo, so with stacking off and
the server answering 503 throughout, a run stops after about 14.5 s (measured in the third code review), against about
7 s before that read was retried.

An attempt written while the key lacked `user.read` names no account. If the server doesn't have its file it is kept, not
removed, so each later publish of that photo asks the server once more.

In 1 and 2 an identical file is still answered "duplicate" by the server, as before. A crash before the attempt is
written has sent nothing.

## Decisions

- **What the results say of a kept upload** (`PublishItem.kept`, from the stored `metadataDigest`; no new column or
  request). The digest is a hash of the metadata level, the descriptive values, the file name, the date and the
  visibility, so a mismatch alone doesn't say which changed. There are four levels: when one of them gives the stored
  digest with everything else as it is now, the level is the only difference and both are named. Otherwise the line
  claims no change, only that any change wasn't applied: the name may hold the photo's number in the run, and a caption
  is not in a file sent at None. When the level and something else both changed, that second line is what shows. An
  equal digest says nothing. A location is never mentioned: the catalog doesn't know whether the sent file had one.
- **No new request; the lookup is approved by the owner (2026-12-22).** It is `POST /search/metadata`, already on the
  allowlist, with the import listing's date filter and order (`asset.read`, which publishing already requires). `RemoteRequestAllowlist` is unchanged. It is a new
  *use* of that request by publishing, and its body leaves out the listing's type, visibility and trash filters, so
  that an archived or trashed upload is found. Checksums are
  compared in the app; the photo's checksum is not sent.
- **When the server can't say, don't send.** A copy sent twice can't be taken back; a photo not sent can be retried.
- **The account is read for every run that uploads** (`GET /users/me`, on the allowlist and already used by publishing
  with stacking), by the job itself when the check didn't. A key without `user.read` still publishes; see above.
- **Which refusals mean "not stored"** was read from Immich 3.4.2's upload code, through a summary of it: access and
  quota are checked before the asset is made, and the asset is removed when a later step fails. 408, 409, 429, every 5xx
  and an unreadable answer stay open. One open answer among a photo's tries keeps the attempt.
- **A list over 50,000 is read again as two halves**, down to about an hour, with the same request. The halves
  alone would allow 6,350 requests, so one lookup stops at 500 and is then "too many" (review C10).
- **The attempt's commit reaches the disk** (`synchronous = FULL` and `fullfsync` for that one write: about 5 ms against
  0.04 ms without `fullfsync`, median of 200 on this Mac), outside the run's task, so a Stop can't leave the setting
  behind. The catalog's other writes can lose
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
`account` (the server's id for it; null when the key can't read it; added after the review, before v19 shipped),
`pictureDigest`, `metadataDigest`, `fileDigest` (SHA-256), `checksum` (as the server lists it: base64 SHA-1),
`fileDate`, `startedAt`. It only adds a table. The test opens a v18 catalog with rows through `LibraryOpening`: the backup
copy is made first and is at v18, the rows are kept, foreign keys check clean.

## Tests

`Tests/PhotoCoreTests/PublishInterruptionTests.swift`, 28 tests. In the first pass (17 tests), with both job files put
back to their `develop` versions (everything else kept), 13 failed. In `crashAfterUpload` the third photo is then sent a second time.

| Test | Without the fix |
|---|---|
| `crashAfterUpload`: the catalog copied at the moment the server has file 3 of 4; the next publish sends only file 4 | Fails |
| `stoppedRunForgotten`: stopped with an answer outstanding, the run dropped | Fails |
| `retryAfterLostAnswer`, `recordFailedThenGone`, `foundWhereverItIs` (archive, trash) | Fail |
| `editedSince`, `neverArrived`, `serverCannotSay`, `attemptNotWritten` | Fail |
| `unreadableForServer`, `unreadableForPhotos`, `retryWithUnreadableRecords`, `unreadableSources` | Fail |
| `lookup`, `cancelledRead`, `migration` | New code; no earlier version to fail |
| `removed`: a photo really removed is still said to be | Passes both ways (a guard) |

After the review, each fix was broken alone in the source, the suite run, and the source put back:

| Broken | Tests that fail |
|---|---|
| C1: the owner not compared | `partnersFile`, `lookup` |
| C1: an unknown owner taken as the key's account | `keyWithoutAccount`, `lookup` |
| C1: attempts not kept apart by account | `anotherAccount` |
| C2: the write in the caller's task | `stoppedWhileWriting` |
| C4: a refused upload keeps its attempt; or drops it despite an earlier lost try | `refusedUpload` (each) |
| C4: a long list not halved | `longLists` |
| D1: GRDB's full description | `attemptNotWritten`, `unreadableForPhotos`, `unreadableForServer`, `retryWithUnreadableRecords` |
| D2: the old failure case | `serverCannotSay`, `keyWithoutAccount` |
| C6: attempts not counted | `stoppedWhileWriting` |
| C3 ruling: nothing said of a kept upload | `keptWithItsSetting`, `keptOtherwise` |
| C3 ruling: the setting not told apart from other changes | `keptWithItsSetting` |
| C3 ruling: every difference put down to the setting | `keptOtherwise` |
| C8: the account read only once | `accountReadTriedAgain` |
| C9: the whole error in the open log | `whatTheLogMaySay` |
| C10: no bound over the halves | `longLists` |
| C11: an attempt with no account removed as not there | `attemptWithoutAccountStays` |
| D6: a location named at every setting; or not named for All metadata | `aLocationIsNamedOnlyWhenThisPublishLeavesItOut`; `aKeptUploadSaysWhatWasNotApplied` |
| D8: the photos left as sent not counted | `keptWithItsSetting`, `activityCountsThePhotosLeftAsSent` |
| D9: no line in Activity | `activityCountsThePhotosLeftAsSent` |

`PublishLookupTextTests` (PhotoAppTests, 5 tests) pins the new lines as Publish Results shows them. The sheet's footer and count
row (D7, D8) are checked by reading only. `fullfsync` (C5) has
no test that fails without it; the test only checks it is off again afterwards.

The upload tests change the caption between the two publishes, so the server's check for identical bytes can't hide a
second upload.

Not covered by a test: `PublishModel.retryJob`'s read failure (the app's publish tests have no Immich harness).

## Runs

| Run | Result |
|---|---|
| Baseline `swift build --build-tests` | Clean |
| `swift test` (full), after the second reviews | 2,258 + 105 tests passed, 1 known issue (#346) |
| `PublishInterruptionTests`, 5 more times | 28 of 28 each time |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Exit 0; two warnings, in test files this branch does not touch (`SmartAlbumTests`, `VirtualCopiesTests`) |
| `Scripts/build-app.sh all` | Both apps and both Help Books built, exit 0 |
| `Scripts/test-app.sh` (all nine scenarios), after the second reviews | 9 passed, 0 failed |

## Not verified

- **The lookup against a real Immich server.** Its fields come from the API check of #271 (OpenAPI of 3.2.0 and 3.4.2),
  and `FakeImmichServer` answers as recorded there. `PublishLiveTests.findsAnUpload` checks it on a throwaway server
  (opt-in, as the other live test); it has not been run.
- A real power cut.
- Two real accounts on one server: the fake has one account, so the test gives the job a second account id.

**Open manual checks** (design review):

- **M1.** Publish Results: a catalog line and a lookup line wrap without clipping.
- **M2.** The "Already There, Left as Sent" section with a long name: rows and footer wrap without clipping, and
  **Retry Failed** and **Done** stay in view.
- **M3.** A run with a share link and a kept photo: the **Left as sent** count shows without scrolling when the sheet
  opens by itself.
- **M4.** On a real Immich server: delete a kept copy, publish again with **All except location** and **New Copy**, and
  confirm the new photo has no location. The advice in the results and the guide rests on this.

## Review findings

| # | Resolution |
|---|---|
| C1 | Fixed, both halves: the owner is always checked, and attempts carry their account. `partnersFile`, `anotherAccount`, `keyWithoutAccount` |
| C2 | Fixed: the write runs outside the run's task and puts back the catalog's own setting. `stoppedWhileWriting` |
| C3 | Behaviour kept by the owner's ruling (2026-12-22), and now said in the results and the guide. `keptWithItsSetting`, `keptOtherwise`, `aKeptUploadSaysWhatWasNotApplied` |
| C4, D2 | Fixed: the cause is shown and logged (kind and status only in the open log), a refused upload drops its attempt, a long list is read in halves, and past that it has its own line. `serverCannotSay`, `refusedUpload`, `longLists`, `PublishLookupTextTests` |
| C5 | Fixed: `fullfsync` for that write |
| C6 | Fixed: unanswered uploads count for the address warning. Checked in `stoppedWhileWriting` |
| C7 | Fixed: the comment |
| D1 | Fixed: `CatalogReason.text`, for every catalog reason a publish keeps; the full error goes to the log (what of it is public: C9) |
| D3, D4 | The designer's paragraph, as written |
| D5 | Fixed |
| C8 | Fixed: the account's read is tried again like the run's other requests. `accountReadTriedAgain` |
| C9 | Fixed: the open log gets a database error's description (statement, no values), and only the type of any other error; the rest is private. The branch's one other new log field with details, a failed lookup's, was already private. `whatTheLogMaySay` |
| C10 | Fixed: the text corrected, and a lookup stops at 500 requests. `longLists` |
| C11 | Fixed: `attemptWithoutAccountStays` |
| D6 | Fixed, the designer's lines as written; the location sentence follows only when this publish's setting leaves location out |
| D7 | Fixed: the footer |
| D8 | Fixed: the indented count row |
| D9 | Fixed: the line in Activity, one and other forms |
| D10, D11 | Fixed: the designer's paragraphs as written, and a new paragraph at "If publishing ends just after" |

## Wording

All new lines in Publish Results and Activity, and the guide's new paragraphs, are the designer's (D2 to D11), except the
two catalog lines of the first pass ("the library's catalog couldn't be read", "… couldn't be written to, so nothing was
sent"), which the first design review passed, and the section title "Already There, Left as Sent", which the second did.

## Open questions for the owner

1. An alternative that needs approval: Immich can be asked for a checksum directly, with a request that is not on the
   allowlist. It would close remaining case 1 and part of 2, and read one answer instead of a day's list. Its exact
   shape was not checked.

## Proposed text

**CLAUDE.md**, Catalog tables, after `remotePublishSettings` (migration v18): "`remoteUploadAttempt` (migration v19: an
upload written down before it is sent, removed with its answer's record)".

**`.claude/rules/network.md`**, after the sentence on album creates: "An upload is written to `remoteUploadAttempt`
before it is sent and removed in the transaction that records its answer. A publish that finds one looks for the file
on the server first (the search POST, by date, checksums compared in the app, the key's own account only) and sends
nothing when the server can't say. The account is read for every publish (`GET /users/me`); a key without `user.read`
still publishes, but a photo whose lost upload can't be told from a partner's file is held."

**docs/SCOPE.md**, Publish to Immich: replace "an upload whose answer is lost as a run ends leaves a photo with no
record" with "an upload whose answer is lost (a crash, a Stop, a lost connection) is found on the server and recorded by
the next publish of that photo, unless its date was changed there or it was locked; one edited since is sent as a new
photo without being asked about; one whose metadata or Metadata setting changed is left as sent, and Publish Results
and Activity say so (#400)". Publish to Apple Photos: remove "an Immich publish stopped during a photo's
catalog read reports it removed from the library"; "`PublishJob`, … otherwise untouched" is no longer true.

## Not filed

- The publish sheet's own reads (`PublishModel.choose`) still use `try?`: a failed read opens it with first-run
  choices and no folder map.
- Unfinished album and stack steps are not kept after quitting (a known limit, unchanged).
- A row that can't be decoded reads "The operation couldn’t be completed. (GRDB.RowDecodingError error 1.)." in the
  results: true, but no help to a person. It needs a damaged catalog, and wording from the designer.
