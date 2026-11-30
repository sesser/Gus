# Publishing: Immich share links and Copy Link: code review

Owner: code-reviewer. Date: 2026-11-30. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/publish-share-links`, f07ed15..63e3c9e (7 commits; source in
7fb72f2, ce35ccc, 63e3c9e). Build and tests: `swift build` clean; full
`swift test` **1754 tests in 236 suites passed**; `Share link rules` and
`Share link runs` (26 tests) passed **100 of 100** consecutive runs; the CI
toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/… swift build
--build-tests --scratch-path .build-xcode26.3`) reports Build complete at this
head.

## Verdict

Not ready yet, but close. The Network rule is kept exactly (one write, one
keyless read, nothing that reads, changes or removes a link), and no secret
reaches any store or printout. Two Should-fix findings remain, both about R13's
"never a second public link the person can't see": a 502 or 504 from a reverse
proxy is reported as "not made", and an in-flight Create Link can be duplicated
or lost through Esc.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoCore/Remote/ShareLinks.swift:437-447` (`ShareLinkMaker.outcome`) | Every `.refused` answer maps to `.notMade`, including 502 and 504. The publishing engine treats those as lost answers: `PublishFailure.isTransient` lists 429/502/503/504, and `AlbumCoordinator.add` (`PublishJob.swift:497-503`) takes a transient failure of the album create as "the album may have been made". A gateway's 502 or 504 means the request may have reached Immich and been carried out. | Immich runs behind nginx (common) and the create takes longer than `proxy_read_timeout`, for example a large individual link whose answer lists every photo. nginx answers 504 while Immich commits the link. The results say **No share link was made.** with "The server answered 504", Activity is a plain "not made", and `createLinkOffer` is `.first` ("Create Link…", not "Create Another Link…"), with no advice to check Immich. Pressing it makes a second public link. The first one exists on the server and the app never told the person about it. | R13, R12; consistency with the engine's own lost-answer rule (CLAUDE.md Network: "an album create is never sent again before the album it may have made is looked for") |
| C2 | Should fix | `Sources/PhotoApp/Model/PublishModel.swift:1161-1214` (`closeLinkPage`, `createLink`), `Views/ShareLinkViews.swift:209`, `Views/PublishResultsSheet.swift:40` | Once Create Link is pressed, the only "in flight" state is `linkPage.state == .making`. **Cancel** (enabled while making), **Esc** (`onExitCommand`) and closing the sheet (`onDisappear`) all call `closeLinkPage()`, which drops that state while the create's Task runs on. Nothing else records that a create is outstanding for the run. | (a) A duplicate link: press Create Link, then Esc while it reads **Making the share link…**. The main page shows **Create Link…** again, because the attempt is not yet in `linkAttempts`, so `createLinkOffer` is unchanged. Press it and Create Link again: a second `POST /shared-links` for the same photos. This breaks R15 ("photos … not in a link made this session") and is the double create R13 guards against. (b) A lost link: press Create Link, then Esc, then **Retry Failed** (enabled, since `isPublishing` is false). The create's answer is appended at line 1194 to `runs[index]`. When the retry ends, `finish` (line 931) replaces `runs[index]` with the retry's copy, which was taken before the append. The made link disappears from the results and from File ▸ Copy Share Link, but it exists on the server (R9: "it lives in the run's results until quit"). | R13, R15, R9 |
| C3 | Nit | `Sources/PhotoCore/Remote/ShareLinks.swift:318-328` (`gap(of:)`) | The "didn't finish" count is `items.count − filed` (album) or `items.count − attempt.photos.count` (individual). That count includes photos left alone as already there (in the trash, hidden or unreadable). Their album step stays `.pending` (`PublishJob.swift:642`), and `needsRetry` excludes them (`isUnfinished` requires `alreadyThere == nil`). | An album run of 5 where 1 photo is a duplicate in the server's trash: 4 are filed and linked, and the caption reads **1 photos that didn't finish aren't in the album, so they aren't in the link. Retry Failed adds them to it.** No Retry Failed is offered for that photo, and none would file it. The individual-link caption has the same miscount. | Correctness of results text (design §6.2) |

## Questions

For the designer (relay through the main session):

- **Q-D1. "No photo was published" after an album that could not be made.**
  Suppose the album create is refused with an answer that is not a fault
  (`AlbumCoordinator`: a 400 has `error.stop == nil`). The run completes with
  every photo uploaded and none filed. `linkablePhotos` is then empty for an
  album run, so the link step records `.nothingFinished`, and Activity and the
  results say **No share link was made: no photo was published.** while the
  counts show the uploads. The string is design §6.5's. Should this case get
  its own words, such as "no photo was filed in the album"? Or should "finished"
  be worded so the sentence stays true?
- **Q-D2. Universal Clipboard.** Copy Link marks the item concealed
  (`org.nspasteboard.ConcealedType`, design §6.3), but the general pasteboard
  still goes to the person's other devices through Universal Clipboard.
  `NSPasteboard.prepareForNewContents(with: .currentHostOnly)` keeps it on
  this Mac. Is the cross-device paste wanted, for example pasting into Messages
  on a phone, or should the link stay on this Mac? Either is defensible; the
  design does not say.

For the main session (not findings against the engineer):

- **CLAUDE.md's Network rule** still says "four writes" and lists no
  `/server/config` read; the code now has five writes and the new read (R19,
  AC18). The wording proposed in `status.md` ("Proposed Network rule") matches
  the code as built. I checked the endpoint, the allowlist entries, the caps
  and `sendsKey`. The owner needs to apply it before the pull request.
- **16 MiB cap on the create's answer** (same as the album calls). Immich's
  answer lists every photo of an individual link. Past the cap, the link is made
  and the run reports "may have been made", which is safe but wrong. That
  needs a run of several thousand photos; the answer size per photo was not
  measured. This is worth a look at the AC17 live check, not a finding.

## Checked and fine

- **Allowlist (R16, R17, AC16).** The allowlist adds exactly
  `POST ^/shared-links$` and `GET ^/server/config$`. `writes` is the five, and
  `GET/PATCH/PUT/DELETE /shared-links…`, `/public/config` and `/config` are
  refused before a byte is sent (test `allowlist`). The create's ids go only in
  the body and pass `RemoteAsset.isServerID` (`ShareLinkBody.make`). The
  answer cap is 16 MiB for the create and 64 KiB for the config.
- **The key.** `sendsKey` is false for `.serverConfig`, and the test checks
  `!config.sentKey`. The create goes through `ImmichClient.answer`, with no
  `retrying` wrapper, so it is sent once. `lostAnswer` passes with retries
  allowed.
- **Secrets.** `ShareLinkPassword` and `ShareLinkAddress` hide their
  contents in `description`, `debugDescription` and `customMirror`. The only
  reads of the address are `revealed`, used once for the pasteboard
  (`PublishModel.swift:1116`). The only reads of the password are the two
  SecureField bindings and the body builder. Nothing in this code is Codable,
  `PublishRun` is not persisted, and no `Logger` call or debug-script line
  prints either value (`printPasteboard` prints the host and flags only). The
  answer decodes `key` alone. `PublishChoices` gains only two Bool keys.
- **Remembered choices without a migration (Q7).** `PublishChoices` uses a
  tolerant decoder: an old row reads both new keys as off, and an older build
  ignores them. The keys are generic (`linkShowsMetadata`,
  `linkAllowsDownload`). Only a run with the option on saves them
  (`ShareLinkForm.remembering`). The option, expiry and password are reset at
  `begin()` and after `start()`, and the password is also cleared on Cancel.
- **Address (R8, R11).** The link is `/share/<key>` on the external domain's
  origin (path dropped) or on the saved address (path prefix kept). A domain
  without a scheme, or one with userinfo, a query or a fragment, falls back to
  the saved address. The key must be base64url, 1 to 128 characters. Reach
  follows the base actually used.
- **Run integration (R2, RI-3).** The link step runs only for `!retrying`,
  `ending == .completed` and a non-empty `newLinkRequest`. A fault or Stop
  records `.stopped`, and the option off sends nothing (`optionOff`).
- **Stop during linking (design §5).** A Stop during the config read cancels
  it at once (the `Task.isCancelled` check after `externalDomain()` covers an
  answer that already arrived). After the create is handed off it runs in a
  detached task: its answer is awaited until `endingBound` after the Stop, then
  cancelled, giving `.mayExist`. `counter.awaiting` is a Bool, so an unmatched
  `false` is harmless.
- **Swift 6.** `ShareLinkMaker` and its closures are Sendable. `PublishModel`
  work (pasteboard, `runs`) stays on the main actor. No decoding or file I/O is
  added on the main actor.
- **Permissions (R12, AC13).** `Missing.shareLink` applies only with the option
  on and never to a retry's check. Publish is dimmed, with the issue shown
  above the exposure text.
- **Create Link… (R15, A3).** It is offered only when `shareLink != nil`. The
  server is checked through `PublishConnection.connect`, so the key gate
  applies, along with the server-removed and address-changed refusals. The
  password is cleared from the page form as soon as Create Link is pressed.
- **UI rules.** There is no new SwiftUI `ScrollView` (`ScrollViewReader` is
  around the sheet's existing `Form`). The menu item reads
  `LibraryMenuState.hasShareLink` from the focused context. Every new string is
  in `Localizable.xcstrings` (LocalizationTests green), and no brand value was
  added (BrandingTests green).
- **Nothing else touched.** No migration, no edit-stack, rendering or golden
  change, no new package. The debug-script commands change no photos, so they
  need no undo group.
- **Tests and determinism.** Every testable acceptance criterion maps to a
  test that fails without the change (all are new behavior). AC5's "a body
  without `allowUpload` gets uploads on" is shown against the fake's Immich
  rules (`immichRules`). The determinism evidence is 100 of 100 consecutive
  clean runs of both suites, which rules out a flake rate above about 3% at
  95%. On top of that, I checked the structural argument in `status.md`:
  `stopBeforeCreate` cancels from the server handler and re-checks after the
  read, `stopWhileAwaitingAnswer` replaces the deadline, and `personsStop` uses
  the engine's `onFullySent` pattern. There are no sleeps, and each test has
  its own fake server and catalog.

## Follow-up

(After the engineer's fixes: each finding with Fixed, Not fixed (and why) or
Withdrawn, and the commit.)
