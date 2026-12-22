# Publish runs lost on a crash, and catalog read errors (#400): design review

**Verdict: pass with changes.** The two new catalog lines are right as sentences. D1 to D3 should be fixed before
QA: the text appended to the new lines is raw database output, a failed lookup is reported as an upload that didn't
finish, and the guide says an edit is sent again when a caption edit isn't.

This is a wording review by reading (no launch, and no `git diff`: the reviewer had no shell, so the changes were
found from `status.md` and the sources). There is no `design.md`; the review is against the **Bug** section of
`status.md`, the neighbouring Publish Results lines and the HIG's writing guidance.

## Requirements

| Requirement | Result |
|---|---|
| A read error is reported as a read error, and can be retried (Bug 2) | Pass, with D1 |
| "Removed from library" only when the catalog was read and lacks the photo | Pass |
| New lines follow the "not published: …" pattern: lower-case start, full stop, reason after a space | Pass |
| "The library's catalog" is the term the app and guide already use | Pass (both damaged-catalog alerts, Data locations) |
| No new UI for the server check (owner's ruling) | Pass |
| A server that can't say: the line is true and says what happens next | **Fail** (D2) |
| Guide paragraph is accurate and says when a photo can be uploaded twice | **Fail** (D3, D4) |
| Clean room and naming: no product name or borrowed wording in the new strings | Pass |
| How the lines look in the sheet | Needs manual check (M1) |

**Backup pointer: don't add one.** The usual causes (full disk, permissions, a disk gone) aren't cured by a restore,
and a restore forgets what was published, so it can cause the duplicates this fix prevents. A damaged catalog already
has its own alert, which points to Data locations. **Retry Failed** is the button under the list, so the line doesn't
need to name it.

## Findings

### D1 (Must): the appended reason is a raw database error

The reason is `error.localizedDescription`. For GRDB's `DatabaseError` that is the whole description, statement
included, so a full disk reads:

> not published: the library's catalog couldn't be written to, so nothing was sent. SQLite error 13: database or
> disk is full - while executing `INSERT INTO "remoteUploadAttempt" (…) VALUES (?,?,…)`

It has no full stop, names internal tables, buries the one useful phrase, and repeats for every photo. Error text
should be plain and free of jargon (HIG, Writing).

Fix: show SQLite's message as a sentence, and keep the full error in the log. `CatalogFile.problem` already takes the
message; the reason also needs a capital and a full stop.

```swift
/// A catalog error as Publish Results shows it: SQLite's own words as a sentence, never the statement.
static func catalogReason(_ error: any Error) -> String {
    var text = (error as? DatabaseError)?.message ?? error.localizedDescription
    if let first = text.first { text = first.uppercased() + text.dropFirst() }
    if let last = text.last, !".!?".contains(last) { text += "." }
    return text
}
```

Result: "… so nothing was sent. Database or disk is full."

Use it for every catalog reason a publish keeps: `PublishCatalogReads` (both `failure` assignments and the read in
`photo`), and in `PublishJob` the `sourcesFailure`, the attempts read, `beginUploadAttempt` and `record` (the last
feeds the older "published, but the app couldn't record it.", which has the same fault).

### D2 (Must): a lookup that fails is reported as "the upload didn't finish"

When the server can't say, `settleEarlierUploads` sets `.uploadInterrupted`, so the person reads
**"not published: the upload didn't finish."** with no reason. The upload may well have finished; that is why the app
asked. Someone who believes the line may upload the file by hand and make the duplicate. A 500 or an unreadable answer
is also lost, where the other server failures show it.

Give the lookup its own failure, with the cause appended as the other server lines do. The wording follows
"the app couldn't tell whether the album “‹name›” was made."

> not published: the app couldn't tell whether the server already has it, so nothing was sent.

followed by a space and `PublishText.cause(cause)`.

**More than 50,000 photos** (`.remote(.tooLarge)`) takes the same path today, and is a dead end: Retry Failed and every
later publish meet the same limit and show the same line. It is very unlikely, but it needs its own line and a way out,
with no reason appended (the generic cause would read "The server's answer could not be read", which is wrong):

> not published: the server has too many photos from around this one's date to tell whether it already has it. Retry
> Failed can't get past this. Look for the photo in Immich, and if it isn't there, export it and upload it there.

Both are new String Catalog keys. `.uploadInterrupted` keeps its line for an upload that really was cut off. Tests
that expect it from a failed lookup change with it.

### D3 (Must): the guide says an edited photo is sent again; a caption edit isn't

"If you edited the photo in between, the edited one is sent as a new photo." Only a change to the picture or the file
settings does that. A new caption, title, keywords or **Metadata** choice leaves the earlier upload in place, and the
run reports it as already on the server. Someone who removed location through **Metadata** would believe the server's
copy had been replaced. No Skip or New Copy question appears either.

### D4 (Should): the guide leaves out when a photo can still arrive twice

`status.md` lists the remaining cases (date changed in Immich, locked folder, publishing again while the server is
still taking the file in). The paragraph mentions none, so it reads as a guarantee.

**Replacement for D3 and D4**, in place of the text from "If publishing ends just after" to "asks first." (the two
"results say" sentences assume D2):

```markdown
If publishing ends just after a file has
been sent, because you stop or quit, the server is lost or the app crashes, the
server may have a photo the app hasn't recorded. It isn't marked In Library
yet. When you next publish it, the app first looks for that file on the server.
If it is there, the app records it, reports it as already on the server and
sends nothing, so a caption, title, keywords or **Metadata** choice you changed
in between doesn't reach the server's copy; to send it, publish the photo once
more and choose **New Copy**, which adds a second photo. If you edited the
picture or changed the file settings in between, or an update of the app draws
it differently, it is sent as a new photo, without the Skip or New Copy
question. While the server can't say whether it has the file, the photo isn't
sent and the results say the app couldn't tell. A photo can still end up on the
server twice if you changed its date or moved it to the locked folder in Immich,
or publish it again while the server is still taking in the first upload.
Quitting while publishing asks first.
```

### D5 (Nit): the Apple Photos topic names only the late answer

A crash after Photos accepts a photo and before the record is written has the same result (`status.md`, **Apple
Photos**). In "Publishing again to Apple Photos", replace "If Photos answers later than that, the photo may be in
Photos with no record" with:

> If Photos answers later than that, or the app crashes just after handing a photo over, the photo may be in Photos
> with no record

## Manual checks

- **M1.** Publish Results with a catalog line and a lookup line: two sentences and a reason wrap inside the sheet
  beside the name column, without clipping or pushing **Retry Failed** and **Done** out of view.

## Not filed

- **Retry Failed** can be called off with only a log entry when the folder map can't be read: the sheet closes and
  nothing follows. It needs a read to fail just after the check's own read succeeded, and an unreadable catalog in the
  check already behaves this way.
- While the app looks for an earlier upload, Activity still says it is rendering. The ruling was no new UI, and the
  lookup is normally brief.
- "it was removed from the library before it was published." doesn't follow the "not published: …" pattern. The line
  is older than this fix and is now only shown when true.
