# Spike: what can PhotoKit do for publishing to Apple Photos?

Issue: #333 · Complexity: Spike · for feature #299 (slug `publish-apple-photos`)

Status: Done

Closed on 2026-12-03 by the owner's choice of checkpoint option 2, write up and stop. No probe was run, so
nothing here was observed in a Photos library: everything in this file was learned without one (about 42 of
the 60 tool calls, before the checkpoint; closing it only edited this file). The owner's answers are under
**Owner rulings**. What stays unverified is under **Open checks for a person at the implementation's QA**,
and the one question the owner did not answer is under **Open question for the PRD**.

Every finding carries one of three marks:

- **[Run]** verified by running code on this Mac (macOS 27.2.1, Xcode 27.2 / Swift 6.4.2, and Xcode 26.3 /
  Swift 6.2.4). Nothing that was run calls PhotoKit: compile-only type checks and `codesign` on a scratch
  bundle that was never launched.
- **[Read]** read from the macOS SDK's PhotoKit headers or Apple's documentation. True as written, not
  observed.
- **[Unverified]** needs a Photos library and a permission prompt. Not done. Where a value is given it is
  recollection or a third-party report and must not be promised in the PRD.

## Question

What can the app do in Apple Photos through PhotoKit on current macOS, so that #299's PRD promises only what
works? #299 reuses the publishing job, records and Skip or New Copy from #28. The eight sub-questions are in
#333.

## What was tried

1. Read #333, #299, `docs/WORKFLOW.md`, the publishing engine (`Sources/PhotoCore/Remote/ImmichPublishing.swift`,
   `PublishJob.swift`, `Catalog/RemotePublications.swift`, migration v18 in `CatalogSchema.swift`),
   `Export/ExportMetadata.swift` and `ExportSettings.swift`, `Scripts/build-app.sh`, `Support/Info.plist`,
   and `docs/SCOPE.md`'s Publish to Immich entry.
2. Read the PhotoKit headers of the macOS 27.2 SDK (`Photos.framework/Headers`: `PHPhotoLibrary.h`,
   `PHAsset.h`, `PHAssetChangeRequest.h`, `PHAssetCreationRequest.h`, `PHAssetExtendedMetadata.h`,
   `PHAssetCollectionChangeRequest.h`, `PHContentEditingOutput.h`, `PHAdjustmentData.h`,
   `PHCloudIdentifier.h`, `PHObject.h`, `PHFetchOptions.h`, `PHError.h`, `PhotosTypes.h`) and compared them
   with the macOS 26.2 SDK inside Xcode 26.3, the CI toolchain.
3. Type-checked (never ran) a scratch file with every PhotoKit call a destination would make, in Swift 6
   mode, target macOS 15, against both toolchains. The file is reproduced under **Compile check**.
4. Signed a scratch bundle ad hoc three times (two different executables, then the second again) and
   compared the designated requirements. The bundle was never launched.
5. Read Apple's documentation: "Delivering an Enhanced Privacy Experience in Your Photos App", "Requesting
   Changes to the Photo Library", "Editing Asset Content", `PHAdjustmentData`, `PHAssetChangeRequest`,
   `NSPhotoLibraryAddUsageDescription`, TN3127 "Inside Code Signing: Requirements", and four Apple Developer
   Forums threads (749286, 805057, 661196, 650092).

Not tried, by the issue's limits: any PhotoKit call at run time (including `authorizationStatus`), any
launch of a bundle, anything in a Photos library, reading the privacy database, creating a signing identity.

## Findings

### 0. Two things the issue did not expect

- **macOS 27 added caption and keywords to PhotoKit. [Read] [Run]** The 27.2 SDK has
  `PHAssetChangeRequest.caption`, `addKeyword(_:)`, `removeKeyword(_:)` and `rating`, and a read side,
  `PHAsset.extendedMetadata` (`caption`, `keywords`, `originalFilename`), all `API_AVAILABLE(macos(27))`.
  An Apple engineer names them as the supported way to set a caption (forum thread 805057). They type-check
  on a creation request (`PHAssetCreationRequest` inherits them). So #299's "PhotoKit appears to offer no way
  to set them" is out of date for caption and keywords. **There is still no title**: no asset title property
  or setter exists anywhere in the headers (the only `title` symbols are for albums, folders and projects).
- **The CI toolchain cannot compile those calls. [Run]** Xcode 26.3's SDK is macOS 26.2 and has none of
  them: `request.caption = …` fails there with "value of type 'PHAssetCreationRequest' has no member
  'caption'", and `#available(macOS 27, *)` does not help because the symbol is missing at compile time.
  Wrapped in `#if compiler(>=6.4)` plus `if #available(macOS 27, *)` the same file type-checks on both
  toolchains. That gate uses the compiler version as a stand-in for the SDK version (Swift 6.4 ships with
  Xcode 27 here); it is the only gate tried. Consequence: any code behind it is never compiled by CI.

### 1. Access levels

- **[Read]** Two levels, `PHAccessLevel.addOnly` and `.readWrite` (macOS 11+).
  `PHPhotoLibrary.authorizationStatus(for:)` reads the state without prompting;
  `requestAuthorization(for:)` prompts. "After the user sets the app's authorization status, the system
  remembers their choice and won't prompt them again."
- **[Read]** Usage strings: `NSPhotoLibraryAddUsageDescription` "if your app only adds to the library", and
  `NSPhotoLibraryUsageDescription` "for all other cases". "Attempting to access the Photos library without a
  valid usage description causes your app to crash."
- **[Read]** "The first time your app performs an operation that requires authorization, the system
  automatically and asynchronously prompts the user for it." So a code path that fetches, or touches albums,
  while the app holds only add-only access is not a silent failure: it can put the full-access prompt in
  front of the person. One iOS 14 report (thread 661196) says exactly that for
  `PHAssetCollection.fetchAssetCollections` and `creationRequestForAssetCollection(withTitle:)`.
- **[Read]** A new asset's identifier is available without any fetch: the creation request's
  `placeholderForCreatedAsset.localIdentifier` ("may be used as a proxy for the real object … both inside
  and outside of the change block"). So add-only access is enough to record what was added.
- **[Read]** Finding anything again is a fetch (`PHAsset.fetchAssets(withLocalIdentifiers:)`,
  `PHAssetCollection.fetchAssetCollections(withLocalIdentifiers:)`), and adding to an existing album needs
  the fetched `PHAssetCollection`. Fetching is reading the library.
- **[Unverified]** What add-only really allows on macOS 27: whether a fetch by the app's own identifiers
  returns nothing or raises the full-access prompt; whether an album can be created and filled in the same
  change block as the add (the API shape allows it: the album request takes the asset's placeholder);
  whether `caption` and `addKeyword` are accepted on a creation request under add-only.
- **[Unverified]** The prompt's wording at each level on macOS 27, and how System Settings ▸ Privacy &
  Security ▸ Photos lists the two levels. The usage string is shown inside the prompt.
- **[Read]** The bundle is signed without the hardened runtime or the sandbox (`codesign --force --sign -`
  in `build-app.sh`), so no entitlement is needed today. If either is ever turned on, PhotoKit also needs
  `com.apple.security.personal-information.photos-library` (thread 749286: without it,
  `requestAuthorization(for: .addOnly)` returned `.denied` on macOS with no prompt).
- **Proposed usage strings** (plain English, no product name, because `Info.plist` strings take no
  argument). `build-app.sh` copies unknown keys through unchanged [Read]. They go in `Support/Info.plist`
  only, never `Support/Importer-Info.plist`:
  - `NSPhotoLibraryAddUsageDescription`: "Adds the photos you publish to your Photos library. It cannot see
    or change the photos that are already there."
  - `NSPhotoLibraryUsageDescription`, only if a later slice has albums: "Adds the photos you publish to your
    Photos library and puts them in the album you choose. This also lets it read your Photos library."

**Recommendation for the owner: albums are not worth the full-access request in the first slice.** Full
access lets the app read every photo, video, date and place in the library, to gain one thing, filing into an
album. Add-only matches what publishing does and matches the least-permission line the Immich key rules
already take. If albums matter later, they are a second slice that asks for full access only when the person
picks an album, with the reason named under that option the way #28 names a missing key permission.

### 2. Metadata on import

What the rendered file carries is known [Read: `ExportMetadata.make`]:

| Level | In the file |
| --- | --- |
| All | EXIF (capture date and camera data), GPS, IPTC and XMP title (`ObjectName`, `dc:title`), caption (`Caption-Abstract`, `dc:description`, TIFF `ImageDescription`), keywords (IPTC `Keywords`, `dc:subject`), creator, copyright, usage terms, contact |
| All except location | The same without GPS and the IPTC place fields |
| Copyright and contact only | Creator, job title, copyright, usage terms, contact. No EXIF, so no capture date; no title, caption or keywords |
| None | Nothing but the color profile and resolution |

So at the first two levels the file already holds every tag Photos could read for title, caption and
keywords, in both IPTC and XMP.

- **[Unverified]** Which of them Photos shows after a PhotoKit add. Reports conflict: a forum poster
  (805057) found the IPTC caption showed on iOS; for imports into Photos on macOS one user reports the
  title read from XMP or IPTC and another that neither appeared; a third reports a recent iOS release
  dropping EXIF from assets created from `Data` rather than a file URL. None is a PhotoKit add on macOS 27. Photos shows creator and copyright nowhere that I know of;
  they stay in the file and come back out on export of the unmodified original.
- **[Read]** Settable on the asset through PhotoKit: `creationDate`, `location`, `isFavorite`, `isHidden`
  (macOS 10.15+); `caption`, keywords, `rating` (macOS 27+, see finding 0). Not settable: title, creator,
  copyright. The file name Photos shows can be given with `PHAssetResourceCreationOptions.originalFilename`.
- **[Unverified]** Whether a value set on the asset wins over the file's. Expected for date and location
  (the asset's properties are what the library shows and sorts by; the file inside the library is not
  rewritten), not observed.
- Ratings stay out. `rating` exists on macOS 27, but the export rule is that ratings, flags and labels are
  never written; setting it would be a requirements change, not an implementation detail.

### 3. Capture date and location

- **[Read]** `creationDate` ("the date and time of this asset's creation (can be updated by the user)") and
  `location` are plain properties on the creation request.
- **Recommended rule, which follows the level by construction:** never set `location` on the asset. A place
  then appears in Photos only when the level left GPS in the file (All). Do not set `creationDate` when the
  file carries the capture date (All, All except location): the file's EXIF also carries the time zone
  offset, which a `Date` cannot. Set `creationDate` only when the file has no date (Copyright and contact
  only, None), if the PRD wants the photo to sort at its capture time. #28 made that choice for Immich ("with
  no date in the file … the capture's wall-clock time is sent"), so the same choice here is consistent, but
  it is a requirement to state, since at None it is the one value that leaves the app besides pixels.
- **[Unverified]** What Photos shows when both are left unset and the file has no date (expected: the time
  of adding, so the photo lands at "today"), and which time zone Photos displays for a `creationDate` set
  without one.

### 4. Replace

- **[Read]** Editing an asset's content needs the `PHAsset` itself:
  `asset.requestContentEditingInput(with:)`, a `PHContentEditingOutput(contentEditingInput:)` with
  `PHAdjustmentData` (format identifier, version, a data blob) and a rendered file written to
  `renderedContentURL` (or `renderedContentURL(for:)`, macOS 14+, for a type in
  `supportedRenderedContentTypes`), then `PHAssetChangeRequest(for: asset).contentEditingOutput = output`.
  Getting the `PHAsset` is a fetch, so **Replace is not possible with add-only access** as far as the API
  shape goes. It type-checks [Run].
- **[Read]** How it would show: "Photos keeps a previous and a current version of its image data, as well as
  a `PHAdjustmentData` object that describes the last edit." The asset becomes an edited photo
  (`hasAdjustments`), whose original is the first file published and whose current version is the new
  render; `revertAssetContentToOriginal()` exists, and Photos offers the person the same revert. A Replace
  would therefore not replace: the first rendition stays inside the asset, and reverting in Photos brings
  it back.
- **[Read]** The prompt: "For each call to `performChanges` … Photos shows an alert asking the user for
  permission to edit the contents of the photo library. If your app needs to submit several changes at
  once, combine them into a single change block." **[Unverified]** whether macOS 27 shows that alert for a
  content edit, for an asset the app itself created, and its wording.
- **[Read]** Metadata does not follow by itself: a content edit carries pixels and adjustment data. Date,
  location, caption and keywords are separate properties of the same change request; title cannot be set
  at all, and **[Unverified]** whether Photos re-reads tags from the new rendered file (expected: no).
- **Conclusion: leave Replace out**, as #28 did ("there is no Replace"). It needs full access, shows as a
  revertable edit rather than a replacement, cannot update the title, and may prompt on every run.
  **What Skip and New Copy alone mean for the person:** a photo published before is either left as it is in
  Photos (Skip, the default) or added again as a second, separate photo (New Copy). After re-editing and
  choosing New Copy, both renditions are in Photos and the person deletes the old one there by hand; the app
  cannot delete or mark it. PhotoKit adds do not, as far as the headers show, refuse a file the library
  already has, so there is no "already there" answer like Immich's duplicate: every add is a new asset
  **[Unverified]**.

### 5. Duplicates and records

- **[Read]** `PHObject.localIdentifier`: "an identifier which persistently identifies the object on a given
  device". It is per library and per device. `PHCloudIdentifier` is the cross-device form
  (`cloudIdentifierMappings(forLocalIdentifiers:)`, macOS 12+; an archival string, macOS 15.2+), mapped
  through `PHPhotoLibrary`, and "can be very expensive".
- **[Read]** There is no option to fetch trashed assets (`PHFetchOptions` has hidden, burst and source-type
  switches only), so an asset in Recently Deleted and one deleted for good should both come back as not
  found. `PHPhotosError.identifierNotFound` exists for the mapping calls.
- **[Read]** There is no public identifier for the library itself, and no public way to open any library
  other than the System Photo Library (`PHPhotoLibrary.shared()` only; `PHPhotosError` has
  `switchingSystemPhotoLibrary` and `libraryVolumeOffline`). If the person switches the System Photo
  Library, or rebuilds or restores it, the recorded identifiers point at nothing and the app cannot tell
  which library it is talking to.
- **[Unverified]** That the identifier really survives quitting, an iCloud Photos sync on the same Mac, and
  a library repair; that a deleted asset's identifier is never reused; whether the cloud mapping calls work
  under add-only access.
- **What this means for the records.** With add-only access the app cannot look anything up, so Skip or New
  Copy rests on the library's own record: "this version was published to Apple Photos before", not "it is
  in Photos now". That is the same footing as #28's question, which is asked from `remotePublication` rows.
  A photo the person deleted in Photos is still offered as Skip by default, and New Copy is the way to put
  it back; the PRD should say so. Telling the two apart needs full access.
- **Fit with migration v18 [Read].** `remotePublication` is keyed by `provider` (text; the Swift enum has
  only `immich`), `address` (not null) and `remoteId`, with a nullable `serviceId`. An Apple Photos record
  fits without a migration: a new provider value, a fixed address constant, the local identifier as
  `remoteId`, answer always `created`. `remotePublishSettings` does not fit as it is: it is keyed by
  `serviceId` referencing `remoteService`, and Apple Photos has no saved server. Remembered choices need
  either a `remoteService` row with no address or key, or a new home; that is a design decision and may be a
  migration.

### 6. Signing

- **[Run]** An ad hoc signature's designated requirement is the code's hash, so it changes with the code.
  Scratch bundle, `codesign --force --sign - --timestamp=none` exactly as `build-app.sh` does:
  - build 1: `designated => cdhash H"266bfece34a1f1ec5e09d85d85781aae9574036f"`
  - build 2 (one constant changed): `designated => cdhash H"e664ec55d80e635ac91eaf8aaf517629cb2fd212"`
  - build 2 rebuilt from the same source: the same hash as build 2.
- **[Read]** TN3127: "Ad hoc signed code … has a DR but it's tied to that specific version of the code …
  macOS can't reliably track the identity of the code", and for a privacy-protected resource, "If you tweak
  the code and run it again, macOS repeats that prompt." macOS records the designated requirement with the
  grant and checks each new build against it.
- **So: yes, expect the Photos prompt again after every rebuild that changes the executable, `Info.plist` or
  a signed resource**, and not after a rebuild of unchanged sources. **[Unverified]** on this Mac for the
  Photos service in particular, including whether a stale grant re-prompts or reads as denied until it is
  cleared.
- **[Run]** This Mac has no code-signing identity (`security find-identity -v -p codesigning`: 0 valid).
- **What to do about it.** Sign with a stable identity, so the designated requirement names the identifier
  and the certificate instead of a hash [Read: TN3127; not run here]. A self-signed code-signing
  certificate made once in Keychain Access (Certificate Assistant ▸ Create a Certificate, type Code Signing)
  is enough and needs no Apple account; an Apple Development certificate also works. `build-app.sh` would
  take the identity from an environment variable and keep `-` as the default, so CI and other contributors
  are unchanged. A contributor without one clicks the prompt after each rebuild, or clears the grant with
  `tccutil reset Photos <bundle id>` when it gets stuck. This changes `Scripts/build-app.sh`, `README.md`
  (requirements) and `CLAUDE.md`'s "ad-hoc signature" line: the first is the engineer's with the task, the
  other two are proposals for their owners.
- **Each copy of the bundle with its own bundle identifier is a separate client** with its own prompt, which
  is what QA's scripted copies are.

### 7. Testing

- **[Read]** PhotoKit only ever talks to the System Photo Library of the logged-in user. No test can point
  it at a scratch library the way `--library-root` does for the catalog.
- **`swift test` must never reach PhotoKit.** The test runner has no usage string, and Apple documents a
  crash for that [Read]. **[Unverified]** but well known for other services: macOS charges a
  shell-launched executable's request to the app that launched the shell, so a debug-script launch of the
  bundle from a terminal could prompt in that app's name, be denied or crash, never cleanly as the app.
  Terminal's own `Info.plist` has neither Photos usage key **[Run]**.
- **Design that follows:** a small protocol for the destination (authorization state and request, add one
  rendered file with its date and name, typed failures), a real adapter that is the only file importing
  `Photos`, and a fake in `PhotoFixtures`. A launch with `--debug-script` always gets the fake, the same
  rule as "a test launch always uses the in-memory store" for keys. `import Photos` does not pull in AppKit
  [Run: `NSImage` is not in scope after `import Photos`], so the adapter may live in `PhotoCore` as far as
  the layering rule goes; keeping it where only the library app constructs it keeps `photocli` and the
  standalone importer without a path to Photos, like the Network rule does for hosts.
- **Automated in `swift test` (with the fake):** the job's steps and order, records and Skip or New Copy,
  the digests, which values go on the asset at each metadata level, every authorization state (not
  determined, denied, restricted, authorized), each `PHPhotosError` mapped to a stop or a retry
  (`accessUserDenied` 3311, `accessRestricted` 3310, `libraryVolumeOffline` 3114,
  `switchingSystemPhotoLibrary` 3143, `notEnoughSpace` 3305, `invalidResource` 3302,
  `operationInterrupted` 3301 as the one transient), Stop and quit behaviour, and the sheet through the
  debug script.
- **Only a person can check:** the prompt and its wording, what Photos shows for each photo (date, place,
  title, caption, keywords, file name), the behaviour after denying and after changing the setting, the
  prompt after a rebuild, iCloud Photos picking the photo up.
- **Where a person checks, in order of safety:**
  1. A second macOS user account on the owner's Mac with a new, empty Photos library and no iCloud. Privacy
     grants and the System Photo Library are per user, so nothing of the owner's is touched.
  2. A macOS 27 virtual machine.
  3. The owner's own library with a handful of synthetic photos, deleted afterwards. The owner's choice.
  4. Not recommended: making a second library the System Photo Library in the owner's account. It turns
     iCloud Photos off for the real library while it lasts, and switching back re-syncs.
- An opt-in live test like `PublishLiveTests` cannot exist here: there is no throwaway library to point it
  at, and the test runner cannot hold the permission.

### 8. Videos and RAW+JPEG pairs

Headers only, nothing run. **[Read]** A video adds through
`creationRequestForAssetFromVideo(atFileURL:)` or a `.video` resource. Publishing leaves videos out and
counts them (#28), and that holds here unchanged. A RAW+JPEG pair is published once, as one rendered file
from its RAW, so it adds as an ordinary photo. Photos' own pair form (a `.photo` plus an `.alternatePhoto`
resource, and `originalResourceChoice` on macOS 27) only matters if originals were sent, which publishing
never does. Export formats are JPEG and TIFF (HEIC output is not built, #313); **[Unverified]** that a
16-bit TIFF adds and shows correctly.

### Other facts the PRD needs

- **iCloud. [Unverified, but expected]** A photo added to a library with iCloud Photos on is uploaded to
  iCloud with everything in the file. Publishing to Apple Photos is then publishing to iCloud; the sheet or
  the guide should say so once.
- **No network code.** PhotoKit is a local framework: nothing here touches `RemoteHTTPSession` or the
  request allowlist. `CLAUDE.md`'s Network rule stays true as written, but it needs a sibling paragraph for
  this destination (adds only; never reads, changes or deletes; one file imports `Photos`; add-only access).
  That text is the owner's to write.
- **`RemotePublishDestination` does not fit as it is. [Read]** It is Immich-shaped: a `RemoteConnection`, a
  multipart body file, server paths, stacks, a shared link. The job (`PublishJob`, 860 lines) is written
  against it. Reuse means lifting the destination-neutral part (rendering, digests, records, Skip or New
  Copy, the Activity job, results, Retry Failed, `PublishSlot`) away from the Immich steps. That refactor is
  the largest cost of #299 and touches shipped, reviewed code.
- **A way that needs no permission exists and is not recommended:** the Add to Photos sharing service
  (thread 749286 mentions it). It opens Photos, returns no identifier and gives no control over date or
  name, so it cannot feed the records.

## Compile check

Scratch file, type-checked only (`swiftc -typecheck -swift-version 6 -warnings-as-errors -target
arm64-apple-macos15.0`), clean on Xcode 27.2 and on Xcode 26.3. With the gate replaced by an always-true
condition it fails on Xcode 26.3 as quoted in finding 0. Condensed:

```swift
import Photos

// requestAuthorization(for:) has an async form; performChanges has an async throwing form.
let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)

try await PHPhotoLibrary.shared().performChanges {
    let request = PHAssetCreationRequest.forAsset()
    let options = PHAssetResourceCreationOptions()
    options.originalFilename = name
    request.addResource(with: .photo, fileURL: file, options: options)
    if let date { request.creationDate = date }
    if let location { request.location = location }
    #if compiler(>=6.4)
    if #available(macOS 27, *) {
        request.caption = caption
        for keyword in keywords { request.addKeyword(keyword) }
    }
    #endif
    identifier.value = request.placeholderForCreatedAsset?.localIdentifier   // a Sendable box
    // Album in the same block (full access expected):
    let collection = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
    collection.addAssets([request.placeholderForCreatedAsset!] as NSArray)
}

// Full access: find again, cloud identifiers, Replace.
PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: identifiers)   // [String: Result<PHCloudIdentifier, Error>]
asset.canPerform(.content)
asset.requestContentEditingInput(with: options) { input, _ in … }
let output = PHContentEditingOutput(contentEditingInput: input)
output.adjustmentData = PHAdjustmentData(formatIdentifier: "…", formatVersion: "1", data: data)
let target = try output.renderedContentURL(for: .jpeg)
try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).contentEditingOutput = output }
```

The change block is `@Sendable`, so values leave it through a `Sendable` box; the implementation needs a
proper one (a lock-protected value), not the `@unchecked` shortcut the scratch file used.

## Owner rulings

Given on 2026-12-03, in answer to the checkpoint and its questions (both kept below as the record).

1. **No probe.** Checkpoint option 2, write up and stop. What Photos displays from the file's tags, the
   prompt's wording, the prompt after a rebuild and whether identifiers persist stay unverified. They are
   checks for a person at the implementation's QA (see **Open checks for a person at the implementation's
   QA**), never promises in the PRD.
2. **First slice: add-only access, no albums, no Replace.** Skip or New Copy from the records, as with
   Immich. The full-access questions (finding assets again, albums, how a Replace looks) are moot for this
   slice.
3. **Signing: yes.** `build-app.sh` takes an optional signing identity, named by an environment variable;
   ad hoc stays the default. The owner will create a self-signed code-signing certificate. The script change
   belongs to the implementation, not to this branch, and the variable's name is not decided here.
4. **macOS 27 caption and keywords: wait.** No code that CI cannot compile. The calls wait until CI moves
   to Xcode 27, so the `#if compiler(>=6.4)` gate of finding 0 is not used.
5. **Not ruled: the capture date at Copyright and contact only and at None** (question 5). It goes to the
   PRD as an open question, with this spike's recommendation (see **Open question for the PRD**).

## Recommendation

**First slice: add-only, no albums, no Replace** (the owner's ruling 2).

- In: Publish to Apple Photos as a second destination in the publish sheet; add-only access asked for when
  the person first publishes there; each rendered file added as a new photo with the naming setting's file
  name; records with the local identifier; Skip (default) or New Copy from the records; the same Activity
  job, results and Retry Failed; clear states for denied, restricted and library unavailable, with the way
  to System Settings.
- Metadata: the file as Export writes it at the chosen level, unchanged. On the asset: no location ever; a
  creation date only when the file has none, if the PRD keeps #28's rule (not ruled: see **Open question
  for the PRD**). Title, caption and keywords are promised only as "in the file". What Photos displays is
  not promised: no probe was run (ruling 1), so it is a known limit until a person checks it at the
  implementation's QA. Caption and keywords through the macOS 27 calls are not in this slice (ruling 4):
  they wait until CI moves to Xcode 27, they are needed only if Photos ignores the file's tags, and they
  may not be allowed under add-only access.
- Out: albums (full access), Replace, finding out whether a published photo is still in Photos, the
  macOS 27 caption and keywords calls, videos, originals, ratings, the standalone importer, `photocli`.
- With it: `NSPhotoLibraryAddUsageDescription` in `Support/Info.plist`; an optional signing identity in
  `build-app.sh`, named by an environment variable with ad hoc as the default (ruling 3), so the owner is
  not asked after every rebuild; the fake destination and the rule that scripted launches never reach
  PhotoKit.

**Risks**

1. The unverified items. The slice is shaped so none of them can make it unbuildable, only change what the
   PRD may promise about what Photos displays. No probe closed them (ruling 1): the first build of the
   feature is the probe, and they are checks for a person at its QA (see **Open checks for a person at the
   implementation's QA**).
2. The job refactor touches shipped publishing code: Immich publishing must stay byte-for-byte the same in
   behaviour, with its tests as the guard.
3. Records cannot tell a deleted photo, a switched library or a rebuilt library from a photo that is there.
   The wording must be "published before", never "in Photos".
4. The permission cannot be automated, so the part that talks to PhotoKit ships on a person's check alone.
   Keep that adapter as thin as possible.
5. A stale privacy grant after a rebuild may read as denied rather than prompt again; the sheet's denied
   state must say how to fix it, not only that access is off.

**Proposed Complexity for the implementation: Hard.** It writes files outside the library (into the Photos
library), reworks the publish job's shared state and off-main work, changes the bundle's `Info.plist` and
signing, and may need a catalog migration for the remembered choices. Each is on `docs/WORKFLOW.md`'s risk
list.

## Open checks for a person at the implementation's QA

Nothing below was observed. The PRD must not promise any of it, and the implementation's `qa.md` carries
it in its "For a person" list. Where to check, safest first, is in finding 7 (a second user account with an
empty Photos library, a virtual machine, or the owner's own library by choice).

Named in the owner's ruling 1:

1. **What Photos displays from the file's tags**, at each metadata level: title, caption, keywords, date,
   place and file name (findings 2 and 3). Reports conflict, and none is a PhotoKit add on macOS 27.
2. **The permission prompt and its wording** for add-only access, with the usage string inside it, and how
   System Settings ▸ Privacy & Security ▸ Photos lists the app (finding 1).
3. **The prompt after a rebuild:** that an ad hoc build is asked again when its code changed, that a build
   signed with the owner's identity is not, and whether a stale grant prompts again or reads as denied
   (finding 6).
4. **That a recorded identifier persists** across quitting, an iCloud Photos sync on the same Mac and a
   library repair, and is never reused (finding 5). With add-only access the app never fetches, so the
   first slice gives a person no way to observe this through the app, and nothing in the slice depends on
   it: Skip or New Copy rests on the library's own record. It stays open until a slice with full access or
   a separate tool looks an identifier up.

Unverified for the same reason, in the first slice's path:

5. Every add is a new asset: Photos does not refuse a file it already has, so New Copy really makes a
   second photo (finding 4).
6. With no date in the file and none set on the asset, the photo lands at the time of adding; and which
   time zone Photos shows for a `creationDate` set without one (finding 3). Both bear on the open question
   below.
7. A 16-bit TIFF adds and shows correctly (finding 8).
8. After Don't Allow, and after the setting is changed in System Settings, the sheet's denied state and
   its way out behave as written (finding 7).
9. With iCloud Photos on, the added photo is uploaded with everything in the file (Other facts).
10. A shell-launched bundle's request is charged to the app that launched the shell (finding 7). The rule
    that a `--debug-script` launch always gets the fake keeps scripted launches away from it either way.

Moot for this slice, still unverified, and to be looked at only if a later slice wants them: what a fetch
does under add-only access, an album created in the same change block as the add, the alert and the look of
a Replace, the cloud identifier calls under add-only access (all full access, ruling 2), and `caption` and
`addKeyword` on a creation request under add-only access (waits for Xcode 27 in CI, ruling 4).

## Open question for the PRD

**The capture date at Copyright and contact only and at None** (question 5 below; the owner did not answer
it). At those two levels the file carries no date.

- **Set `creationDate` on the asset from the capture date.** The photo sorts at its capture time in Photos.
  This is what #28 does for Immich ("with no date in the file … the capture's wall-clock time is sent").
  At None it is the one value besides pixels that leaves the app, so the PRD has to state it. A `Date`
  carries no time zone offset; which zone Photos then shows is unverified (check 6).
- **Leave it unset.** Nothing but pixels leaves the app at None. The photo is expected to land at the time
  of publishing, in "today", away from the other photos of its shoot; that too is unverified (check 6).

**Recommendation: set it,** for consistency with #28, and say so in the PRD and the user guide. Either way
`location` is never set on the asset, and at All and All except location `creationDate` is not set, because
the file's EXIF carries the date with its time zone offset (finding 3).

## Checkpoint (closed)

**Closed on 2026-12-03 by option 2, write up and stop.** The owner was away from the computer, so no probe
ran; the rulings are under **Owner rulings**. The rest of this section is the checkpoint as it was reported
(commit `baffb78`), kept as the record.

**Tried:** see **What was tried**. About 42 of the 60 tool calls.

**Found so far:** the API surface is settled from headers and a compile check on both toolchains; the
signing question is settled for the mechanism (ad hoc means a per-build identity); the fit with #28's
records and job is mapped; a first slice is recommended that does not depend on anything unverified.

**Left:** observing Photos itself. One probe run answers all of it: what add-only allows, what Photos
displays from the file's tags at each level, the date and place rules, the prompts and their wording, the
prompt after a rebuild, and (only if the owner wants full access looked at) finding assets again, albums and
the look of a Replace. Rough cost: about 15 tool calls to build a scratch probe app and write its checklist,
ten to fifteen minutes of the owner's time to run it and read off the results, about 5 calls to write them
up. The probe stays in the scratchpad and is never committed; its findings go here.

**Options**

1. **Continue with the probe** (about 20 calls, plus the owner's run). Needs the answers under Questions for
   the owner.
2. **Write up and stop.** Set `Status: Done` as the file stands. The PRD then promises only the slice above,
   lists what Photos displays as open checks for sign-off, and the first build of the feature is the probe.
3. **Abandon** #299. Nothing found argues for it.

Recommended: 1 if a second user account or a virtual machine is at hand, since ten minutes there removes
every open item before the PRD is written; otherwise 2, because the recommended slice holds either way.

**Outcome:** option 2.

## Questions for the owner (answered 2026-12-03)

The questions as asked at the checkpoint, each with the owner's answer.

1. **May a probe run, and against which library?** It would be a scratch app with its own bundle identifier
   (not the app's), ad hoc signed, launched and clicked by the owner. It would ask for **add-only** access
   and add **eight synthetic photos** from `PhotoFixtures` (test scenes, no real pictures): one JPEG per
   metadata level, two more with a date and a place set on the asset, one 16-bit TIFF, and one with the
   macOS 27 caption and keywords. It would then try one album create, which may raise the full-access
   prompt; the owner answers Don't Allow unless question 2 says otherwise. It reads nothing. Choices, safest
   first: a second user account on this Mac, a macOS 27 virtual machine, or the owner's own library (the
   eight photos are deleted by hand afterwards, and reach iCloud first if iCloud Photos is on).
   **Answer: no probe** (ruling 1). No probe app was built.
2. **Should the probe also look at full access** (find the eight again by identifier, read back their
   caption and keywords, create one album, Replace one photo)? Only worth it if albums or Replace are still
   wanted after reading findings 1 and 4. On the owner's own library this lets the probe read that library;
   it would fetch only its own eight identifiers.
   **Answer: moot.** There is no probe, and the first slice has no albums and no Replace (ruling 2).
3. **Albums:** is add-only with no albums acceptable for the first slice (recommended)?
   **Answer: yes** (ruling 2).
4. **Replace:** is leaving it out, as in #28, acceptable (recommended)?
   **Answer: yes.** Skip or New Copy from the records, as with Immich (ruling 2).
5. **Date at Copyright only and None:** should the capture date be set on the asset there, as #28 does for
   Immich (recommended), or should those photos land at the time of publishing?
   **Not answered.** It is the PRD's to settle: see **Open question for the PRD**.
6. **Signing:** is a self-signed code-signing certificate on the owner's Mac acceptable, with
   `build-app.sh` using it when an environment variable names it and ad hoc otherwise? Without it the
   Photos prompt is expected after every rebuild.
   **Answer: yes.** The owner will create the certificate (ruling 3).
7. **macOS 27 caption and keywords:** if Photos turns out not to show the file's caption and keywords, is
   code that CI cannot compile (it builds with Xcode 26.3) acceptable, or does that wait until CI moves to
   Xcode 27?
   **Answer: it waits** until CI moves to Xcode 27 (ruling 4).

## Sources

- macOS 27.2 SDK and macOS 26.2 SDK (Xcode 26.3), `System/Library/Frameworks/Photos.framework/Headers`.
- [Delivering an Enhanced Privacy Experience in Your Photos App](https://developer.apple.com/documentation/photokit/delivering-an-enhanced-privacy-experience-in-your-photos-app)
- [Requesting Changes to the Photo Library](https://developer.apple.com/documentation/photokit/requesting-changes-to-the-photo-library)
- [Editing Asset Content](https://developer.apple.com/documentation/photokit/editing-asset-content)
- [PHAdjustmentData](https://developer.apple.com/documentation/photos/phadjustmentdata), [PHAssetChangeRequest](https://developer.apple.com/documentation/photos/phassetchangerequest)
- [NSPhotoLibraryAddUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsphotolibraryaddusagedescription)
- [TN3127: Inside Code Signing: Requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)
- Apple Developer Forums threads [749286](https://developer.apple.com/forums/thread/749286),
  [805057](https://developer.apple.com/forums/thread/805057),
  [661196](https://developer.apple.com/forums/thread/661196),
  [650092](https://developer.apple.com/forums/thread/650092) (third-party reports unless an Apple engineer is named).
