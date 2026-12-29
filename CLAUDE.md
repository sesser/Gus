# CLAUDE.md

Guidance for working in this repository: a native macOS photo DAM and RAW editor.
The product name is a placeholder (see Naming rules); refer to it as "the app".

## Workflow

`docs/WORKFLOW.md` is not loaded automatically. Read it before filing or
editing an issue, starting a feature, bug fix or spike, spawning a project
agent, changing the roadmap, posting a stage summary on an issue, running
sign-off or Ship, opening a pull request, or starting a docs or process
change. Questions and quick edits don't need it.

## Clean-room constraint

This is an original application. Do not copy names, icons, assets, UI strings, or
code from any existing photo application, and do not aim for a pixel-level clone
of any interface. The workflow (projects, albums, stacks, non-destructive
versions, fast culling) is a common genre; the design and code are our own.

## Commands

```bash
swift build
swift test
swift test --filter BrandingTests
swift test --filter PhotoAppTests
Scripts/build-app.sh
Scripts/build-app.sh importer
RELEASE_BUNDLE=1 Scripts/build-app.sh all
Scripts/test-app.sh
swift run -c release photobench help
swift run -c release photobench scenes --output DIR
swift run photocli help
```

`UPDATE_GOLDENS=1 swift test --filter GoldenTests` rewrites goldens (see
Checking image code). The opt-in tests that need large renders or real camera
files, and their environment variables, are in `.claude/rules/testing.md`.

A plain `Scripts/build-app.sh` makes the development bundle, with
`--debug-script`, the fake Immich server and the fake Photos library.
`RELEASE_BUNDLE=1` makes the released one, without them (`DEBUG_SCRIPT` unset,
built in `.build-release`; a script-only file is wrapped whole in
`#if DEBUG_SCRIPT`). A release bundle given `--debug-script` exits 64, and
`Scripts/package-release.sh` packages only release bundles.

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

UI checks run the development bundle's executable with `--library-root <folder>
--debug-script "…"`, never without `--library-root` (that opens the real
library). The how-to and its pitfalls are in `.claude/rules/ui-checks.md`; read
it before any scripted launch. Scripts wait with `await <condition>` and check
with `expect <query> <value>`; a failed check, a timed-out wait or an unknown
command ends the run non-zero (1, 2, 64), and `print` never ends it.
`Scripts/test-app.sh` runs the scripted app checks (ten scenarios) against a
scratch copy of the bundle on scratch libraries; the pre-push hook runs it
after the tests and skips it without a window server session.
`docs/PROFILING.md` has the benchmark commands.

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
  `swift run photocli`, `swift run -c release photobench`, `vtool -show-build`);
  `Scripts/test-app.sh` is not on that list.
  `UPDATE_GOLDENS=1` always asks first, since it rewrites goldens (see
  Checking image code), and `xcodebuild` is denied. Put personal additions in
  `.claude/settings.local.json`, which is not committed.
- `.claude/agents/` holds five project subagents (product-manager,
  apple-ui-designer, swift-macos-engineer, code-reviewer, qa-tester); their
  descriptions say when to use each, and `docs/WORKFLOW.md` says how they
  work together and who owns which file.
- `.claude/rules/` holds rules that load only when matching files are
  touched: `network.md` (Immich), `apple-photos.md`, `ui-checks.md` (scripted
  launches) and `testing.md` (opt-in suites).

Work done before that workflow is recorded in `docs/UI_REDESIGN.md` and
`docs/archive/PHASE1_PLAN.md` … `PHASE6_PLAN.md`.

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
  render session, LUTs, `Masks/`: local adjustments, mask shapes,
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
  LUT browser (Import and Manage as pages), the preset manager.
- `Sources/PhotoImporter` — the standalone importer: the same import window
  with no library (copies only; presets and options in its own preferences).
- `Sources/PhotoCore/Commands` — the command registry (`CommandRegistry`: one
  `CommandSpec` per command with a parameter schema and a JSON handler) and
  `CommandLineInterface` (argv parsing and the output contract).
- `Sources/PhotoCLI` — `photocli`, a thin dispatcher over the registry
  (PhotoCore only, no AppKit or SwiftUI).
- `Sources/PhotoFixtures` — synthetic JPEG/HEIC and Bayer DNG writers, the
  `TestScene`s for goldens and references (tests, benchmarks), and
  `FakeImmichServer` and `FakePhotoLibrary`; PhotoApp links it too, except in
  release bundles (`RELEASE_BUNDLE=1`), so the debug script can start the fake
  server and publish to the fake library.
- `Sources/PhotoBench` — synthetic library generator and headless profiling.
- `Sources/StringCatalogCompiler` — `.xcstrings` to `.strings`/`.stringsdict`.
- `Sources/HelpBook` and `Sources/HelpBookCompiler` — `docs/USER_GUIDE.md` to
  the two Help Books (the library app's and the importer's), run as the
  `help-book` tool by `Scripts/build-app.sh`. The Help menu item is
  `HelpCommands` (`Sources/PhotoUI/Help/`); `HelpBookDeclaration`
  (`Sources/PhotoCore/Help/`) reads the bundle's book keys.
- `Support/AppIcon` — the app icon, both apps': `AppIcon.appiconset` (every size,
  already in the macOS icon shape), which `build-app.sh` turns into `AppIcon.icns`
  with `iconutil`; `AppIcon.svg` is its source and `IconComposer-layers` its layers.
- `Tests/PhotoCoreTests` — Swift Testing suites; `Goldens/` (16-bit PNGs read
  from the source tree) and `Reference/` (CPU implementations).
- `Tests/PhotoAppTests` — Swift Testing suites for the app's models
  (`LibraryModel`, `AdjustmentEditor`, `PublishModel`) on scratch libraries,
  with no window; `Support/` holds the harness (`ScratchLibrary`,
  `EventUndoManager`, the waits).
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
  pair) and are not written to XMP sidecars. LUTs are copied into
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
- **Network.** Only the library app contacts one kind of host, an Immich
  server the user adds, through PhotoCore `Remote/` and `RemoteHTTPSession`
  only (no other `URLSession`). Only allowlisted requests; nothing on the
  server is updated or deleted, and adding a request or write to the
  allowlist needs the owner's approval; the API key lives only in the
  Keychain and never in logs or output. `https://` by default (plain `http://`
  only to a local-network host after the user confirms); certificates are
  never trusted silently. The full rules are in `.claude/rules/network.md`.
- **Apple Photos.** Add-only: never read, change or delete anything in the
  Photos library. `SystemPhotoLibrary.swift` is the one file importing
  `Photos`. Access is asked for only when the person presses Publish. Tests
  and scripted launches use `FakePhotoLibrary`, never the real library. The
  full rules are in `.claude/rules/apple-photos.md`.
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
