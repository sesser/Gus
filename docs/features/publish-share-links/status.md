Issue: #297 · Complexity: Hard

# Publishing: Immich share links and Copy Link: status

Owner: swift-macos-engineer. Branch `feature/publish-share-links` (off `develop`).
Spec: the PRD (issue #297, approved 2026-11-30 with rulings Q1 to Q6, RI-1 to
RI-3 and design A3) and [design.md](design.md) (S1 to S15; owner rulings in §15).

**State: Done** (2026-11-30). Every acceptance criterion is built and mapped
below to a test, a scripted check or a check for a person; nothing is blocked.
Next: code-reviewer (on opus: Hard, and the diff touches network code, a new
write and a typed secret; `/security-review` applies) and the designer's
review, then qa-tester. Open for others: **Design questions** (two, wording),
**Requirements issues** (one, informational), the owner's approval of the
**Proposed Network rule**, and the checks **For a person**.

## Build and test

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
| AC14 | `lostAnswer` (sent once with retries allowed; may exist); script B |
| AC15 | `partialAlbum`, `partialIndividual` |
| AC16 | `allowlist` (both suites) |
| AC17 | For a person (the owner): live check on throwaway Immich 3.2.0 and 3.4.2 |
| AC18 | After Ship: the user guide is updated here; the proposed `CLAUDE.md` wording is below; the roadmap's principle 3 and `docs/SCOPE.md` are the product manager's |
| AC19 | `body`, `choicesAndPassword`; script C (`password set` on the server's link) |
| AC20 | `redacted`, `choicesAndPassword` (every catalog row); script C's search. Keychain: no code path gives the password to a key store (`ShareLinkPassword` is never Codable and is used only by the form, the job and the body builder); debug launches use the in-memory store |
| AC21 | `form`; scripts A and C (reopened: password empty, also after a run with one and with remembered choices) |
| AC22 | `form`, `remembered`; script A (first opening: both off) |
| AC23 | `faultStop` |
| AC24 | `optionOff` (never offered), `personsStop`, `partialIndividual`; script C (the page's password starts empty; the offer goes once a link covers the photos) |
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
