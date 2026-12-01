# Publishing: Immich share links and Copy Link: QA

Owner: qa-tester. Date: 2026-11-30. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/publish-share-links` at 1b421c7 (clean tree), on a Mac with an Apple M4 Pro, macOS 27.2.1 (26B131), SDK 27.2, bundle from `Scripts/build-app.sh`. Issue #297, Complexity Hard.

## Verdict

Passes, with checks left for a person. Every acceptance criterion except AC17 (the owner's live check) and the roadmap and SCOPE half of AC18 (written at Ship) is shown by a test and, where the app can show it, by a scripted run of the bundle against the fake server. No failure and no missing test found. Nothing is on or near the owner's library, nothing secret was found in any store.

## Safety checks

- Every launch was `<copy>/Contents/MacOS/Gus --library-root <scratch copy> --debug-script "…; quit"`, never activated, never `open`. The copy has identifier `me.sesser.gus.debugtest`, re-signed ad hoc. The server was the fake one on 127.0.0.1; no real Immich server was contacted.
- After the runs: no `Gus` process left (`pgrep -x Gus` finds none); nothing under `~/Library/Application Support/Gus` is newer than the start of the session (the library's newest file is from Nov 28); `git status` is clean.
- The plain-text pasteboard was empty before the Copy Link checks and was cleared after them (it holds none of the links now). Any non-text content it held before is not restored; I could not see it.

## Acceptance criteria

Tests are in `Tests/PhotoCoreTests/ShareLinkTests.swift`: suites `Share link rules` (`ShareLinkRuleTests`), `Share link runs` (`ShareLinkRunTests`), `Share link after Retry Failed` and `Share link page`. Scripts are listed below under **Scripts** (A, B1 to B3, C, D, E1 to E8, F, S, S2). Full `swift test`: 1765 tests in 238 suites passed; `swift test --filter ShareLink`: 37 tests in 4 suites passed.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 option off sends nothing new | Test, Script | `Share link runs.optionOff` (no `/shared-links` or `/server/config`; writes are the two uploads); script D (second run, option off: its requests hold neither, one link on the server) | Pass |
| AC2 option off at every opening and run | Test, Script | `Share link rules.form`; script A and D (reopened sheet: option off, caption shown; after turning it on again: password empty) | Pass |
| AC3 one album create after the last upload and filing; Stop sends none | Test, Script | `albumLink` (order of requests), `personsStop`; script A (one `POST /shared-links` after the PUTs), E4 (Stop: no create, `links: none`) | Pass |
| AC23 a fault stop makes no link, says so, offers Create Link… | Test, Script | `faultStop` (key rejected; the job's link step is gated on `run.ending == .completed`, so every fault kind takes it); script E6 (key revoked while answers were held: "No share link was made: publishing was stopped.", then Create Link… sent one create for the 2 photos) | Pass |
| AC24 Create Link… only for runs with the option on; kinds, password asked again, offer goes | Test, Script | `optionOff` (never offered), `personsStop`, `partialIndividual`, `Share link page` (`opens`, `failureKeepsPassword`, `lostAnswerCloses`, `closeWhileMaking`); scripts E4 (after Stop), E5b (after Retry Failed: "Create Link for 2 More Photos…", first link untouched, two creates), E6, E8 (page opens with the password empty; offer gone once a link covers the photos) | Pass |
| AC25 earlier-links note for any existing album only | Test, Script | `exposure`; script A (existing album: the note; new album: none; option off: none); snapshot s1 | Pass |
| AC4 individual link: exactly the run's photos, skipped absent | Test, Script | `individualLink` (a skipped photo is absent); B1 to B3, E4 (`INDIVIDUAL`, `photos 4`, `photos 2` after Stop) | Pass |
| AC5 every body: `allowUpload` false, no slug or description, password and expiry only when given | Test, Script | `body`, `choicesAndPassword`, `immichRules`; scripts A, C, D (`body keys` lists `allowUpload` and never `slug` or `description`; `password` and `expiresAt` only when set). Mutation: with `allowUpload` set true in a scratch copy, 4 tests failed (`body`, `immichRules`, `choicesAndPassword`, `albumLink`) | Pass |
| AC19 password in the body only when typed | Test, Script | `body` (empty is no key), `choicesAndPassword`; script C and D (`password set` on the server's link), B1 and E5 (`password -` when none) | Pass |
| AC20 no trace of the password | Test, Script | `redacted`, `choicesAndPassword` (every catalog row); script C and the search below: password and link key in the catalog with its WAL and SHM, the copy's preferences, the unified log of the process, and every debug output: none | Pass |
| AC21 password empty at every opening and run | Test, Script | `form`; scripts A, C, D (reopened after a run with a password and with remembered choices: empty), E4, E8 (the page: empty) | Pass |
| AC22 metadata and download start off | Test, Script | `form`, `remembered`; script A (first opening on a server with none: both off); D (after a run with both on: remembered on, password empty) | Pass |
| AC6 download unavailable while metadata is off; the server applies Immich's rule | Test, Script | `downloadNeedsMetadata`, `immichRules`; script A (`download on` with metadata off prints `download false … dimmed`; with metadata on enabled); snapshot s1 | Pass |
| AC7 expiry in the body; none leaves it out | Test, Script | `body` (each expiry, counted from when the link is made); script A, C (`expires set`), B (`expires -`) | Pass |
| AC8 sheet text names the album's whole contents and that the app cannot remove a link | Test, Script | `exposure`; script A prints both texts; snapshot s1 shows them drawn | Pass |
| AC9 address from the external domain, else the saved address, config failure is not a failure | Test, Script | `address`, `externalDomain`; B1 (`https://photos.example.com`: "Link to photos.example.com"), A and B2 (no domain, and a 500 on `GET /server/config`: "Link to 127.0.0.1:…", the run succeeded) | Pass |
| AC10 Copy Link; no address or key in any store | Test, Script | `redacted`; scripts A and C (pasteboard: a link, host, key present, concealed marker); the search below on C's key | Pass |
| AC11 twice to one album: two creates, no GET, PATCH or DELETE of a link | Test | `twiceToOneAlbum` (also `allowlist` for the refusals). Not scripted by me: the app never sends a link read; the script request lists of A, E5a, E8 show only `GET /server/config` and `POST /shared-links` among the link requests | Pass |
| AC12 local or `http://` base says the link works only on that network; an `https://` external domain does not | Test, Script | `address`, `albumLink`; A and B2 (127.0.0.1: "works only on the network … isn't encrypted"), B1 (https domain: no such line), B3 (`http://` public domain: only "It isn't encrypted") | Pass |
| AC13 403 names `sharedLink.create`; uploads stay complete; the missing permission is named under the option before the run | Test, Script | `missingPermission`, `permission`; E1 (key without it: the issue under the option, Publish dimmed, start refused). E2: a canned 403 on the create leaves 4 published and "No share link was made. The server answered 403" with Create Link…; the permission name comes from the server's own message, which the fake's canned status does not carry, so the naming is shown by the test and the live check (P4) | Pass |
| AC14 a lost answer is sent once; the results say a link may exist | Test, Script | `lostAnswer`, `gatewayTimeout`; E3 (lost answer: one `POST /shared-links`, server made it, "may have been made … Check your links in Immich", Create Another Link…, warning), E7b (a 504 answered 3 times queued: one POST) | Pass |
| AC15 2 of 12 failing: link for what finished; Retry Failed on album: no new link; on individual: Create Link… for the retried | Test, Script | `partialAlbum`, `partialIndividual`, `gapLeavesOutAlreadyThere`, `gapCountsFailedBesideAlreadyThere`; E5a (album: link made, gap "2 photos that didn't finish aren't in the album…"; after Retry Failed no create), E5b (individual: link for 2, after Retry Failed "Create Link for 2 More Photos…", first link untouched) | Pass |
| AC16 allowlist: five writes, one new read, refusals | Test | `allowlist`. Mutation: with the create not a write, the test failed | Pass |
| AC17 live check on throwaway Immich 3.2.0 and 3.4.2 | Person | P4 | Open |
| AC18 CLAUDE.md, roadmap principle 3, SCOPE and the user guide say five writes | Read | `CLAUDE.md` Network rule (bdd58bd) says five writes, the config read, no read, change or removal of a link; the user guide's Share links paragraphs and the key permission list are written (`docs/USER_GUIDE.md` lines 1316 to 1351, 1444 on). `docs/roadmap.md` (line 39) and `docs/SCOPE.md` (lines 1016, 1215) still say four writes: they are the product manager's at Ship | Open until Ship |

Design rulings (R16-1 to R16-7), each shown as built:

| Ruling | How | Evidence | Result |
|---|---|---|---|
| R16-1 page line "This link opens the ‹n› photos of this run that are on the server." | Script | E4, E5b, E6, E8 print it; snapshot s4 | Pass |
| R16-2 `http://` external domain: "It isn't encrypted" under the link, plain Activity line | Script | B3 | Pass |
| R16-3 a failure keeps the page and the password; a lost answer closes it | Test, Script | `failureKeepsPassword`, `lostAnswerCloses`; engineer's script D (not rerun by me) | Pass |
| R16-4 "No share link was made: no photo was added to the album." | Test, Script | `nothingFiled`; F (album create refused: Activity and results line, no Create Link…; after Retry Failed: Create Link… offered) | Pass |
| R16-5 Universal Clipboard stays allowed | Person | P2 | Open |
| R16-6 making state: Close, Making row, Retry Failed dimmed | Test, Script | `closeWhileMaking`; E8 and snapshots s4 (page: spinner, **Close**, Create Link dimmed) and s5 (results: **Making the share link…**, Retry Failed dimmed with "A share link is being made."; `retry refused`; the page will not reopen; the link lands in the run after release) | Pass |
| R16-7 stale link sentences go after a Retry Failed that leaves Create Link… | Test, Script | `Share link after Retry Failed`; F (after the retry no link line in the retry's Activity message; results hold Create Link… alone) | Pass |

## Findings

None. Observations that are not findings:

- Q-obs-1. A canned status through the debug script (`fault answer POST /shared-links 403 1`) gives a refusal with no permission name, because the fake's canned body is "Status 403". The app takes the name from the server's own message (`failure.missingPermission`). The fake's real permission check produces the named message and `missingPermission` covers it. A key without the permission is also stopped before the run by the check, so this case reaches the create only when the key changes mid-run. The live run in P4 can confirm Immich's wording.
- Q-obs-2. `faultStop` uses a rejected key; the other fault stops (changed certificate, unreachable server) take the same ending (`run.ending == .completed` gates the link step), so I did not script them.
- Q-obs-3. A `GET /server/config` that the key cannot send is public by design, so nothing is checked there beyond `sentKey` false (`albumLink`, scripts A to B: `key -`).

## Scripts

All run as: `$S/run.sh <name> "<script>"`, where `run.sh` copies the scratch library for each run and launches the copy:

```
cp -R $S/lib $S/lib-<name>
$S/Gus.app/Contents/MacOS/Gus --library-root $S/lib-<name> --debug-script "<script>" > $S/out-<name>.txt
```

`$S` is `/private/tmp/claude-501/-Users-randy--claude-spares-spare-RAhpzV/cbd4f944-e457-4858-a457-eec41d5d6feb/scratchpad/qa`. The library: `photobench generate --output $S/src --jpeg 4 --dng 0 --heic 0`, then `photobench import --library-root $S/lib --source $S/src` (4 photos). The copy: `cp -R build/Gus.app $S/Gus.app; plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $S/Gus.app/Contents/Info.plist; codesign --force --deep --sign - $S/Gus.app`. The password used was `QAPW-7f3a91zk` throughout.

Common prefix `P` (selects the 4 photos, starts the fake server with every permission, adds the server in the publish sheet, stacking off):

```
wait 3; sidebar all; search; wait 1; selectall; print selection; import server fake start 2; import server fake fault permissions all; publish sheet; publish serversheet add; publish serversheet field name Home; publish serversheet field address fake; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish stacking off
```

**A (AC1, 2, 3, 5, 6, 7, 8, 12, 19, 22, 25; the option, pairing, album note, one run)**

```
P; publish print; publish link print; publish link on; publish link metadata off; publish link download on; publish link print; publish link metadata on; publish link download on; publish link expiry day; publish link password QAPW-7f3a91zk; publish link confirm nope; publish link print; publish link confirm QAPW-7f3a91zk; publish album existing Trip; publish link print; publish album new Trip; publish link print; publish start; publish wait; publish results link; publish results copy; publish menucopy; import server fake links; import server fake requests; publish sheet; publish link print; publish results link; quit
```

Showed: option off with its caption and Publish enabled; on with both choices off and Allow download dimmed with "Immich allows downloading only when metadata is shown."; `download on` while metadata off left download false; with metadata on, enabled; expiry "In 1 day" with its caption; unconfirmed password dimmed Publish ("Confirm the share link password."), a mismatch said so, matching enabled; existing album: exposure "The link opens the album “Trip”: every photo in it, including photos from earlier runs and photos added some other way." with "Links made earlier for this album stay as they are. This makes a new one."; new album: "The link opens the new album “Trip”: every photo in it." and no note; the warning "Anyone who has the link can open it. This app can't turn a link off or delete it; do that in Immich."; Activity "A share link was made. It works only on the network “127.0.0.1:…” is on, and it isn't encrypted."; results row "Link to 127.0.0.1:…", Copy Link, "Opens the album “Trip”."; pasteboard `link true … key present … concealed true` for both Copy Link and File ▸ Copy Share Link; the server's link `ALBUM … allowUpload false … expires set password set`, body keys `albumId, allowDownload, allowUpload, expiresAt, password, showMetadata, type`; the requests end with `GET /server/config key -` then `POST /shared-links key sent`; the reopened sheet showed the option off.

**B1, B2, B3 (AC4, 9, 12; address)**: `P; import server fake fault domain https://photos.example.com; import server fake mark; T`, `P; import server fake fault answer GET /server/config 500 1; import server fake mark; T`, and `P; import server fake fault domain http://photos.example.com; import server fake mark; T`, where `T` is `publish link on; publish start; publish wait; publish results link; import server fake links; import server fake requests since; quit`. Showed: B1 "Link to photos.example.com", no local line, link `INDIVIDUAL photos 4` with no password or expiry; B2 the saved address and the local line, run published 4; B3 "Link to photos.example.com" with only "It isn't encrypted: its address starts with http://.". In each, the requests since the mark are `GET /server/config key -` and `POST /shared-links key sent` only.

**D (AC1, 2, 21, 22; remembered choices, second run with the option off)**

```
P; publish link on; publish link metadata on; publish link download on; publish link password QAPW-7f3a91zk; publish link confirm QAPW-7f3a91zk; publish start; publish wait; import server fake links; publish sheet; publish link print; publish link on; publish link print; publish link off; publish link print; import server fake mark; publish start; publish answer newcopy; publish wait; publish results link; import server fake requests since; import server fake links; quit
```

Showed: link made with `showMetadata true allowDownload true password set`; the reopened sheet option off; turned on: metadata true, download true, password empty, confirm hidden; second run (New Copy, option off): "4 were already on the server.", results "link section absent", requests since the mark hold no `/shared-links` or `/server/config`, one link on the server in all.

**E1 (AC13)**: `P; import server fake fault permissions asset.upload,album.create,albumAsset.create,asset.read,asset.view,album.read,stack.create; publish sheet; publish link on; publish link print; publish start; quit`. Showed "A share link needs sharedLink.create on this key. Add it, or turn off Create share link." under the option, Publish dimmed, `publish start refused`.

**E2 (AC13)**: `P; import server fake fault answer POST /shared-links 403 1; publish album new Trip; publish link on; publish start; publish wait; publish results link; import server fake links; import server fake requests; quit`. Showed "Published 4 photos.", "No share link was made. The server answered 403. “Status 403”", Create Link…, warning, no link on the server. (E2b, a real 403 by dropping the permission after the check, is refused by the start's own check: the naming is the test's.)

**E3 (AC14)**: `P; import server fake fault lose POST /shared-links 1; publish link on; publish start; publish wait; publish results link; import server fake links; import server fake requests; quit`. Showed "A share link may have been made. Check your links in Immich.", the results text, **Create Another Link…**, warning; one `POST /shared-links`; the server made one link. **E7b**: the same with `fault answer POST /shared-links 504 3`: one POST, the same text.

**E4 (AC3, 24; Stop)**

```
P; import server fake fault hold on; publish link on; publish link password QAPW-7f3a91zk; publish link confirm QAPW-7f3a91zk; publish stopatsent; publish start; wait 3; import server fake fault hold off; publish wait; publish results link; import server fake requests; import server fake links; publish linkpage open; publish linkpage create; publish results link; import server fake links; publish linkpage open; quit
```

Showed: "Publishing stopped. Photos on the server: 2 of 4.", "No share link was made: publishing was stopped.", Create Link…, `links: none`; the page "This link opens the 2 photos of this run that are on the server." with **password empty**; created: "Link to 127.0.0.1:…" `INDIVIDUAL photos 2`, no password on the link (it was not typed on the page); `createLink '-'`; reopening the page says `closed`.

**E5a, E5b (AC15)**: `P; [publish album new Trip;] publish link on; import server fake fault answer POST /assets 400 2; publish start; publish wait; publish results link; import server fake links; import server fake fault clear; import server fake fault permissions all; import server fake mark; publish results retry; publish wait; publish results link; import server fake requests since; import server fake links; [publish linkpage open; publish linkpage create; publish results link; import server fake links;] quit` (the album form for E5a, the bracketed page steps for E5b). Showed: 2 published, 2 failed, a link; E5a gap "2 photos that didn't finish aren't in the album, so they aren't in the link. Retry Failed adds them to it.", after the retry "The album link already shows the photos Retry Failed finished.", no `POST /shared-links` since the mark, one link; E5b gap "2 photos that didn't finish aren't in this link. Retry Failed doesn't change it.", after the retry "Create Link for 2 More Photos…", the page, a second `INDIVIDUAL photos 2` link, the first untouched, offer gone.

**E6 (AC23)**: `P; publish link on; import server fake fault hold on; publish press; wait 2; import server fake fault revoke; import server fake fault hold release; publish wait; publish results link; import server fake requests; import server fake fault clear; import server fake fault permissions all; publish linkpage open; publish linkpage create; publish results link; import server fake links; quit`. Showed: "Publishing stopped: “Home” rejected the API key.", "Published 2 photos.", "2 failed.", "No share link was made: publishing was stopped.", Create Link… ; no create before the page; after it one link for 2 photos with the gap line.

**E8 (AC24, R16-3, R16-6)**: `P; publish link on; import server fake fault answer POST /shared-links 500 1; import server fake fault answer POST /assets 400 1; publish start; publish wait; publish results link; import server fake fault clear; import server fake fault permissions all; import server fake fault holdlink on; publish linkpage open; publish linkpage password QAPW-7f3a91zk; publish linkpage confirm QAPW-7f3a91zk; publish linkpage create nowait; wait 1; publish linkpage cancel; publish results link; publish linkpage open; publish results retry; import server fake fault holdlink release; publish linkpage wait; publish results link; import server fake links; quit`. Showed: 3 published, 1 failed, "No share link was made. The server answered 500."; the page opened with password empty and the cover line for 3 photos; Create Link dimmed until confirmed; pressed: state `making`, dismiss **Close**; closed: results **Making the share link…**, refusal "A share link is being made.", the page would not reopen, Retry Failed refused; released: the link landed ("Link to 127.0.0.1:…", gap "1 photo that didn't finish isn't in this link. Retry Failed doesn't change it.", `password set` on the server's link, offer gone).

**F (R16-4, R16-7)**: `P; publish album new Trip; publish link on; import server fake fault answer POST /albums 400 9; publish start; publish wait; publish results link; import server fake fault clear; import server fake fault permissions all; publish results retry; publish wait; publish results link; quit`. Showed: "4 failed.", "No share link was made: no photo was added to the album." in Activity and results, no Create Link…; after the retry the retry's Activity has no link line and the results hold Create Link… alone.

**S, S2 (snapshots, dark appearance)**: scripts A and E8 shapes with `wait 1; snapshot <png>`. Looked at: the publish sheet with the option on, an existing album, metadata on, Allow download off (enabled), Expires "In 1 day", the password and confirmation with a mismatch ("The passwords don't match.", Publish dimmed): nothing truncated, the section reads in order; the results with a made link (Share Link section first, Copy Link, the local-network line with its triangle, the keep line, Published 4, Done); the failed create (Share Link section with "No share link was made." and the reason, Create Link…, counts, a Failed list, Retry Failed and Done); the page while making (cover line, exposure, warning, dimmed fields, the footer with the spinner, **Making the share link…**, **Close**, Create Link dimmed); the results while making (the spinner row under the reason, Retry Failed dimmed with "A share link is being made."). The glass panes are blank in snapshots as CLAUDE.md says; these are sheets and show.

**Secrets search (AC10, AC20), after script C**

Script C: `P; publish album new Trip; publish link on; publish link metadata on; publish link expiry week; publish link password QAPW-7f3a91zk; publish link confirm QAPW-7f3a91zk; publish start; publish wait; publish results link; publish results copy; publish menucopy; publish sheet; publish link on; publish link print; import server fake links; publish results link; quit`. The link's key (67 characters) was read from the pasteboard after the app quit (`pbpaste | sed 's#.*/share/##'`). Searched for the password, the key and `/share/`:

- the catalog `catalog.sqlite`, `-wal`, `-shm` of the scratch library (`grep -a -F`): 0 matches each; `remotePublishSettings.choices` holds `"linkAllowsDownload":false,"linkShowsMetadata":true` and no other link value (no option, password, expiry or key); `remotePublication` 4 rows, `remoteLink` 0;
- the copy's preferences (`plutil -p ~/Library/Preferences/me.sesser.gus.debugtest.plist`): 0 matches;
- the unified log of the process (`/usr/bin/log show --start <time> --info --debug --predicate 'process == "Gus"'`, 2,457 lines for C and 39,592 for the whole session): 0 matches for the password and for `/share/`;
- every script's output: 0 matches for the password and for `/share/`;
- the Keychain: no item for the service `me.sesser.gus.debugtest.servers`; debug launches use the in-memory key store, and the password has no code path to a key store (`ShareLinkPassword` is not Codable).

**Mutation spot checks (scratch copy of the branch outside the checkout, deleted after)**: with `"allowUpload": true` in `ShareLinkBody`, 4 tests failed (`body`, `immichRules`, `choicesAndPassword`, `albumLink`); with `.createSharedLink` taken out of `ImmichEndpoint.writes`, the `allowlist` test failed. The create is never resent because `ShareLinkMaker` makes one `exchange` and no retry wraps it (the engine's retry policy wraps the per-photo steps only); a test for it is `lostAnswer` (the fake loses the first answer; a second POST would make two links and fail `creates.count == 1`).

## For a person

Run the bundle on a scratch library from `photobench` with `--library-root`, against the fake server in a debug script, or a throwaway Immich. Never VoiceOver, macOS 15 or macOS 26 checks (owner's standing ruling). Use Light and Dark where a look is asked.

- **P1** (covers M1): with a password typed in the publish sheet and on the Create Share Link page, macOS offers nothing on focus, typing or pressing Publish: no saved password, no strong password, no offer to save to the Keychain.
- **P2** (covers M2, R16-5): Copy Link, then paste into Notes or Messages (it must paste). In a clipboard manager, if one is installed, the link should not be kept. With Universal Clipboard on, it pastes on another device (an owner call if it should not; the one line is `prepareForNewContents(with: .currentHostOnly)`).
- **P3** (covers M3): the publish sheet at its smallest height with the option on, keyboard only from **Create share link** to **Publish** (Allow download is skipped while dimmed). Turn the option on with Reduce Motion off and on: the section scrolls into view, with no animation under Reduce Motion, and no jump when it was already in view.
- **P4** (covers M4, AC17): throwaway Immich 3.2.0 and then 3.4.2 (`PublishLiveTests`). Publish to a new album with Create share link on, and again without an album. For each link: open it signed out (private window, no key); it must open at `<external domain or saved address>/share/<key>` and show what R3 says (the album's photos, or the run's photos); metadata and download honored (Show metadata off hides the details and Allow download is unavailable; on with download on lets a visitor download); an album link shows a photo added to the album after it was made (if it does, the sheet's album text should gain "and any added later", design §11). Also confirm: the external domain from `GET /server/config` is used when the server has one; a key without `sharedLink.create` is named under the option before the run; and the live message for a refused create, if it can be made to happen, names `sharedLink.create` (Q-obs-1).
- **P5** (covers M5): the dimmed **Allow download** reads as depending on **Show metadata** without its caption; **Copy Link** reads **Copied** with a check mark for two seconds and the row does not shift.
- **P6** (covers M6): the results sheet with a link and several lists (Failed, Not Finished) at its ideal height: the Share Link section first, the sheet scrolls, Done stays visible; the Create Share Link page with a password and confirmation typed and a mismatch showing keeps **Cancel** and **Create Link** visible. Light and Dark.
- **P7** (covers M7): the Activity row for a run with a link, and for a local-network link (the longest line), at the popover's width: nothing truncated, **Show Results…** the one action.
- **P8** (covers M8): on the page, fail a create (fake server `fault answer POST /shared-links 500 1`): the two password fields still show their dots; a second **Create Link** makes the link with the password (`import server fake links` says `password set`); lose an answer (`fault lose POST /shared-links 1`) and the page closes to the results with the "may have been made" text.
- **P9** (covers M9, R16-6): hold the create's answer (`import server fake fault holdlink on`) and press **Create Link** on the page: spinner, **Making the share link…**, **Close**, controls dimmed. Press Esc, then Done and reopen the results: the Share Link section shows the spinner row and **Retry Failed** is dimmed with "A share link is being made."; by eye, the line "No share link was made." above it and the spinner row do not read as a repeat or truncate (script S2's third snapshot shows them stacked in one card); release the answer and the link shows without reopening; Tab reaches **Close** and Esc triggers it.
- **P10** (covers M10): a new album whose album create is refused (`fault answer POST /albums 400 9`): "…no photo was added to the album.", no Create Link…; after Retry Failed files the photos, **Create Link…** alone and no link line in the retry's Activity message. A run stopped with some photos finished: before a retry "…publishing was stopped." with **Create Link…**, after one the button alone. A run whose own create was lost: after Retry Failed the results and Activity still say a link may have been made. (The text is scripted and checked; this is for the look of each state.)
- **P11** (covers M11): the results' Share Link section holding only **Create Link…**: by eye, it reads as the section's action and not a stray button (alignment against the rows above, spacing under the header), in Light and Dark.

Not scriptable here and not asked of a person: nothing else. Everything that needed an activated launch (keys, key-window menu state) is covered by the debug script's `publish menucopy`, which does not need one.

## Follow-up

(Reruns after fixes, and the owner's sign-off, are recorded here.)

### Owner's sign-off

- **Signed off:** 2026-11-30, by the owner (relayed by the main session, step 5 of `docs/WORKFLOW.md`).
- **Commit signed off:** 8dd9bbe on `feature/publish-share-links` (the QA commit). The code under test is unchanged since b763dec.
- **Checks left open:** the owner named no checks left open. The owner did not say which of P1 to P11 they ran, so this file does not record any of them as checked or passed; they stay listed under "For a person" as written.
- **Still waiting for Ship:** AC18. The roadmap and `docs/SCOPE.md` still say four writes; the product manager changes both to five at Ship (step 6). AC18 stays Open until then.
