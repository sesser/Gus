<p align="center">
  <img src="Support/AppIcon/AppIcon-1024.png" width="128" height="128" alt="Gus app icon">
</p>

<h1 align="center">Gus</h1>

<p align="center">
  A photo library and RAW editor for macOS, written in Swift.
</p>

<p align="center">
  <a href="docs/screenshots/gus-loupe-20261110.png"><img src="docs/screenshots/gus-loupe-20261110.png" alt="A RAW file in the loupe with the Adjust inspector open" width="100%"></a>
</p>

Gus catalogs photos where they already are and never changes them. Edits
are stored in the library as a list of steps and applied when a photo is
shown or exported, so the original file stays exactly as the camera wrote
it. It's a native Mac app (SwiftUI and AppKit, Core Image for rendering),
and it is still in development.

I built this with Claude. AI did the work, I did the orchestration.

## Download

Get the latest release, 0.4.0, from the
[releases page](https://github.com/sesser/Gus/releases/latest). It needs an
Apple silicon Mac (Intel Macs are not supported) with macOS 15 or later.

- `Gus-0.4.0.zip`: Gus, the photo library app.
- `Gus-Importer-0.4.0.zip`: Gus Importer, a separate, optional app that copies
  photos from a card or folder without a library. You don't need it to use Gus.

Unzip it and move the app to Applications.

**The app is unsigned.** It isn't signed with a Developer ID or notarized, so
macOS blocks it the first time. To open it:

1. Try to open the app, then dismiss the warning.
2. Open System Settings, then Privacy & Security, scroll to the message about
   the app and choose Open Anyway.

Or remove the quarantine flag in Terminal before the first launch (use the line
for each app you downloaded):

```bash
xattr -dr com.apple.quarantine "/Applications/Gus.app"
```

```bash
xattr -dr com.apple.quarantine "/Applications/Gus Importer.app"
```

## What works today

This list describes the latest code, on the `develop` branch, which can be
ahead of the latest release. The command-line tool, `photocli`, isn't part of
the download.

**Library and culling**

- Projects, albums, smart albums, keywords and a Dates tree
- Ratings, pick/reject flags and color labels from the keyboard, plus a
  full-screen review mode
- RAW+JPEG pairs shown as one photo; culling, keywords and albums apply to both
- Keyword suggestions from Apple's Vision framework, run on the Mac
- Photos on a disconnected drive stay in the library, with their previews,
  until the drive comes back
- MOV, MP4 and M4V videos, catalogued and played alongside photos
- See which videos are 4K, HD or SD right in the grid, and a video's
  resolution, frame rate, codecs and kind of HDR on the Info tab
- Trim the start and end off a video, to the frame, with the system's trim
  handles (⌘T) or I and O at the playhead. The original is never touched, and
  Undo, History and Duplicate work for videos too, so one clip can give two
  excerpts
- Give a video the look of your photos with a preset (its color and tone
  parts) or a LUT, on one clip or a whole selection. It plays and
  exports that way, and Show Original compares
- Keep, remove or turn down a video's own sound, and add one audio file, music
  or a voiceover, to replace it or play along with it. The added file starts
  and stops with the trim, and you hear it as it will be exported
- A film strip under the photo in the loupe, to see and click through the
  photos around it
- Compare two photos side by side in the loupe (S), with zoom and position
  linked; rate and flag the active one (A switches) to pick the better shot.
  A photo and its copy compare like any two photos; Duplicate is off while
  comparing
- Duplicate a photo to try another edit: the copy has its own edits, rating,
  keywords and albums, sits next to the original and can be removed alone
- Rename a project or an album in place, show photos or a project's folder in the
  Finder (⇧⌘R), and remove photos or a whole project from the library
  (⌘⌫ and Remove Project from Library). Removing changes the catalog only:
  your files and sidecars are never touched, and a removal can't be undone
- Gus keeps the newest five copies of your library's catalog, checked, made
  before an update changes it and about weekly when you open the app, and warns
  you if it finds the catalog damaged. The user guide says how to restore one in
  the Finder. They are on the same disk and don't hold your photos, so they
  don't replace Time Machine or another backup
- Built-in help in both apps: Help ▸ Gus Help (Help ▸ Gus Importer Help in the
  importer) opens the user guide in Help Viewer, one page per topic, and Help ▸
  Search finds its topics. It works offline and is English only
- An About window (app menu or Help, in both apps) with the version, the
  projects Gus stands on and what each gave it, a link to each, and Gus's own
  copyright and license. The full license texts open from it once the app
  bundles carry the license files (not yet: #172)

**Import**

- An import window for cards and folders, with naming templates and
  metadata presets
- Every copy is read back and checked by hash before the source can be deleted
- Copy a card or folder to a backup folder too, in the same import, in both
  apps. The backup is checked the same way, an original is deleted only when
  both copies are, and a summary says what was backed up and what it knows was
  not. It never says the card can be erased
- Drag a folder from Finder to add it in place as a project
- A standalone importer app for copying cards without a library
- Import from an Immich server: add a server (its address and an API key),
  browse its photos in the same import window by album or capture date, pick
  some and Gus copies the original files to your folder, checks each one
  against the server's checksum and adds it to the library as an ordinary
  photo. Photos you already imported from that server, or published to it, are
  marked and left unchecked. Importing the same album or All Photos again goes
  into the project of that name instead of making a second one (card and
  folder imports still make a new project each time). Importing only reads
  from the server and changes nothing on it, and Immich's own edits,
  favorites, tags and albums aren't brought over (a description and a star
  rating are, when yours are empty). Photos only: no videos, and a Live Photo
  comes as its still. The library app only, not the standalone importer

**Editing**

- At 100% and above, the photo's real pixels while you drag a slider, so
  fine detail can be judged without letting go
- Crop, rotate and straighten
- White balance, exposure, tone, clarity, vibrance and
  saturation, Auto Tone (one press sets Exposure, Highlights, Shadows,
  Whites and Blacks while holding the highlights, on one photo or a
  selection), a tone curve, a color mixer and color grading
- Put the sections of a photo's Adjust tab in the order you work in, in
  Settings ▸ Adjust or from a section heading's Reorder Sections…, without
  changing how photos look
- Black and white with film filters: turn the group on and pick Yellow,
  Orange, Red, Green or Blue (or mix the five sliders) to say how colors turn
  into grays, as a colored filter on the lens did. It applies to the whole
  photo, not to a mask
- Sharpening, noise reduction, vignette, grain and LUTs (`.cube`)
- A sharpening map that shows where sharpening goes and where Masking holds
  it back
- Optional machine learning noise reduction for raw files, run on the Mac
  (macOS 27 or later, for cameras Apple's raw decoder supports)
- Color fringe removal: pick a purple or green fringe from the photo, with a
  pixel magnifier showing the exact pixel and its values, or choose one from a
  short list, and it turns gray along high-contrast edges. Red/cyan and
  blue/yellow edges toward the corners are measured and corrected automatically.
- Lens distortion and lens vignetting: set them by hand on any photo, or let
  Auto read the camera's own table from the file (Fujifilm raws and DNGs
  that carry one). Auto does nothing where macOS or Fujifilm's built-in table
  already corrected the photo, so it never corrects twice. If a photo has
  spots or masks, Gus asks before a change moves them
- Masks: linear and radial gradients, a brush, and luminance and color
  ranges, combined by adding, subtracting or intersecting. Each mask
  carries its own exposure, tone, white balance, presence and sharpening.
- Subject, People and Background masks: Gus finds the subject or the people
  (up to four) in a photo on the Mac, and you adjust them or everything else
  like any other mask. The result is stored with the photo and is not
  recomputed unless you choose Update Detection. People can pick out
  something that isn't a person
- Camera masks: on an iPhone Portrait photo (HEIC or JPEG), add a mask from
  what the camera itself recorded: Portrait Subject, Skin, Hair, Teeth or
  Glasses (From the Camera in the mask pull-downs). They combine and edit like
  any other mask and follow crop and straighten. Photos without that data
  (other cameras, raws) show nothing new. Nothing is stored in the library and
  nothing is recomputed: Gus reads the data from the original each time, so a
  mask on a photo whose disk is disconnected selects nothing until it is back
- Spot healing and cloning: click a dust spot or blemish and Gus fills it
  from a clean patch nearby, chosen for you; drag the source if you want
  another, switch a spot between Heal and Clone, and set its size, feather
  and opacity. Spots stay on the same picture content when you crop or
  rotate, can be turned off to compare, and are left out of presets (Copy
  Adjustments can carry them to photos of the same size; at most 100 per
  photo; many spots slow the loupe down)
- A History panel in the loupe's inspector lists a photo's saved edits and
  keeps them across restarts; click an earlier entry to go back to it, and
  undo that if you change your mind
- RAW files from the same camera come out the same whatever you looked at
  before them: no more smeared left and right edges on some photos
- Raw files macOS can't decode (some Fujifilm X-E3 files on macOS 27.2) now
  show up and can be edited and exported. They get the same White Balance as
  any raw (the nine modes, Kelvin, Tint and Auto) and a built-in profile and
  baseline look measured against macOS's, so an unedited one comes out close
  to a raw macOS decodes. A Kelvin value can read a little differently
  between the two decoders for the same camera (Fujifilm X-T3 files read
  14% to 30% lower). For Fujifilm files Gus uses the camera's own frame and
  the lens corrections stored in the file (distortion, color fringing, corner
  shading)
- Those raws now open fast: Gus demosaics them on the GPU with its own code
  (an X-E3 file is ready at 100% in about 0.6 s, where LibRaw's own took
  about 8 s) and applies a fixed, light color noise cleanup, so there is no
  control for it. Detail is a little softer than LibRaw's on a few files. If
  the GPU can't do it, Gus falls back to LibRaw and says so in the log
- Presets show as a compact list of names (the default) or as thumbnails, with
  a switch at the right of the Presets buttons; hovering a preset previews it
  on the photo in either view, and Gus remembers your choice
- Copy Adjustments (⇧⌘C) asks what to copy: a check box per heading and group
  (Crop & Straighten, Spots and the Lens groups start unchecked, the groups the
  photo has not changed are marked "No changes"), and Paste Adjustments (⇧⌘V)
  changes only what was copied, in one undo step. Masks are never copied.
  Spots paste only onto photos of the same size
- Before/after, copy and paste, and presets, including import of Lightroom
  presets (`.lrtemplate`, `.xmp`, `.dng`) and Luminar preset packs (`.lnpc`,
  several at once) with a report of anything that doesn't carry over. Luminar's
  conversion is approximate, and the report says where
- HDR display of HDR sources (floating-point DNG, HLG and PQ) on EDR screens.
  HLG photos can still change brightness when you let go of a slider (#283)
- See and edit gain-map photos (most iPhone HEIC and JPEG photos, and Ultra
  HDR JPEGs) in HDR, on macOS 26 or later: check HDR at the top of the Adjust
  tab, photo by photo. It's off until you do. Every adjustment works, the
  picture stays as it looked while you dragged, the histogram shows the light
  above white, and the loupe says which version is on screen and why when it
  can't show HDR. A screen that allows less than the photo needs gets it fitted
  to the screen. Thumbnails are always standard range, and so are exports unless
  you turn on Include HDR
- Merge to HDR (⇧⌘L): select two to nine photos of one scene (all raws, or
  all JPEG, HEIC, TIFF or PNG) and Gus merges them into one new, tone-mapped
  photo, a 16-bit TIFF or a DNG, saved next to the frame you choose as the
  reference and added to the library with that frame's details. The sheet
  shows the frames; click one to make it the reference, which also decides
  what is aligned to and which frame wins where something moved. Auto-align
  and De-ghost are check boxes (on by default): a person who walked through the
  scene shows once, not as a ghost. This is the one thing Gus writes into your
  folders, always a new file with a numbered name: no original is ever opened
  for writing or replaced, and Undo takes the photo out of the library and
  leaves the file. Merging JPEGs works but is rougher than raws, because the
  camera's own tone curve isn't undone. Merges of the same frames are
  separate photos. In very dark areas of a wide bracket the reference's noise
  can still be read as movement

**Metadata and export**

- Ratings, keywords and IPTC fields are written to XMP sidecars. If another
  app has changed a sidecar, Gus shows the difference instead of overwriting it.
- Export to JPEG or 8/16-bit TIFF in sRGB, Display P3, Adobe RGB or ProPhoto
  RGB, with resizing, output sharpening, templated file names, a choice of
  metadata, an optional watermark and saved presets. Export never replaces an
  original that's in your library, even when you choose Replace: the new file
  gets a numbered name instead (`IMG_1-2.jpg`)
- Export videos, trimmed or not, alone or with photos: MOV or MP4, H.264 or
  H.265, at the original size, 4K, 1080p or 720p. The output is always standard
  range, HDR clips included. MOV is the default; an MP4 keeps no keywords or
  camera model (made on macOS 26, no software name either), some apps date it by
  the export, and imported back into Gus it keeps its capture date but has no
  location. A video export can crash or hang while the Mac is busy (#376)
- Export a gain-map photo's HDR edit (macOS 26 or later): turn on Include HDR,
  and each photo with HDR on is written as a JPEG (sRGB or Display P3) that
  shows in HDR in viewers that support gain maps and as the ordinary export
  elsewhere. On macOS releases that write no ISO 21496-1 gain map (seen on
  macOS 26), the file uses an older description of it, and apps outside Apple's
  may show only the ordinary picture (untested). A photo that can't be written
  in HDR is reported as failed, never quietly written without it. Apple's apps
  may not show some IPTC fields that
  came from the original, such as place names and headline, though they are in
  the file
- Publish to an Immich server (File ▸ Publish…, ⌥⌘E): selected photos go up
  with their edits, as Export would write them (always standard range, no
  videos), optionally into an album or the archive, each stacked on top of its
  original there: the photo you imported from that server, or one in an Immich
  external library found through a list of which of your folders is which
  server path. Check Originals says beforehand which have one. Publishing a
  photo again asks whether to skip it or add a new copy (which can add a
  second copy of an unchanged photo, #302), and Retry Failed finishes what a
  run left undone until you quit. An upload cut off by a crash, a quit or a
  lost connection is looked for on the server first and not sent again if it is
  there; that copy stays as first sent, location included, even if you have
  since chosen to leave location out. It is one way, not a sync
- An Immich share link for what you publish: turn on Create share link for a
  run and it ends with a link to the album (every photo in it) or, without an
  album, to the run's photos. When the run ends the results open by
  themselves, and Copy Link there puts the link on the clipboard. View only
  at first; you can show metadata, allow downloads, set an expiry and a
  password. Each run makes a new link, and Gus never stores the link or the
  password, never changes or removes a link (do that in Immich), and says when
  a link works only on your local network
- Publish to Apple Photos (the same File ▸ Publish…): choose Apple Photos as
  the destination and the selected photos are added to your Photos library as
  new photos, rendered as Export would write them (always standard range, no
  videos). macOS asks for permission the first time you publish, and Gus asks
  only to add: it never reads, changes or deletes anything already in Photos,
  and makes no albums. Publishing a photo again asks whether to skip it or add
  a new copy, going by Gus's own records of what it published (it can't tell
  whether you have since deleted the photo in Photos). Stop waits up to 10
  seconds for the photo being added; one whose answer comes later may land in
  Photos with no record, and a later publish adds it again. With Copyright and
  contact only, or None, Gus sets the photo's date in Photos from its capture
  date. If iCloud Photos is on, published photos go to iCloud
- ExifTool is used for metadata when it's installed, ImageIO otherwise

**Command line**

`photocli` renders photos, queries a library with smart-album rules, changes
adjustments, ratings, flags and labels, adds masks (including Subject, People
and Background, and the camera's Portrait Subject, Skin, Hair, Teeth and
Glasses), exports photos (not videos) and merges brackets to HDR (`merge`, with
`--reference`, `--no-align` and `--no-deghost`), and lists and restores catalog
backups (`backup list`, `backup restore`). Every command
prints JSON. It can read a library at any time, but only writes to one the
app doesn't have open.

**Development**

- A test copy of the app (another bundle identifier, `swift run`, or a
  scripted launch) won't open your library unless it's given
  `--library-root <folder>`; it says why and quits

**Privacy and network**

Gus does its analysis (keyword suggestions, subject masks) on the Mac and has
no telemetry. The one thing it contacts over a network is an Immich server you
add yourself, and only that server. It sends the API key (kept in the macOS
Keychain, nowhere else) and read requests, which include, when it looks for
originals, the server paths your folder list gives. Only when you publish does
it also send the rendered photos, create an album, add photos to one and stack
them on their originals, and, only when you turn it on, create a share link
(reading the server's public settings, without the key, for the link's
address). It never reads, changes or removes a share link, and never sends a
request that updates or deletes anything on the server, though creating a stack makes Immich replace the stack
the original was in, and photos of that stack sitting in Immich's trash can
drop out of it. Publishing to Apple Photos stays on the Mac: it sends nothing over a
network, and only the library app (not the importer or `photocli`) can reach Photos. A server must use `https://`; plain `http://` is allowed only
on your local network and only after Gus tells you the key and photos cross
the network unencrypted and you confirm. A certificate macOS doesn't trust is
never accepted silently: you see its fingerprint and may trust that one
certificate for that server, and Gus refuses it if it changes. There is no
switch to turn certificate checking off. A copy of a library shares its saved
server keys with the original, so changing a server's address or key in one can
send the new key to the old address from the other (#303). The About window and
the standalone importer contact nothing.

## Not there yet

Removing larger objects (a remove brush) and automatic dust detection,
automatic lens corrections from other makers' tables (Sony, Panasonic,
Olympus) and lens profiles, DNG
export of your own photos (only an HDR merge can write a DNG), recovering a
camera's tone curve for JPEG merges, sky and named-object masks, hand-made and
burst stacks, panorama merge, finding photos of a person, black and white for
part of a photo (through a mask), mapping of Lightroom black and white settings
on import, hierarchical keywords, importing straight from a camera over USB,
importing from or publishing to servers
other than Immich, albums in Apple Photos or replacing a photo there, finding
what you've published or changed since (#298), publishing videos or HDR,
publishing from `photocli`, importing videos or edits from Immich, HDR export
as HEIC or TIFF, HDR export of HLG, PQ and floating-point DNG photos (#314), a
control for how strong a gain-map photo's HDR is, help in other languages, and
help buttons that open a topic from a window.

Gus is not a video editor and isn't meant to become one, and MKV or AV1 export
isn't planned. Metadata is never written into original files; it goes to XMP
sidecars.

## Requirements

- macOS 15 or later on Apple Silicon. Development and testing happen on the
  newest macOS. VoiceOver, macOS 15 and macOS 26 are largely untested by a
  person, but should work in theory.
- To build from source, Xcode 26 or later (the code needs the macOS 26 SDK;
  26.3 is the oldest it's tested with).
- Optional: [ExifTool](https://exiftool.org) on `PATH` or in `/opt/homebrew/bin`

## Building

```bash
git clone git@github.com:sesser/Gus.git
```

```bash
cd Gus
```

```bash
Scripts/build-app.sh
```

```bash
open build/*.app
```

`Scripts/build-app.sh` builds an optimized `.app` in `build/` and signs it ad
hoc. `Scripts/build-app.sh importer` builds the standalone importer, `all`
builds both, and `CONFIGURATION=debug` gives a debug build. This is the
development bundle, with the `--debug-script` checks. The released apps are
built with `RELEASE_BUNDLE=1 Scripts/build-app.sh all`, which leaves out the
debug script, the fake Immich server and the fake Photos library (a release
bundle given `--debug-script` says so and quits);
`Scripts/package-release.sh` packages only those. To sign with a
code-signing identity from your keychain instead, set `SIGNING_IDENTITY` to its
name (`SIGNING_IDENTITY="<name>" Scripts/build-app.sh`); the build fails if that
identity isn't there. An ad hoc rebuild can lose the permission macOS gave the
app for Photos; a stable identity keeps it.

To build and run the tests without making a bundle:

```bash
swift build
```

```bash
swift test
```

To have the tests run before each push that changes code, install the pre-push
hook once per clone:

```bash
Scripts/install-hooks.sh
```

It runs `swift test` twice, with your selected Xcode and then with Xcode 26.3,
then builds for Intel (as CodeQL does),
then builds the app bundle and runs the scripted app checks (below; skipped
with a message when there is no window server session, such as an SSH login),
and stops the push if Xcode 26.3 isn't at `/Applications/Xcode_26.3.app`
(`PRE_PUSH_XCODE26` names another place; `git push --no-verify` skips the
hook). The app checks add about 2 to 3 minutes to a push, most of it the
optimized build. CI builds and tests every push to `develop` and `master` and
pull requests from other people, and compiles the release variant there too. It
skips my own pull requests, which the hook has already tested.

`Scripts/test-app.sh` runs the app checks on their own: ten scripted scenarios
(launch, checks, culling, editor, refusal, export, failedsave, addfolder, backup,
sections) against a scratch copy of the bundle and scratch libraries, in about a
minute. It never opens your library. `--bundle PATH` checks a development bundle you already built (a release
bundle has no debug script), `--keep` keeps the scratch files, and scenario names
run just those, in the order given.

The build also turns `docs/USER_GUIDE.md` into each bundle's Help Book
(`Help.help` in `Contents/Resources`) and needs `/usr/bin/hiutil`, which macOS
provides; it fails with a message if the guide can't be turned into a book. A
change to the guide changes what ships. After a rebuild that keeps the same
version, Help Viewer may keep showing the old pages until its cache is cleared.

`swift run photocli help` lists the command-line tool's commands. GRDB is
the only package dependency. LibRaw 0.22.3 is vendored in `Sources/CLibRaw`
under the LGPL 2.1 (see `THIRD_PARTY_NOTICES.md`) and decodes raw files the
macOS raw decoder can't.

## Documentation

- [User guide](docs/USER_GUIDE.md)
- [Roadmap](docs/roadmap.md): what's planned and what was dropped
  ([closed issues](https://github.com/sesser/Gus/issues?q=is%3Aissue+is%3Aclosed)
  are the record of what shipped)
- [Scope](docs/SCOPE.md): each feature in detail, with its known limits
- [Workflow](docs/WORKFLOW.md): how a feature goes from idea to merge
- [Profiling](docs/PROFILING.md)
- Earlier design notes, from before the workflow: one per phase of work in
  [docs/archive](docs/archive), and the UI redesign in
  [docs/UI_REDESIGN.md](docs/UI_REDESIGN.md)

## Repository layout

| Path | Contents |
|---|---|
| `Sources/PhotoCore` | Catalog (GRDB), import, metadata, edits, masks and rendering, camera color (`CameraColor/`), presets, previews, video (`Video/`), sidecars, export, server connections for Immich import and publishing (`Remote/`), publishing to Apple Photos (`PhotoLibrary/`), the Help Book declaration (`Help/`) |
| `Sources/PhotoUI` | UI shared by both apps: the import window, the About window, the Help menu item (`Help/`), grid pieces, palette, String Catalog |
| `Sources/PhotoApp` | The library app: window and toolbar, grid, loupe, inspector, sidebar, sheets |
| `Sources/PhotoImporter` | The standalone importer |
| `Sources/PhotoCLI` | `photocli` |
| `Sources/CLibRaw` | LibRaw's source, vendored and built by `Package.swift`; never edited |
| `Sources/PhotoFixtures` | Synthetic JPEG, HEIC and DNG files and a fake Immich server and a fake Photos library, for tests and benchmarks (the library app also links it in development builds, so its debug script can start the fakes) |
| `Sources/PhotoBench` | Synthetic library generator (`--brackets` makes HDR merge series), test scene files and profiling, `photobench merge` and `photobench mattes` (synthetic Portrait photos with camera mattes) included (`photobench`) |
| `Sources/StringCatalogCompiler` | Compiles the String Catalog for the build script |
| `Sources/HelpBook`, `Sources/HelpBookCompiler` | Turn `docs/USER_GUIDE.md` into the two Help Books (`help-book`, run by the build script) |
| `Support/AppIcon` | The app icon: the `.appiconset` the build script turns into `AppIcon.icns`, its SVG source and the layers for Icon Composer |
| `Tests/PhotoCoreTests` | Tests, golden images and CPU reference implementations |
| `Tests/PhotoAppTests` | Model tests for the library app: culling and undo, the editor, publishing to a fake Photos library (`swift test --filter PhotoAppTests` runs only these) |
| `Branding.xcconfig` | Product name and identifiers (see [RENAMING.md](RENAMING.md)) |

## Branches

`develop` has the latest work. `master` holds releases, each tagged with its
version.

## License

Copyright © 2026 Randy Sesser.

Gus is free software: you can redistribute it and/or modify it under the terms
of the [GNU General Public License, version 3](LICENSE) or (at your option) any
later version. It is distributed in the hope that it will be useful, but
without any warranty; see the license for details.

The vendored LibRaw is included under the GNU Lesser General Public License,
version 2.1; see `THIRD_PARTY_NOTICES.md`.

## Credits

Gus stands on other people's work, and says so:

- **LibRaw** decodes the raws macOS can't (see above).
- **darktable** showed how to apply the lens corrections Fujifilm stores in its
  raw files (distortion, lateral colour, vignetting): Gus's version was written
  in Swift and Metal after reading how darktable does it, with nothing copied,
  and is checked against the camera's own JPEG. See `THIRD_PARTY_NOTICES.md`.
- **LightCraft** for the brush and colour-range mask math (same file).
- **GRDB** for the catalog (MIT; its notice is in `THIRD_PARTY_NOTICES.md`).
- **ExifTool** reads metadata when it is installed; it is not part of Gus.
