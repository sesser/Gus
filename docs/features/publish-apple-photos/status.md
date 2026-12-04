Issue: #299 · Complexity: Hard

# Publishing: Apple Photos: status

Owner: swift-macos-engineer. Branch `feature/publish-apple-photos` (off `develop`).
Spec: the PRD (issue #299, approved 2026-12-03 with rulings RI-1 to RI-3) and
[design.md](design.md) (AP1 to AP12; rulings in §14). Input: spike #333
(`docs/spike-publish-apple-photos`, PR #334, not merged into this branch).

**State: Done** (2026-12-03). Every criterion built and tested; the checks only a
person can make (P1 to P8 of the PRD, M1 to M8 of the design) are listed at the
end for QA.

## Build and test

### Baseline (2026-12-03, branch tip 117c9d2, before any change)

- `swift build --build-tests`: clean apart from two pre-existing test warnings
  (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`).
- `swift test`: **1798 tests in 241 suites passed**.

### Latest (2026-12-03)

- `swift build`: clean, no warnings.
- `swift test` at 0868b9d (the tip): **1820 tests in 244 suites passed**.
  Also at d130b09 (every source change but the two debug-script tweaks of 0868b9d):
  **1820 tests in 244 suites passed** (22 new: 16 in "Apple Photos publishing
  rules" and "… runs", 6 in "Apple Photos boundaries").
- `Scripts/build-app.sh all`: both bundles built, ad hoc signed
  (`codesign -dr -` → `designated => cdhash H"…"` for each), `vtool -show-build`
  of the library app: minos 15.0, sdk 27.2.
- CI toolchain:
  `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`
  (Swift 6.2.4): **Build complete**, no warning but the pre-existing
  `VirtualCopiesTests.swift:170` one; rebuilt after touching every new file, no
  new warning.

### Determinism

The run tests use the fake's continuations (an add held until released, a
request held until answered) and the ending's deadline through an injected gate
(`waitForEndingDeadline`, released by the test), with interrupted retries at zero
delay: no test sleeps or waits on a clock. Two races were found and fixed while
writing them (a photo cancelled during its catalog read was reported removed from
the library; the next photo could be handed over before the previous photo's
stop reached the task group, fixed by the job's halt flag set before the hand-over
turn passes on). After the fix the "Apple Photos publishing runs" suite ran
**30 times clean**, and the Apple Photos and Immich publishing suites together
10 times clean. With no suspected rate left, the structural argument above is the
claim; 30 clean runs bound a remaining flake below about 1 in 10 at 95%.

## What was built

PhotoCore (`Sources/PhotoCore/PhotoLibrary/`, new):

- `PhotoLibraryDestination`: the destination protocol (status read, request,
  add), `PhotoLibraryAccess`, `PhotoLibraryStop`, `PhotoLibraryFailure` (the
  PHPhotosErrorDomain codes of R12 mapped to stops and per-photo failures),
  `PhotoLibraryPublishing` (fixed address and destination id, the launch rule,
  the creation-date rule, the "published before" lookup, the settings URL and the
  `tccutil` line).
- `PhotoLibraryPublishJob`: a sibling of `PublishJob` sharing the run model,
  records, progress, `RemoteUploadEnding` (the one 10 s bound) and the render step
  (`PublishRendering`, lifted out of `PublishJob` unchanged). Adds go one at a time
  in grid order (`AddTurns`), each recorded before the next starts; a Stop records
  the add in hand if Photos answers before the deadline.
- Shared types gained cases: `RemoteProvider.applePhotos`,
  `PublishStop.photoLibrary`, `PublishItemFailure.photoLibrary`,
  `PublishRun.isPhotoLibrary`.

PhotoFixtures: `FakePhotoLibrary` (in memory; states, held requests and adds,
queued failures, a copy of every file handed to it).

PhotoApp:

- `SystemPhotoLibrary.swift`: the only file that imports `Photos`; add-only
  status, request and `PHAssetCreationRequest`; every call re-checks the launch
  rule and fails closed.
- `PublishModel`: `photoLibrary` (the real one only for a normal bundled launch),
  Destination choice, access reads (choose, activation, Check Again), the request
  only at Publish, Skip or New Copy for Apple Photos (`Question.Target`), the run,
  Retry Failed (access check as the job's checking phase, `PublishRetryOutcome`),
  remembered choices, Open System Settings… through an injectable opener, Copy
  Command.
- `PublishSheet` + `PhotoLibraryDestinationRows`: Destination pop-up (Apple Photos
  first), captions, iCloud line, not-asked line, denied and restricted blocks with
  Check Again, Open System Settings… and the closed disclosure with the command
  (`Text(verbatim:)`, monospaced 11 pt) and Copy Command; Album, Show in, Share
  Link and Stacking hidden; Files caption per level; **Waiting for permission…**.
  The no-server `ContentUnavailableView` is gone (RI-2).
- Activity job, results header (with the access-stop line), Run pop-up labels,
  quit alert message, toolbar tooltip; `PublishText` and the String Catalog (43
  new keys; three removed: the two no-server strings and the old tooltip).
- `DebugPublishCommands`: `publish photos …`, `publish destination photos`,
  `publish quit`; `publish print` lists the Destination items and Apple Photos
  lines.
- `Support/Info.plist`: `NSPhotoLibraryAddUsageDescription` (design §7).

`Scripts/build-app.sh` (**modified**, R17): `SIGNING_IDENTITY` set signs with that
identity; unset signs ad hoc as before; an identity the keychain doesn't list
(`security find-identity -v -p codesigning`) fails before anything is built.

`docs/USER_GUIDE.md`: "Publishing to Apple Photos", "Publishing again to Apple
Photos", the Destination wording in the Immich section, the signing option.

### Decisions recorded here

- **No catalog migration.** Records go in the existing `remotePublication` table
  with `provider` `applePhotos`, address `photos:system-library` and no service id;
  every reader of the table filters by provider and address (checked:
  `RemotePublications.swift` lines 88, 107, 124, 146 and
  `RemoteLibraryMarks.swift` line 98), so the import window's In Library marks
  and a server's address-change handling never see them (design §13.8).
- **Remembered choices** (R19, PRD open question 1) live in the app's
  preferences, not the catalog: `publish.lastServer` (already the last server's
  uuid) now also takes `photo-library`, and `publish.photoLibrary.choices` holds
  Apple Photos' render settings and preset as JSON. The System Photo Library is
  the user's, not a library's, and Export's settings are app-wide the same way. A
  preset id is kept only while that preset exists in the open library with the
  same settings (ids are per library). Saved when a run starts, never on Cancel.
- **Destination model** (design §13.2): `PublishModel` keeps `serviceID` for a
  server and a `photoLibraryChosen` flag; a run's `service` is a record with no id
  named "Apple Photos" and the fixed address, so the results, Run pop-up and
  records need no second shape.
- **Sibling job, not a generic one**: `PublishJob` is untouched apart from the
  render step moved into `PublishRendering`, to keep R16's risk low.
- **Skip or New Copy** asks about a photo only when its record's picture digest
  matches the photo now (see Requirements issues).

## Acceptance criteria

`T` = unit test (suite "Apple Photos publishing rules", "… runs" or "Apple Photos
boundaries"). `D` = debug script on a copy of the bundle (identifier
`<release id>.debugtest.photos`, ad hoc signed) with `--library-root` on a
scratch library from `photobench generate --jpeg 4 --pairs 1 --videos 1`, the
executable started from a shell, never `open`, never activated, the fake Photos
library installed by `publish photos fake`.

| AC | Test or check | Result |
|---|---|---|
| AC1 | T `notOutsideTheLibraryApp`, Publishing boundaries' `noPublishingOutsideTheLibraryApp`; D: Apple Photos runs (D9, D10); a server run (D17) | Pass |
| AC2 | T `addsAsExported`: photo, pair (once, from its RAW), copy, video counted; names from the naming setting; bytes equal an Export | Pass |
| AC3 | T `addsAsExported` (the fake records only status, request and add calls); T `addOnly` (`.addOnly` only, no fetch, collection, change, edit, delete or observer symbol in the adapter) | Pass |
| AC4 | T `accessStops`, `retryChecksAccess`; D4 (status reads only, `requests 0` at open in every state), D5 (request at Publish, **Waiting for permission…**, deny shows the block and starts nothing, allow runs) | Pass |
| AC5 | T `addsAsExported` (records: provider, address, identifier; removing a photo removes its records), `stopRecordsTheAddInHand` (recorded before the next add) | Pass |
| AC6 | T `publishedBefore` (same picture asked, edited not asked, Immich's records ignored), T `wording` (no "in Photos"/"already there" in any #299 string; "published before" present); D9 (1, 3 and all-published forms; Skip default; New Copy adds) | Pass |
| AC7 | T `metadataLevels` (each level's tags present or absent in the file handed over), `requestShape` (a file, a name and a date only) | Pass |
| AC8 | T `creationDate`, `metadataLevels`; D14/D16: `date 2023-11-14T22:13:20Z` at Copyright only, `date -` at All | Pass |
| AC9 | T `stopRecordsTheAddInHand`, `stopGivesUpAtTheDeadline`; D11 (held add, Stop: **Stopping. Waiting for Photos to finish adding…**, Stop and the menu item dimmed, Publish dimmed; released inside the bound: recorded, "1 of 5"; held past it: not counted, `0 of 5`); D12 quit text | Pass |
| AC10 | T `retryFailed`; D15 (two failures, Retry Failed adds only those two, no question) | Pass |
| AC11 | T `failureMapping`, `errorOutcomes`, `interrupted`; D13 (each of the nine causes: the four stops stop, the rest fail one photo; interrupted once then fine publishes) | Pass |
| AC12 | T `addsAsExported` (the run's temporary folder is gone after it ends; only rendered files are handed over) | Pass |
| AC13 | T `oneFileImportsPhotos`, `constructedOnlyForANormalLaunch`, `launchRule`; D3: a scripted launch without the fake lists no Apple Photos (`items [---, Add Server…]`) | Pass |
| AC14 | T `usageString`; built bundle: `NSPhotoLibraryAddUsageDescription` present with the design's sentence, `NSPhotoLibraryUsageDescription` absent; importer bundle has neither | Pass |
| AC15 | Every Immich publishing test passes unchanged (full run); the only Immich-visible changes are the Destination label and the gone no-server state (no test covered the old state) | Pass |
| AC16 | Unset: `codesign -dr -` → cdhash (ad hoc) for both bundles. `SIGNING_IDENTITY="No Such Identity 12345" Scripts/build-app.sh` → exit 1, `error: SIGNING_IDENTITY names a code-signing identity that isn't available: No Such Identity 12345`. A real identity: person (needs the owner's certificate) | Pass; real identity is a person check |
| AC17 | D14: the iCloud line is printed with Apple Photos chosen; the user guide says it | Pass |
| AC18 | D16: quit and reopen → Destination **Apple Photos**, settings `… Copyright and contact only` back; the question still asked with Skip default (D9) | Pass |
| AC19 | T `publishedBefore` (Immich records don't count); D17: published to Home, then to Apple Photos with no question | Pass |

### Debug-script checks (design §11)

| # | Result |
|---|---|
| D1 | Pass: no server saved, Destination **Apple Photos**, `sections hidden album show sharelink stacking`, captions listed |
| D2 | Pass: after a Home run, Home preselected; to Apple Photos and back: `show archive`, `stacking false` as saved, share link off |
| D3 | Pass: with the fake `[✓Apple Photos, ---, Add Server…]`; without it `[---, Add Server…]` |
| D4 | Pass: not asked (line), authorized (nothing), denied and restricted (blocks, buttons, Publish dimmed); `requests 0` throughout |
| D5 | Pass: Publish → request held, bar **Waiting for permission…**; deny → denied block, `not started`, sheet open; allow → run |
| D6 | Pass: command `tccutil reset Photos me.sesser.gus.debugtest.photos` (the copy's id); Copy Command → pasteboard holds exactly it, no newline, announcement **Command copied** (pasteboard restored after); authorized + activation notification → block gone; Check Again → same |
| D7 | Pass: `opened ["x-apple.systempreferences:com.apple.preference.security?Privacy_Photos"]`, nothing opened |
| D8 | Pass: Cancel during the held request → sheet closed; answered later → `not started`, no job, no adds, `results none` |
| D9 | Pass: "1 photo was published before" (+ "The other 4 photos…"), "3 photos were published before" (+ 2), "5 photos were published before" (no tail); T `wording` scans the catalog |
| D10 | Pass: job **Publish to Apple Photos**, **Adding 2 of 5**, **Rendering 4 of 5**, **Checking access to Photos…** on a retry; Activity lines at the end |
| D11 | Pass: see AC9 |
| D12 | Pass: `'Quit While Publishing?' 'Photos already added to Apple Photos stay there. Photos that failed can't be retried after quitting, and the rest are not published.' keep 'Keep Publishing'` |
| D13 | Pass: see AC11; the stops add their extra line in Activity and the results header |
| D14 | Pass: the four captions of §3.4's table, the iCloud line each time |
| D15 | Pass: two failures retried alone; after an access stop: retry with access still off stops at its check (run's adds unchanged); notDetermined + Stop during the check: **Stopping…**, the prompt answered later changes nothing; with access on: the five photos added, no question |
| D16 | Pass: see AC18 (`publish.lastServer = photo-library`, `publish.photoLibrary.choices` in the copy's preferences) |
| D17 | Pass: see AC19 |
| D18 | Pass: `labels [7:22 PM, Apple Photos \| 7:22 PM, Home]` |

## For a person (QA's list)

The PRD's P1 to P8 and the design's M1 to M8, on a second macOS user account with
an empty Photos library and no iCloud, a macOS 27 VM, or the owner's library with
a few synthetic photos. Nothing automated ever called PhotoKit, prompted, or
touched privacy settings: every scripted launch used the fake. Also:

- The Activity toolbar title for an Apple Photos run is the fixed **Publish to
  Apple Photos**, not fitted like a server's name; check it isn't clipped in the
  toolbar capsule.
- The denied block's command line and Copy Command in a narrow sheet (M1).

## Requirements issues (for the product manager)

- **RI-a. Which published photos are asked about.** AC6 and design §4 say an
  edited photo is not asked about, "the same digest rule as Immich". Immich asks
  about any photo with a record for that server, whatever its picture
  (`docs/SCOPE.md`, issue #28 R18); its digest only decides "already on the
  server". I implemented AC6 as written: a photo is asked about only when its
  record's picture digest equals the photo's render now
  (`PhotoLibraryPublishing.publishedBefore`). Options: keep it (AC6 as written;
  an edited photo goes in as a new photo with no question), or ask about any
  recorded photo like Immich (one line). Recommendation: keep; an edit is a new
  picture, and for Photos there is no server-side duplicate check to fall back on.
  The PRD's "same as Immich" wording should say which.
- **RI-b. Capture date at Copyright only and None (AC8, P4).** The date sent is
  Immich's rule: the photo's wall-clock time labelled UTC. Immich shows it as
  taken; Photos converts a `Date` to the Mac's time zone, so the photo will most
  likely show shifted by the local offset (unverified until P4). Implemented per
  AC8; the held design string stays unshipped. If P4 shows the shift, the fix is
  to send the capture time in the Mac's zone (or the photo's offset when known),
  which is a ruling for the PRD.

## Design questions (for the designer)

- **Owner remark, 2026-12-03**: "Remembering the last destination is fine as long
  as it's obvious which destination is selected." The pop-up's title names the
  destination and the lines under it differ (address and check for a server; the
  Photos caption and iCloud line for Apple Photos), but the header of the sheet
  does not say where the photos go. For the design review to judge against the
  remark; I added nothing beyond the design. The other remark ("most people will
  have Immich or Apple Photos, probably not both") needs nothing from the build.
- **Toolbar title.** The design gives the Activity job title; for a server the
  toolbar form fits the server's name into it by middle truncation. Apple Photos'
  title is fixed text, shown whole. If the capsule clips it, the designer may want
  a shorter toolbar form.

## README

- Optional `SIGNING_IDENTITY` for `Scripts/build-app.sh` (requirements and build
  commands): signs with a keychain identity so Photos permission survives rebuilds.
- New folder `Sources/PhotoCore/PhotoLibrary/` (repository layout).
- Proposals for `CLAUDE.md` (the owner's): the "ad-hoc signature" line in Commands
  now has the `SIGNING_IDENTITY` exception; a sibling paragraph to the Network rule
  for Apple Photos (adds only; never reads, changes or deletes; one file imports
  `Photos`; add-only access; tests and scripted launches use the fake); `Layout`
  gains `PhotoLibrary/` under PhotoCore and `FakePhotoLibrary` under PhotoFixtures.

## Proposed follow-up issues

- **bug: An Immich publish stopped during a photo's catalog read reports it
  removed from the library.** `PublishJob`'s item step reads the version and, when
  the read throws because the task was cancelled, records `removedFromLibrary`
  instead of leaving the photo not published. The Apple Photos job checks
  cancellation before and after that read; the Immich job has the same latent race
  (not changed here, R16). Low frequency: needs a Stop inside a short read.
