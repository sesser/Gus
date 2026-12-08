# CLAUDE.md

Guidance for working in this repository: a native macOS photo DAM and RAW editor.
The product name is a placeholder (see Naming rules); refer to it as "the app".

## Workflow
See @docs/WORKFLOW.md

## Clean-room constraint

This is an original application. Do not copy names, icons, assets, UI strings, or
code from any existing photo application, and do not aim for a pixel-level clone
of any interface. The workflow (projects, albums, stacks, non-destructive
versions, fast culling) is a common genre; the design and code are our own.

## Commands

```bash
swift build
```

```bash
swift test
```

```bash
swift test --filter BrandingTests
```

```bash
Scripts/build-app.sh
```

```bash
Scripts/build-app.sh importer
```

```bash
swift run -c release photobench help
```

```bash
swift run -c release photobench scenes --output DIR
```

```bash
swift run photocli help
```

```bash
UPDATE_GOLDENS=1 swift test --filter GoldenTests
```

```bash
LARGE_RENDER_TESTS=1 swift test --filter "LargeRenderTests|LargeBrushTests"
```

```bash
CAMERA_RAW_SAMPLE=path/to/file.RW2 swift test --filter CameraRAWMaskTests
```

```bash
RAW_EDGE_SAMPLES=wide.RW2:longer.RW2 swift test --filter RAWEdgeSmearTests
```

```bash
RAF_SAMPLE=path/to/file.RAF swift test --filter LibRawFallbackTests
```

```bash
RAW_CONTEXT_SOAK=12000 swift test --filter RAWContextSoakTests
```

```bash
XTRANS_SAMPLES=a.RAF:b.RAF swift test --filter DemosaicXTransSampleTests
```

```bash
BAYER_SAMPLES=a.RW2:b.CR2 swift test --filter DemosaicTruthTests
```

The build does not depend on Xcode: everything goes through SwiftPM, and tests
use Swift Testing (not XCTest). `Scripts/build-app.sh` assembles the `.app`
bundle (Info.plist from `Branding.xcconfig`, String Catalog compiled by the
`catalog-strings` tool, ad-hoc signature, or the keychain identity
`SIGNING_IDENTITY` names, which keeps the Photos grant across rebuilds; a
named identity that isn't there fails the build, and each app's Help Book
built from `docs/USER_GUIDE.md` by the `help-book` tool and indexed with
`/usr/bin/hiutil`); `importer` builds the standalone importer and `all`
builds both.

Debug builds compile `PhotoCore` and `PhotoFixtures` optimized (`Package.swift`: `-O`, with assertions and the debug-only bounds checks kept by `-assert-config Debug`), because unoptimized per-pixel Swift made `swift test` take about 12 minutes instead of about 77 s.

The app's minimum is macOS 15, but the SDK it links decides its look: linked
with the macOS 26 SDK or later it runs in the current design on 26+, linked
with an older one in the earlier design. `build-app.sh` needs Xcode 26 or
later and fails if the executable records an older SDK. It passes the SDK to
clang as `-isysroot` when linking: SwiftPM's default build system (Swift
Build) gives clang only `--sysroot`, so a plain `swift build` executable
records its minimum (15.0) as its SDK version (`vtool -show-build`). Use the
bundle, not `swift run`, to look at the UI.

To check UI changes without screen recording permission, run the bundle's
executable with `--library-root <folder> --debug-script "wait 2; snapshot /tmp/a.png; quit"`
(see `Sources/PhotoApp/Model/DebugScript.swift` for every command: keywords,
albums, sidecars, the import window, folder drops…). In the current design
`snapshot` leaves the glass panes (sidebar, inspector, toolbar items) blank:
it renders the window's layers, which cannot draw them. The content area
comes out right; check the panes with `buttons`, `hit` and `print`.
`accessibility <role>` lists what the grid and loupe tell VoiceOver and runs
their actions; SwiftUI builds its accessibility tree only for an attached
assistive app, so SwiftUI elements (the import tiles) are not found this way.
The script turns off `groupsByEvent` and opens an undo group only around
commands that change photos (`changing` in `DebugScript`): a new command that
changes photos without one makes `registerUndo` raise an Objective-C
exception, which unwinds through Swift and crashes later. A command whose
change is saved after an await (a measuring paste) must wait inside its undo
group (`waitForBatchMeasuring`). App
launch options must always take a value: AppKit treats a stray argument as a
document and then does not open the main window. A process started from a shell is not the active app, so it has
no key window: scripted keys go straight to the window, and local event
monitors (the video loupe's) never see them. To test those, launch with
`open -W -n --stdout <log> build/*.app --args --library-root <folder> …`,
which activates the app. Every launch passes `--library-root`: without it
the app opens the real library, whatever its bundle identifier (that only
separates preferences). macOS may refuse to activate it while you use
another app (`print responder` then shows `key nil`); bring the running
process forward by its ID (`pgrep -n -x <executable>`, then System Events:
`set frontmost of (first process whose unix id is <pid>) to true`). Never
run `open` on the bundle again for this: if the scripted copy has already
quit, that starts a new one on the real library. Menu state needs a key window:
`menuitems <text>` prints items as AppKit sees them (after the update an
opening menu gets), `menupress <title>` runs one. `menukey` turns grouping
undo by event on while its posted keys are handled.
A FAT32 disk image (`hdiutil create -fs "MS-DOS FAT32" …`, then `hdiutil
attach`) stands in for a camera card. `docs/PROFILING.md` has the benchmark
commands.

`photocli` renders, queries and edits a library without the app (every
command prints one JSON object; see `docs/archive/PHASE5_PLAN.md`, and
`docs/archive/PHASE6_PLAN.md` for `mask list`, `mask add`, `mask set` and
`mask remove`). Its write commands refuse while the app has that library
open (`LibraryLock`), so quit the app (or use another `--library-root`)
before `develop`, `rate`, `flag`, `label`, `mask add`, `mask set` or
`mask remove` (`--dry-run` on `develop` and the mask commands changes
nothing and needs no lock).

## Claude Code setup

`.claude/` is checked in so every contributor starts from the same baseline:

- `.claude/settings.json` allows the commands above without a prompt
  (`swift build`, `swift test` with its env-var variants, `Scripts/build-app.sh`,
  `swift run photocli`, `swift run -c release photobench`, `vtool -show-build`).
  `UPDATE_GOLDENS=1` always asks first, since it rewrites goldens (see
  Checking image code), and `xcodebuild` is denied. Put personal additions in
  `.claude/settings.local.json`, which is not committed.
- `.claude/agents/` holds five project subagents. Product decides what to
  build, design decides how it looks, engineering builds it, and code review
  and QA check it before the pull request.

| Agent | Use it for | Tools |
| --- | --- | --- |
| `product-manager` | Turning an idea into requirements: a PRD with testable acceptance criteria and non-goals in `docs/features/<slug>/prd.md`. Keeps `docs/roadmap.md` (the order of the significant end-user features only; every feature and bug is a GitHub issue first, and bugs and smaller work stay issues only, see `docs/WORKFLOW.md`). As the last commit on the feature branch, after the owner's sign-off and before the pull request (Ship mode), marks the feature shipped and updates `README.md` and `docs/SCOPE.md`. Does not design UI or write code. | Read, Write, Edit, Grep, Glob, WebSearch, WebFetch. Never builds. |
| `apple-ui-designer` | Designing or reviewing windows, toolbars, sidebars, menus, inspectors and sheets against the HIG; deciding where a command lives (menu bar, toolbar, context menu, shortcut). Writes `docs/features/<slug>/design.md` and, after implementation, `review.md`. | Read, search, web, edit docs. Never builds. |
| `swift-macos-engineer` | Implementing against the PRD and design, bug fixes, refactors and tests. Keeps `docs/features/<slug>/status.md` and `docs/USER_GUIDE.md`. Builds and tests after each step. | Full: read, edit, shell, web. |
| `code-reviewer` | Reviewing a branch before its pull request for correctness, concurrency and this file's rules. Writes `docs/features/<slug>/code-review.md`; says when `/security-review` should also run. Never edits code. | Read, search, shell (git, build, test), edit its own file. |
| `qa-tester` | Mapping each acceptance criterion to a test or a debug-script check, running them against a copy of the bundle, and listing what only a person can check. Writes `docs/features/<slug>/qa.md`. Never edits code. | Read, search, shell, edit its own file. |

How to work with them, who owns which file, and how questions go back to
their owner: see `docs/WORKFLOW.md`. Work done before that workflow was
recorded in `docs/UI_REDESIGN.md` and the phase plans
(`docs/archive/PHASE1_PLAN.md` … `docs/archive/PHASE6_PLAN.md`); they stay
the historical record of those decisions.

This file's rules win over anything in an agent's prompt: GRDB is the only
package dependency (LibRaw is vendored source: see Dependencies), goldens are updated only on purpose, brand values stay in
`AppBranding.swift`, and work goes on a branch off `develop`.

Commits must be signed: branch rules on `develop` require it, and an unsigned
commit blocks the merge. Every agent that commits keeps the repository's
signing on: never `--no-gpg-sign` or `-c commit.gpgsign=false`. Rewriting
history (`filter-branch`, `rebase`, `commit --amend`) drops or invalidates
signatures, so after any rewrite re-sign the commits (`git rebase -r -f -S
<base>`) and check that GitHub shows them verified before pushing.

## Checking image code

- **Goldens** (`Tests/PhotoCoreTests/Goldens`, `GoldenTests`) pin every
  module's rendering of the synthetic `TestScene`s. When one fails, open the
  side-by-side image the failure names (expected | actual | 8× difference)
  and say in one sentence what differs before touching code. A change that is
  meant to alter rendering bumps `PreviewCacheKey.currentPipelineVersion` and
  updates the affected goldens (`UPDATE_GOLDENS=1`, which rewrites only goldens
  outside their tolerance and prints each one) in a separate commit with a one-line reason. Never loosen a
  tolerance or update a golden only to make a test pass. `GOLDENS_REPORT=1`
  prints every difference.
- **RAW goldens** are compared only on the macOS build and RAW decoder
  version that made them: each has a `<name>.fingerprint.json` beside it
  (written by `UPDATE_GOLDENS=1`), and elsewhere the test is skipped with
  both named. Apple's decoder changes between releases; `RAWDecodeTests`
  checks each setting's direction or order everywhere instead.
- **CPU references** (`Tests/PhotoCoreTests/Reference`, `ReferenceTests`):
  write the math in plain Swift (no Core Image) in the working space, and
  check the renderer against it with a tolerance derived from the formats
  involved (half float: 2⁻¹¹ per rounding). Derive expected values from the
  reference; do not tune constants by trial and error.
- Goldens render on the GPU: Core Image has no software renderer on Apple
  silicon (the option needs OpenCL).

Commands meant for the user to paste run in zsh: keep scripts POSIX sh or zsh
compatible and never put `#` comment lines inside pasted command snippets.

## Layout

- `Sources/PhotoCore` — library with no AppKit/SwiftUI: branding, catalog
  (GRDB), import, metadata, `Edits/` (edit stack, adjustments, renderer, live
  render session, look-up tables, `Masks/`: local adjustments, mask shapes,
  the brush rasterizer; `Spots/`: heal and clone spots, their renderer and
  automatic source), `Presets/` (preset files, Lightroom preset
  reading and mapping), preview pipeline, `Sidecars/` (XMP),
  `CardImport/` (templates, copying), `Export/` (rendering, naming, metadata
  and watermarks for exports), `Suggestions/` (Vision), `Video/`, `Remote/`
  (server connections for Immich import: address rules, key store,
  certificate trust, the allowlisted HTTP session, the client, the importer,
  browse rules), `PhotoLibrary/` (publishing to Apple Photos: the
  destination protocol, access states and failures, the launch rule, the
  publish job). Everything testable lives here.
- `Sources/CLibRaw` — LibRaw 0.22.3, vendored (LGPL 2.1, `THIRD_PARTY_NOTICES.md`):
  upstream's `src`, `internal` and `include/libraw`, built by `Package.swift` and
  called only from `Preview/LibRawDecoder.swift`, for raws the system's RAW
  decoder gives no image for. Never edit it.
- `Sources/PhotoUI` — UI shared by both apps: `Import/` (the import window:
  toolbar, options inspector, the `NSCollectionView` grid of `ImportCell`s
  with check boxes, its model, `ImportCommands` and debug-script commands, and
  the server source with its Server sheet),
  `Grid/` (`UniformGridLayout` and the cell images: symbols, stars, type
  badges), `TemplateField` (the naming template token field; `TemplateParts`
  and `TemplateToken` in PhotoCore split and read templates), `WindowModal`
  (panels and alerts attached to the key window), `QuitGuard` (asks before
  a quit stops an import or export; the rule is `QuitConfirmation` in
  PhotoCore), `ToolbarMetrics` (custom toolbar items' inset and status
  lines), `Palette` (dynamic colors
  from `PaletteSpec` in PhotoCore), `LaunchOptions`, and the String Catalog
  (`Resources/Localizable.xcstrings`).
- `Sources/PhotoApp` — SwiftUI app shell (one library window with a
  customizable toolbar, `LibraryCommands` on focused values, review mode),
  AppKit grid (`NSCollectionView`) and loupe (with the crop and mask
  overlays), inspector (Info and Adjust tabs, the Masks heading), sidebar,
  smart album editor, and the sheets on the library window: Export, the
  look-up table browser (Import and Manage as pages), the preset manager.
- `Sources/PhotoImporter` — the standalone importer: the same import window
  with no library (copies only; presets and options in its own preferences).
- `Sources/PhotoCore/Commands` — the command registry (`CommandRegistry`: one
  `CommandSpec` per command with a parameter schema and a JSON handler) and
  `CommandLineInterface` (argv parsing and the output contract).
- `Sources/PhotoCLI` — `photocli`, a thin dispatcher over the registry
  (PhotoCore only, no AppKit or SwiftUI).
- `Sources/PhotoFixtures` — synthetic JPEG/HEIC and Bayer DNG writers, the
  `TestScene`s for goldens and references (tests, benchmarks), and
  `FakeImmichServer` and `FakePhotoLibrary`; PhotoApp links it too so the
  debug script can start the fake server and publish to the fake library.
- `Sources/PhotoBench` — synthetic library generator and headless profiling.
- `Sources/StringCatalogCompiler` — `.xcstrings` to `.strings`/`.stringsdict`.
- `Sources/HelpBook` and `Sources/HelpBookCompiler` — `docs/USER_GUIDE.md` to
  the two Help Books (the library app's and the importer's), run as the
  `help-book` tool by `Scripts/build-app.sh`. The Help menu item is
  `HelpCommands` (`Sources/PhotoUI/Help/`); `HelpBookDeclaration`
  (`Sources/PhotoCore/Help/`) reads the bundle's book keys.
- `Sources/AppIconCompiler` — `Support/AppIcon.png` to an `.iconset` (masked to the
  macOS icon shape); `build-app.sh` turns it into `AppIcon.icns` with `iconutil`.
- `Tests/PhotoCoreTests` — Swift Testing suites; `Goldens/` (16-bit PNGs read
  from the source tree) and `Reference/` (CPU implementations).
- `docs/WORKFLOW.md` — the agent workflow and who owns which file;
  `docs/roadmap.md` — Now, Next, Later (links to GitHub issues), Dropped; closed issues are the Shipped record;
  `docs/SCOPE.md` — what each shipped feature does and its known limits, and what is not built yet;
  `docs/features/<slug>/` — each feature's PRD, design, status and reviews.
- `docs/archive/PHASE1_PLAN.md` … `docs/archive/PHASE6_PLAN.md` — design
  decisions per phase, before the workflow (historical).
- `THIRD_PARTY_NOTICES.md` — math ported from other projects, with notices.

## Naming rules

- The product name is not a code identifier. Modules and types use neutral,
  role-based names (`PhotoCore`, `PhotoApp`, `Catalog`, `PreviewService`, …).
- `Sources/PhotoCore/Branding/AppBranding.swift` is the only Swift file that may
  contain brand values. `Branding.xcconfig` holds the build-setting copies
  (`PRODUCT_NAME`, `PRODUCT_DISPLAY_NAME`, `PRODUCT_BUNDLE_IDENTIFIER`,
  `PRODUCT_URL_SCHEME`, `PRESET_FILE_EXTENSION`). `BrandingTests` enforces both
  and fails on any leak.
- User-facing strings go through `Sources/PhotoUI/Resources/Localizable.xcstrings`
  and refer to the product name only via a `%@` argument filled from
  `AppBranding.displayName`. Nothing extracts strings automatically: add new
  keys to the catalog by hand; `LocalizationTests` fails on any UI literal
  without an entry.
- Persisted data never embeds the product name: catalog file and folder names,
  table and column names, JSON keys and edit-operation identifiers are generic.
  Only the top-level Application Support and Caches folder names are branded.
- Renaming is documented in `RENAMING.md`; `DataDirectoryMigrator` moves the
  data directory on first launch after a rename.

## Architecture rules

- **Referenced masters only.** Originals are never moved, copied or modified. The
  catalog stores volume, path relative to the volume, SHA-256 content hash, size,
  mtime and metadata.
- **Volumes can go offline.** Masters on external or network volumes that are not
  mounted show as offline; catalog rows are never deleted because a volume is
  missing. Volumes are matched by identity (UUID) so a remount elsewhere is found.
- **Catalog** is SQLite via GRDB with numbered migrations from day one. Tables:
  `volume`, `project`, `image` (master), `version`, `album`, `albumMember`,
  `smartAlbum`, `stack`, `stackMember`, `keyword`, `versionKeyword`,
  `keywordSuggestion`, `imagePair`, `importRun`, `importPreset`,
  `metadataSync`, `sidecarQueue`, `adjustmentPreset`
  (with `collection` and `groups`, null for all), `lookTableCollection`,
  `lookTableEntry`, `exportPreset`, `maskRaster`, `remoteService`,
  `remoteLink` (migration v16), `remotePublication`,
  `remotePublishSettings` (migration v18). Ratings 0–5, flags
  (-1 reject, 0 none, 1 pick) and color labels (0–7) live on versions.
  Never edit an existing migration; add a new one.
- **Edit stack**: each version stores an ordered, versioned JSON list of
  operations. A stored stack this build cannot read (a newer schema, damaged,
  over `MaskLimits`) is never written over: the catalog refuses the write
  and the editor turns editing off. The render hash covers enabled operations only. `Adjustments`
  is the typed view of it: one operation per module, defaults left out (so a
  reset gives back the identity hash), unknown operations kept. A group of
  controls turned off keeps its operations with `isEnabled` false;
  `Adjustments.effective` is what renders.
  `AdjustmentRenderer` renders in a fixed order, the Lens heading's alignment
  and fringe removal first, on the decoded image before the crop, with built-in
  Core Image filters and generated tables. Custom kernels are stitchable Core
  Image kernels compiled from Metal source at run time
  (`Kernels/LensKernels.swift`; `StitchableKernels` is the spike), each in a
  Metal library of its own: Core Image ran one kernel of a library for another.
  `RuntimeKernels` stays a spike; see `docs/archive/PHASE5_PLAN.md` for its
  accuracy, speed and the alternatives. Each
  module describes its parameters (`AdjustmentParameters.swift`); keep that
  in step when adding one (`AdjustmentParameterTests`). RAW
  decode settings go to `CIRAWFilter` only when set, so an identity stack
  renders exactly as before; changing that, or any rendering of an existing
  stack, needs a `PreviewCacheKey.currentPipelineVersion` bump.
- **Editing** happens in the loupe: `AdjustmentEditor` renders live frames
  through a `LiveRenderSession` (decoded master reused per frame), saves once
  per gesture as one undo step, and hands the last frame to the memory cache
  as the new edit's preview. Edits are per file (not shared by a RAW+JPEG
  pair) and are not written to XMP sidecars. Look-up tables are copied into
  `Library/LUTs/<sha256>.cube` and listed in flat collections (built-in ones
  generated in code); removing them from the library never deletes a file.
- **Preview cache** is tiered (`thumbnail` for the grid, `preview` for the loupe),
  lives under the Caches folder on the local disk, is keyed by
  content hash + edit-stack render hash + tier + pipeline version, is generated on
  demand, and can be deleted at any time.
- **Rendering**: Core Image with `CIRAWFilter`, one Metal-backed `CIContext`,
  extended linear Rec. 2020 working space, output converted to Display P3.
  Caches are SDR. On EDR displays the loupe swaps in an HDR render from the
  master (half-float extended linear Display P3, tagged with its content
  headroom), memory-only, for HDR content only: floating-point DNGs and
  HLG/PQ-encoded images. A gain map alone is not HDR content (issue #277): its
  HDR rendition is a different, often brighter picture, and live frames,
  previews and exports are its SDR rendition, so gain-map photos show their SDR
  rendition (HDR editing of them is #282). Camera raws stay SDR. The layer
  enables extended range only while it shows an HDR image. Every `CIRAWFilter`
  whose image is rendered takes it from `RAWDecodeGraph.output(of:)`, which
  gives each decode a render graph
  of its own: the decoder's lens correction reads a table that is not in Core
  Image's graph digest, and a context reusing one decode's prepared graph for
  another smeared its edges. This rests on Core Image behavior observed on
  macOS 27.2 only, so run `RAWEdgeSmearTests` (two real wide-angle raws) on
  every new macOS.
- **Concurrency**: Swift 6 strict concurrency. Import and preview work is async
  and cancellable; no image decoding on the main thread. Images are fully
  decoded and converted to the window's color space (BGRA) before they reach
  layers, otherwise Core Animation converts them on the main thread at commit.
- **No SwiftUI `ScrollView` under the toolbar.** On macOS 26+ in the earlier
  design (the app linked with the macOS 15 SDK) such a scroll view (the
  inspector's) swallowed every click. The SDK, not the minimum, chose that
  design, but older systems still get it, so keep `AppKitScrollView`;
  inspector buttons are `AppKitButton`s, which the debug script's `click` can
  drive.
- **Menus** read `LibraryMenuContext` / `ImportMenuContext` through
  `@FocusedValue`, published by the window with `focusedSceneValue`; never a
  model passed into `Commands`, which SwiftUI does not refresh. Bare-key items
  (culling, `Z`, `\`, `C`, ⌫) are shown but the grid and loupe handle the
  keys (AppKit offers an unmodified key to the first responder first); they
  are enabled only while the grid, loupe or video loupe has the keyboard.
  Text fields that hand the keyboard back on Return or Escape post
  `.browserShouldTakeFocus` with their window.
- **Metadata** goes through the `MetadataReader` protocol. ExifTool
  (`-stay_open` subprocess) is the default when installed; ImageIO is the
  in-process fallback; videos always go through AVFoundation.
- **RAW+JPEG pairs** share culling, keywords and albums: every catalog write on a
  pair's default version also reaches the partner (`ImagePairing`). Grid
  queries resolve pairs in memory, never by joining `imagePair`.
- **XMP sidecars**: the catalog is the source of truth. Originals are never
  written, sidecars only (`IMG_1.xmp`, shared by a pair, owned by its RAW).
  SQLite triggers queue every change to synced values in `sidecarQueue`;
  `SidecarSync` writes when the file is unchanged since its baseline and
  otherwise flags it for review. Never overwrite a sidecar another app changed.
- **Undo** uses the window's undo manager. Each step records exactly what it
  changed and runs on the model's ordered write chain (`persist`), so an undo
  runs after the change it reverses.
- **Copying imports** verify every copy (re-read around the file cache, hash
  compared) before it counts; only verified sources may be deleted.
- **Export** renders through the same `PreviewGenerator` at full resolution,
  then resizes, sharpens and watermarks. The library's descriptive fields and
  keywords win over the master's; ratings and labels are never written. File
  names are decided for the whole batch before anything is written, and each
  file is moved into place only when it is complete.
- **Standalone importer** shares the import window, model and `CopyImporter`
  with the library app; never fork them. Without a catalog (`CardImportModel.library`
  nil) it copies only, writes preset metadata into new sidecars (never into
  existing ones), and does not mark duplicates.
- **Network.** The app contacts one kind of host: an Immich server the user
  adds, and only the library app does it (the standalone importer, About and
  `photocli` have no path to it). All of it is PhotoCore `Remote/`: import
  reads behind `RemotePhotoSource` and never writes; publishing goes behind
  `RemotePublishDestination`. The key lives only in the Keychain
  (`KeychainKeyStore`, service `<bundle id>.servers`, account the
  connection's uuid), never in the catalog, preferences, logs, Activity or
  debug output. Only the allowlisted requests are ever built
  (`RemoteRequestAllowlist`, matched against the whole path), checked before
  a request exists: GET, the one search POST, and, for publishing only, five
  writes (`RemoteRequestAllowlist.writes`: upload an asset, create an album,
  add assets to an album, create a stack, create a shared link), and one more
  read, the server's public configuration (`GET /server/config`, sent without
  the key, only for a share link's address; deprecated since Immich 3.2.0 and
  kept because its replacement has no external domain). An id a server gave
  goes into a path only if it is 1 to 64 ASCII letters, digits and hyphens
  (`RemoteAsset.isServerID`). No request updates or deletes anything on the
  server; adding another write needs the owner's approval. A shared link is
  never read, changed or removed: there is no `GET`, `PATCH` or `DELETE` on
  `/shared-links`. A share link is made only when the person turns it on for
  a run, or with Create Link… in the results, and its create is sent once: a
  lost answer is never sent again (`ShareLinkMaker`). The link's key and
  address, and the password typed for it, live only in memory
  (`ShareLinkAddress` and `ShareLinkPassword` print without them) and are
  never written to the catalog, preferences, the Keychain, logs, Activity or
  debug output; the password goes only in the create body, and the answer's
  copy of it is not read. Creating a stack
  makes the server replace the stack it joins, so it names the original's
  current primary and runs one at a time per original (`StackSequencer`); an
  album create is never sent again before the album it may have made is
  looked for (`AlbumCoordinator`). One publish runs at a time
  (`PublishSlot`). An upload sends only the rendered temporary file and the
  values publishing names (`PublishUploadBody`: date, name, visibility),
  never an original or a sidecar; it streams from disk, and a stopped run
  cancels it at once unless it was fully sent, then waits at most 10 s for
  its answer (`RemoteUploadEnding`). Rendered files and upload bodies go
  under the system's temporary folder, in a folder of this launch's inside
  one base folder every copy of the app shares, named from the fixed
  `AppBranding.bundleIdentifier` (`PublishTemporaryFolders`:
  `<AppBranding.bundleIdentifier>.publish/<launch>`, each launch's held by a
  lock for the life of its process, the base the user's alone, mode 0700);
  each run removes its own when it ends, and a launch removes only the
  folders of launches that have ended (their lock is free) and day-old
  folders with no lock file, never following a symbolic link and nothing at
  all unless the base is the user's own real folder. A launch that can't lock
  a folder there works in one of its own beside the base. The key goes
  only as `x-api-key` and only to the connection's host. Every read of a
  saved key and every save of a key with its row go through the account's
  `RemoteKeyGate`, so the key is always read with the row saved with it
  (`RemoteSavedKey`: publishing's check, the import window's check and the
  Server sheet's with its key field empty), and a key is given only while
  the row still has the address and trusted certificate the caller holds
  (publishing, the import window) or opened on (the Server sheet, whose check
  then goes to the address its form shows), so a key saved for a new address
  never reaches the previous one. The gate is per process and pairs the key
  with that process's catalog only: nothing keeps a second copy of the app
  off a library (the library lock only keeps `photocli`'s writes off a
  library the app has open), and copies of a library name the same Keychain
  item. A Server sheet behind the saved server writes nothing
  (`Catalog.saveRemoteService(_:checkedWith:opened:keys:)`).
  Response bodies and downloads are capped (an error's body at 64 KiB, read only for the
  server's message). Redirects are never followed, and there are no cookies,
  cache or credential storage. Transport policy: `https://` by default;
  plain `http://` only to a local-network host after the user confirms the
  notice. An untrusted certificate is never accepted silently; the user may
  trust one fingerprint per connection, a changed one fails, and nothing
  turns checking off. Nothing else may use `URLSession`:
  `RemoteHTTPSession.swift` is the one HTTP path (the fake server uses the
  Network framework). Tests use `FakeImmichServer` and `InMemoryKeyStore`. A
  test launch always uses the in-memory store. No package was added:
  Foundation and the Security framework.
- **Apple Photos.** Publishing to Apple Photos only adds: it never reads,
  changes or deletes anything in the Photos library (no fetch, no change
  request on an existing asset). It asks for add-only access
  (`PHAccessLevel.addOnly`), and only when the person presses Publish; a
  status read never prompts. `Sources/PhotoApp/Model/SystemPhotoLibrary.swift`
  is the one file that imports `Photos`; everything else goes through
  `PhotoLibraryDestination` in PhotoCore `PhotoLibrary/`. Only a bundled
  launch without `--debug-script` or `--benchmark-scroll` may use the real
  library (`PhotoLibraryPublishing.usesSystemLibrary`, checked again before
  every call, failing closed); tests and scripted launches use
  `FakePhotoLibrary`. Records go in `remotePublication` (provider
  `applePhotos`, address `photos:system-library`). It is not network code and
  adds no package.
- **Help Books.** `docs/USER_GUIDE.md` is the one source of both books; no
  generated page is committed. The build reads its structure: `##` chapters,
  `###` topics, links between topics as `[text](#slug)`, and line-level
  `<!-- book: library-only | importer-only | not-in-book -->` … `<!-- /book -->`
  markers (`Sources/HelpBook/Guide.swift`, `GuideMarkers.swift`). `‹app name›`
  in the guide is filled with each book's own name; other `‹…›` placeholders
  stay literal. A guide the build can't turn into a book fails it, naming the
  line, so a change to the guide is a code change (`docs/WORKFLOW.md`).
- **Dependencies**: GRDB, and LibRaw 0.22.3 vendored in `Sources/CLibRaw` (LGPL 2.1;
  `THIRD_PARTY_NOTICES.md`; never edit the vendored tree), which decodes only raws
  the system's RAW decoder gives no image for (`LibRawDecoder`, the fallback in
  `PreviewGenerator.decode`; `SystemRAWDecoder.reads` is the one test of which
  decoder a raw gets).
  Ask before adding anything else. Apple frameworks (Vision, AVFoundation,
  AVKit) are fine.

## Scope

`docs/SCOPE.md` lists what the app does today, feature by feature (with each
feature's known limits, rulings and open checks), and what it does not do yet.
It is not loaded automatically: open it and read the entry for the area you are
working in before changing that area. The product-manager agent keeps it at Ship.
