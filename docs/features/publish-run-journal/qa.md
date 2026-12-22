# Publish runs are lost on a crash, and catalog read errors show as removed from library (#400): QA

Owner: qa-tester. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/publish-run-journal` at `dfebf1be`, against `develop` at `06ace366`, on a MacBook Pro (Mac16,8, M4 Pro), macOS
27.3 (26C62), app linked with the 27.3 SDK.

## Verdict

**Pass with notes.** Both bugs reproduce on `develop`'s build and are gone on the branch. No finished upload was sent
again in any interruption tried. Two Nits (Q1, Q2) block nothing. Open for a person: the look of Publish Results (P1)
and, optionally, a real Immich server (P2, P3).

Nothing real was touched: every launch had `--library-root` on a scratch folder, only `FakeImmichServer` and
`FakePhotoLibrary` were used, no file under `~/Library/Application Support/Gus/Library` is newer than the start of
this pass, and no scratch instance was left running.

## Suites

- `swift test`: 2,258 in 278 suites and 105 in 18 suites passed, 1 known issue (#346). No hang; the temporary-folder
  test passed.
- `Scripts/test-app.sh`: 9 passed, 0 failed.
- `Scripts/build-app.sh` built the branch and `develop` bundles, Help Books included.

## The bugs on `develop`

| Scenario | `develop` | Branch |
|---|---|---|
| Killed after the server stored the file, caption changed, published again | 2 copies on the server, "published" | 1 copy, "already on the server", nothing sent |
| A table unreadable from before an Immich publish | all 6 "it was removed from the library before it was published." | all 6 "not published: the library's catalog couldn't be read. No such table: versionKeyword." |
| The same for Apple Photos (fake library) | all 6 "removed from the library" | all 6 "couldn't be read", 0 adds |
| The `version` table lost with the first two photos in flight (both destinations) | photos 3 to 6 "removed from the library" | photos 3 to 6 "couldn't be read. No such table: version." |

The engineer's `PublishInterruptionTests`, run in a scratch copy of the branch with `develop`'s `PublishJob.swift` and
`PhotoLibraryPublishJob.swift` (`PublishLiveTests.swift` removed there, since it needs a new method): 22 of 28 fail,
`crashAfterUpload` among them. The 6 that pass cover a cancelled read, a Stop during the attempt's write, the log, a
really removed photo, the lookup call itself and the migration.

## Acceptance criteria

Tests are in `PublishInterruptionTests` unless another suite is named. S-numbers are under **Scripts**.

| AC | How | Evidence | Result |
|---|---|---|---|
| 1. Killed after the server stored the file: not sent again, recorded, attempt row gone | Script, Test | S1; `crashAfterUpload` | Pass |
| 2. Killed before the server stored it: sent, once | Script, Test | S3; `neverArrived` | Pass |
| 3. Several photos mid-batch, and a second kill during recovery (during the uploads and during the lookup) | Script, Test | S2, S4; `crashAfterUpload`, `stoppedRunForgotten` | Pass |
| 4. Lost answer: Retry Failed finds it, sends nothing, finishes the album | Script, Test | S5, S6; `retryAfterLostAnswer` | Pass |
| 5. Record write fails, app quits: recorded next time without sending | Script, Test | S7; `recordFailedThenGone` | Pass |
| 6. The attempt is written before the upload; if it can't be, nothing is sent | Script, Test | S13; `attemptNotWritten` | Pass |
| 7. Lookup fails (500): nothing sent, attempt kept, cause shown; Retry Failed after recovery | Script, Test | S5; `serverCannotSay` | Pass |
| 8. More photos than the lookup can read: nothing sent, attempt kept, its own line | Script, Test | S8; `longLists`, `PublishLookupTextTests.tooManyPhotosSaysWhatToDoAndGivesNoCause` | Pass |
| 9. Another account's asset with the same checksum is not taken as ours | Script, Test | S9; `partnersFile`, `anotherAccount` | Pass |
| 10. Key without `user.read`: ordinary publishing works; an unanswered upload is held, naming `user.read` | Script, Test | S10; `keyWithoutAccount`, `accountReadTriedAgain`, `attemptWithoutAccountStays` | Pass |
| 11. 400, 401, 403, 404, 405, 411, 413, 415, 422 clear the attempt; 408, 409, 429, 500, 502, 503, 504 keep it | Script, Test | S11; `refusedUpload` | Pass |
| 12. Only Metadata changed: kept, nothing sent, section, both lines, location sentence only where it can be true, count row, footer, Activity | Script, Test | S12, strings below; `keptWithItsSetting`, `PublishLookupTextTests` | Pass |
| 13. Something else changed: the general line | Script, Test | S12; `keptOtherwise` | Pass |
| 14. The guide says so | Reading | `git diff develop -- docs/USER_GUIDE.md`; both Help Books build | Pass |
| 15. Picture edited since: the earlier upload is recorded and the photo sent as it is now | Test | `editedSince` | Pass |
| 16. A copy moved to Immich's archive or trash since is still found | Test | `foundWhereverItIs` | Pass |
| 17. Immich publish: a read error is reported as one, nothing sent, Retry Failed works | Script, Test | S14, Q2's damaged row; `unreadableForServer`, `retryWithUnreadableRecords`, `unreadableSources` | Pass |
| 18. Apple Photos: the same, and no photo added twice | Script, Test | S15; `unreadableForPhotos` | Pass |
| 19. A photo really removed is still reported as removed | Test | `removed` | Pass |
| 20. v19 on a `develop` catalog: opens, backup first, publications intact | Script, Test | S16; `migration` | Pass |
| 21. An ordinary publish differs from `develop` by at most one account read | Script | S17 | Pass |
| 22. No new request on the allowlist; nothing updated or deleted | Script, Reading | `ImmichAPI.swift` and `RemoteHTTPSession.swift` not in the diff; fake's request log | Pass |
| 23. No resume UI | Reading | the diff adds result lines, one section and one count row | Pass |
| 24. No key, auth header, caption, path or location in the public log or the catalog | Script, Test | S18; `whatTheLogMaySay` | Pass |
| 25. A Stop or cancel during a read or an attempt's write is not an error | Test | `cancelledRead`, `stoppedWhileWriting` | Pass |
| 26. Publish Results on screen: lines wrap, count row visible, buttons in view (M1 to M3) | Person | snapshots of the sheet pass; P1 | Open |
| 27. The lookup against a real Immich server (and M4) | Person | P2, P3 (optional) | Open |

Counts: 25 pass (19 shown in the built app, most with a test too; 4 by test only; 2 by reading), 0 fail, 2 open for a
person.

### Strings shown (AC 12, 13)

Section "Already There, Left as Sent".

- Only the setting changed, sent with All metadata: "sent earlier with Metadata set to “All metadata”, so any location
  it had is still on the server. This publish's “All except location” wasn't applied."
- Only the setting changed, otherwise: "sent earlier with Metadata set to “Copyright and contact only”, and left that
  way. This publish's “All except location” wasn't applied."
- Something else changed, this publish leaving location out: "sent earlier and left that way. Any change since to its
  title, caption, keywords or other metadata, or to Timeline or Archive, wasn't applied. If it was sent with “All
  metadata”, any location it had is still on the server." At All metadata the last sentence is absent (S5).
- Count rows: "Already on the server 3" with "Left as sent 3" indented under it.
- Footer: "This app never changes or deletes a photo on the server. To replace one of these, delete it in Immich, then
  publish it again and choose New Copy."
- Activity: "Published 3 photos." / "3 were already on the server." / "3 already there were left as they were sent; any
  changes since then weren't applied."

## Findings

**Q1 (Nit, docs; the code review's C13, still open).** `status.md`, "The opposite limits", names only the limit of
50,000 photos within about an hour. The lookup also stops at 500 requests, which gives a second way to "too many"
(the text mentions the cap further down, under the list-halving note, but not as a limit). Expected: one sentence
there.

**Q2 (Nit, wording; the designer's call).** A read error that isn't a database error shows a code type name. Seen with a
damaged row: "not published: the library's catalog couldn't be read. The operation couldn’t be completed.
(GRDB.RowDecodingError error 1.)." To reproduce on a scratch library: open the Publish sheet, run
`sqlite3 <library>/Library/catalog.sqlite "update image set importedAt = 'no date' where id = 2"`, then Publish (all 6
photos fail with that line and nothing is sent). `develop` calls the same case "removed from the library", so this is
still better. Expected: no reason, or a plain one, when the error isn't SQLite's.

## Scripts

Bundles: each a copy of `Scripts/build-app.sh`'s output with identifier `me.sesser.gus.debugtest`, run as
`<copy>/Contents/MacOS/Gus --library-root <scratch library> -ApplePersistenceIgnoreState YES --debug-script "…"`.
Libraries: `photobench import` of 6 generated JPEGs with a GPS position, caption and title, copied per scenario.

So that the server outlives a killed app, it ran outside it: `FakeImmichServer.swift` (copied, without its JPEG
fixtures) compiled with a small control program. Its controls (`hold` = store and don't answer, `stall` = don't store,
`lose`, `answer <status>`, `permissions`, `addforeign`, `searchdelay`) are the fake's own faults; asset counts and the
request log came from it. The harness was in the session scratchpad
(`/private/tmp/claude-501/s/284674967493/scratchpad/qa400/`), which a reboot may clear.

Below, `SETUP(x)` and `AGAIN(x)` stand for these, with `<server>` the fake's address:

```
SETUP(x): await grid; sidebar all; x; publish sheet; publish serversheet add; publish serversheet field name Home; publish serversheet field address <server>; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish album none; publish stacking off
AGAIN(x): await grid; sidebar all; x; publish sheet; wait 1; publish serversheet edit; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish album none; publish stacking off
```

`P1` is `focus QA400SECRETNAME-1`. `await file <path>` waits while the server or catalog is changed from outside.

**S1. Kill after the server stored the file.** Server `hold`.
`SETUP(P1); publish start; wait 600; quit`, then `kill -9` once one upload was held: 1 attempt row, 0 records, 1 asset.
`AGAIN(P1); publish start; publish wait; publish results; publish activity; quit`: "already on the server", 0 uploads,
1 lookup, attempt gone, record `duplicate`, 1 asset. With `develop`'s bundle and a caption changed in between: 2 assets.

**S2. Kill mid-batch, then again during recovery.** Server `hold`; two answers released one at a time.
`SETUP(selectall); publish start; wait 600; quit`, `kill -9` with 2 held: 2 records, 2 attempts, 4 assets. Captions of
photos 3 and 4 changed, server `hold`.
`AGAIN(selectall); publish start; publish answer skip; wait 600; quit`, `kill -9` with photos 5 and 6 held: 3 and 4 found
and recorded, not sent; 2 uploads; 2 attempts.
`AGAIN(selectall); publish start; publish answer skip; publish wait; publish results; publish activity; quit`: 5 and 6
"already on the server", 0 uploads, 2 lookups. 6 assets, 6 records, 0 attempts, 6 upload requests in all.

**S3. Kill before the server stored anything.** Server `stall`.
`SETUP(selectall); publish start; wait 600; quit`, `kill -9` with 2 uploads begun: 2 attempts, 0 assets. Captions changed.
`AGAIN(selectall); publish start; publish wait; publish results; publish activity; quit`: "Published 6 photos.", 6
uploads, 6 assets, 0 attempts.

**S4. Kill during the recovery lookup.** As S1, then server `searchdelay 8`,
`AGAIN(P1); publish start; wait 600; quit`, `kill -9` while the search waited: the attempt row is still there. S1's
second script then: "already on the server", 1 upload request in all.

**S5. Lost answer, lookup failing, then recovered.** Server `lose POST /assets 99`.
`SETUP(P1); publish start; publish wait; publish results; publish results close; snapshot <1>; await file <go1> 600; publish results retry; publish wait; publish results; publish activity; snapshot <2>; publish results close; snapshot <3>; await file <go2> 600; publish results retry; publish wait; publish results; publish activity; quit`
Run 1: 1 asset, "not published: the upload didn't finish.". Then caption changed and `answer POST /search/metadata 500`:
0 uploads, attempt kept, "not published: the app couldn't tell whether the server already has it, so nothing was sent.
The server answered 500. “Status 500”". Then recovered: 0 uploads, "already on the server; sent earlier and left that
way. Any change since to its title, …, wasn't applied.", attempt gone.

**S6. Album finished after a lost answer.** Server `lose POST /assets 99`.
`SETUP(P1); publish album new QA400 Lost; publish start; publish wait; publish results; publish results close; publish sheet; publish serversheet edit; publish serversheet field address <server as localhost>; publish serversheet print; publish serversheet close; wait 1; publish cancel; snapshot <1>; await file <go> 600; publish results retry; publish wait; publish results; publish activity; quit`
Faults cleared before the retry: 0 uploads, the album was created, 1 asset, 1 record. The Server sheet warned "Photos
imported from or published to the old address won't be recognized at the new one." for a new address.

**S7. Record write fails, then quit.** Server `hold`.
`SETUP(P1); publish start; await file <go> 600; failwrites all; snapshot <1>; publish wait; publish results; quit`,
answer released after `failwrites`: "published, but the app couldn't record it. Database or disk is full.", attempt kept.
Caption changed; `AGAIN(P1); publish start; publish wait; publish results; quit`: "already on the server", 1 upload
request in all, record written, attempt gone.

**S8. Too many to look through.** Server `lose POST /assets 99`.
`SETUP(P1); publish start; publish wait; publish results close; snapshot <1>; await file <go> 600; publish sheet; publish stacking off; publish start; publish wait; publish results; publish activity; wait 1; snapshot <2>; publish results retry; publish wait; publish results; quit`
Before `go`, faults cleared and 50,001 other assets added one second after the file's date. 0 uploads, attempt kept, 355
search requests per try, "not published: the server has too many photos from around this one's date to tell whether it
already has it. Retry Failed can't get past this. Look for the photo in Immich, and if it isn't there, export it and
upload it there." The snapshot shows it wrapped, with Retry Failed and Done in view.

**S9. Partner's asset.** Server `answer POST /assets 503`.
`SETUP(P1); publish start; publish wait; publish results; publish results close; snapshot <1>; await file <go> 600; publish sheet; publish stacking off; publish start; publish wait; publish results; publish activity; quit`
Before `go`, another owner's visible asset with the same checksum and date was added: 1 lookup, 1 upload, "published",
our own asset created, attempt gone.

**S10. No `user.read`.** Permissions `asset.upload,asset.read`.
`SETUP(P1); publish print; publish start; publish wait; publish results; publish results close; snapshot <1>; await file <go1> 600; focus QA400SECRETNAME-2; publish sheet; publish stacking off; publish start; publish wait; publish results close; snapshot <2>; await file <go2> 600; publish sheet; publish stacking off; publish start; publish wait; publish results; publish activity; snapshot <3>; publish results close; snapshot <4>; await file <go3> 600; publish results retry; publish wait; publish results; publish activity; quit`
Photo 1 published normally (the account read is refused and the upload goes). Photo 2's answers lost: attempt with no
account. Published again: 0 uploads, "… so nothing was sent. The server answered 403. “Missing required permission:
user.read”". With `user.read` added, Retry Failed: found, 0 uploads, attempt gone.

**S11. Refusals.** For each status, server `answer POST /assets <status>`:
`SETUP(P1); publish start; publish wait; publish results; quit`. 400, 401, 403, 404, 405, 411, 413, 415, 422: 1 request,
0 attempts. 408, 409, 500: 1 request, 1 attempt. 429, 502, 503, 504: 4 requests, 1 attempt. No record or asset in any;
each line "not published: the server didn't accept the upload (NNN). “Status NNN”".

**S12. Metadata setting.** Library with one long file name; photos 1 and 3 picked, 2 rejected. Server
`lose POST /assets 99`; `META(y)` is
`publish sheet; publish stacking off; publish settings open; publish settings metadata y; publish settings done`.
`SETUP(flag picked; await grid; wait 1; selectall; print selection) ; publish settings open; publish settings metadata all; publish settings done; publish start; publish wait; publish results close; flag rejected; await grid; wait 1; selectall; print selection; META(copyright); publish start; publish wait; publish results close; snapshot <1>; await file <go> 600; flag any; await grid; wait 1; selectall; print selection; META(nolocation); publish link on; publish start; publish wait; publish results; publish activity; wait 1; snapshot <2>; publish scroll 250; snapshot <3>; publish scroll bottom; snapshot <4>; quit`
Photo 3's caption changed and faults cleared before `go`. 3 published, 3 kept, 3 upload requests (the new photos), 6
assets, 0 attempts; the strings above. Snapshots: the counts with "Left as sent" are visible without scrolling under the
share link; rows and footer wrap; the long name is shortened in the middle; Done in view.

**S13. Catalog and lookup lines together.** As S12's library, server `lose POST /assets 99`.
`SETUP(flag picked; await grid; wait 1; selectall) ; publish stacking off; publish start; publish wait; publish results close; snapshot <1>; await file <go> 600; flag any; await grid; wait 1; selectall; publish sheet; publish stacking off; failwrites all; publish start; publish wait; failwrites off; publish results; publish activity; wait 1; snapshot <2>; publish scroll bottom; snapshot <3>; quit`
With the search answering 500 before `go`: 0 uploads; the two attempted photos get the lookup line, the other four "not
published: the library's catalog couldn't be written to, so nothing was sent. Database or disk is full."

**S14. Read errors, Immich.** How a read was made to fail: from outside, on the scratch catalog, while the app had it
open: `PRAGMA busy_timeout=5000; ALTER TABLE versionKeyword RENAME TO hidden_versionKeyword` (and back).
`SETUP(selectall); snapshot <1>; await file <go1> 600; publish start; publish wait; publish results; publish activity; snapshot <2>; publish results close; snapshot <3>; await file <go2> 600; publish results; publish results retry; publish wait; publish results; publish activity; quit`
Unreadable: 0 uploads, 0 attempts, 6 photos still in the catalog, all "couldn't be read". Table restored: Retry Failed
publishes 6 (6 uploads, 6 assets, 6 records).
Mid-run: server `hold`;
`SETUP(selectall); publish start; publish wait; publish results; publish activity; publish results close; snapshot <1>; await file <go> 600; publish results; publish results retry; publish wait; publish results; publish activity; quit`
with `version` renamed while 2 uploads were held: 1 and 2 "published, but the app couldn't record it. No such table:
main.version.", 3 to 6 "couldn't be read". After restore, Retry Failed: all 6, 6 upload requests in all.

**S15. Read errors, Apple Photos (fake).** `PHOTOS` is
`await grid; sidebar all; selectall; publish photos fake authorized; publish sheet; publish destination photos; wait 1`.
`PHOTOS; snapshot <1>; await file <go1> 600; publish start; publish wait; publish results; publish activity; publish photos print; publish results close; snapshot <2>; await file <go2> 600; publish results; publish results retry; publish wait; publish results; publish activity; publish photos print; quit`
`versionKeyword` renamed before `go1`: 0 adds, all "couldn't be read"; restored: Retry Failed adds 6.
`PHOTOS; publish photos hold; publish start; publish photos waithold; snapshot <1>; await file <go1> 600; publish photos release; publish wait; publish results; publish activity; publish photos print; publish results close; snapshot <2>; await file <go2> 600; publish results; publish results retry; publish wait; publish results; publish activity; publish photos print; quit`
`version` renamed while the first adds were held: as S14's mid-run; 6 adds in all, none twice.

**S16. Migration.** A library published with `develop`'s bundle (v18, 6 publications) was opened with the branch's:
`AGAIN(selectall); publish start; publish answer cancel; publish cancel; quit`. It asked "6 photos were already published
to “Home”". Then v19; `remoteUploadAttempt` empty; `foreign_key_check` clean, `integrity_check` ok; the 6 publication rows
identical column for column; `Library/Backups/catalog-…-before-update.sqlite` at v18 with the 6 rows.

**S17. Ordinary publish, both builds.** New library, all permissions:
`SETUP(selectall); publish stacking off|on; publish album new QA400 Album; publish start; publish wait; publish results; publish activity; quit`
Stacking off: `develop` 21 requests, branch 22; the only difference is one more `GET /api/users/me`. Stacking on: 22 and
22, identical counts. Both: "Published 6 photos.", 6 records.

**S18. Logs.**
`log show --info --debug --style compact --start "2026-12-22 12:04:00" --predicate 'subsystem == "me.sesser.gus" AND category == "publish"'`
and the same with `processImagePath` for the scratch bundles. The publish lines from the app carry only a status or
SQLite's code, message and statement (with `?`, no values), the rest `<private>`; a damaged row gives only
`GRDB.RowDecodingError`. No hit for the key, `x-api-key`, `Authorization`, the caption, title, file names, folder,
coordinates, account id or server address. The key is not in any scratch catalog or in the test identifier's
preferences.

## For a person

**P1. Publish Results on screen (M1, M2, M3).** About two minutes; fake server, scratch library, your library is not
opened. Paste these in order. The last one leaves the app running.

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/publish-run-journal && Scripts/build-app.sh
rm -rf ~/gus-400-qa && mkdir -p ~/gus-400-qa && ditto build/Gus.app ~/gus-400-qa/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest ~/gus-400-qa/Gus.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-400-qa/Gus.app
swift run -c release photobench generate --output ~/gus-400-qa/photos --jpeg 3 --dng 0 --heic 0 --jpeg-size 800x600
mv ~/gus-400-qa/photos/Shoot-001/IMG_00001.JPG ~/gus-400-qa/photos/Shoot-001/IMG_00001-wedding-reception-golden-hour-family-portraits-final-selection.JPG
swift run -c release photobench import --library-root ~/gus-400-qa/library --source ~/gus-400-qa/photos --imageio
~/gus-400-qa/Gus.app/Contents/MacOS/Gus --library-root ~/gus-400-qa/library --debug-script "await grid; sidebar all; import server fake start 0; import server fake fault permissions asset.upload,asset.read,album.read,user.read,sharedLink.create; selectall; publish sheet; publish serversheet add; publish serversheet field name Home; publish serversheet field address fake; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish album none; publish stacking off; import server fake fault lose POST /assets 99; publish start; publish wait; publish results close; import server fake fault clear; import server fake fault answer POST /search/metadata 500 99; publish sheet; publish stacking off; failwrites all; publish start; publish wait; failwrites off; publish results close; import server fake fault clear; focus IMG_00002; metadata caption Changed since; await writes; selectall; publish sheet; publish stacking off; publish settings open; publish settings metadata nolocation; publish settings done; publish link on; import server fake fault answer POST /assets 400 99; publish start; publish wait; wait 2"
```

Click the app's window (a launch from Terminal doesn't bring it forward) and wait until Publish Results opens with a
Share Link section. Look for:

- **M3:** without scrolling, "Already on the server 2" with "Left as sent 2" indented under it, and "Failed 1".
- **M2:** scroll down. Under "Already There, Left as Sent", the long name is shortened in the middle, both reasons and the
  footer wrap in full, and Retry Failed and Done stay in view.
- **M1:** in the **Run** menu choose the middle of the three. The lines "… The server answered 500. “Status 500”" and
  "… couldn't be written to, so nothing was sent. Database or disk is full." wrap without clipping, with Retry Failed and
  Done in view.

Then press Done, quit the app, and run `rm -rf ~/gus-400-qa` (or keep it for P2).

**P2 (optional). The lookup on your Immich server.** A scratch copy and a scratch library; it adds one or two photos to
your server, which you can delete there afterwards. Do the first three P1 commands (skip the first if already built),
put a copy of one photo that has a location in a new folder `~/gus-400-qa/real-photos`, then:

```zsh
swift run -c release photobench import --library-root ~/gus-400-qa/real-library --source ~/gus-400-qa/real-photos --imageio
sqlite3 ~/gus-400-qa/real-library/Library/catalog.sqlite "CREATE TRIGGER qa_norecord BEFORE INSERT ON remotePublication BEGIN SELECT RAISE(FAIL, 'qa test'); END"
~/gus-400-qa/Gus.app/Contents/MacOS/Gus --library-root ~/gus-400-qa/real-library
```

Run the second command from the worktree folder, as in P1. In the app, select the photo, publish, add your server
(key with `asset.upload`, `asset.read` and `user.read`), turn **Stack with original** off, leave **Metadata** at All
metadata, and publish. Expect "published, but the app couldn't record it. Qa test." and one copy in Immich. Quit the
app, then:

```zsh
sqlite3 ~/gus-400-qa/real-library/Library/catalog.sqlite "DROP TRIGGER qa_norecord"
~/gus-400-qa/Gus.app/Contents/MacOS/Gus --library-root ~/gus-400-qa/real-library
```

Change the photo's caption, set **Metadata** to All except location, and publish it again (add the key again if asked).
Expect no upload: "already on the server", listed under Already There, Left as Sent with a line saying location is still
on the server, and still exactly one copy in Immich. If you see a second copy or "couldn't tell", note the line.

**P3 (optional, after P2). Replacing a kept copy (M4).** In Immich delete that copy and empty the trash. In the app
publish the photo again with All except location and choose **New Copy**. In Immich the new copy's info shows no
location.

When done, remove the server in the app's Server sheet (that deletes the scratch copy's saved key), quit, and run
`rm -rf ~/gus-400-qa`.

### Not checked

- A real Immich server, and two real accounts with partner sharing (the fake models owners).
- A real power cut: `kill -9` keeps the system's file cache, so the forced-to-disk attempt write is not shown.
- The real Apple Photos library.
- Quitting through the app's own quit question, and Stop with an answer held (tests only).
- The Xcode 26.3 build (the engineer reports it).

## Not filed

- When a record can't be saved, Activity counts the photo as both published and failed ("Published 2 photos." with
  "6 failed."): the same on `develop`.
- A photo in flight when a lost server stops the run can be listed "not published because publishing stopped" though the
  server took it: `develop`'s wording, and the next publish finds it (seen while dry-running P1's set-up).
- A server that stores a file and then answers a listed 4xx would be sent it again: from the security review, rests on
  how Immich refuses uploads, which `status.md` records.
- No follow-up issues proposed.

## Follow-up

## Owner sign-off (2026-12-22)

The owner signed off on #400 at `62df2168` (source as QA passed it at `dfebf1be`; only `status.md` changed since) after being given the hand check P1 (Publish Results on screen: M1 to M3). Recorded as the
owner's word that it passed, without a result per item.

Not reported as run, and added to #82: P2 (the lookup on a real Immich server) and P3 (M4: delete a kept copy, publish
again with New Copy and a stricter Metadata setting, and confirm the new copy has no location).

Accepted with the sign-off: a key without `user.read` publishes normally but holds a photo with an interrupted upload; a
stricter Metadata setting is not applied to a copy already on the server; each upload costs about 5 ms more.
