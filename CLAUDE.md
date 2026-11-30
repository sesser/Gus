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
`catalog-strings` tool, ad-hoc signature); `importer` builds the standalone
importer and `all` builds both.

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
| `product-manager` | Turning an idea into requirements: a PRD with testable acceptance criteria and non-goals in `docs/features/<slug>/prd.md`. Keeps `docs/roadmap.md` (the order of open GitHub issues; every feature and bug is an issue first, see `docs/WORKFLOW.md`). As the last commit on the feature branch, after the owner's sign-off and before the pull request (Ship mode), marks the feature shipped and updates `README.md` and this file's "Scope so far" and "Not yet". Does not design UI or write code. | Read, Write, Edit, Grep, Glob, WebSearch, WebFetch. Never builds. |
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
  browse rules). Everything testable lives here.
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
  `FakeImmichServer`; PhotoApp links it too so the debug script can start the
  fake server.
- `Sources/PhotoBench` — synthetic library generator and headless profiling.
- `Sources/StringCatalogCompiler` — `.xcstrings` to `.strings`/`.stringsdict`.
- `Sources/AppIconCompiler` — `Support/AppIcon.png` to an `.iconset` (masked to the
  macOS icon shape); `build-app.sh` turns it into `AppIcon.icns` with `iconutil`.
- `Tests/PhotoCoreTests` — Swift Testing suites; `Goldens/` (16-bit PNGs read
  from the source tree) and `Reference/` (CPU implementations).
- `docs/WORKFLOW.md` — the agent workflow and who owns which file;
  `docs/roadmap.md` — Now, Next, Later (links to GitHub issues), Dropped; closed issues are the Shipped record;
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
  a request exists: GET, the one search POST, and, for publishing only, four
  writes (`RemoteRequestAllowlist.writes`: upload an asset, create an album,
  add assets to an album, create a stack). An id a server gave goes into a
  path only if it is 1 to 64 ASCII letters, digits and hyphens
  (`RemoteAsset.isServerID`). No request updates or deletes anything on the
  server; adding another write needs the owner's approval. Creating a stack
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
- **Dependencies**: GRDB, and LibRaw 0.22.3 vendored in `Sources/CLibRaw` (LGPL 2.1;
  `THIRD_PARTY_NOTICES.md`; never edit the vendored tree), which decodes only raws
  the system's RAW decoder gives no image for (`LibRawDecoder`, the fallback in
  `PreviewGenerator.decode`; `SystemRAWDecoder.reads` is the one test of which
  decoder a raw gets).
  Ask before adding anything else. Apple frameworks (Vision, AVFoundation,
  AVKit) are fine.

## Scope so far

Phase 1: importer, grid, loupe, culling (rating, flag, label), sidebar filters,
tests, profiling.

Phase 2: file names and type badges in the grid, RAW+JPEG pairs, keywords
(entry with autocomplete, inspector, sidebar, on-device suggestions), undo,
more metadata columns, albums, smart albums and the Dates tree, XMP sidecars
with review of outside changes, copying imports from cards and folders, videos
(catalogued and played).

Phase 3, first pass: global adjustments in the loupe's Adjust tab (a profile
group, removed later by #219; white balance, exposure with Auto, tone, presence, tone curve with histogram,
sharpening, noise reduction, color grading), an Effects heading (look-up table
collections with a browser window, import and management; vignette; grain),
per-group on/off check boxes, before/after, copy/paste and presets.
Presets, second pass: a Color Mixer (hue, saturation and luminance of eight
hue bands), preset collections, presets that apply only some groups,
preset files with their look-up tables embedded (`PresetFile`: xz-compressed
JSON; the extension is a brand value, declared in Info.plist so the Finder
opens them in the app, which imports them), and
import of Lightroom `.lrtemplate`, `.xmp` and `.dng` presets
(`Sources/PhotoCore/Presets/`: `CameraRawSettings` reads them,
`CameraRawMapping` converts and reports what has no equivalent).
Folders dragged from Finder onto the library window import in place, one
project per folder, queued behind each other (`FolderImportQueue`).

Phase 4, first pass: export (File ▸ Export…, ⇧⌘E) of the selection to a
folder as JPEG or 8/16-bit TIFF in sRGB, Display P3, Adobe RGB or ProPhoto
RGB; templated names; full size, fit, long or short edge or percentage with
output sharpening and PPI; four metadata levels; a PNG watermark placed by
anchor; export presets (`exportPreset` table); background export with
progress.

Crop, rotate and straighten: a `crop` operation (`Edits/Crop.swift`) applied
first: quarter turns, straightening about the center, then a unit rectangle
of the turned frame. Without it a photo keeps its decoder's frame, which for
some raws is the camera's aspect crop; with it raws decode the whole sensor
(`CameraFrame` undoes the Olympus/OM System `AspectFrame` or the Panasonic
RW2 crop tags in an in-memory copy).
`CropGeometry` keeps the rectangle on the straightened image. Editing is a
session in `AdjustmentEditor` shown by `CropOverlayView` over the loupe and
saved on Done. Rotate outside a session commits at once (`Crop.turned`: a
raw without a crop takes its camera frame as the rectangle, since any crop
decodes the whole sensor). Crop is not an `Adjustments.Group`: presets never
carry it. Grid batch commands (paste, presets, Auto Exposure, Reset All,
Rotate) go through `BatchEdit` (videos, offline masters when read) and
`changeAdjustments`, one undo step.

Info tab metadata: title, description, alt text, extended description,
copyright, usage terms and the creator's contact details (IPTC Core and
Extension, `Catalog/Descriptions.swift`), edited for the whole selection as
one undo step each, kept on `image`, synced to sidecars and written on export.
Reading a file again only fills empty descriptive fields; the library's win.

Phase 5: golden-image tests and CPU references for the renderer, `photocli`
over a command registry (render, adjustments, query, develop, rate, flag,
label, export), the library lock, and a spike on runtime-compiled GPU kernels.

Phase 6: local adjustments with masks (linear and radial gradients, brush,
luminance and color ranges; add, subtract, intersect, invert; Amount; local
exposure, tone, white balance, presence and sharpening). Masks live in one
`localAdjustments` operation as objects (`EditParameter.object`, schema 2
for stacks that hold one), in the mask frame (the oriented decode before
crop), read strictly and never written over when unreadable. Presets and
paste leave them out. See `docs/archive/PHASE6_PLAN.md`.

UI redesign (`docs/UI_REDESIGN.md`, steps 1–15): built with the macOS 26
SDK, VoiceOver for the grids and loupe, a menu bar on focused values,
context menus, a customizable toolbar in place of the bottom bars, the loupe
caption, system sidebar and inspector, a dynamic palette with Increase
Contrast variants and dark only in the library window, Export, look-up
tables and presets as sheets, the Import window on a toolbar, an options
inspector and the shared grid, token template fields, and review mode (F).

Loupe film strip (`docs/UI_REDESIGN.md` §11, issue #25, PR #27): the
source's photos in a strip between the loupe and its caption, the focused
photo centered, resized in steps by a drag handle, View ▸ Show / Hide Film
Strip (⌥⌘B), never shown in review (`Loupe/FilmStrip*.swift`,
`FilmStripGeometry`).

UI reconciliation (`docs/features/ui-redesign/`, design.md §6 E1–E28, PR
#34): each source's own empty state, Adjust tab states as content-unavailable
views, Export enabled only when the targets include a photo, export results
in Activity only (no alert), one File ▸ Stop (⌘.) naming the newest job, one
Edit ▸ Deselect All (⇧⌘A) shared with the import window, View ▸ Play / Pause
and a video loupe context menu, Adjust ▸ Import Look-Up Tables…, Reset Crop
and Show / Hide Mask Overlay, one set of field labels (`FieldLabel`), delete
confirmations for presets, and no dead Help item (Help ▸ Search stays).

Sharpening map (`docs/features/sharpen-mask-preview/`, PR #37): the loupe
shows where Sharpening's Masking lets sharpening through, as a live estimate
while values change and at full resolution once input pauses
(`Edits/SharpeningMap.swift`). A view only: never saved, never in previews
or exports.

Machine learning noise reduction for raws (`docs/features/ml-denoise/`, PR
#39): `noiseReduction.machineLearning` in the Noise Reduction group decodes
with the macOS 27 RAW decoder's version 9 (`9.dng` for DNG, `9` for camera
raws; no model shipped, and the app never starts the model's download). Off
by default; stacks that don't ask for it decode with the pinned pre-9
default, so no existing render changed. Where it can't apply (before macOS
27, camera not supported, decode failed) the photo renders classically,
keeps the setting and says why (`MachineLearningNoiseReduction`); those
fallback previews stay in memory only. A missing model can't be told apart
from a failed decode yet (RI-E6).

Library launch guard (`docs/features/library-launch-guard/`, bug fix, PR
#47): a test launch without `--library-root` is refused before anything in
the standard data or cache folders is opened or created. A test launch is
a bundle whose identifier isn't `AppBranding.bundleIdentifier` (no bundle,
as with `swift run`, included) or one with `--debug-script` or
`--benchmark-scroll`. Refused: the reason on standard error, an alert
unless the launch is scripted, then exit 64 (`Launch/LibraryLaunchGuard.swift`
in PhotoCore, asked first by `AppLauncher`, the app's `@main`;
`LibraryModel.open` checks again). `photocli`, `photobench` and the
standalone importer are not guarded. `photocli render <file>` reads no
library unless `--library-root` names one (#222, bug fix, branch
`bug/photocli-render-input-library`, `docs/features/photocli-render-input-library/`):
there only the file being rendered is refused as `--out`; `--version` renders
and named libraries keep #166's check of every master. Before, that check
opened the standard catalog read-only, and SQLite still wrote its `-shm`
file. The owner's ruling of 2026-11-19 narrows his #166 ruling of
2026-11-15 and accepts its cost: a file render without `--library-root` onto
a master of the standard library now overwrites it. Other `photocli` commands
still fall back on the standard library as documented. Follow-ups: #233 (an
environment variable that guards agents' `photocli` runs against the standard
library) and #234 (read commands open the catalog as a writer, so they can
migrate it). A test launch (the same definition: another bundle identifier, no
bundle, `--debug-script` or `--benchmark-scroll`) also never reads the real
app's Keychain item: `RemoteKeyStores.forLaunch` gives it an in-memory key
store, so a scripted copy cannot reach the owner's saved server keys.

Chromatic aberration and color fringes (`docs/features/chromatic-aberration/`,
PR #48): a Lens heading in the Adjust tab with two groups, applied to the
decoded image before the crop (`Edits/LensCorrections.swift`,
`LensRenderer.swift`, `Kernels/LensKernels.swift`). Color Fringes
(`colorFringes`) grays up to two colors near high-contrast edges, each with a
Tolerance, filled by picking from the photo (`FringePicker`) or from a short
list, with a Fringe Map. Color Alignment (`colorAlignment`) measures red/cyan
and blue/yellow edges once and stores the result, or takes hand-set values;
paste and presets measure each receiving photo, and one that can't be measured
is left unchanged. Off by default, so no existing render changed. The Pixel
Magnifier (`Edits/PixelMagnifier.swift`, `PixelMagnifierTool`;
`Loupe/PixelMagnifierView.swift`) shows the sampled image's full-resolution
pixels while picking, the pixel a click takes and its values, at a level kept
as a preference. A view only, built for other tools; only the fringe eyedropper
uses it so far. If the Lens kernels can't compile, the corrections are skipped
with no message (RI-CR1, a known limitation).

Sharp live frames at 100% (`docs/features/viewport-render-1to1/`, PR #49,
and the bug fix `docs/features/viewport-render-qa-findings/`): at 100% and
above, live frames are the visible area rendered from the full-resolution
decode at the photo's own scale, matching the render after letting go,
for every live change (sliders, curve, wheels, mask handles, brush, hover
previews, Show Original, mask overlay). RAW decode settings are soft while
moving and sharp on a pause; a drag may start soft, or go soft briefly while
a mid-drag decode change (Exposure or Highlights crossing 0) decodes. Never
blank; the histogram stays whole-photo. The full-resolution copy is held
only at covered zooms, with no memory cap. Below 100% nothing changed; no
rendering changed.

Edit history (`docs/features/edit-history/`, branch `feature/edit-history`):
a History panel at the foot of the inspector in the loupe (both tabs;
View ▸ Show / Hide History, ⌥⌘3; not in the grid or review mode) lists the
open photo's saved edits, newest first, with a label (the undo action name,
stored as text) and a time, the current state marked. Choosing an earlier
entry writes its snapshot back as a new entry and one undo step; nothing is
erased, and reverting to a state the photo already has does nothing. Stored
per version in `editHistory` (migration v14; the stack as LZFSE-compressed
JSON, at most 100 entries and 4 MiB per version, the newest always kept; no
clear command), written in the same transaction as the stack by
`setEditStack` and the batch writers (`historyLabel` is required), so undo,
redo, revert, batch actions and `photocli` edits all record entries. Edits
only; each file of a RAW+JPEG pair has its own history; a copied version
starts empty; history is gone with its version; unreadable stacks, videos
and offline masters have none (`Catalog/EditHistory.swift`,
`EditHistoryPanel.swift`; `Views/HistoryPanel.swift`). No rendering changed.
Manual checks P1–P6 are open (`docs/features/edit-history/qa.md`).

RAW edge smear (`docs/features/raw-edge-smear/`, bug fix, issue #55, branch
`bug/raw-edge-smear`): a fault in Core Image's RAW decoder made some raws
(4 of 54 in one Panasonic folder, by decoding order) come out with their
left and right edges smeared, because a context reused what it prepared for
an earlier raw whose lens correction table differed. Every RAW decode now
takes its image from `RAWDecodeGraph.output(of:)`, a pass-through clamp with
bounds of its own per decode (`Preview/RAWDecodeGraph.swift`), so the shared
contexts never reuse one decode's graph for another. Previews, live frames,
the 100% region, resized exports and Color Alignment's automatic measurement
are right whatever was rendered before. `PreviewCacheKey.currentPipelineVersion`
is 8: only so previews cached smeared are made again. No golden moved; healthy
photos are not byte for byte as before (about a quarter of cached previews
differ by 1 to 4 levels in a few thousandths of a percent of their values,
float rounding). Rests on undocumented Core Image behavior observed on macOS
27.2: run `RAWEdgeSmearTests` on real files on every new macOS. Shipped,
checks pending: P2 (macOS 26 and 15, whether the fault and the fix hold
there) in `docs/features/raw-edge-smear/qa.md`. Color Alignment values
measured automatically before the fix may be slightly wrong until measured
again.

Activity popover (`docs/features/activity-popover/`, bug fix, issue #56,
branch `bug/activity-popover-anchor`): clicking the toolbar's Activity item
with nothing running and unread messages made the item vanish and the
messages count as read, so its popover never opened. Now the item stays while
its popover is open and the messages are read when it closes, not when it
opens; while a job runs nothing changed. The rule is `ActivityLog.showsItem`
and `setPopoverShown` in PhotoCore (`Browser/ActivityLog.swift`; the app's
`ActivityToolbarItem` binds to `isPopoverShown`). The debug script gained
`activity open|close|snapshot|click`. No rendering changed. Shipped, checks
pending: P7 and P8 (overflow menu and window close; VoiceOver), P9 (second
click with a real mouse while a job runs) and P10 (macOS 15 and 26) in
`docs/features/activity-popover/qa.md`.

Library operations (`docs/features/library-ops/`, issue #61): rename a
project in place (sidebar, File ▸ Rename, row menu; one undo step; catalog
only, `Catalog/InPlaceRename.swift`); File ▸ Remove from Library… (⌘⌫)
removes the selected photos, either file of a RAW+JPEG pair taking both, an
original taking its copies and a copy removed alone leaving its original and
the master, and Remove Project from Library… removes a project, its photos and its own albums
and smart albums (`Catalog/LibraryRemoval.swift`: one transaction, all or
nothing, the sidecar queue paused around it). Both ask first, with no default
button (Return does nothing), say how many files go and that edits are lost,
and cannot be undone; files and sidecars are never touched, offline photos
can be removed, and a re-import gives new photos. Both are off while a folder
add or card import runs. File ▸ Show in Finder (⇧⌘R) reveals photos' masters
(one window per folder) or a project's source folder (`Browser/FinderReveal.swift`).
Cached previews of removed photos stay (#142). Shipped, checks pending: macOS
15 and 26 (confirmation keys, look) not checked by a person, in #82 and
`docs/features/library-ops/qa.md`.

Rename albums in place (`docs/features/rename-albums-in-place/`, issue #141):
albums rename in the sidebar row the way projects do (File ▸ Rename, the row's
context menu, Return; Return saves, Esc cancels, leaving the field saves; one
undo step, "Rename Album"). Projects and albums share one rename state and one
name rule (`Catalog/InPlaceRename.swift`: trims only, empty refused, no
length limit). A row that leaves the list during a rename (section hidden or
folded, sidebar hidden, review on) saves the typed name as one step. A renamed
row that moves stays selected and in view. The album Rename sheet is removed;
keywords keep their sheet (with the merge note) and smart albums keep Edit
Smart Album…. Catalog only: no migration, no pipeline bump. Known difference:
New Album still collapses inner spaces and cuts names at 200 characters, a
rename in place does not. Shipped, checks pending: P1–P6 (look, endings,
moving row, menu bar, row folded away during a rename including hiding the
sidebar, scrolling the field out of view) in #82 and
`docs/features/rename-albums-in-place/qa.md`.

Virtual copies (`docs/features/virtual-copies/`, issue #62): Duplicate makes a
copy of each selected photo (videos skipped and counted in Activity): another
version of the same master (not its default) with the original's edit stack as
a snapshot, one undo step, no migration, no pipeline bump. A copy has its own
edits, history, rating, flag, label, keywords and albums (seeded from the
original, then independent), is its own marked item in the grid, loupe, film
strip and review, is placed after its original when made, then sorts by its
own values, and counts everywhere photos are counted. A copy is stackless,
never joins a RAW+JPEG pair (copies are per file) and never touches a sidecar
or the sidecar review; export names it apart from its original; the smart
album rule "is a copy" finds them. Removing an original takes its copies (the
confirmation says how many); removing a copy leaves the original and the
master. Descriptive Info fields live on the image, so they are shared with the
original (editing one on a copy queues the original's sidecar), and keyword
suggestions are per master. Naming a copy, making it the default version and
`photocli duplicate` are not built. Shipped, checks pending: P1 to P5 in #82
and `docs/features/virtual-copies/qa.md`. Known and left: removing from the
library right after undoing Duplicate asks about copies already gone and
clears undo.

Side by side comparison (`docs/features/side-by-side-comparison/`, issue #63):
a state of the loupe, also in review mode (Esc leaves review first), not a
mode of its own. S (View ▸ Compare Side by Side / Stop Comparing) shows two
different photos, each with its saved edits, from two selected photos, from one
(with the photo last compared with, else the next comparable) or from the
loupe's photo; S again leaves and selects the pair on screen, and S once more
brings the same pair back. Exactly one photo is active (ring), A switches;
culling, keywords, albums, export and Show in Finder act on the active photo
with undo. Zoom and pan are linked by default (View ▸ Link Zoom and Position,
a preference); arrow keys or a film strip click replace the active side's
photo. Refused with an alert: a video, an offline photo, the two files of one
RAW+JPEG pair shown separately. No editing while comparing (the Adjust tab says
so; Remove, Paste, Apply Preset and Duplicate are off, Duplicate also gone from
the pane menu). A photo and its copy (#62) compare as two photos, with no
shortcut to compare with a copy; a copy shows its own name and the Copy badge in
the caption and VoiceOver. Undo or redo of a Duplicate never moves the focus
off the panes: an undo that removes a compared copy ends the comparison on the
remaining photo (on the active copy's original if both go); redo never changes
a comparison. Two photos only. Code in
`Browser/Comparison.swift`, `Loupe/ComparisonView.swift` and
`Model/ComparisonActions.swift`, rules in PhotoCore. Debug script: `compare`,
`compareclick`, `compare panbench`; `photobench compare` times and measures two
full-resolution renders. No migration, no pipeline bump, no rendering changed.
Known limitation #153 (linked, after ⌘= twice and a drag, the fitted photo's
zoom state can flip and Z goes to fit instead of 100%). Shipped, checks
pending: the AC7 hitch count (zero dropped frames panning two 24 MP raws, never
measured: display asleep), animations, a real mouse and trackpad, menus and
refusal-alert keys, looks, P7 (a copy beside its photo in a narrow window) and
P8 (Duplicate while comparing: keys, menus, undo and redo), in #82 and
`docs/features/side-by-side-comparison/qa.md`. The owner acknowledged the
merged result with #155 and #62 on 2026-11-12.

Export never overwrites a master (`docs/features/export-overwrites-masters/`,
bug fix, issue #160, branch `bug/export-overwrites-masters`): Replace in the
sheet and `photocli export --policy overwrite` could write an export over a
catalogued original (the project's own folder, a RAW's name matching its
pair's JPEG, a link to the folder, `IMG_1.JPG` against `IMG_1.jpg`). Now a name
that is a master's is never given to an export, and an existing file with a
master's size and SHA-256 is never replaced: the photo gets the next free
numbered name (`IMG_1-2.jpg`), written without replacing anything. Masters are
known by place (the whole catalog, each volume at its recorded mount and
wherever it is mounted now; folders resolved through links, names compared
as the file system does, a missing master's place kept) and by content (for
volumes the catalog can't recognize; an exact copy of an original is left
alone too). Ordinary existing files are still replaced; Keep Both and Skip
are as before. If the catalog can't be read, nothing is written. The
alert says how many of the files in the way are originals (four wordings);
title and buttons are unchanged. `photocli export` prints
`protectedMasters`. Rule in PhotoCore (`Catalog/MasterFiles.swift`,
`Export/ExportNaming.swift`, `ExportJob`), shared by the app and `photocli`.
Hashing reads one reused 1 MiB buffer. No migration, no pipeline bump, no
rendering changed. Known limits: a master another app changed since the
catalog last hashed it, on a volume the catalog can't recognize, is an
ordinary file and is replaced; a 0-byte master protects every empty file;
network volumes untimed; a file that becomes a master's between the check and
the write is replaced (accepted); Activity doesn't say when Replace numbered
photos. Open follow-ups: double Return can start two exports, and the count
before the alert can't be stopped; `photocli render --out` overwriting a
master was fixed later (#166, then narrowed by #222: see the Library launch
guard entry); the importer's hashing loops may hold whole files in memory;
`photocli` reads masters at the recorded mount path (where it checks them
at all).

Raws macOS can't decode (`docs/features/raf-not-rendering/`, bug fix, issue
#161, branch `bug/raf-not-rendering`): on macOS 27.2 the system's RAW decoder
gave no image for some Fujifilm files (the X-E3's lossless compressed RAFs: a
black loupe, grey tiles, `undecodable` from `photocli`). Now, when and only
when the system decoder gives no image for a raw, `PreviewGenerator.decode`
falls back to the vendored LibRaw (`Preview/LibRawDecoder.swift`; order of
decoders in `PreviewGenerator.rawImage`). Raws the system decodes are
untouched, byte for byte, and nothing got slower. The one test of which kind a
file is, `SystemRAWDecoder.reads`, decides everywhere (Adjust tab, Auto White
Balance, live session, 100% renderer, fringe picker, Color Alignment). A LibRaw
photo is a rendered image like a JPEG: it renders, edits, exports and saves
history, but flatter than the system's, with White Balance As Shot, Auto and
Custom only and Temperature and Tint relative (a Kelvin value pasted onto it
is kept and does nothing, and the reverse) and no Color noise reduction; Use machine learning is dimmed ("Not available for this
camera."), and a pasted setting says it isn't applied and Luminance applies
instead. Fujifilm RAFs LibRaw decodes get the camera's own frame (6000x4000
for the X-E3) and the lens corrections the camera stored in the file
(distortion, lateral color, corner shading: `Preview/FujifilmRAF.swift`,
`EmbeddedLensCorrection.swift`, kernel `embeddedLens` in
`Kernels/LensKernels.swift`; math after darktable, GPL 3 or later), applied on
LibRaw's image before the crop, automatically, with no control. Other files
keep LibRaw's inset crop and get no corrections. Half-size decodes serve
thumbnails and previews (about 0.6 s); a full decode, for 100%, large exports
and tight crops, takes about 9 s for an X-E3 file (single-threaded). No
migration, no pipeline bump, no golden moved. Limits that are the owner's: a
raw over 150,000,000 sensor pixels is refused (`LibRawDecoder.maximumSensorPixels`);
the corrections are about 3 full-size pixels off the camera's own JPEG in the
outer quarter of the radius with the 35mm; files in a 1.25x crop mode are shown
uncorrected, in their frame (no sample to check); LibRaw's white level depends
on the frame's content (up to 0.4 EV between two frames of a scene); previews
cached by earlier builds of this branch stay until the preview cache is
deleted; the bundles carry no LGPL notices yet; no deflate or lossy DNGs (no
zlib or JPEG support in LibRaw here); no decoder badge or `photocli` field says
which decoder rendered. Shipped; the owner checked P1 to P7 (the window frame
and corners, the note's look, White Balance and Noise Reduction by hand, a
paste from an X-T3, switching photos, Custom from the Mode pop-up) by eye on
2026-11-15, everything fine (#82, `docs/features/raf-not-rendering/qa.md`).

About window (`docs/features/about-gus-dedication/`, issue #179, branch
`feature/about-gus`): the app menu's About and Help ▸ About open one window of
our own in both apps, replacing the system panel (`Sources/PhotoUI/About/`;
`AboutCommands` on `.appInfo` and `.help`, `AboutScenes`). It shows the version
and build from the bundle (left out with no bundle), a dedication naming the
project (Gus, also in the importer, whose menus, title and header keep its own
name), five entries (LibRaw, darktable, LightCraft, GRDB, ExifTool) each with a
sentence worded by what the project is to Gus (included, studied,
reimplemented, optional and not included), its license and a link (reported,
never opened, under the debug script; no network code), and Gus's copyright and
GPL 3-or-later statement. The one record is `Acknowledgements.all` in PhotoCore
(`About/`); `AcknowledgementConsistencyTests` fails when it disagrees with
`THIRD_PARTY_NOTICES.md`, the README's Credits or the package and vendored
source. View License buttons open a window with the project's section of
`THIRD_PARTY_NOTICES.md` or the whole `LICENSE`, read from the bundle's
`Contents/Resources` (`BundledLicenses`), byte for byte, never typed into Swift
or the String Catalog; with the files absent there are no buttons. Today's
bundles don't carry the files: #172 puts them there (this feature's packaging
test). The quit question now goes on the key or main window, never an About or
license window, and on the front-most sheet of a window that shows one
(`QuitConfirmation.host`, `frontSheet`). The notices gained GRDB (with its
second MIT notice and a note on three Swift.org-derived files whose Apache 2.0
text is not reproduced: the owner's open question) and ExifTool, and the
Credits an ExifTool line. No migration, no pipeline bump, no rendering changed.
Known: LibRaw's View License shows its notice, not the LGPL text (RI-E1); the
`Info.plist`s have no `NSHumanReadableCopyright`. Shipped; the owner checked P1
to P9 (look in light and with Increase Contrast, Keyboard Navigation, no
network, a real link click, resizing, menus by eye, Esc, ⌘W and ⌘F with a real
keyboard, a real ⌘Q during an export from About and with a sheet up, ⌘F on a
non-Latin layout) by eye on 2026-11-15, everything fine (#82,
`docs/features/about-gus-dedication/qa.md`). AC7's and AC13's packaging halves
still wait on #172.

White balance and baseline look across decoders
(`docs/features/white-balance-across-decoders/`, issue #170, covers #171,
branch `feature/libraw-color-pipeline`): a raw the system decoder gives no
image for now has the White Balance of any raw (the nine modes, Kelvin and
Tint, Auto), and an unedited one comes out close to a raw the system decodes.
This replaces #161's relative White Balance and flatter look above. LibRaw
decodes to camera RGB (balanced for the camera's neutral, not clipped at it,
no matrix, the file's white level), and a color step after the decode
(`Sources/PhotoCore/CameraColor/`: `ColorTemperature`, `CameraColor`,
`CameraProfile`, `CameraColorTransform`, `CameraColorStep`; Core Image
filters, no custom kernel) turns that into the working space for the stack's
Kelvin and Tint by the DNG specification's method (one or two matrices, forward
matrices, Bradford to D50), with a built-in profile and a baseline look
measured against the system decoder. A Kelvin or Tint alone takes the other
from as shot; Custom keeps the numbers shown (sliders' ranges 2000 to 50000 K,
±150); Kelvin pastes and presets work both ways between decoders and relative
values never render on a raw (`RenderContext.balancedByDecoder`); a raw with
no usable color data renders as shot and the tab says White Balance is
unavailable. A white balance change re-runs the step over the kept decode, at
fit and at 100%, never a new decode. Fujifilm's held-back exposure (dynamic
range 200% and 400%) is added. The stack may name a `cameraProfile`
(`Adjustments.cameraProfile`): kept and written back unchanged, not used yet.
`PreviewCacheKey.currentPipelineVersion` is 9, with version 8's previews
written before 2026-11-13 carried over at launch (`PreviewDiskCache.carryOver`),
so the library's previews survive and no LibRaw photo shows its old look. No
migration, no golden moved; photos the system decodes and JPEGs render byte for
byte as before. AC5 is measured and accepted by the owner 2026-11-14, not met
for the X-T3: as-shot Kelvin is 14% to 30% under the system decoder's (X-E3
1.5% under), partly LibRaw's matrix against the camera itself, and the user
guide says so. Rulings of 2026-11-14: the three functions that followed
Adobe's DNG SDK were written again from published sources and measurement of
the system decoder (C1, option b), AC5 accepted as measured, and Custom
storing the numbers shown, clamped to the sliders' ranges (DQ-1, design
§17.1). The 150 million pixel cap is as recorded in the #161 entry. Known: one baseline
exposure (the X-E3's) for every maker, so a Sony, Olympus or Canon raw opens
0.25 to 0.45 EV darker than the system decoder shows it; hue/saturation and
look tables are carried by the profile value and not applied. Shipped; the
owner checked P1 to P10 (the X-E3 beside the X-T3, the note, White Balance by
hand, Auto's wait, paste with real menus or keys, switching photos and Custom
with no extra undo step, the unavailable and not-applied captions, a live drag
with the mouse, light beyond the sliders' ends, the new look across a cached
library) by eye on 2026-11-15, everything fine (#82,
`docs/features/white-balance-across-decoders/qa.md`).

GPU demosaic for raws LibRaw decodes (`docs/features/gpu-demosaic/`, issue #196,
branch `feature/gpu-demosaic`; follows #195, LibRaw built with -O3, PR #197):
for a raw the system decoder gives no image for, LibRaw now only unpacks
(`Demosaic/SensorMosaic.swift`: the visible area in page-aligned memory Metal
uses in place, the pattern, per-site blacks, white span and multipliers) and
our own Metal kernels demosaic (`Demosaic/DemosaicKernels.swift`,
`GPUDemosaic.swift`, `DemosaicTables.swift`; compiled at run time in safe math
with `fp contract(off)`): Bayer by Hamilton-Adams green and color differences,
X-Trans by four directional green estimates (taps derived from the pattern, so
the same derivation gives Hamilton and Adams' on a Bayer one), blended by
inverse squared variation. The Fujifilm frame and lens corrections, the
orientation and the color step follow as before, and a white balance change
still re-runs only the color step. A fixed baseline color noise step follows
the demosaic (edge-avoiding a trous smoothing of R-G and B-G against a noise
model the file gives, in place in bands of 256 rows; `NoiseModel.swift`): no
control, no stored setting, and the Noise Reduction group is as before. Any
other pattern, any GPU failure (no device, compile, allocation, execution) and
the debug switch give LibRaw's own decode, unchanged, with a log notice naming
the reason. Written from published papers and measurement only (the list is in
`status.md`); nothing derived from another project's code. An X-E3 file at full
size is ready in 0.62 s (LibRaw's demosaic: 7.7 s; X-T3 0.65 s against 8.4 s),
a 24 MP decode peaks at about 300 MB above its start (LibRaw's own: about 550
MB), GPU time 78 to 85 ms; Bayer files 0.10 to 0.31 s against 0.40 to 0.63 s;
half-size decodes are no slower. Raws the system decodes are untouched.
`PreviewCacheKey.currentPipelineVersion` is 12, a plain bump: every cached
preview is made again once. `photocli render` prints `decoder` (`systemRAW`,
`libRaw`, `imageIO`) and, for LibRaw's, `demosaic` (`method`, `pattern` or
`reason`). Hidden switch for comparing, never a setting: launch option
`--demosaic libraw`, `RAW_DEMOSAIC=libraw` for every tool and the tests,
`photocli render … --demosaic libraw`. Checks with the owner's files (never
committed): `XTRANS_SAMPLES=a.RAF:b.RAF swift test --filter
DemosaicXTransSampleTests`, `BAYER_SAMPLES=a.RW2:b.CR2 swift test --filter
DemosaicTruthTests`, `swift run -c release photobench demosaic --mode timing
--files a.RAF` (modes `truth`, `real`, `timing`, `live`, `memory`, `pattern`).
No migration, no stack change, no golden moved. Accepted by the owner as
measured, 2026-11-16: the X-Trans kernel alone is 0.26 to 1.09 dB under
LibRaw's three passes against binned truths (AC3; the sharper kernel is #199);
AC4's per-pixel agreement with LibRaw's output is held only at ISO 800 or
lower, with three files just outside (high ISO is judged by false color,
detail and the system-decoder cross-check); AC6's detail is 0.92x to 0.94x on 5
of 28 real files (false color is 0.17x to 0.82x of LibRaw's on all 28); AC2's
edge chroma error on the E-M5 III is 1.04x LibRaw's. Known: the sample suites
record those files rather than expect them; LibRaw's own X-Trans demosaic
fails with an I/O error on frames of 450 rows or fewer (fallback path only, no
camera's frame is that small); the macOS 15 job of CI has not built the new
tests (Swift 6.2 has no `Test.cancel`; they avoid it). Shipped, checks
pending: macOS 15 and 26 (CI is the first run there). The owner checked P1 to
P4 (X-E3, X-T3 and X100S files at ISO 200 to 12800 beside `--demosaic libraw`,
high-ISO look, stopping an export, first launch with an empty cache) by eye on
2026-11-17: "no noticeable difference in rendering at 100% against the old
look; previews for X-E3 files generate a lot faster, no lag"
(`docs/features/gpu-demosaic/qa.md`).

Luminar preset packs (`docs/features/luminar-preset-import/`, issue #203,
branch `feature/luminar-preset-import`): the preset manager's Import (Adjust ▸
Import Presets… and the Presets heading's Import…) takes `.lnpc` packs, several
at once, beside the other formats. Each pack becomes one preset collection and
one look-up table collection of the pack's name (never a folder's), presets in
the pack's order, named in the system language when the pack has it, English
otherwise. Importing a pack again replaces its presets by name in the same
collection (the existing rule of `saveAdjustmentPresets`, ids kept) and lists
no table twice (by SHA-256); a renamed collection is not recognized. A converted
preset sets only the groups it has, and one with nothing carried over imports
with none. The conversion is approximate and the owner's (Skylum documents
neither the format nor its scales): `Presets/Luminar/` (`LuminarPack`,
`LuminarTemplate`, `LuminarCurves`, `LuminarMapping`, `LuminarTool`) reads a
pack from memory with our own zip reader (`Support/ZipArchive.swift`, Apple's
Compression framework for deflate, no new package; nothing is extracted or
written), and `PresetImport` scans, converts and saves. Assumed scales are
named constants in `LuminarMapping` (Exposure ±100 = ±2 EV, Color Balance 0.2,
Warmth 0.1, Structure to Clarity 0.75, Details to Clarity 1.0, Supercontrast
gain 0.5, and the rest), pinned by `assumedScalesAreTheRecordedOnes`, with no
setting. Tools with no equivalent (Accent AI, Sky Enhancer, masks and the
rest of the left-out list) set nothing and are listed. After a pack import the
manager opens on its Import Report page (a button reopens the last one): per
pack and per preset what was mapped, approximated or left out, what is not
recognized (shown by the pack's identifier, verbatim) and which files were not
imported and why; one file that can't be read never stops the others. A table
tool that also sets contrast or saturation is listed under both Mapped and
Approximated (design §13). The report waits while any other sheet, dialog or
alert of the library window is up (`LibraryModal`, `LibraryModalTests`). The
one Luminar name list is the identifier-to-display-name table (36 tools,
`LuminarTool.swift`, each with a keyed `presetPackTool.<case>` catalog entry,
checked against the table by `PresetPackTableTests`); there is no file type,
UTI or `Info.plist` entry for `.lnpc`, so the Finder never opens it in the app,
and no Luminar asset ships. `PresetFile.installTables` now checks cubes
concurrently (an import of 40 presets and 36 tables takes about 0.7 s; `.guspreset`
imports behave as before, only faster). Limits: a pack's file at most 256 MiB, 512
MiB decompressed, 64 MiB per member (4 MiB for text), 1,000 presets, no ZIP64 or
encryption, regular files only (links followed). Known: two presets with the same
name in one pack collapse to one, the first kept, compared without regard to case,
and the report still counts both (RI-E3, kept by the owner, no suffix);
Develop's Brightness shows as "Not recognized"; a table two packs share is
listed in the first's collection; C11 (⌘⌫ pressed while a pack import ends, in
the one catalog read before the removal confirmation, can open the manager
before the confirmation) and C12 (`LibraryModalTests` reads `MainView` and
`SidebarView` only and doesn't count `.fileImporter`, `.fileExporter` or
`.fileMover`) are accepted. The code review lists what `/security-review`
should read (the zip reader's bounds, CRC and budgets; the file-size and
symbolic link checks; memory held across an import; the table checks run in
parallel): the branch adds parsers of outside files, and the other formats'
existing reads have no size cap (older than this work). No migration, no
`PreviewCacheKey.currentPipelineVersion` bump, no golden moved, no rendering
changed. Shipped; the owner checked P1 to P5 (the open panel and the three
ways in, the page's look and keys, the Finder not opening packs, the report
beside other sheets and the Importing… state, the eye comparison of his four
packs' presets with the prototype's output) by eye on 2026-11-18, everything
fine (#82, `docs/features/luminar-preset-import/qa.md`). The opt-in
`PresetPackSampleTests` (`LUMINAR_PACKS`, `LUMINAR_PROTOTYPE_OUTPUT`; the
packs are never committed) finds all 40 presets of the four packs equal to the
prototype's within rounding.

Spot healing and cloning (`docs/features/healing/`, issue #86, branch
`feature/healing`): a Spots heading in the Adjust tab (Edit Spots, `H`; Adjust
▸ Spots, palette toolbar item) places circular Heal or Clone spots by clicking
the photo, each with a size, feather and opacity. Heal copies the source's
texture and blends it into the surroundings (the source plus a harmonic
membrane of the boundary differences); Clone copies as it is. The source is
chosen automatically on placement (a clean nearby patch clear of the spot,
every other spot and the edges, scored by context match; deterministic) and
can be dragged elsewhere; Adjust ▸ Spots ▸ Choose Source Automatically (one
undo step) asks the same question again, for keyboard and VoiceOver users.
Select, move, resize, change mode and delete, with the keyboard too (⌥-arrows
move, ⌥⌘-arrows move the source; bare `V` shows or hides the overlay, in
Adjust ▸ Spots); one undo step and History entry each. The heading's check
box turns every spot off and on without losing them (Turn Off / On Spots;
`spots` is an `Adjustments.Group`, off renders byte for byte as no spots).
One `spots` operation, schema 2 like masks, strict read, never written over
when unreadable, at most 100 spots (`SpotLimits.spots`; the 101st is refused
with a message). Positions are in the mask frame (oriented decode before the
crop), so spots stay on the same picture content under crop, turns and
Straighten; a raw with spots decodes its whole sensor. Rendered first among
the adjustments, after the Lens heading's steps and before white balance,
tone, masks and the crop, in `AdjustmentRenderer.spotStep` (one renderer for
loupe, live frames at 100%, previews, export and `photocli render`; every
decoder alike). Paste, presets and sync leave spots and their on/off out
(`Group.presetGroups`); spots are per file (a RAW+JPEG pair's other file is
unchanged; a virtual copy starts with the original's and is independent), are
never written to sidecars or originals, and can't be edited while comparing.
Kernels are written from published sources only (Pérez et al. 2003, Farbman et
al. 2009, Criminisi et al. 2004 for the source match; the list is in
`status.md`), compiled at run time. Code in PhotoCore `Edits/Spots/`
(`Spots.swift`, `SpotGeometry.swift`, `SpotRenderer.swift`,
`SpotSourceFinder.swift`) and PhotoApp (`Model/SpotEditing.swift`,
`SpotActions.swift`, `DebugSpotCommands.swift`; `Loupe/SpotOverlayView.swift`;
`Views/SpotsSection.swift`). A CPU reference agrees within a derived tolerance;
three new goldens (`spots-heal-dustySky`, `spots-clone-dustySky`,
`spots-healCropTurn-dustySky`); `photobench scenes` writes the dusty sky. No
migration, no pipeline bump, no existing golden moved; photos without spots
render byte for byte as before. Debug script: `spots`, `spot …`. Rulings: DQ-1
(Show / Hide Spot Overlay stays in Adjust ▸ Spots as bare `V`), DQ-2 (one 10 pt
grab distance for every event, touch included). Known: many spots are slow (100
spots cost about 102 ms of render at 2560 × 1707, a drag at 100% 44 to 56 ms
a frame with 93; accepted, one-pass render is #211); a nudge chosen from the
menu with a key still held shares one ⌘Z with the next change (C1 residual);
a spot's center held inside the crop can sit a hair off at an extreme aspect
ratio (C7, nit); a VoiceOver press on empty canvas adds no spot (adding needs a
pointer, R-3; Add Spot at Center of View is #210); if the spot kernels can't
compile, spots are skipped with no message (as RI-CR1); no `photocli spot`
commands; spot names wait for #92 (presets and paste of spots). Not built:
Remove brush (#208), Visualize Spots (#209). Shipped; the owner signed off
2026-11-18, P1 to P7 done, 15 of 15 criteria pass (`docs/features/healing/qa.md`).
VoiceOver, macOS 15 and macOS 26 are covered by CI only.

Profile group removed (`docs/features/remove-profile-group/`, issue #219,
branch `feature/remove-profile-group`): the Adjust tab has no Profile group (no
Look pop-up, no Decoder pop-up, no note for raws LibRaw decodes), and the
Light heading starts at White Balance. No render uses a stored `look`: the
decoder's boost amount is never set, so every photo renders with its decoder's
default (`RawDecode.storedLook`, read as stored text; `AdjustmentRenderer`
sets no boost). A photo saved with Look Neutral or Flat renders with more
contrast than before; its value is kept and written back unchanged by every
write (edit, undo, history revert, paste, batch, `photocli develop`), and only
Reset All Adjustments (`Adjustments.resettingAll()`, the loupe's menu and ⋯
command and the grid batch) clears it, by removing the whole `rawDecode`
operation with its decoder version. A stored `decoderVersion` that is not the
machine learning one is still honoured; machine learning noise reduction is
chosen only with Use machine learning and works as before. Profile is no
preset group: an old preset or `.guspreset` with `rawDecode` values imports
without error, keeps them in its stored data and applies nothing from `look`
(a legacy machine learning decoder in a preset still turns machine learning
on; the owner accepted that an old preset whose Profile was unticked in
Include now does so too, C1). Lightroom import maps no profile to a Look; a
name outside the Standard family (Standard, Adobe Color, Adobe Standard,
default, embedded) is reported as "Profiles and creative looks", the family
is not. `photocli adjustments` lists `rawDecode` with `decoderVersion` only,
and `--set rawDecode.look=…` fails as an unknown parameter (the owner kept
`decoderVersion` settable, RI-E1). `RawDefaults.offeredDecoderVersions` and the
editor's `chooseDecoder` are gone. The render hash still covers a stored Look
(unchanged, so the corpus hashes hold), but its render changed, so
`PreviewCacheKey.currentPipelineVersion` is 13, a plain bump: every preview is
made again once. The `raw-lookNeutral` and `raw-lookFlat` goldens were deleted
in a commit of their own; no other golden moved. No catalog migration, no
stored stack rewritten. Shipped, checks pending: P2 and P5 (a photo with a
stored Flat Look, seeded with the command in `qa.md`: its History and Reset
All Adjustments by hand) in #82 and `docs/features/remove-profile-group/qa.md`.
The owner signed off by eye on 2026-11-19 (P1, P3, P4, P6 and P7 checked, fine).
Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Black & White module (`docs/features/bw-module/`, issue #218, branch
`feature/bw-module`): a Black & White heading in the Adjust tab between Color
Mixer and Color Grading, with a check box that is always shown (checking it on a
fresh photo stores an explicit `on`, so an all-zero group that is on is itself an
edit and turns the photo gray), a segmented quick-set (Yellow, Orange, Red, Green,
Blue: that filter at 100, the other four at 0, one undo step) and five 0 to 100
sliders. The conversion is a normalised channel mix: Rec. 709 luminance weights
times the filters' transmittance (`t^(amount/100)`, filters multiply), divided by
their sum so a neutral gray keeps its level; a `CIColorMatrix` in the working
space with no clipping (`Edits/BlackAndWhite.swift`,
`AdjustmentRenderer.blackAndWhite`). The filter strengths are the engineer's
estimates from published filter pass bands, accepted by the owner at sign-off
(`status.md`), and if too strong the table changes, not the quick-set value. It
renders right after the Color Mixer and before Vibrance, Saturation and Color
Grading (owner ruling RI-1: the Color Mixer runs after the tone table, so it can't
also come before the Tone Curve; a per-channel Tone Curve therefore acts like an
extra filter, and Saturation and Vibrance leave the grays unchanged). Masks, the
look-up table, vignette, noise reduction, sharpening and grain render after it, so
a mask's White Balance tints the gray (DQ-1) and grain stays neutral. Color
Fringes swatches keep their true colors (`LensRenderer.swatch` leaves the group
out). A normal group: per-group on/off, paste, presets, batches, virtual copies,
RAW+JPEG files separately, reset to a stack with no operation (history labels
"Turn On / Off Black & White", "Black & White Filter", "Reset Black & White");
every decoder alike; videos skipped. Adjust ▸ Black & White ▸ submenu (loupe
only; dimmed in the grid, while comparing and while cropping). A gray file shows
a caption saying the filters change nothing (`Edits/SourceColorModel.swift`).
`photocli develop` takes `blackAndWhite.*` (an explicit `on` wins; a filter set
means on). No migration, no `PreviewCacheKey.currentPipelineVersion` bump, no
existing golden moved, three new goldens (`blackAndWhite-noFilter-patchChart`,
`-red-hazyLandscape`, `-yellowGreen-hueRamp`). A fix found at sign-off:
`AppKitSegmented.fillsWidth` (off by default, on for the quick-set) keeps five
segments from widening the Adjust column past the inspector, and the debug script
gained `print inspectorwidth` (visible width, how far the controls reach, `fits`
or `overflow`). Shipped; the owner signed off by eye on 2026-11-19, no checks left
open. Covered by CI only: VoiceOver, macOS 15 and macOS 26. Known: the Tone Curve,
Color Grading and Spots mode controls are 276 pt wide and would overflow the
narrowest inspector (256 pt of content), as before this branch (follow-up).

Lens corrections (`docs/features/lens-corrections/`, issue #87, branch
`feature/lens-corrections`): Distortion and Lens Vignetting, two groups under
the Adjust tab's Lens heading (`lensDistortion` and `lensVignetting`
operations, explicit on value, off by default; `Edits/LensCorrections.swift`,
`LensRenderer`, `Kernels/LensKernels.swift`). Each has a Source, Auto or
Manual, and a signed Amount that works on any photo. Auto reads the camera's
own table from the file: Fujifilm RAF tables (vignetting; distortion where
the table has it) and DNG `WarpRectilinear` and `FixVignetteRadial`. Auto is
inert where the system decoder already corrects the raw, or Fujifilm's
built-in table does (raws LibRaw decodes): nothing is applied, the caption
says so, and Manual works on top of the camera's correction. A non-raw file
(and a RAW+JPEG pair's JPEG) has no Auto and starts in Manual; a raw with no
readable table says "No distortion table was found." The manual Amount is kept
while Source is Auto and not applied. Constrain to image (on by default)
scales the corrected photo to fill its frame. Order: distortion first in the
Lens heading, before Color Fringes and Color Alignment, all before the crop;
lens vignetting before exposure and tone, not after Effects' Vignette. The
fringe picker and Color Alignment's measurement see the corrected image (the
Pixel Magnifier plate reads "After lens correction"). R15: clicking a Source
segment while its group is off turns the group on, one step. The mask and
spot frame is the corrected frame, so a change that really moves it on a
photo with spots or masks asks first, in a narrow alert (Change default,
Cancel): once per visit to the photo, at commit for a slider drag, once with
counts for a paste or preset on several photos, never for Undo, Redo, History
or Reset All (`Adjustments.choosingLensSource` and the frame rule in
PhotoCore). A newer paste or preset ends a pending file read. Paste and
presets carry both groups, each receiving photo reading its own table; one
that can't be corrected is left unchanged and Activity says so. Reset Lens
returns the four groups to their start. Kernels that can't compile or a
corrupt table are said on the group (Color Fringes and Color Alignment still
skip silently, RI-CR1). No migration, `PreviewCacheKey.currentPipelineVersion`
stays 13 (a stack without the groups renders byte for byte as before; one that
turns them on has a new render hash), five new goldens, CPU references in
`Reference/LensCorrectionReference.swift`, no existing golden moved. Rulings
2026-11-19: RI-1 (Auto inert, Manual on top), RI-3 (the frame alert), RQ-1
(Fujifilm and DNG now; other makers follow-ups), RQ-2 (DNG `GainMap` deferred),
DQ-2 (R15), DQ-3 (the "No table found" caption stays on makers not read).
Known: ⌘Z during a grid paste's file read undoes the step before the paste;
the only real DNG with `WarpRectilinear` has a no-op green plane, so
distortion read from a table has no by-eye check on real files (the XF14 and
XF23 distortion tables are zeros): it rests on the CPU references, goldens and
synthetic opcode tests; Panasonic, Olympus and Sony ARW readers (#227 Sony)
and DNG `GainMap` are follow-ups; `DeferredRenderTests` flakes now and then
(#229); Color Alignment's lensAlign kernel can read a stale area (#228). Shipped, checks pending: P5 (the frame question with real keys: Return,
Esc, ⌘., Cancel after a real slider drag, once per visit, keys with the sheet
up) in #82 and `docs/features/lens-corrections/qa.md`; the owner checked the
rest, including Lens Vignetting Auto on the XF14 and XF23 files against the
camera JPEG, by eye on 2026-11-19, everything fine. VoiceOver, macOS 15 and
macOS 26 are covered by CI only.

AI masks (`docs/features/ai-masks/`, issue #88, branch `feature/ai-masks`):
Subject, People and Background, three new mask component kinds
(`MaskShape.detection`, stored as `{"shape": "subject"|"people"|"background",
"raster": "<sha-256>"}`, no pixels; a failed detection has no `raster`; read
strictly, `kindVersion` stays 1, so older builds read the new shape names as
unknown and never write over the stack). Detection is Apple's Vision on the
Mac (`VNGenerateForegroundInstanceMaskRequest`, every instance;
`VNGeneratePersonInstanceMaskRequest`, at most four people), no model bundled,
nothing sent, no new dependency, `GenerateIterativeSegmentationRequest` not
used (`Suggestions/MaskDetector.swift`, `VisionMaskDetector`). It runs async
and cancellable on a 2560 px render of the mask frame (the oriented decode
before the crop, Distortion only, no other adjustment: `MaskDetectionRun.input`),
so earlier edits don't change it. A wand pull-down at the end of the New Mask and
Add to Mask rows (Adjust ▸ New Mask ▸ Subject, People, Background, and the
mask's ⋯ menu); a transient Detecting line with Cancel; the component enters
the stack only when the result lands (a result, an empty result or a failure),
as one undo step and one History entry; leaving the photo, closing the loupe or
starting a comparison cancels. Background is its own kind and may name
Subject's row. Add, subtract, intersect, invert and Amount as any component;
no feather or refine. Adjust ▸ Update Detection (and the mask's ⋯ and context
menus) is the only recompute (a result differs across compute devices, so it
is never silent); a change to a component a running Update covers cancels it
(`MaskDetectionUpdate.isIntact`). Migration v15: table `maskRaster` (`digest`
SHA-256 of the stored 8-bit gray PNG bytes, `width`, `height`, `instances`,
`data`, provenance; rows never updated; an empty result is a stored 1x1 black
PNG with 0 instances) and a nullable `editHistory.maskRasters` naming the rows
each history snapshot refers to. Rows no version's stack (read as text) and no
history entry name are deleted at launch, on the write chain
(`Catalog.removeUnreferencedMaskRasters`; an orphan keeps its bytes until the
next launch, so Redo finds its row); a damaged `maskRasters` list falls back
to scanning the snapshot, and an unreadable snapshot deletes nothing that
launch. Limits: raster side at most 1024 px, 2 MiB per row, row key checked
against its bytes; a row that fails any check, or is gone, is Missing
(`Catalog/MaskRasters.swift`, `Edits/Masks/MaskRaster.swift`,
`MaskRasterStore`: 48 decoded results in memory). Rendering: the result
stretched over the mask frame, through the crop, then a guided filter (He, Sun
and Tang) guided by the luminance of the image entering the mask step, at the
render's size, radius one mask pixel, epsilon 10^-3, in four runtime-compiled
stitchable kernels, variance in float without E[I²] − E[I]²
(`Edits/Masks/GuidedMaskFilter.swift`; a CPU reference and three new goldens,
`mask-subject-patchChart`, `mask-background-edgeTarget`,
`mask-peopleSubtractCropTurn-hazyLandscape`; no existing golden moved). Empty,
Failed, Unavailable and Missing components select nothing, say why, and the photo renders
byte for byte as without them. Left out of paste, presets and sync; Duplicate
shares the row; each file of a RAW+JPEG pair has its own; export and
`photocli render` use the library's `MaskRasterStore`. `photocli mask add
--shape subject|people|background` (no `--kind`; `--dry-run` reports
`detection` and stores nothing; the result and the stack in one transaction) and
`mask list` shows each detection's `state` and `instances`. The spike's code
(`photobench aimask-spike`) is deleted. No `PreviewCacheKey.currentPipelineVersion`
bump (it stays 13): no existing stack renders differently, and the render hash
covers the digest. Debug script: `adjust mask detector disc|empty|fail|
unavailable|hang`, `adjust mask detect|detectcomponent|update|cancel|raster
delete|raster corrupt|invert|operation|removecomponent|move`, `print masks`,
`flash`. Known: People can select something that is not a person (a flower
close-up at 0.999) and has no confidence threshold, both stated in the user
guide; People beyond four are a follow-up (combining Vision's two person
requests); C14, a nit left unfixed: with two identical components in one mask,
inverting the one a running Update covers reads as a move to the other twin and
the result lands there (rare; byte-identical results unless the frame
changed); Q1: a preview cached while a result's row existed still shows the
mask after the row goes missing, until the preview cache is deleted (the
loupe's live render, captions and new previews are right; AC13's last words
held in the tests, not for that cache); `raster delete` in the debug script
leaves the same stale preview (QA's Q2, the line in `status.md` corrected).
AC11 (the Vision fixture test, R13) passes on a CI runner with no usable
compute device by Vision's code 22 only and shows nothing about macOS 15 or 26;
People's mask size is seen only where it finds something; only macOS 27.2.1 on
an M4 Pro was measured (owner ruling: no hand checks on 15 and 26). The
`security-review.md` found nothing at High or Medium; its two Low findings
(the stored-PNG read, the cleanup of unreferenced rows) are fixed. Shipped; the
owner checked P1 to P7 (the Adjust menu, responsiveness on a large raw, the row
and captions at the narrowest inspector, edges and the look on his own photos,
export beside the loupe, keyboard, Update on a healthy mask) by hand on
2026-11-21, no findings, no checks left open (`docs/features/ai-masks/qa.md`).
Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Preset list view (`docs/features/preset-list-view/`, issue #241, branch
`feature/preset-list-view`): the Adjust tab's Presets heading shows presets as a
list (the default) or as today's thumbnails, chosen by an icon-only two-segment
switch at the right of the Save…, Import… and Manage… row (`square.grid.2x2` and
`list.bullet`, VoiceOver names Thumbnails and List). The choice is one app-wide
preference, `adjust.presetsView` (`Presets/PresetsViewChoice.swift`: nothing
stored, an unknown string or another type gives `list`), written by
`LibraryModel.presetsView`. List view shows the same collections, headings
(open or closed as in the thumbnails) and order, one 22 pt row per preset with
its name only (tail truncation, the thumbnails' tooltip, a check mark on the
preset the photo already has), and builds no `PresetGrid`, so no thumbnail is
rendered while it shows (a list launch starts none; switching renders them as
before). A row applies like a thumbnail (loupe: the photo; grid: the selection;
one undo step; same context menu; Return, keypad Enter and Space on a focused
row, Caps Lock ignored: `PresetRowKey`). Hover previews in the loupe through
the unchanged `previewAdjustmentPreset` path in both views (live, not saved, no
undo or History entry; the 120 ms hold; nothing in the grid). The button row is
laid out by `PresetsBarLayout` over the pure `PresetsBarGeometry` in one view
order (Save, Import, Manage, switch): one line from a 276.5 pt column, else
the switch beside Import…, else beside Manage…, never on a push button, so at
the default inspector width Manage… now sits under Save… (it was always one
line before; DQ-1, the designer accepted). Code: `Views/PresetsSection.swift`,
`Views/PresetList.swift` (`PresetListRowButton` subclasses
`ImageTile.HoverButton`); `AppKitSegmented` takes `symbols` for icon-only
segments. `PresetItemRules.markedAgainst` reads the saved hash, so the mark
follows saves, undo and redo (the thumbnails' outline too). A fix on the way:
`print inspectorwidth` no longer hid the #223 overflow for a keeps-width control
stretched across the column (`InspectorSegmentedWidth.verdict`). Debug script:
`preset view`, `preset row`, `preset heading`, `hover`, `print presetsbar`. No
migration, no `PreviewCacheKey.currentPipelineVersion` bump (13), no golden
moved, no rendering changed. Shipped; the owner checked P1 to P5 (the list's
look in Light, Dark and Increase Contrast, keyboard and Full Keyboard Access,
the button row at every width, a real mouse sweep and right-click, switching and
the kept choice) by hand on 2026-11-21, no findings, no checks left open
(`docs/features/preset-list-view/qa.md`). VoiceOver, macOS 15 and macOS 26 are
covered by CI only. Not built: search or filter, a picture or group badges on a
row, a keyboard or VoiceOver way to preview without applying (hover has none for
thumbnails either), a view choice per collection.

HDR merge (`docs/features/hdr-merge/`, issue #150, branch `feature/hdr-merge`):
File ▸ Merge to HDR… (⇧⌘L, also the grid's context menu after Duplicate) merges
2 to 9 selected photos of one scene into one new, tone-mapped photo: a 16-bit
Display P3 TIFF (default) or a 16-bit floating-point linear DNG (the merged
light, not tone-mapped, opening as bright as its reference; half floats because
the system's RAW decoder gives no image for 32-bit float DNGs). The command is
off only for fewer than two targets (a lone video is one), a merge running or a
sheet up; every other refusal (a video, an offline or unreadable master, a
read-only folder, frames of different sizes, a photo with its own copy, a raw
mixed with non-raw, over 9 frames, over 150 MP a frame, over half the Mac's
memory for the held frames) is shown in the sheet before anything runs, naming
the frame, with Merge off. A RAW+JPEG pair counts once, as its raw. The sheet
(`MergeSheetState` in PhotoCore, views in PhotoApp) lists the frames; clicking a
row chooses the **reference** (default: the 0 EV frame, else the first by capture
time), which names the result, decides its folder and project (written beside it,
cataloged as a new master in its project with its metadata, rating, flag, label
and an XMP sidecar when sidecars apply), is the frame everything is aligned to
and the one that wins where something moved. The folder check, the Name line
and the refusal follow the reference. **Auto-align** and **De-ghost** are check
boxes, both on at every open and never stored: with Auto-align off nothing is
measured or warped and a frame of another scene is merged, not refused; with
De-ghost off the merge is the plain exposure-weighted blend. A name is the
reference's stem plus `_HDR`, numbered (`-2`) past any file or master of the same
stem in any extension, so a TIFF and a DNG never share a sidecar and nothing is
replaced; the file is written hidden and moved into place only when complete
(FAT32 and exFAT included), and Stop, a failure or Quit leave no file and no row
(`MergeModel.waitUntilDone`, `MainActorWait`). Undo (one step, "Merge to HDR")
takes the photo out of the catalog and leaves the file; Redo puts it back
(`Catalog/MergedMasters.swift`, which also carries `editHistory.maskRasters`).
Merging the same frames again is a new photo: every file's XMP has its own
`DocumentID`; every date is the reference's capture date. Method, from published
sources only (Debevec and Malik, Granados et al. weights, Ward 2003 with Vision's
homographic registration on luminance ranks, Grosch 2006 for ghosts, Durand and
Dorsey with a guided filter for the tone map; the list is in `status.md`): linear
decodes by the decoder each raw gets (system, LibRaw, ImageIO), exposure measured
from the pixels, rendered in bands so three 24 MP raws peak near 2.8 GB. Code:
PhotoCore `Merge/` (`HDRMerger`, `MergeGhosts`, `MergeToneMap`, `MergeSelection`,
`MergeNaming`, `LinearDNGWriter`, `HDRMergeJob`), `Catalog/MergedMasters.swift`,
`Reference/MergeReference.swift`; PhotoApp `Model/MergeModel.swift` and the sheet;
`photocli merge --version N … [--format tiff|dng] [--reference N] [--no-align]
[--no-deghost]` (refused while the app has the library open; JSON has the path,
`align` and `deghost`); `photobench merge`, and `photobench generate --brackets N`
writes bracket series for the debug script (`merge sheet|reference|align|deghost|
start|stop|…`). A merged DNG chosen beside its own source raws is neither flagged
nor refused. No migration, no `PreviewCacheKey.currentPipelineVersion` bump (13),
no golden moved, no rendering of an existing photo changed. Known limits: a JPEG,
HEIC, TIFF or PNG bracket is linearized by its color profile only, so a camera's
tone curve skews the measured exposures and a strong S-curve makes de-ghosting
see still mid-tones as movement (a follow-up: recover the response curve);
where the reference sits only a few noise σ above black (a wide bracket's
darkest frame) its noise can still be read as movement (#257); no link from a
result to its frames, no "merged" mark or smart album rule; an Activity row has no Show in Library. Shipped; the owner signed off
by eye on 2026-11-22, no checks left open (`docs/features/hdr-merge/qa.md`).
Left as nits: the Photo column cuts a seven-character name beside the
Reference mark (accepted), no test asserts that an extreme reference draws no
warning, and the debug script's `print merge` goes on printing the sheet's line
after it closes. Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Choose what Copy Adjustments copies (`docs/features/copy-adjustments-selective/`,
issue #243, branch `feature/copy-adjustments-selective`): Adjust ▸ Copy
Adjustments… (⇧⌘C, the grid, loupe and video loupe context menus, the Adjust
tab's ⋯ menu, the palette's toolbar item) opens a sheet (`LibraryModal
.copyAdjustments`) with a check box per Adjust tab heading and group plus Crop &
Straighten, in the tab's order and names (22 boxes; a heading's box is mixed
when only some groups are checked; Check All and Uncheck All). Crop & Straighten,
Spots and the four Lens groups start unchecked; of the rest a group is checked
when the source changed it (a group off in the source but holding values counts)
and otherwise unchecked, marked "No changes". Defaults are worked out per copy
and not remembered; Copy (Return) is off with nothing checked; Esc keeps any
earlier copy; no sheet for a video or unreadable edits (the existing warning).
The source is the editor's saved values in the loupe, else the catalog's after
pending saves. Paste Adjustments (⇧⌘V) replaces exactly the copied items'
values and on/off state (a group at its defaults in the source resets the
target's) and nothing else: masks, the stored decode, unknown operations and
the camera profile reference stay the target's. One undo step, "Paste
Adjustments", videos skipped, as before. Plain Copy then Paste no longer carries
the crop or resets groups the source never changed. Lens groups paste as before
(each photo reads its own table; Color Alignment measures each); the lens frame
question counts only the masks and spots a target already has, not those the
paste brings. Spots paste only onto a photo whose mask-frame size
(`PreviewGenerator.maskFrameSize(of:)`: the oriented whole-sensor decode, no
turns or crop, nothing decoded) equals the source's, a copy from a source with
no spots included; the others keep theirs and Activity says how many and why
(size differs; size or the source's original unreadable). The crop pastes as
stored, with no remapping. The clipboard is still in the app. Code: PhotoCore
`Edits/CopyAdjustments.swift` (`CopyItem`, `CopyRow`, `CopySheetState`,
`CopiedAdjustments`, `SpotPastePlan`) and `Edits/LensFrameQuestion.swift`;
PhotoApp `Model/CopyAdjustmentsActions.swift`, `CopyAdjustmentsText.swift`,
`DebugCopyAdjustmentsCommands.swift`, `Views/CopyAdjustmentsSheet.swift`
(`AppKitCheckbox`, system check boxes). The Paste toolbar item's tooltip names
what was copied. Debug script: `copyadjust`, `copyadjust all|<item>…`,
`copyadjust sheet …`, `print copysheet|clipboard|stacks|messages`. 18 strings
added, the Spots note now says Copy Adjustments can copy them. Rulings
2026-11-20: Q1 (changed groups only), Q2 (spots with the same-size rule), Q3
(crop unchecked); 2026-11-22: design §15 DQ-1 (a second warning when a size
can't be read) and DQ-2 (the Paste tooltip). No migration, no
`PreviewCacheKey.currentPipelineVersion` bump (13), no golden moved, no
rendering changed. Known: a one-photo Spots paste reads two files inside a
write-chain step with no Stop (C6; up to about 100 ms for a cropped RW2 or ORF,
seconds on a slow card reader or share; measuring at copy time would change
DQ-1); in the grid a ⌘Z in the first instant of a paste can undo the step before
it, and ⌘Z while a several-photo Spots paste measures does too (the measuring
paste's limit from #87); a cropped Olympus, OM System or Panasonic raw is read
whole to get its size. Shipped; the owner signed off 2026-11-22 after building
the bundle on a scratch library, no checks left open
(`docs/features/copy-adjustments-selective/qa.md`; P1 to P6 were not recorded
one by one). Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Import from Immich (`docs/features/immich-import/`, issue #271, branch
`feature/immich-import`): the library app's Import window takes a server as a
third source beside a card and a folder (the Source pop-up's server rows and
Add Server…; File ▸ Add / Edit / Remove Server…; View ▸ Album, Date Range…).
A connection is a name, an address and an API key; the key lives only in the
macOS Keychain (service `<bundle id>.servers`, account the connection's uuid),
the name, address and trusted-certificate fingerprint in the catalog. The
Server sheet checks the server (reachable, is Immich, version 3.2.0 or newer,
key accepted, and the five permissions `asset.read`, `asset.view`,
`asset.download`, `album.read`, `user.read`, or `all`: RI-E1 added `user.read`
so only the key's own account's photos are listed; a sheet opened from Publish
asks for others, see Publish to Immich below) and names each failure.
Browsing shows the account's images only (no video, archived, hidden, locked,
trashed or partners' photos), newest capture first, in pages as the grid
scrolls, with thumbnails fetched on demand (six at once, memory only), a scope
(All Photos or an album, with the server's counts) and an optional capture
date range. Nothing is checked on opening, Select All takes what is loaded and
not yet imported, photos already linked are marked In Library and unchecked
and skipped, an edited asset carries an Edited badge and imports its original
(never Immich's render: every request says `edited=false`). Import copies each
original to the chosen destination by the import template, downloaded to a
hidden temporary name, verified (byte count; SHA-1 against the asset's
`checksum`; assets from an external library, whose checksum is a path hash, by
size alone and counted as such: RI-E2), then the catalog's SHA-256 and the
duplicate rule, and moved into place only when complete; description and star
rating fill the library's empty values (queued to the sidecar by the existing
triggers); favorite, tags, albums, people and Immich edits are not mapped. A
Live Photo comes as its still, its video not downloaded and counted. Stop and
the quit question work as in a card import; a failed photo (deleted on the
server, corrupt, short, name the destination refuses) is counted with its
reason and the job goes on; an unreachable server or a rejected key stops it
after bounded retries and says which, keeping what verified. One Activity job
with counts of imported, already imported, duplicates, left out and failed.
Catalog: migration v16, tables `remoteService` (provider, name, address,
trusted fingerprint; no key) and `remoteLink` (service, remote asset id,
remote fingerprint; one link per version, deleted with the photo in
`LibraryRemoval`'s transaction; kept when a connection is removed, so
re-adding the server finds them again; a virtual copy carries none). No
product name in any stored name; the provider is a value (`immich`), so a later
source adds a row, not a table; publishing (#28, below) builds on these tables
and the connection layer. Transport (R5 to R7): `https://` by
default; plain `http://` only to a local-network host (private ranges,
loopback, link-local, `.local`, single-label names, numeric forms decoded) and
only after the person confirms the notice that the key and photos cross the
network in the clear (the window's subtitle then says "Not encrypted"); any other host is
refused. A certificate the system does not trust is never accepted silently:
the Server sheet shows its SHA-256 fingerprint and the person may trust that
one certificate; it is then the only one accepted for that server, and a
different one fails as "certificate changed" with Review Certificate…, never a
prompt in the middle of an import. There is no switch that turns checking off.
As #271 shipped, only seven allowlisted requests were ever built (GET only,
plus the one search POST; publishing added one GET and four writes, below),
checked before a request exists; the key is sent only as
`x-api-key` and only to the connection's host; redirects are never followed;
no cookies, cache or credential storage; bodies and downloads are capped.
Code: PhotoCore `Remote/` (`ServerAddress`, `RemoteKeyStore`, `RemoteTrust`,
`ImmichAPI`, `RemoteHTTPSession`, `ImmichClient`, `RemoteImporter`,
`RemoteAsset`, `RemoteBrowseRules`), `Catalog/RemoteServices.swift`; PhotoUI
`Import/ServerSource.swift`, `ServerSheet.swift`, `ServerText.swift` and the
Import window's server states; PhotoApp `DebugServerCommands.swift`;
`Sources/PhotoFixtures/FakeImmichServer.swift` (an Immich in the test
process). The library app's `Support/Info.plist` has `NSAppTransportSecurity`
▸ `NSAllowsLocalNetworking` and `NSLocalNetworkUsageDescription`; the
standalone importer has neither and no path to the server code, which it still
links (R24; AC16 reads "no path to the connection code", RI-E3; #273). A test launch (`--debug-script`, another bundle
identifier, no bundle) uses an in-memory key store, never the Keychain. About
and the user guide say the About window contacts nothing and the app contacts
only a server the person adds. Project reuse (owner finding O1, DQ-12, 2026-11-24):
the Project name field starts as "‹server name› - ‹scope›" (the album's name or
All Photos), and a server import adds to the oldest project whose name is
exactly the field's cleaned text (case counts, canonically equal Unicode is
equal, spaces already collapsed, an empty field is the server's address), else
makes one, chosen when the first photo verifies (so an import that brings
nothing touches no project); a reused project keeps its original source folder,
each import is still its own `importRun`, and an album keeps its own project
because its name differs. A note under the field, "Adds to the existing project
with this name.", shows while the name matches and Add to is New Project (DQ-13;
the field is stacked, label above, DQ-14; set to an existing project the field
goes). Card and folder imports are unchanged and still always make a new
project (`createProject`). The consequence: a RAW and a JPEG of one stem that
arrive in two imports of one scope now land in one project and pair by the
library's own rule (before, two projects, never paired); the RAW's values win
and the server's rating and description only fill empties. Renaming a server
changes the default name, so its next import makes a new project. Code:
`Catalog.projectForImport`, `RemoteProjectName` (`Remote/RemoteBrowseRules.swift`),
`RemoteImporter.makeTarget`. No `PreviewCacheKey.currentPipelineVersion` bump
(13), no golden moved, no rendering changed, no new package (Foundation's
`URLSession` and the Security framework). Debug script: `import server …`
(`fake start`, `add`, `sheet …`, `album`, `dates`, `scroll`, `stop`, `project`,
`print`), `import grid`; `photocli` has no server access. Rulings: the owner's
2026-11-23 defaults for Q1 to Q11 (minimum 3.2.0; local-network http after a
confirmation; per-certificate trust with no off switch; no Immich in the
standalone importer), RI-E1 to RI-E3, the designer's DQ-1 to DQ-14 (design.md
§14 and §15), and the held decisions the owner ruled on 2026-11-24: Tailscale's
100.64.0.0/10 and MagicDNS names stay non-local (plain http to them is refused,
use https), the fake test server stays linked into the app (C10; the release
binary carries it and only a scripted launch starts it, on 127.0.0.1), and the
Info.plist permission text stays plain English outside the String Catalog (the
catalog compiler writes only `Localizable.strings`). Known and left: downloads
are one at a time; the check runs in the sheet and again when the saved server
becomes the source; the project note can lag when another path makes a project
between opening the window and Import (the import is right either way);
"Imported 0 photos" in the window after a run that found only duplicates
(Activity says it right); a ⌘Q with a sheet up is ignored by AppKit for every
sheet in the app, the Server sheet included (#276); the debug script cannot
open the certificate page by itself; a compressed answer is refused at its head
(`Accept-Encoding: identity`, any other `Content-Encoding` ends `.malformed`), but
URLSession can decode before the head reaches the app: about 1 MiB of gzip with no
`Content-Type` (or `text/plain`), its body sent after its head, became 0.16 to 2.5
GB (12 to 28 MB with `application/json`), and a response head is unbounded until
the 30 s request timeout; both are URLSession behavior accepted by the owner on
2026-11-24, with a transport that never decodes left to #279. Follow-ups: #273,
#274 (a preview test that flakes), #275, #276, #279. Shipped; the owner signed off 2026-11-24 at ce3b75e after
checking P1 to P8 and P14 by hand (sheet size and the certificate page, trusting
a certificate, Remove Server three ways, alert keys and a real outage, keyboard,
toolbar at 900 pt, the Keychain prompt, ⌘Q with the sheet up, the Project name
field), no checks left open (`docs/features/immich-import/qa.md`). Covered by CI
only: VoiceOver, macOS 15 and macOS 26.

Gain-map photos shown SDR (`docs/features/heic-exposure-bright/`, bug fix, issue
#277, branch `bug/heic-exposure-bright`): on an extended-range display the loupe
showed an iPhone gain-map HEIC's HDR rendition (0.86 stops brighter by mean
luminance on the owner's file, mid-tones and shadows too) while live frames,
previews and exports were SDR, so the picture jumped on every slider release. A
gain map alone is no longer HDR content (the owner's ruling RI-1, 2026-11-24):
`decodeHDR` makes no HDR rendition for a non-raw file without HLG or PQ encoding
(`PreviewGenerator.hasHDREncoding`), so the loupe and comparison panes show the
SDR rendition, with no HDR badge, at fit, at 100% and after a release.
Floating-point DNGs and HLG or PQ images, with or without a gain map, keep their
HDR rendition; camera raws stay SDR. View ▸ Show / Hide HDR Highlights was
unchanged (renamed Show / Hide HDR by #282). No `PreviewCacheKey.currentPipelineVersion` bump (13), no golden
moved, previews and exports render as before. The opt-in real-file test is
`HEIC_GAINMAP_SAMPLE=path/to/IMG.HEIC swift test --filter
GainMapRenditionTests` (the owner's file is never committed). HDR editing of
gain-map photos came with #282 (below), as a choice per photo; a photo without it
still shows SDR as here. Known: HLG HEICs still jump on release and their fitted
render is darker than their 100% render (about 1.6 stops on synthetic files; no
real file measured; #283); HDR photos show SDR while a slider is held, as before
this fix. Shipped; the owner signed off 2026-11-24 at 53a496b, no check named as
left open (P1 to P5 were not recorded one by one,
`docs/features/heic-exposure-bright/qa.md`). Covered by CI only: VoiceOver,
macOS 15 and macOS 26.

Gain-map photos in HDR (`docs/features/gain-map-hdr-editing/`, issue #282,
branch `feature/gain-map-hdr-editing`; spike `docs/features/gain-map-hdr/`): a
HEIC or JPEG (Ultra HDR included) with a gain map macOS reads, not a raw, HLG or
PQ, has an HDR choice, off by default: the **HDR** check box after Original in
the Adjust tab and Adjust ▸ Turn On / Off HDR (macOS 26 or later). It is one
`hdr` operation in the edit stack (no group), left out of the render hash, with a
copy in `version.hdr` (migration v17) written with every stack: one undo step and
History entry, a History revert restores the entry's value, Reset All turns it
off, presets and Copy and Paste Adjustments never carry or change it, a virtual
copy starts with the original's, each file of a RAW+JPEG pair has its own. The
check box and menu item can't change it while the original is offline, while
comparing or while cropping. With it on, the loupe, review and each comparison
pane show the HDR version: the edited SDR render with the file's gain map applied
last, taken through Distortion, spots and the crop, so every adjustment works in
HDR and keeps each point's brightening; live frames (fit and 100%), settled
renders, mask overlay, crop session and Show Original are HDR, with at most one
SDR-to-HDR change on arrival; sharpening and fringe maps and the Pixel Magnifier
stay SDR. The picture is fitted to what the display allows by the gain map's own
rule and follows it; on a screen that allows less than the photo needs the first
HDR photo may change once more about 1.5 s later (accepted by the owner; the
allowance is remembered per screen for the run). The caption says **HDR** or
**SDR**, with the reason when HDR can't be shown (HDR Hidden, No HDR Display,
HDR Failed, Offline); View ▸ Show / Hide HDR still wins and keeps the choices.
The histogram describes the whole HDR version on a fixed +3 stop axis (the Tone
Curve's stays SDR). Thumbnails, cached previews, exports, `photocli render` and
automatic measurements are SDR, byte for byte the same with the choice on or off;
the Export sheet says how many photos have HDR on (exports can carry HDR since
#286, below, when Include HDR is on). `photocli develop --set
hdr.on=true|false` (refused for a file without a gain map or an unreadable
original). HLG, PQ and floating-point DNG photos behave as before. In narrow
windows the loupe caption drops items in a fixed order
(`Browser/LoupeCaptionLevels.swift`), never widening the column or dropping the
version badge or Offline. Core Image takes an Apple gain map's headroom from the
receiving image's Apple maker dictionary, so `GainMap` sets the file's on the
picture it brightens. Code: PhotoCore `Preview/GainMap.swift`,
`Preview/HDRVersionStatus.swift`, `Edits/HDRChoice.swift`,
`Edits/HDRHistogram.swift`; PhotoApp the loupe, comparison and inspector views
and `Model/HDRText.swift`. Opt-in real-file tests: `GAINMAP_SAMPLES=a.HEIC:b.HEIC
swift test --filter "GainMapAdjustmentTests/everyAdjustmentOnRealFiles"` and
`GAINMAP_TIMING=a.HEIC swift test --filter GainMapTimingTests` (the owner's files,
never committed; all three carry both ISO and Apple maps, so Apple-only was
checked on copies with the ISO map hidden, accepted by the owner 2026-11-25).
Debug script: `hdr display <h>|sdr|flat|system`, `hdr fail on|off`, `adjust hdr
on|off`, `print hdr`, `panes`. No `PreviewCacheKey.currentPipelineVersion` bump
(13), no golden moved, no new package. Known and left: comparison captions
overflow narrow windows (older, less than before); a rating can be clipped by a
map badge beside Offline at the minimum width (#291); a long file name cuts
"copy" off the narrowest window title (#292); a photo that goes offline while
open keeps its Adjust tab, so Undo, History and Reset All still act on the
choice, and one opened offline needs reopening (#290); Show / Hide HDR and a
display move return a zoomed loupe to 100% (older). Not built here: HDR export
(#286, shipped since: below), a strength control (#288), background HDR
suppression (#287). Shipped;
the owner signed off 2026-11-25 at 84791f7, no check named as left open (P1 to
P6 were not recorded one by one, `docs/features/gain-map-hdr-editing/qa.md`).
VoiceOver and macOS 26 are left to CI; nothing checks macOS 15.

Publish to Immich (`docs/features/publishing-engine/`, issue #28, branch
`feature/publishing-engine`): File ▸ Publish… (⌥⌘E; the toolbar's Publish and a
photo's context menu; the library app only, not the standalone importer or
`photocli`) uploads the selected photos, or the loupe's, to one saved Immich
server per run, rendered as an export with `ExportSettings` unchanged (the
sheet's File Settings or an export preset, always SDR, the naming setting's
file name). Targets follow Export: videos left out and counted, a RAW+JPEG pair
once from its RAW, each virtual copy on its own, an offline original failing
that photo only. The sheet chooses the server (Add Server… and Edit open the
shared Server sheet), an album (none, new, or one of the account's own),
Timeline or Archive (set by the upload; a stacked original leaves the timeline
with an archived edit), Stack with original (on), Edit Folder Map…, Check
Originals, and a description for the run that replaces each file's without
changing the library; it remembers settings, album, visibility and stacking per
server, not the description. Only the file, its name, capture date and
visibility are uploaded; with no date in the file (Copyright and contact only,
None) the capture's wall-clock time is sent labelled UTC. Ratings, flags and
labels are never sent. An original is the asset the photo was imported from (a
copy takes its original's link, then the pair partner's; only one is tried),
else one found by the folder map (this Mac's folder to the server's path,
longest folder first, matched by volume identity, NFC and NFD, case counts,
same byte size); only the account's own image assets that are not trashed,
hidden, locked or published by this library qualify, and a photo with none is
published unstacked with the reason. The edit becomes the primary of the
original's stack: Immich replaces the stack it joins (the create names the
current primary, one stack at a time per original, the last edit in grid order
on top), and members in its trash drop out, except a trashed primary, which the
create must name. Every accepted upload is recorded at once (migration v18:
`remotePublication`, and `remotePublishSettings` for the remembered choices and
folder map, removed with the server; records survive removing the server and
apply again at the same address, and go with a photo removed from the library).
Photos already published to that server are asked about once, Skip (default) or
New Copy; there is no Replace. A file the server already has is reported as
already on the server and filed and stacked only if it can be read and is
neither trashed nor hidden. The Import window shows published assets In Library.
The run is one background Activity job (one publish at a time, Stop, File ▸ Stop
Publishing ⌘., the quit question, not on the undo stack); each photo's album and
stack follow its upload; a fully sent upload is waited on for up to 10 s when a
run ends, others are cancelled at once. Temporary faults are retried; a rejected
key, changed certificate, missing permission or unreachable server stops the
run; a lost album create never makes a second album. Results (Show Results…,
File ▸ Publish Results…) list every failed, unfinished and unstacked photo;
Retry Failed repeats only unfinished steps with the run's choices, covers
unreached photos only after a fault, is called off with nothing changed by a
Stop during its server check, and lasts until quit. Keys: a sheet opened from
Publish needs only `asset.upload` and `asset.read` (an album adds `album.read`
and `albumAsset.create`, a new one `album.create`; stacking `user.read` and
`stack.create`; a missing one is named under its option), a local `http://`
server's consent covers publishing and the sheet says Not encrypted, and Edit
Server… warns when a new address would leave publish records or import links
behind (#300). The allowlist gained `GET /assets/{id}` and the only four writes
(upload, create album, add to album, create stack); nothing updates or deletes.
Rendered files go in a per-launch folder under the system's temporary folder,
held by a lock, and are removed when the run ends; originals and sidecars are
never written. Import changed with it: every saved key is read with its
server's row under a per-account gate (`RemoteKeyGate`), the Import window
follows a server saved again from Publish (a rename in place, a new address or
certificate chosen afresh, a running import finishing first), and a Server sheet
behind the saved server, key field empty, saves nothing and closes. Code:
PhotoCore `Remote/` (`ImmichPublishing`, `PublishJob`, `PublishRun`,
`PublishRetry`, `PublishOriginals`, `PublishSettings`,
`PublishTemporaryFolders`, `PublishCheckRecovery`, `RemoteKeyPairing`,
`RemoteServerChecks`), `Catalog/RemotePublications.swift`; PhotoApp
`Model/PublishModel.swift`, `PublishText.swift`,
`DebugPublishCommands.swift`, `Views/PublishSheet.swift`,
`PublishResultsSheet.swift`; Export's settings state and form are shared with
the publish sheet. Debug script: `publish …`. The opt-in `PublishLiveTests`
(`PUBLISH_LIVE_SERVER`, `PUBLISH_LIVE_KEY_FILE`) runs against a throwaway
Immich; behavior was checked live on 3.2.0 and 3.4.2 with synthetic data. No
`PreviewCacheKey.currentPipelineVersion` bump (13), no golden moved, no
rendering changed, no new package. Known and left: the Keychain item doesn't
record the address its key was saved for, so a copy of a library, a second app
process or a failed rollback can send a new key to a previous address (#303);
an unchanged photo with a caption or capture time may export to different bytes
after a relaunch, so New Copy adds a second copy (#302); an upload whose answer
is lost as a run ends leaves a photo with no record; unfinished steps are not
kept after quitting; after its own Server sheet is cancelled the publish sheet
can keep an earlier check when the address was changed in the import window
(Publish still uses the saved one); a key changed alone in the import window
isn't noticed by an open sheet; a name-only Save whose catalog write fails says
nothing; a Server sheet or Remove alert already up when a run starts isn't
checked again, and removing doesn't stop a use of the key under way. Shipped;
the owner signed off 2026-11-26 at e73cb45 and published to their own server
(AC17), no check named as left open (P1 to P6 and P8 were not recorded one by
one, `docs/features/publishing-engine/qa.md`). Covered by CI only: VoiceOver,
macOS 15 and macOS 26.

Export gain-map photos in HDR (`docs/features/gain-map-hdr-export/`, issue
#286, branch `feature/gain-map-hdr-export`; spike
`docs/features/gain-map-hdr-writing/`): the Export sheet has **Include HDR**,
last under File Type, off by default (macOS 26 or later; earlier it is absent
and a stored or preset value counts as off). With it on, each photo whose HDR
choice is on is written as one JPEG: the SDR export's compressed picture and
color profile byte for byte, plus a gain map in the form macOS writes: ISO
21496-1 where Core Image writes it (macOS 27.2.1), and where it writes none
(macOS 26.7.2) Core Image's XMP gain-map metadata only, with no ISO data (owner,
ruling 17). The XMP-only form is read back by macOS 26 on CI; apps outside
Apple's will probably show it in SDR (untested; the user guide says so, and
nothing in the app does). The choice goes by the content of Core Image's file,
never the macOS version; half the ISO data, or neither form, fails the photo.
Every other photo is
written as with the setting off (a RAW+JPEG pair, exported from its raw, is
SDR). The file's HDR version is the edited photo's at full brightness, whatever
the display or View ▸ Hide HDR: the gain map follows Distortion, spots, turns,
Straighten, crop and resizing, output sharpening applies to it, a watermark is
not brightened, and the file states the original's headroom. A file with only
Apple's kind of map can show up to about 0.07 stops brighter than the loupe on a
display between SDR and the photo's headroom (owner, RI-E1). Quality sets the
SDR picture only; the gain map stays at metadata None. Only sRGB and Display P3
(a product choice): with TIFF, Adobe RGB or ProPhoto RGB the box is dimmed,
keeps its value, the export is SDR, and the sheet and `photocli` say why. A line
in the sheet's header says how many photos will be written in HDR and SDR. A
photo that should be HDR and can't be fails with its reason in Activity and is
never written in SDR instead. The setting is saved in export presets (older ones
load off; default settings encode as before). `photocli export` honors it and
prints an `hdr` object (`requested`, `written`, `files`, and `sdrReason` with a
`message` when ruled out); `photocli render` stays SDR. Publishing stays SDR: no
check box there, a line says a preset's setting applies to Export only, a server
never published to starts with it off, and the publish record's picture and
metadata digests ignore it. Writing: the app encodes today's export in memory,
takes the gain map from a JPEG Core Image makes of the same pictures, attaches
it with our own code (`Export/GainMapAttachment.swift`), writes the result once
to the hidden name (exclusive create) and moves it into place, never reading
back from the destination (security review L1). Before attaching, the export
checks the gain map picture in both forms (AC19): only its one description (an
ISO segment of at most 256 bytes, content not read, or one XMP packet that
`Export/GainMapXMP.swift` accepts: ASCII, the listed gain-map and pixel-format
properties only), color profile and coding segments, one scan with nothing after
its end, and two things Core Image writes at some sizes, each checked exactly:
its restart-marker table (`AROT`, from 3,000,000 pixels) and its plain JFIF
header (pictures a few pixels across, RI-E4). Anything else fails the photo
(`hdrFailed`), so a macOS release that writes something more, XMP beside ISO
data included, fails those HDR exports until the app is updated (Include HDR off
still exports). Both extras were measured on macOS 27.2.1 only. A change to the
writer needs a test at real size: builds of this branch once failed every HDR
export of 3,000,000 pixels or more while the small-picture tests passed (QA Q9).
Metadata: the file holds the SDR
export's fields, but macOS's ImageIO, Core Image and Spotlight may not report
some that came from the original's IPTC (place names, headline, credit, source,
instructions, category, supplemental categories, urgency, job identifier,
caption writer, subject code, genre, and the IPTC dates ImageIO derives; in the
cases measured, when the file also had an XMP packet of library fields), ImageIO
reports no `{JFIF}` entry and Core Image no `{JPEG}` one, and after reading the
file's properties macOS 27.2.1 reports it as HEIC (owner, RI-E3 and Q7: accept
and document; the capture date reads; ExifTool read the fields QA checked). On
macOS 26 ImageIO may also report a `Headroom` property the SDR export lacks
(owner, ruling 18; the tests allow it in the XMP-only form only).
`HDRExportJobTests` pins exactly what is missing, measured on macOS 27.2.1 with
synthetic or ExifTool-tagged originals only; the pins matched on macOS 26.7.2 on
CI. A release that reads differently is a requirements question, not a reason to
loosen them on 27. Code: PhotoCore `Export/HDRExport.swift` (`HDRExportRule`,
`HDRExportNotice`), `Export/GainMapAttachment.swift`, `ExportRenderer`,
`ExportJob`. Debug script: `export set
hdr=on|off`, `export hdrfail on|nogainmap|off`, `publish preset apply <name>`.
Opt-in: `ULTRAHDR_SAMPLE=path.jpg swift test --filter HDRExportFidelityTests`.
No migration, no `PreviewCacheKey.currentPipelineVersion` bump (13), no golden
moved, no rendering of an existing stack changed, no new package. Known: an HDR
photo takes more time, memory and file size than its SDR export (the writing
spike measured 0.17 s against 0.09 s and about 200 MB more for 12.5 MP with
macOS writing the whole file, and a 19% larger file attached by hand; the time
and memory of the app's own writing were not measured); no agent exported a real
iPhone file (one public Ultra HDR sample was the real photo used); a few edited
photos (grain; crop with Straighten) can render a few levels differently from
run to run, in SDR exports too (#321, seen on `develop` as well); one HDR export
on CI (macOS 26.7.2) failed once with "no usable gain map" for a file that had
just exported, unexplained and not reproduced (#320); some rotated HEICs export
cropped with a black band, in SDR too (#316, older); IPTC a gain-map JPEG
original holds only in its IPTC block reaches no export (#317, older). Not
built: HDR publishing (#312), HEIC output (#313), HDR export of HLG, PQ or
floating-point DNG photos (#314), HDR TIFF, writing gain-map data ourselves
(ISO 21496-1 where macOS writes none), Adobe Ultra HDR or Apple-style gain map
metadata beyond what macOS writes. Shipped; the owner signed off 2026-11-29 at
f50607d and then reported the look check (AC15) and the viewer check (AC18)
done, naming no viewers, files or per-step results; those were about files with
ISO data, which the later build writes byte for byte on macOS 27.2.1 (apart from
IPTC record order, #302, and #321). After the macOS 26 fixes the owner signed
off again 2026-11-29 at 493bdeb (code 0930a91) with a pasted comparison showing
six files the same between two builds' export folders; their names are the
sample set's, so it does not show any iPhone photo was exported, and the check
for the owner's own large photos (P5) was not reported. The optional checks P3
and P4 were not reported; no check was named as open
(`docs/features/gain-map-hdr-export/qa.md`). VoiceOver and macOS 26 are covered
by CI only, and no viewer has been tried with an XMP-only file; nothing checks
macOS 15.

Not yet: publishing to Apple Photos (#299) or to servers other than Immich,
Immich share links (#297), Published to and Changed since published filters
(#298), named publish destinations, several servers or destinations in one run,
replacing or syncing what was published (no update or delete is sent), keeping
import links and publish records when a server's address changes (#300),
keeping unfinished publish steps across launches, publishing videos or HDR
(#312), separate keys for importing and publishing, importing from servers other than
Immich, Apple Photos as a source, Immich in the standalone importer or
`photocli`, importing videos, Live Photo motion, Immich's edits,
favorites, tags, albums and people, archived photos, search, other users' and
partners' photos, a photo count for All Photos (the server gives none),
re-downloading a photo changed on the server, resuming a download across
launches, moving the connection code to a library-only target (so the
standalone importer links none; #273), a stacked Job code field, Copy
Adjustments' remembering choices, copying without asking, masks
(#92) and remapping a crop or spots to another frame size, local Black & White through masks, Lightroom Black & White mapping on
import, Black & White items for a grid selection, sky and named-object masks,
picking one instance, people beyond four, a feather or refine control on AI
masks, AI masks in presets, paste and batches, automatic dust detection, a Remove brush, automatic lens corrections from tables other than
Fujifilm RAF and DNG ones (Sony, Panasonic, Olympus; DNG GainMap), lens profiles
(no lensfun or `.lcp`), perspective and keystone, DNG export of existing
photos (the merge writes its own DNG only), a recovered camera response for
JPEG merges, a noise model for merge de-ghosting, finding merged photos (a
stored link, a mark, a smart album rule), panorama merge (#151), `.dcp` profiles
and built-in look profiles (dropped 2026-11-18, #89 and #216; a profile's
hue/saturation and look tables are not applied), a Profile group or any
Neutral or Flat base look (#219 removed it; the loss is accepted),
a sharper X-Trans demosaic (#199),
general (hand-made or burst) stacks, HDR export
as HEIC (#313) or TIFF, HDR export of HLG, PQ or floating-point DNG photos
(#314), writing ISO 21496-1 gain-map data where macOS writes none, Adobe Ultra
HDR or Apple-style gain map metadata beyond what macOS writes, an HDR strength
control or any control for light above SDR white (#288), holding HDR back while the app is in the background (#287),
HDR in the grid, film strip or cached previews, the HDR choice for a grid
selection or app-wide, gain maps in raws (iPhone ProRAW included) or other file
types, hierarchical
keywords, PTP cameras, a second backup destination. Writing metadata into
originals was dropped (2026-11-04, `docs/roadmap.md`): originals are never
written.
