# Publish Results opens when a run made a share link: QA

Owner: qa-tester. Date: 2026-12-02. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/publish-results-on-link` at 528ea67, on a Mac16,8, macOS 27.2.1 (26B131), Xcode 26 SDK (the bundle records SDK 27.2, minimum 15.0).
Issue #326, Complexity Routine. Criteria: the PRD (the issue body, owner ruling Q1), [design.md](design.md), [status.md](status.md), [code-review.md](code-review.md), [review.md](review.md).

## Verdict

Passes. All 14 acceptance criteria pass by unit test and/or a script run on a copy of the bundle (AC7 only by the shared rule and a unit test, because no script can reach it); nothing failed and there are no findings for the engineer. What is left is a short list for a person (P1 to P8), mostly how the sheet looks and how the Dock and screen behave, which no script can see.

Safety: every launch carried `--library-root` on a scratch `photobench` library, on a copy of the bundle with its own identifier (`me.sesser.gus.debugtest326qa`, ad hoc signed). No `open`, no activated launch. I did not run `publish menucopy` or `publish results copy`; the pasteboard change count was the same before and after every run's end. After the runs no `Gus` process was running, and the owner's library folder (`~/Library/Application Support/Gus/Library`) has no file newer than 06:16 today (before I started at 08:57).

## Acceptance criteria

Tests: the full `swift test` passed (1780 tests in 239 suites, 0 failures). The feature's own are `PublishResultsRequestTests` ("Publish results by themselves", 12 tests) and `LibraryModalTests` ("Library window modals", 4 tests), run again alone: 16 of 16 passed. `LibraryModalTests` read the source text for wiring (PhotoApp has no test target); the rules themselves are pure functions in `PublishResultsRequest` with behavioral tests. Scripts S-A1 to S-P7 are in **Scripts** below.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 (R1, R5): link-making run opens the sheet with Share Link and Copy Link, Done default | Test, Script, Person | `linkMade`, `opensNow`; S-A1 (`up true` once the run ended, `attachedSheet true` a moment later; `publish results link` printed the Share Link section and Copy Link); S-S snapshot of the sheet (Share Link, Copy Link, Done; look checked, Done is grey because the scripted window is never key). The sheet's code is unchanged from #297 (`git diff develop` touches no sheet view). Done as the accent-filled default: P1 | Pass; P1 for the default look |
| AC2 (R2): no option, no sheet | Test, Script | `noLink`; S-G1 (`up false`, Activity "Published 4 photos.") | Pass |
| AC3 (R2): stopped or fault, no sheet, no link | Test, Script | `noLink` (a `.stopped` ending and no attempt); S-G2b (File ▸ Stop Publishing: "No share link was made: publishing was stopped.", `up false`); S-G2a (a run cut off by "Home stopped responding": same line, `up false`) | Pass |
| AC4 (R2): link creation failed or lost, no sheet | Test, Script | `noLink` (`notMade`, `mayExist`); S-G3 (403: "No share link was made."), S-G4 (lost answer: "A share link may have been made. Check your links in Immich."), both `up false`, warning row with Show Results… enabled | Pass |
| AC5 (R2): no photo finished or none filed, no sheet | Test, Script | `noLink` (`nothingFinished`, `nothingFiled`); S-G7 (every upload 400: "No share link was made: no photo was published.", `up false`). The album case (`nothingFiled`) is covered by the unit test only | Pass |
| AC6 (R3): other sheet or alert up, results wait, input kept | Test, Script, Person | `waits`, `eachBlockerWaits`, `presetManagerDrainsTheQueue`; S-C (Export up: `waiting run 1`, `up false`; Export's settings printed the same before and after the run's end, `fileNameTemplate ABC123`; after `export close` `up true`), S-D (preset manager), S-F (an `NSAlert` through `WindowModal`), S-K (⌘K panel: `blockedBy keywordPanel`, then Escape, `up true`). Real typed text and a real open panel: P3 | Pass; P3 for real typing |
| AC7 (R3): Publish sheet up when the run ends | Test | `waits`. Not reachable by a script: S-P7 confirmed `publish sheet` stays `closed` while a run is going (`PublishModel.begin()` refuses), so the Publish sheet can never be up at a run's end. It is a `LibraryModal`, the same predicate S-C and S-F exercise | Pass (by the shared rule) |
| AC8 (R4): background app is not brought forward | Test, Script, Person | `openingTakesNothing` (no activate, order, notify, pasteboard call in the opening path); every script ran in a process that was never active: after the sheet came up `appActive false appFrontmost false key false`. The screen, keyboard and Dock of a real second app: P2 | Pass; P2 for the Dock and screen |
| AC9 (R4): minimized or non-key window not restored | Script, Person | S-B: window minimized when the run ended: `up true`, still `miniaturized true visible false attachedSheet false`; after `deminiaturize` the sheet is attached. Not key in every script. S-HA: app hidden (⌘H's call): `up true`, `visible false`, then attached after unhide. The Dock thumbnail and bounce: P2 | Pass; P2 for the Dock |
| AC10 (R4): no library window, nothing opens, no crash | Test, Script | `noWindow`; S-H (library window ordered out with the import window open: `windowOpen false`, `up false`, `waiting -`; after `show` still `up false`; Activity message present; `publish results` then opens the sheet; no crash) | Pass |
| AC11 (R6, R7): Activity message stays, Copy Share Link works, pasteboard and notifications untouched | Test, Script | `openingTakesNothing`; S-A1 (after the sheet was opened and closed `messages 1`, `Show Results…` enabled, `copyShareLink enabled`; pasteboard change count 373 before and after); S-B, S-HA (375 before and after). No `UNUserNotification` or `NSUserNotification` anywhere in `Sources` (grep). Copy Share Link itself was not run (it writes the real clipboard); it is #297's, unchanged | Pass |
| AC12 (R5): no link key or address in Activity text, debug output or logs | Script | After 20 runs: 0 matches of `/share/` (every link address has it) in the 20 script outputs, in the unified log of the copy's process (39,660 lines, `/usr/bin/log show --info --debug`), in 60 catalog files of the scratch libraries (`catalog.sqlite`, `-wal`, `-shm`), or in the copy's preferences. The Activity lines print "A share link was made…" with the server's host only | Pass |
| AC13 (R9): after Done or Esc, reopening works, Copy Link reset from "Copied" | Script, Person | S-A1 (`publish results close`, then `publish results` opens the same run's sheet, Copy Link shown). "Copied" reset is `@State` in #297's sheet and cannot be scripted: P1 | Pass; P1 for the reset |
| AC14 (R8): a second link-making run opens again | Test, Script | `everyRun`; S-G6 (first run opened and was closed; a second run to the same server, New Copy, ended with `up true runs 2`) | Pass |

Other requirements checked on the way: Retry Failed does not reopen the sheet (design §2): unit `retryDoesNotAsk` (the engineer showed it fails with the old rule) and S-G5 (a run with one failed photo opened the sheet; after it was closed, Retry Failed ended with `up false`, and its own Activity message was posted). A newer run replaces a waiting one (Assumption 1): unit `replaced`. A hidden app keeps its window (C1): unit `hiddenAppHasItsWindow` and S-HA. PRD Q3 is answered by S-B and S-HA: a sheet is presented on a minimized, hidden or non-key window without activating the app (the SwiftUI sheet is held until the window is back on screen).

## Findings

None for the engineer. Observations, none blocking:

- Q-note 1: `publish stopatsent` set before `publish press` or `publish start` did not stop the run in my S-G2 try (the run finished and made its link); `status.md` says script G2 used it. It works when set after `publish press` with a held upload (S-G2a). I used File ▸ Stop Publishing for AC3 (S-G2b) instead, which is the criterion's own wording. The debug command's header says only "stops the run when the next upload is fully sent", so this is a usage detail, not a bug in the feature.
- Q-note 2: the wiring that is only text-checked in `LibraryModalTests` (`onDismiss: { model.modalDidClose() }`, the `didEndSheetNotification` observer, `endKeywordEntry`) is shown to work by S-C, S-D, S-F and S-K, which release the waiting sheet through exactly those routes. If someone later breaks one, a script, not a unit test, will catch it.
- Q-note 3: the sidebar-rename and search-field inline text (design's "other inline text") could not be checked by script: `renameproject` needs a selected project, and the scripted window is never key. It is P5.

Design questions: none. Requirements issues: none.

## Scripts

All run as `Gus.app/Contents/MacOS/Gus --library-root <copy of the scratch library> --debug-script "<prefix>; <body>; quit"` on the ad hoc signed copy, one fresh copy of the library per run, with `timeout`. The scratch library is 4 JPEGs: `swift run -c release photobench generate --output <src> --jpeg 4 --dng 0 --heic 0 --jpeg-size 400x300`, then `photobench import --library-root <lib> --source <src>`. The runner (`run.sh` in the session scratchpad) is exactly this:

```
rm -rf lib-$name; cp -R lib lib-$name
Gus --library-root lib-$name --debug-script "$P; $body; quit"
```

Prefix `P` (starts the fake Immich server, adds the server through the Server sheet, opens the Publish sheet on the 4 photos):

```
wait 3; sidebar all; search; wait 1; selectall; print selection; import server fake start 2; import server fake fault permissions all; publish sheet; publish serversheet add; publish serversheet field name Home; publish serversheet field address fake; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish stacking off
```

Shorthand: `O` = `publish opening` (prints `up`, `waiting`, `blockedBy`, the app's and window's state, never a link). `H` = `publish link on; import server fake fault holdlink on; publish press; wait 2` (a run held at the link's create so the script can act while it runs). `E` = `import server fake fault holdlink release; publish wait; wait 1`.

| Script | Body | What it showed |
|---|---|---|
| S-A1 (AC1, AC11, AC13) | `publish link on; publish pasteboard; O; publish start; publish wait; O; wait 1; O; publish pasteboard; publish results link; publish menu; publish results close; wait 1; O; publish activity; publish menu; publish results; wait 1; O; publish results close; wait 1; O` | Before the run `up false`. After it `up true`, then `attachedSheet true`; Share Link with Copy Link; pasteboard count 373 both times; Activity message listed ("A share link was made…"); `copyShareLink enabled`; after `results close` `up false` and Show Results… enabled; `publish results` reopened the sheet; closed again. |
| S-S (AC1 look) | `publish link on; publish start; publish wait; wait 2; snapshot <png>; publish results print` | The snapshot of the sheet: "Publish to “Home”", Share Link, "Link to 127.0.0.1:…", Copy Link, "Opens 4 photos.", the http warning, Published 4, Done. No address or key on it. |
| S-G1 (AC2) | `publish start; publish wait; wait 1; O; publish activity` | `up false`, "Published 4 photos." only. |
| S-G2b (AC3) | `publish link on; import server fake fault hold on; publish press; wait 1; publish stop; import server fake fault hold off; publish wait; wait 1; O; publish activity` | "Publishing stopped. Photos on the server: 2 of 4." "No share link was made: publishing was stopped." `up false`. |
| S-G2a (AC3) | `publish link on; import server fake fault hold on; publish press; publish stopatsent; wait 1; import server fake fault hold release; publish wait; wait 1; O; publish activity` | "Publishing stopped: “Home” stopped responding." "No share link was made: publishing was stopped." `up false`. |
| S-G3 (AC4) | `publish link on; import server fake fault answer POST /shared-links 403 1; publish start; publish wait; wait 1; O; publish activity` | Warning row, "No share link was made." `up false`. |
| S-G4 (AC4) | `publish link on; import server fake fault lose POST /shared-links 1; publish start; publish wait; wait 1; O; publish activity` | "A share link may have been made. Check your links in Immich." `up false`. |
| S-G7 (AC5) | `publish link on; import server fake fault answer POST /assets 400 9; publish start; publish wait; wait 1; O; publish activity` | "No photos were published." "No share link was made: no photo was published." `up false`. |
| S-G6 (AC14) | `publish link on; publish start; publish wait; wait 1; O; publish results close; wait 1; O; publish sheet; publish link on; publish start; publish answer newcopy; publish wait; wait 1; O; publish activity` | First run `up true runs 1`; closed `up false`; second run (New Copy) `up true runs 2`, `activity 2`. |
| S-G5 (Retry Failed) | `publish link on; import server fake fault answer POST /assets 400 1; publish start; publish wait; wait 1; O; publish results close; wait 1; publish activity; publish results; wait 1; publish results print; publish results retry; publish wait; wait 1; O; publish activity` | 3 published, 1 failed, link made, `up true`. After closing, `publish results retry` ended: `up false`, `activity 2` (the retry's message), no sheet. |
| S-B (AC9, AC11) | `H; publish window miniaturize; O; E; O; publish pasteboard; publish window deminiaturize; wait 2; O; publish pasteboard; publish activity` | Run ended with the window minimized: `up true`, `miniaturized true`, `visible false`, `attachedSheet false`, `appActive false`; after `deminiaturize` `attachedSheet true`. Pasteboard 375 throughout. |
| S-HA (AC9) | `H; publish window hideapp; O; E; O; publish window unhideapp; wait 2; O; publish pasteboard` | Run ended while hidden (`appHidden true visible false`): `up true`; after `unhideapp` `visible true attachedSheet true`; app never active; pasteboard unchanged. |
| S-C (AC6) | `H; export window; wait 1; export template ABC123; export print; O; E; O; export print; publish activity; export close; wait 2; O` | Export up: `waiting run 1`, `up false`, `blockedBy modal,attachedSheet`; Export settings (`fileNameTemplate ABC123`) identical after the run's end; Activity message posted; after `export close` `up true`. |
| S-D (AC6) | `H; preset reportpage; wait 1; preset sheets; O; E; O; publish activity; preset close manager; wait 2; O` | Preset manager up: `blockedBy presetManager,attachedSheet`, `waiting run 1`; after `preset close manager` `up true`. |
| S-F (AC6) | `H; publish window alert; wait 1; O; E; O; publish window endalert; wait 2; O` | An `NSAlert` through `WindowModal`: `waiting run 1`, `up false`; after `endalert` `up true`. |
| S-K (AC6) | `H; keyentry; wait 1; text zzzword; O; E; O; key escape; wait 2; O` | ⌘K panel up: `blockedBy keywordPanel`, `waiting run 1`; Escape released it, `up true`. |
| S-H (AC10) | `import open; wait 2` after `H`, then `O; publish window hide; O; E; O; publish window show; wait 2; O; publish activity; publish menu; publish results; wait 1; O` | Library window ordered out (with the import window open): `windowOpen false`, `up false`, `waiting -`; Activity message present; after `show` `windowOpen true`, still `up false`; `publish results` opened the sheet. (Without the import window the script itself stalls when its only window is ordered out, so that variant was not usable.) |
| S-P7 (AC7) | `publish link on; import server fake fault holdlink on; publish press; wait 2; publish sheet nowait; wait 1; O; import server fake fault holdlink release; publish wait; wait 1; O; publish menu` | `publish sheet` while a run is going stays `closed`: the Publish sheet cannot be up when a run ends. The run then ended with `up true`. |
| AC12 sweep | `grep -c "/share/"` over the 20 outputs, the 60 catalog files, the copy's preferences, and `/usr/bin/log show --last 40m --info --debug --predicate 'process == "Gus"'` (39,660 lines) | 0 matches everywhere. |

## For a person

The one list for the owner. No VoiceOver and no macOS 15 or 26-specific checks. Build the bundle and run it on a scratch library with a throwaway or fake Immich, never the real library, for example:

```
cd ~/Projects/Gus && Scripts/build-app.sh && swift run -c release photobench generate --output /tmp/qa326-src --jpeg 8 --dng 0 --heic 0 && swift run -c release photobench import --library-root /tmp/qa326-lib --source /tmp/qa326-src && open -n build/Gus.app --args --library-root /tmp/qa326-lib
```

(An Immich server is needed; the fake one is only reachable through the debug script, so use a throwaway Immich or your own, with the Publish sheet's **Create share link** on.)

- **P1 (M1; AC1, AC13).** The app in front and idle. Publish with Create share link on. The Publish Results sheet comes up by itself with Share Link first. Look for: **Done** filled with the accent color (the default button), **Copy Link** a plain button that copies. Press Done, then File ▸ Publish Results…: the button reads **Copy Link**, not **Copied**.
- **P2 (M2, M3; AC8, AC9).** (a) Start a link-making publish, switch to another app and keep typing there until the run ends: the sheet does not take the screen or the keyboard and the Dock icon does not bounce; switching back shows the sheet. (b) Repeat with the library window minimized: it stays in the Dock; restoring it shows the sheet.
- **P3 (M4, M5; AC6).** With Export up and words typed in its fields (and again with a real open panel, for example Choose Image… for a watermark), let a link-making run end: neither is covered or changed, and the results come up after it closes. Same with the ⌘K keyword popover holding typed words: the words are kept, the sheet waits and opens when it closes.
- **P4 (M7).** (a) Press ⌘H while a run is going, unhide after it ends (Dock click or ⌘-Tab): the sheet is on the window. (The call is scripted and passes; this confirms the real key.) (b) Put the library window full screen on its own Space (review mode), start a run, switch to another Space until it ends, come back: the sheet is on the window. If it is missing in (b), report it: the fix is another term in `PublishResultsRequest.hasWindow`.
- **P5 (M8).** With the app in front, a sidebar rename field and then the search field each holding typed text when a run ends: the text is kept and the sheet appears (a rename field is not treated as busy).
- **P6 (M9).** Reduce Transparency and Increase Contrast on (System Settings ▸ Accessibility ▸ Display): on the sheet, Done and Copy Link remain distinguishable and the text is legible.
- **P7 (M10).** A judgment check: with the grid in front, type a rating digit just as the sheet comes up. It goes to the sheet and does nothing harmful. Accepted by design §4; confirm it feels acceptable.
- **P8 (M11, optional, needs a preset pack).** With Export up, let a preset pack import end (its report waits for a free window) and a share-link run end in the same period; close Export. The preset report opens first and Publish Results opens after the report is closed, never both at once. Unit tests cover the rule: this is a confidence check, not a gate.

Covered by script, so not on the owner's list: Retry Failed does not reopen the sheet (design M6; S-G5), the hidden-app case (the scripted half of M7), and the AppKit alert and ⌘K panel wiring (S-F, S-K).

## Follow-up

Reruns after fixes: none were needed (no findings; Q list empty).

Owner's sign-off (step 5 of `docs/WORKFLOW.md`): signed off on 2026-12-02 at commit 3e2745c (the QA commit; the code under test is 1d8d5c1). The owner's words: "Sign off". The owner named no checks as left open at sign-off, so none are carried to the standing manual-checks issue (#82).
