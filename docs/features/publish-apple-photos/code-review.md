# Publishing: Apple Photos: code review

Owner: code-reviewer. Date: 2026-12-03. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/publish-apple-photos`, 587815a..a97e960 (`git diff origin/develop...HEAD`, 5 code commits after the two design commits). Build and tests: `swift build` clean; `swift test` **1820 tests in 244 suites passed**; the three Apple Photos suites (`PhotoLibraryRunTests|PhotoLibraryRulesTests|PhotoLibraryBoundaryTests`, 22 tests) **40 of 40 runs clean**. CI toolchain build not repeated here (the engineer recorded it in `status.md`). App not launched.

## Verdict

Close to ready: the PhotoKit boundary (R14), add-only access (R4), the lift of the render step (R16), the job's add turns, halt flag and 10 s deadline race, and records-before-next-add (R6) all hold up under reading and tests. One Should fix stands: a run started from the Skip or New Copy alert does not check access again, so access turned off while the alert is up still starts a run that renders before Photos refuses it (R5). Two Nits.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoApp/Model/PublishModel.swift:1026-1028` (with `PhotoLibraryPublishJob.swift:57-61`) | The Apple Photos branch of `answer(skip:)` starts the run with no access check. `run(_:)` doesn't check either ("the sheet has checked access before"). The access read in `requestPhotoLibraryPublish` happens before the question is shown, and nothing reads it again before the answer starts the run. The server branch does check again before starting (`stillSaved`, review D-15). | Publish 3 photos already published before, so the alert is up. Switch to System Settings and turn Photos off for the app, then come back. `applicationBecameActive` runs, because `isConfirming` is false while the alert is up (`confirmingSession` was cleared by the defer), and sets `photoAccess = .denied`, so the denied block shows under the alert. Press New Copy: `startPhotoLibrary` claims the slot and starts the job anyway. Up to `concurrency` (2) photos are rendered, the first add fails with 3311, and the run ends as "Publishing stopped: Access to Photos was turned off" with a failed photo in the results. R5 says denied "stop[s] the run before anything is rendered or sent", and design §3.5 says the access check comes before the question "so that no one answers Skip or New Copy and is then refused". Fix: in the `.photoLibrary` branch, read `destination.accessStatus()` (a status read, no prompt), set `photoAccess` and return false unless it is `.authorized`. Or have `run(_:)` do the same status check `retry` does, without the request. Nothing is sent or recorded either way, so the impact is small, but it breaks a Must. | R5, design §3.5 |
| C2 | Nit | `Sources/PhotoApp/Model/SystemPhotoLibrary.swift:48` | When `performChanges` succeeds but the placeholder's `localIdentifier` is nil or empty, the adapter throws `.other(nil)`. | The change committed, so the photo is in Photos, but the results say "not published: Photos couldn't add it." and Retry Failed offers it, which adds a second copy. Apple documents the placeholder as always present for a creation request, so this should not happen in practice. If it ever does, the message should not claim the add failed. A distinct failure (for example `.record`-like, "added, but Photos gave no identifier") and leaving the photo out of Retry Failed would be truthful. | R6, R11 (accuracy of results) |
| C3 | Nit | `Scripts/build-app.sh:26-27` | The pre-check runs `grep -F` for `$SIGNING_IDENTITY` over the whole `security find-identity -v -p codesigning` output, which includes the summary line `     0 valid identities found`. | On this Mac (no identities), `SIGNING_IDENTITY=valid`, `=identities` or `=0` passes the check. The full build then runs and fails at `codesign` with codesign's own error, not the script's clear message. It still exits non-zero, so it never falls back to ad hoc and R17's "never silently" holds. Only "fails before anything is built, naming the variable" does not. Matching only the numbered identity lines (`grep -E '^ *[0-9]+\) '` before `grep -F`) would close it. | R17, AC16 |

## Questions

For the owner and product manager. These are not findings: they are code facts that bear on the two open Requirements issues and one wording point.

- **RI-a (which photos are asked about), code risk.** `PhotoLibraryPublishing.publishedBefore` asks only when a record's `pictureDigest` equals `PublishJob.pictureDigest(item, settings:)` now. That digest covers the master's content hash, the edit-stack hash, the render settings (format, size, quality, sharpening, watermark and the rest; names, metadata level and HDR excluded) and `PreviewCacheKey.currentPipelineVersion`. So, as implemented:
  - Any future pipeline-version bump makes every photo published before not asked about.
  - So does changing size, format, quality or watermark between runs.
  - Republishing them then adds second copies to Photos with no question.
  - For Immich the question is asked for any record, and the server's own duplicate check backs it up. Photos has no such check (PRD Dependencies: "Every add is a new asset").
  
  This weighs on the ruling. The alternative the engineer names (ask about any recorded photo) is a one-line change in `publishedBefore`.
- **RI-b (capture-date time zone), code risk.** `creationDate` is `PublishJob.uploadDate(...)`: `captureDate + offsetSeconds`, a wall-clock time labelled UTC. Immich wants that. `PHAssetCreationRequest.creationDate` is an absolute instant, so Photos will most likely show it shifted by the Mac's offset at Copyright only and None. For example, a 10:00 capture shown at 02:00 on a Pacific-time Mac in winter. When the offset is known, `captureDate` itself is already the true instant, so the fix for that case, if the owner rules for it, is to pass it unchanged. Photos with no recorded offset need a separate rule (the Mac's zone). The code follows AC8 as written.
- **Wording, PRD R10 and the user guide.** Both say a photo left unrecorded after the 10 s bound is duplicated by "a later New Copy". With no record, a later publish never asks: it adds the second copy straight away. A wording point for the product manager, not a code issue.

## Checked and fine

- **R14 boundary.**
  - Only `SystemPhotoLibrary.swift` imports `Photos` (test `oneFileImportsPhotos`, regex checked).
  - The test target does not link `PhotoApp` (`Package.swift` test dependencies: PhotoCore and PhotoFixtures), so `swift test` cannot reach PhotoKit at all.
  - `photocli`, the importer and `PhotoCore/Commands` have no Photos code.
  - `PublishModel.photoLibraryForLaunch` returns nil when the bundle id is nil (`swift run`), under `--debug-script` and under `--benchmark-scroll`.
  - The adapter re-checks the same rule before each of its three calls and returns `.restricted` (or throws) without calling PhotoKit.
  - `openInWorkspace` opens nothing from a scripted launch.
  - The debug script gets Apple Photos only through `publish photos fake`.
- **R4 add-only.** Only `authorizationStatus(for: .addOnly)`, `requestAuthorization(for: .addOnly)` and `PHAssetCreationRequest.forAsset()` with `addResource(with: .photo, fileURL:)` (a copy; `shouldMoveFile` stays false). There is no fetch, collection, change request, content-editing or observer symbol. The request is made only at Publish or in a retry's check; opening the sheet, choosing the destination, activation and Check Again only read the status.
- **R15 plist.** `NSPhotoLibraryAddUsageDescription` is in `Support/Info.plist` only, has no product name, and there is no read-write key. The importer's plist has neither.
- **R16, the render lift.** `PublishRendering.render` is the old inline block moved as it was: the same name, safe file name, values, SDR export and the same mapping of `missingWatermark`, `undecodable`, `CancellationError` and other errors. `PublishJob`'s `if Task.isCancelled` after the render is kept. The new `PublishStop.photoLibrary` and `PublishItemFailure.photoLibrary` cases only add arms. `runningServerUUID`, `retryRefusal`, the share-link and album paths all skip a run whose `service.id` is nil or whose provider is `.applePhotos`. Every existing Immich test passes.
- **Job concurrency.**
  - `AddTurns`: every started photo ends its turn on every path (`publish`'s `turns.end` after `steps`), so no waiter is stranded.
  - The halt flag is set before a faulting photo ends its turn, so the next photo cannot hand over before `group.cancelAll`.
  - `FirstAnswer` is lock-based with one waiter: correct, and Sendable without `@unchecked`.
  - The awaiting counter in `addOnce` is begun and ended under one lock, balanced in all three orderings of the answer against `onCancel`.
  - The deadline is the run's one `RemoteUploadEnding` bound (`waitForDeadline` sets it only on the first cancellation).
  - A late add's answer is dropped.
  - The record is written in a detached task (`ItemContext.record`), so a cancelled run still records an add in hand, before its turn ends (R6, AC5).
  - A photo cancelled during its catalog read is left not published, not "removed from the library".
  - The window between the `isHalted` check and the add being spawned is a few statements long. A Stop landing in it is treated as an add in hand, as R10 intends.
- **Records, no migration.** `remotePublication` has no constraint on `provider`. Every reader filters by provider and address (`RemotePublications.swift` 88, 107, 124, 146; `RemoteLibraryMarks.swift` 98). `photos:system-library` cannot parse as a server address (test). Records cascade with their version (test). No schema file changed, and older builds only ever select `provider = 'immich'`.
- **Remembered choices (R19)** are in UserDefaults (`publish.lastServer` = `photo-library`, `publish.photoLibrary.choices`), saved at run start only. A preset id is dropped unless it matches in this library; presets are loaded before the destination is chosen. No persisted name contains the product name.
- **Retry Failed** uses the run's settings. Its access check is the checking phase: a Stop there calls the retry off, and denied ends it at the check without `hasBeenRetried`.
- **Strings and branding.** Every new UI string is in `Localizable.xcstrings` (LocalizationTests pass). The reset command is `Text(verbatim:)` built from the running bundle id. BrandingTests pass. "Apple Photos" names the destination; it is not borrowed UI.
- **Swift 6.** No `@unchecked Sendable`, `nonisolated(unsafe)` or `try!` is added. UI state stays on the main actor. PhotoKit adds run in a detached task; status reads on the main actor are cheap and never prompt.
- **`build-app.sh`.** With the variable unset, signing is ad hoc as before. The variable is quoted everywhere. `all` re-invokes the script, so the check runs for each bundle.
- **Tests.** Each AC the PRD marks testable has a unit test or a recorded debug-script check (status table). The tests:
  - wait on the fake's continuations and an injected deadline gate;
  - have no sleeps;
  - use interrupted delays of `.zero`.
  
  **Determinism:** the structural argument holds. In `stopGivesUpAtTheDeadline`, `task.cancel()` runs every cancellation handler synchronously before the test awaits, so the `.ending` + `awaitsAnswer` report exists before the gate opens. Evidence: 40 clean runs here plus the engineer's 30, 70 in all, which bound a remaining flake below about 1 in 23 at 95%. No golden or tolerance changed.

## Follow-up

(Second pass: each finding with Fixed, Not fixed (and why) or Withdrawn, and the commit.)
