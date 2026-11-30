Issue: #297 · Complexity: Hard

# Publishing: Immich share links and Copy Link: status

Owner: swift-macos-engineer. Branch `feature/publish-share-links` (off `develop`).
Spec: the PRD (issue #297, approved 2026-11-30 with rulings Q1 to Q6, RI-1 to
RI-3 and design A3) and [design.md](design.md) (S1 to S15; owner rulings in §15).

**State: Done** (2026-11-30, after the third review round: C4 and C5 fixed). Every acceptance
criterion is built and mapped below to a test, a scripted check or a check for
a person; every finding of `code-review.md` (C1 to C3) and `review.md` (F1 to
F5, and I4), and design rulings R16-1 to R16-7, are answered in **Review
fixes** below; nothing is blocked. Next: code-reviewer (a pass over the F5
commit, on opus) and the designer's confirmation of F5, then qa-tester. Open
for others: **Requirements issues** (RI-E1, informational) and the checks
**For a person** (review.md's M1 to M10).

## Build and test

### After C4 and C5 (2026-11-30, third round)

- `swift test --filter ShareLink`: 37 tests in 4 suites passed.
- `swift test` (full): **1765 tests in 238 suites passed**.
- Test and docs only (no source change), so the bundle and the CI toolchain
  results below stand.

### After F5 and I4 (2026-11-30, second round)

- `swift build --build-tests`: clean; no new warning.
- `swift test` (full): **1765 tests in 238 suites passed**. New suite `Share
  link after Retry Failed` (3 tests: `album`, `individual`,
  `answeredAttemptsStay`).
- Fails without the fix: with `hidesNeverTried` forced to false, `album` and
  `individual` failed (2 issues); restored, all pass. `answeredAttemptsStay`
  guards the other direction (a retry must not hide **not made** or **may
  have been made**) and passes either way.
- `Scripts/build-app.sh`: built and signed `build/Gus.app`.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (Swift 6.2.4):
  **Build complete**; with the changed files touched and rebuilt, no warning or
  error.
- Determinism: the new tests use the fake server with no timing; the one Stop
  (`individual`, a retry called off) is placed structurally: the retry waits
  at `beforeFirstPhoto` on a stream the test feeds only after cancelling its
  task, so the job always sees the cancel before any photo.

### After the review fixes (2026-11-30, first round)

- Baseline on the branch's tip before the fixes (e5d8cf8): `swift build
  --build-tests` clean.
- `swift build --build-tests`: clean; no new warning (the only ones are the
  pre-existing `SmartAlbumTests.swift:165` and `VirtualCopiesTests.swift:170`).
- `swift test` (full): **1762 tests in 237 suites passed**. New: suite `Share
  link page` (4 tests), and in `Share link runs` `gatewayTimeout`,
  `gapLeavesOutAlreadyThere`, `gapCountsFailedBesideAlreadyThere`,
  `nothingFiled`; `Share link rules.outcomes` gains the transient statuses.
- Fails without the fix: with each fix reverted in place (C1's transient
  check, F2's count, F3's password kept at the press, C2's making mark kept on
  close), the new tests failed (14 issues in 7 tests: `outcomes`,
  `gatewayTimeout`, `gapLeavesOutAlreadyThere` for both kinds,
  `gapCountsFailedBesideAlreadyThere`, `failureKeepsPassword`,
  `closeWhileMaking`); restored, all pass. `nothingFiled` tests a new case.
- `Scripts/build-app.sh`: built and signed `build/Gus.app`.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (Swift 6.2.4,
  `/Applications/Xcode_26.3.app` a symlink to `Xcode-26.3.0.app`): **Build
  complete**; with the changed files touched and rebuilt, no warning or error.

### Before review

- Baseline, `swift build --build-tests` on `develop`'s tip (1619d5f): clean.
- `swift build`: clean, no warnings.
- `swift test` (full): **1754 tests in 236 suites passed** (2026-11-30, after
  the last code change). The new suites: `Share link rules` (10 tests) and
  `Share link runs` (16), in `Tests/PhotoCoreTests/ShareLinkTests.swift`;
  `RemoteConnectionTests.allowlist` now pins five writes.
- `Scripts/build-app.sh`: built and signed `build/Gus.app`.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (Swift 6.2.4;
  `/Applications/Xcode_26.3.app` is a symlink to `Xcode-26.3.0.app`): **Build
  complete**. The changed files were touched and rebuilt under it: no warning or
  error in them (the only warnings are the pre-existing ones at
  `VirtualCopiesTests.swift:170`).

### Determinism

The new tests add no timing: `Share link page` drives `ShareLinkCreations`
(a value type) by hand and sends each create with `ShareLinkMaker` to its own
fake server, so the order of press, close and answer is the test's own;
`gapCountsFailedBesideAlreadyThere` picks the refused upload with a counter
in the upload hook (concurrency 1), not by name or time. No shared state
crosses tests (each has its own fake server, catalog and folder). The rest
below stands.

The run tests use the fake server and no sleeps or timing. Where a Stop must
land at a point, the point is made structural: `personsStop` stops at the
first fully sent upload with its answer held (the publishing engine's pattern);
`stopBeforeCreate` cancels from the server's request handler for
`/api/server/config`, which runs before that answer is sent, and the run waits
at `beforeFirstPhoto` until its task is stored, so the handler always finds
it; `stopWhileAwaitingAnswer` holds the create's answer (`holdLinkAnswer`) and
replaces the ending's deadline (`waitForEndingDeadline`) with one that never
comes (the answer is released) or comes at once (it never is), so neither
branch depends on the clock. No shared state crosses tests: each has its own
fake server, catalog and temporary folder.

## Review fixes (2026-11-30)

| Finding | Fix | Test or check |
|---|---|---|
| **C1** (code review): a 502 or 504 from a proxy said "not made" | `ShareLinkMaker.outcome` takes every transient failure (`PublishFailure.isTransient`: 429, 502, 503, 504, unreachable) as **may have been made**, as `AlbumCoordinator` takes the album create; the create is still sent once | `outcomes` (each status), `gatewayTimeout` (a create answered 504: one create, may exist, **Create Another Link…**, warning); script D |
| **C2** (code review), design **R16-6**: Esc or Cancel while making dropped the making state | New `ShareLinkCreations` (PhotoCore) holds the page and a per-run `making` set, added at the press and removed only when the create's task ends. While a run is making: the results show **Making the share link…** with a spinner in place of **Create Link…**; the page won't open for it and `begin()` refuses a second create; **Retry Failed** is dimmed with **A share link is being made.** (`RetryRefusal.makingLink`; `retry` refuses it too, and `createLink` refuses while a retry is pending); the page's dismissing button reads **Close** while making (Esc the same). The answer is appended to its run when it lands, page open or not; the page closes on a made link or a lost answer and stays on a failure (R16-3) | `closeWhileMaking` (case a: no reopen, no second press; case b: the link lands in the run after the close, and a retry afterwards keeps it); script E |
| **C3** (code review) | Same as F2 | As F2 |
| **F1** (design review), **R16-1** | `PublishText.createLinkCovers`: **This link opens the ‹n› photos of this run that are on the server.** (new key with plural variations, "…the 1 photo of this run that is on the server."); the old key is removed | `LocalizationTests`; scripts D and E print the line |
| **F2** (design review): "didn't finish" counted photos left alone | `PublishRun.gap(of:)` counts only photos that failed or are unfinished (`needsRetry`) and are not in the link, for both kinds | `gapLeavesOutAlreadyThere` (a trashed duplicate; album and individual: no gap), `gapCountsFailedBesideAlreadyThere` (a failed upload beside it: **1**) |
| **F3** (design review), **R16-3**: the page cleared the password before the check | `begin()` copies the password into the press's ticket and leaves the form as typed; the form goes only when the page closes (made link, lost answer, Cancel/Close, Esc, the sheet closing). A failed check, a missing permission or an answered refusal stays on the page with its words; a lost answer closes it to the results | `failureKeepsPassword` (a failed check, then a 500, then a second press: the server's link has the typed password), `lostAnswerCloses` (closed; reopened with no password); script D (`password set` on the link) |
| **F4** (design review): user guide | The Share links paragraphs: R16-1's wording; **Making the share link…**; Create Link… after an answered refusal, only for a run with the option on; the `http://` external domain line (R16-2); R16-4's case; C1's gateway errors; the page's R16-3 and R16-6 behavior | Read; the designer confirms |
| **R16-4**: an album run with photos on the server and none in the album | New `ShareLinkOutcome.nothingFiled`, chosen by `PublishRun.nothingToLink` (album run, a photo `isAccepted`, `linkablePhotos` empty) in the job and in `ShareLinkMaker`; **No share link was made: no photo was added to the album.** in Activity and the results (one key); `createLinkOffer` and `linkWarns` treat it as `.nothingFinished` (the row warns through the counts) | `nothingFiled` (album create refused 400: the case, no create, no offer; Retry Failed files them and **Create Link…** appears; an album run where no upload landed keeps "no photo was published"); script F |
| **R16-5**: Universal Clipboard | No change, as ruled | M2 (design's list) |
| **F5** (design review, second pass), **R16-7** (DQ3) | `PublishRun.hasBeenRetried`, set by the job on the run a retry returns when it started on a photo (a retry called off before any photo returns nil, and one stopped by its server check never reaches the job, so neither counts). `hidesNeverTried` = retried and **Create Link…** offered; then `shownLinkAttempts` leaves out **…publishing was stopped.**, **…no photo was published.** and **…no photo was added to the album.** (`ShareLinkOutcome.neverTried`), and `activityLinkAttempt` (which `PublishText.activityLinkLine` now reads) gives no line for them. A made link, **No share link was made.** with its reason, and **may have been made** stay in both. No new string. User guide: one sentence | `Share link after Retry Failed`: `album` (no retry and a retry that files nothing: shown and in Activity; a retry that files them: neither, **Create Link…** offered), `individual` (a fault stop: shown before; a retry called off changes nothing; a retry that finishes: neither), `answeredAttemptsStay` (a 500 and a lost answer, then a retry: both still shown and in Activity); scripts F and G |
| **C4** (code review, third pass): the called-off retry's assertion checked the test's own run | `individual` now also runs a called-off `job.run(_, retrying: true)` (held at `beforeFirstPhoto`, cancelled first) and checks the run the job returns: not marked retried, the stopped sentence still shown. With `!calledOff` removed from `PublishJob`'s flag line, that assertion failed; restored, it passes | `individual` |
| **C5** (code review, third pass): the user guide's sentence was broader than the rule | Now "Once a **Retry Failed** has published or filed photos and **Create Link…** is offered…" | Read |
| **I4** (design review, second pass) | The unreachable **Making the share link…** caption under `run.linkAttempts.isEmpty` in `ShareLinkResultsSection` is removed | Build; the Making row stays (R16-6) |

The page's rules live in PhotoCore so they are tested without a view;
`PublishModel` keeps only the server check, the create's task and the text.
Debug script: `publish linkpage create nowait`, `publish linkpage wait`, the
page's print adds `dismiss`, and `import server fake fault holdlink
on|off|release` holds the create's answer after the link is made.

### Scripted checks after F5 (2026-11-30, M10's case)

- **F again** (R16-4, R16-7): the album create refused (400): Activity and
  results **No share link was made: no photo was added to the album.**, no
  Create Link…. After Retry Failed filed the photos: the results' Share Link
  section is **Create Link…** alone (snapshot), and the retry's Activity
  message has no link line.
- **G** (R16-7, a stopped run): upload answers held, the person's Stop at
  the first fully sent upload: Activity and results **No share link was made:
  publishing was stopped.** with **Create Link…**. After Retry Failed: **Create
  Link…** alone, no link line in Activity.

### Scripted checks after the fixes (2026-11-30)

Same setup as below (a copy with identifier `dev.scratch.sharelinks`,
`--library-root` on copies of a `photobench generate --jpeg 4 --dng 0 --heic
0` library, never activated, fake server). Nothing was copied to the
pasteboard.

- **D** (C1, F1, F3): the run's create answered 504: Activity **A share link
  may have been made…**, results **Create Another Link…**, warning. The page
  reads **This link opens the 4 photos of this run that are on the server.**;
  with a password typed and a 500 queued, Create Link leaves the page `failed
  'No share link was made. The server answered 500. “Status 500”'` with the
  password `set` (snapshot: the dots still in the field); the second press
  closes the page, and the server's link has `password set`.
- **E** (C2, R16-6): the run's create refused (500) and one upload refused;
  the create's answer held. Create Link: the page shows `making`, `dismiss
  'Close'` (snapshot: spinner, **Close**, Create Link dimmed). Close: the
  results show **Making the share link…** in Create Link…'s place, **Retry
  Failed** dimmed with **A share link is being made.** (snapshot); the page
  won't reopen; Retry Failed is refused. Released: the link lands in the run
  (**Link to 127.0.0.1:…**, gap **1 photo that didn't finish isn't in this
  link.**), Retry Failed enabled again; one link on the server.
- **F** (R16-4): a new album whose create is refused (400): Activity and
  results **No share link was made: no photo was added to the album.**, no
  Create Link…, the row a warning through **4 failed.**; after Retry Failed
  (faults cleared) the photos are filed and **Create Link…** appears. See
  DQ3 for the line that stays.

Fixture note: `FakeImmichServer` answers a second canned status for the same
route with the first one's status while that fault is listed; the scripts
clear faults between them (`fault clear`). Tests are unaffected.

## Q7: Immich verification (2026-11-30)

Read from source, not observed live: `open-api/immich-openapi-specs.json`,
`server/src` and `web/src` at tags `v3.2.0` (the app's minimum) and `v3.4.2`
(the latest release, published 2026-11-18), through the GitHub API. No Immich
server was contacted. The live check (AC17) is the owner's.

1. **The link's address.** The web app builds it as
   `new URL(Route.viewSharedLink(link), externalDomain || location.origin)`
   (`web/src/lib/services/shared-link.service.ts`, `asUrl`), and
   `viewSharedLink` is `slug ? /s/<encodeURIComponent(slug)> : /share/<key>`
   (`web/src/lib/route.ts`), identical at both tags. The app never sends a
   slug (R4), so the form is **`/share/<key>`**. The key is `randomBytes(50)`
   as base64url (`SharedLinkService.create`, `mapSharedLink`): 67 characters
   of `A-Z a-z 0-9 - _`. Because the path starts with `/`, `new URL` drops any
   path of the external domain: the app does the same. For the saved address
   (the web app's `location.origin` stands for it) the saved path prefix, if
   any, is kept, since that is where the person reaches the server.
2. **`GET /server/config` and its replacement.** Both tags mark it deprecated
   since v3.2.0 with `replacementId: 'getPublicConfig'`, which is
   `GET /public/config` (state Alpha). **`/public/config` carries no
   `externalDomain` at either tag** (3.2.0: `oauth`, `passwordLogin`,
   `server.loginPageMessage`, `theme`; 3.4.2: `ffmpeg`, `map`, `oauth`,
   `passkey`, `passwordLogin`, `server.loginPageMessage`). The only other
   routes carrying it need a key and a permission: `GET /config`
   (`userConfig.read`, Alpha; the 3.4.2 web app reads it there) and
   `GET /admin/config` (admin). So the one public, keyless read of the
   external domain on both versions is **`GET /server/config` itself**
   (`@Authenticated({ public: true })`, `ServerConfigDto.externalDomain`,
   required, `""` when unset). The app reads it, without the key, as R17
   says. If a later Immich removes it, the read fails and R8's fallback (the
   saved address) applies; nothing else breaks. Moving to `GET /config` would
   send the key and need `userConfig.read`, which the owner did not approve:
   not done. This answer does not change a requirement (R17 is met as
   written); it is reported in the hand-off so product can note it.
3. **`sharedLink.create` on the key permission list.** It is in the
   `Permission` enum at both tags (`sharedLink.create`, `.read`, `.update`,
   `.delete`), and `POST /shared-links` carries
   `x-immich-permission: sharedLink.create` at both. `requireAccess` for
   `albumShare` and `assetShare` checks ownership (owner, or an editor of a
   shared album; owner, album or partner for assets), not key permissions, so
   `sharedLink.create` is the only key permission the create needs. A refusal
   for ownership is `400 "Not found or no albumShare access"` (or
   `assetShare`).
4. **The create's rules** (`SharedLinkService.create`, both tags):
   `allowUpload: dto.allowUpload ?? true`; `showExif: dto.showMetadata ?? true`;
   `allowDownload` false whenever `showMetadata` is false (3.2.0:
   `showMetadata === false ? false : allowDownload ?? true`; 3.4.2:
   `showMetadata !== false && (allowDownload ?? true)`, the same truth table);
   `expiresAt || null`; `description || null`; `slug || null`; `password` as
   sent. The body's `albumId` and `assetIds` must be UUIDs. The answer is 201
   `SharedLinkResponseDto`, with `key`, `slug`, the link's album or assets
   (large for a long run) and **`password` echoed in plain text**
   (`password: sharedLink.password`): the app's decoder reads only `key`, and
   the body is dropped after it.
5. **Remembered choices.** `remotePublishSettings.choices` is a JSON `TEXT`
   column holding `PublishChoices`, whose decoder reads each key with a
   default. Two new optional keys (`linkShowsMetadata`, `linkAllowsDownload`,
   both default off) fit **without a migration**; an older build reading them
   ignores them. Show metadata and Allow download are remembered (S8).

## What was built

- **Network (PhotoCore `Remote/`).** `ImmichEndpoint.serverConfig`
  (`GET /server/config`, no key, 64 KiB cap) and `.createSharedLink`
  (`POST /shared-links`, `sharedLink.create`, 16 MiB cap like the album
  calls); both on `RemoteRequestAllowlist`, nothing else.
  `RemotePublishDestination` gains `externalDomain()` (never fails: nil when
  unset or unreadable) and `createSharedLink(_:)` (returns only the key; the
  answer's password and photo list are not decoded).
- **`ShareLinks.swift`.** `ShareLinkPassword` and `ShareLinkAddress`, whose
  description, debug description and mirror hide the password and the key;
  `ShareLinkBody` (type, album id or photo ids, the two choices,
  `allowUpload: false`, `expiresAt` and `password` only when given; ids must
  pass `RemoteAsset.isServerID`); `ShareLinkAddress.make` (Q7's form; R11's
  reach from the base chosen, design §11); `ShareLinkMaker` (config read,
  then one create in a task of its own: a Stop before it is sent makes no
  link, after it the answer is awaited until the ending bound; a lost or
  unreadable answer is "may have been made" and is never resent);
  `ShareLinkForm` (the sheet's rules); `ShareLinkExposure`; and `PublishRun`'s
  `shareLink` options and `linkAttempts`, with the coverage rules
  (`linkablePhotos`, `linkedPhotos`, `photosForNewLink`, `createLinkOffer`,
  `gap(of:)`, `linkWarns`, `newestLink`).
- **The run.** `PublishJob` makes the run's one link after every photo's steps,
  only when the run completed (no Stop, no fault) and a photo finished;
  never on a retry. The password is a job property, dropped with the job when
  the run ends. Progress phase `.linking` ("Making the share link…", spinner,
  Stop enabled).
- **Permissions.** `PublishPermissions.shareLink`, `Missing.shareLink`
  (included in `isEmpty`, so the Server section's Check Again line shows);
  required only while the option is on; never by a retry's check.
- **Remembered.** `PublishChoices.linkShowsMetadata` and `linkAllowsDownload`
  in the existing JSON (no migration), saved only by a run with the option on.
- **App.** `ShareLinkViews.swift` (one `ShareLinkControls` view for the sheet
  and the Create Link page; the results' Share Link section; the page);
  `PublishSheet` (the section after Album, scrolled into view when turned on,
  Reduce Motion honored; Publish's hint), `PublishResultsSheet` (the section
  first; the page in place of the main page), `PublishModel` (the form,
  password copy and reset at start, Cancel clears the password, the Server
  sheet detour keeps it, Copy Link with the concealed marker, Create Link),
  `PublishText` (every string of design §9), File ▸ Copy Share Link
  (`LibraryMenuContext.hasShareLink`), the Activity spinner, the key captions'
  sentence in `ServerText`, 60 catalog keys (counts with plural variations).
- **Fake server.** `GET /server/config` (public, `setExternalDomain`) and
  `POST /shared-links` with Immich's rules (ownership checks, `allowUpload`
  true when left out, download off when metadata is hidden, the password
  echoed), `sharedLinks`, and the `holdLinkAnswer` fault.
- **Debug script.** `publish link …`, `publish results link|copy`,
  `publish menucopy`, `publish linkpage …`; `import server fake fault domain`
  and `import server fake links`. None prints a password, a key or an address.

### The two items design.md left to the engineer

- **AutoFill (§4.3, M1).** Both fields are `SecureField`s with
  `.textContentType(nil)` (SwiftUI, macOS 11+, checked in the SDK's
  swiftinterface: it sets the environment's content type), so no
  `password` or `newPassword` type reaches them. Whether macOS offers
  anything on focus, typing or Publish cannot be seen from a script: M1.
- **Concealed pasteboard type (§6.3, M2).** Copy Link declares `.string` and
  `org.nspasteboard.ConcealedType` (an empty string), the nspasteboard.org
  convention. The scripted check reads both back (`concealed true`); that a
  paste into another app still works, and what a clipboard manager does, is M2.

## Acceptance criteria

| AC | Covered by |
| --- | --- |
| AC1 | `optionOff` (no `/shared-links` or `/server/config` request; writes are the uploads only); script A |
| AC2 | `form` (`reset`); `begin()` and `start()` call it; script A: the reopened sheet reads option off, Never, no password |
| AC3 | `albumLink` (one album create after the last upload and filing; config without the key); `personsStop` (Stop mid-run: none); script A |
| AC4 | `individualLink` (exactly the run's photos; the skipped one absent) |
| AC5 | `body`, `immichRules` (a body without `allowUpload` gets uploads on), `choicesAndPassword`; script A/B `fake links` body keys |
| AC6 | `downloadNeedsMetadata`, `form`, `immichRules`, `choicesAndPassword`; script A (download dimmed and cleared) |
| AC7 | `body` (each expiry), `choicesAndPassword` |
| AC8 | `exposure` (which text); scripts A and B print the text; drawn in B2 (snapshot) |
| AC9 | `address`, `externalDomain` (domain, empty, config failing: run not failed) |
| AC10 | `redacted`; scripts A and C (pasteboard: link, host, key present, concealed); C searched the catalog with its WAL, the preferences of the copy's identifier, the unified log of the launch and every debug output for the key, the password and `/share/`: none |
| AC11 | `twiceToOneAlbum` |
| AC12 | `address`, `albumLink` (http at 127.0.0.1: local and unencrypted); script A prints the line |
| AC13 | `missingPermission` (403 names sharedLink.create; uploads and filing complete), `permission`; script B (issue under the option, Publish dimmed) |
| AC14 | `lostAnswer` (sent once with retries allowed; may exist), `gatewayTimeout` (a 504: may exist); scripts B, D |
| AC15 | `partialAlbum`, `partialIndividual`, `gapLeavesOutAlreadyThere`, `gapCountsFailedBesideAlreadyThere` |
| AC16 | `allowlist` (both suites) |
| AC17 | For a person (the owner): live check on throwaway Immich 3.2.0 and 3.4.2 |
| AC18 | After Ship: the user guide is updated here; the proposed `CLAUDE.md` wording is below; the roadmap's principle 3 and `docs/SCOPE.md` are the product manager's |
| AC19 | `body`, `choicesAndPassword`; script C (`password set` on the server's link) |
| AC20 | `redacted`, `choicesAndPassword` (every catalog row); script C's search. Keychain: no code path gives the password to a key store (`ShareLinkPassword` is never Codable and is used only by the form, the job and the body builder); debug launches use the in-memory store |
| AC21 | `form`; scripts A and C (reopened: password empty, also after a run with one and with remembered choices) |
| AC22 | `form`, `remembered`; script A (first opening: both off) |
| AC23 | `faultStop` |
| AC24 | `optionOff` (never offered), `personsStop`, `partialIndividual`, suite `Share link page` (`opens`, `failureKeepsPassword`, `lostAnswerCloses`, `closeWhileMaking`); scripts C, D, E (the page's password starts empty; the offer goes once a link covers the photos) |
| AC25 | `exposure`; script A (existing album: the note), B (new album: none) |

## Scripted checks (2026-11-30)

A copy of `build/Gus.app` with the identifier `dev.scratch.sharelinks`
(re-signed ad hoc), run as `<copy>/Contents/MacOS/Gus --library-root <scratch>
--debug-script "…"`, never activated, on copies of a `photobench generate
--jpeg 4` library imported with `photobench import`, against the fake server.
The plain-text clipboard was saved before and restored after (the Copy Link
checks write to the general pasteboard).

- **A**: the section off, then on; metadata and download pairing; expiry
  caption; password unconfirmed, mismatched, matched; a run to a new album:
  Activity line (local, http), results row, Copy Link and File ▸ Copy Share
  Link (pasteboard: link, host, key, concealed), menu states, the server's
  link (`allowUpload false`, `password set`, `expires set`); reopened: off,
  Never, no password, metadata remembered, the existing album's note.
- **B**: a key without `sharedLink.create` (issue above the exposure text,
  Publish dimmed, drawn); a 500 on the create (not made, the server's words,
  Create Link…); the page (cover line, password dims Create until confirmed),
  a link made from it; a lost answer (may exist, Create Another Link…,
  warning row).
- **C**: a Stop with held answers (not made: stopped; Create Link… for the 2
  photos on the server); the page with a password; the search above.

Snapshots render a sheet only after a `wait`: one taken right after a command
shows the previous frame (true of every SwiftUI sheet here, not this one).

## For a person

- **M1** (design §4.3): with a password typed, nothing is offered by macOS on
  focus, typing or pressing Publish (no saved password, no strong password, no
  save to Keychain), in the publish sheet and on the Create Share Link page.
- **M2** (design §6.3): paste a copied link into Notes or Messages (the
  concealed item must still paste); in a clipboard manager, if installed, the
  link should not be kept.
- **M3**: the sheet at its smallest height with the option on, from **Create
  share link** to **Publish** with the keyboard only; the section scrolls into
  view when the option is turned on.
- **M4 / AC17**: throwaway Immich 3.2.0 and 3.4.2, a link of each kind opened
  signed out, without the key; the metadata and download choices honored; an
  album link showing a photo added after it was made (design §11).
- **M5**: the dimmed **Allow download** reads as depending on **Show
  metadata**; **Copy Link** reads **Copied** with a check mark for two
  seconds.

## Proposed Network rule for `CLAUDE.md` (the owner's file)

Applied by the owner (bdd58bd, "five writes" and the keyless config read). The
review fixes add no request.

In the **Network** rule, replace "and, for publishing only, four writes
(`RemoteRequestAllowlist.writes`: upload an asset, create an album, add assets
to an album, create a stack)" with:

> and, for publishing only, five writes (`RemoteRequestAllowlist.writes`:
> upload an asset, create an album, add assets to an album, create a stack,
> create a shared link), and one more read, the server's public configuration
> (`GET /server/config`, sent without the key, only for a share link's
> address; deprecated since Immich 3.2.0 and kept because its replacement has
> no external domain).

and add after "No request updates or deletes anything on the server; adding
another write needs the owner's approval.":

> A shared link is never read, changed or removed: there is no `GET`, `PATCH`
> or `DELETE` on `/shared-links`. A share link is made only when the person
> turns it on for a run, or with Create Link… in the results, and its create
> is sent once: a lost answer is never sent again (`ShareLinkMaker`). The
> link's key and address, and the password typed for it, live only in memory
> (`ShareLinkAddress` and `ShareLinkPassword` print without them) and are
> never written to the catalog, preferences, the Keychain, logs, Activity or
> debug output; the password goes only in the create body, and the answer's
> copy of it is not read.

and in the caps sentence, after "an error's body at 64 KiB": "(the shared
link create's answer at 16 MiB, the public configuration at 64 KiB)".

## README

Publishing's key permissions gain an optional one: **sharedLink.create**,
needed only for a share link. No build command, requirement or layout change
apart from the new files.

## Design questions

- **DQ3** was ruled by R16-7 (design.md §16) and is built (F5 above). Its
  text as asked:
- **DQ3. The link line after a Retry Failed that finished photos** (
  2026-11-30). When the run's own attempt was **No share link was made: no
  photo was added to the album.** (R16-4), **…no photo was published.** or
  **…publishing was stopped.**, and a Retry Failed then files or uploads
  photos, the results still show that sentence above **Create Link…**, and
  the Activity message posted at the retry's end repeats it (it reads the
  run's first attempt). Script F shows it: after the retry filed all 4,
  Activity says "no photo was added to the album". Before this round the same
  was true of the other two sentences. Options: (a) keep it: it describes
  the run's first ending, and Create Link… shows what can be done now (no
  cost); (b) after a retry, drop the sentence from the results when
  **Create Link…** is offered and leave the link line out of the retry's
  Activity message (a few lines in `shownLinkAttempts` and
  `activityLinkLine`, no new string); (c) a new sentence such as **No share
  link was made yet. Create Link… makes one.** (one key). Recommendation:
  (b). Ruled as R16-7, a refinement of (b): built.

Ruled (design.md §16): DQ1 by R16-1, DQ2 by R16-2, DQ3 by R16-7; all applied.

- **DQ1. "Photos that finished" on the Create Share Link page.** After a Stop
  with stacking on, the results count the two uploaded photos as "2 are on the
  server but not finished" (their stack step never ran), while the page's top
  line says **This link covers the 2 photos that finished.** For a link to
  photos, a photo is in it once it is on the server, whatever its stack step
  did (R3: "the uploaded edits"); for an album link, once it is filed.
  Options: (a) keep the string (no cost); (b) reword the photos case to
  **This link covers the ‹n› photos this run put on the server.** (one catalog
  key, plural variations, no logic). Recommendation: (b). The same applies to
  the caption **‹n› photos that didn't finish aren't in this link**, which is
  accurate (those were not uploaded) and can stay.

- **DQ2. An `http://` external domain on a public host.** R11 and §6.5 cover
  a local-network or http base; a saved address over http is always local
  (the transport policy), but Immich's external domain can be
  `http://photos.example.com`. The link then opens anywhere and isn't
  encrypted. Built: the results show the existing sentence **It isn't
  encrypted: its address starts with http://.** under the link, and Activity
  the plain **A share link was made. Copy it from the results.** Options: (a)
  keep that; (b) also an Activity line for it (a new string); (c) no message
  (the link works). Recommendation: (a).

## Requirements issues

- **RI-E1 (informational, no change needed).** R17 says the deprecated
  `GET /server/config` has "a replacement the engineer must find". Its
  declared replacement, `GET /public/config`, has no external domain at 3.2.0
  or 3.4.2 (status.md, Q7, item 2), so the app reads `GET /server/config`
  itself, public and without the key, as R17 approves. When Immich removes it,
  links fall back to the saved address (R8, R11). Product may want R17's
  parenthetical and the Dependencies to say so; the requirement itself holds.

## Notes

- R18 says the run releases its copy of the password once the create is
  sent. The job holds it as a property until the run ends, a moment after the
  create (the config read and the create are the run's last steps); it is in
  memory only throughout.
- A Stop during the link step leaves the run's ending as completed (every
  photo's steps were done): the Stop affects only the link, as design §5
  describes.
- R11's rule is applied to the base address chosen (design §11: "Host for
  R11 comes from the base address chosen by R8"), so an external domain on a
  local host gets the local-network line too. An `http://` external domain on
  a public host (a saved address can't be one) gets only **It isn't
  encrypted: its address starts with http://.** in the results and the plain
  Activity line: see DQ2.

## Follow-ups proposed

- **Publishing: the external domain when Immich drops `GET /server/config`**
  (enhancement). Body: Immich marks `GET /server/config` deprecated since
  3.2.0; its replacement `GET /public/config` has no `externalDomain`, and
  the only other source, `GET /config`, needs the key and `userConfig.read`.
  Share links read the deprecated route without the key (issue #297, status.md
  Q7) and fall back to the saved address if it fails. Watch each Immich
  release; when the route goes or a public replacement gains the field, decide
  with the owner whether to read the new one (a Network rule change).
