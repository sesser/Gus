# Export gain-map photos in HDR: security review

Date: 2026-11-28. Branch `feature/gain-map-hdr-export` (issue #286), `git diff
origin/develop...273e80c`, read at commit 273e80c. Static review only: nothing
was built, run or changed. The working tree had an uncommitted C3 fix in
`ExportRenderer.write` at review time; it moves the read out of the `do` but
keeps it, so L1 still applies to it.

## Verdict

No findings at High or Medium. One Low (L1): the HDR path re-reads its own
hidden file by path, and that read follows a symbolic link. The new JPEG and
Multi-Picture Format code is sound, and the inputs it parses never come
straight from an outside file. Master protection, `photocli export` and
publishing are unchanged in what they can write or send.

## Scope checks

- **No network, no subprocess, no new package.** The added Swift has no
  `URLSession`, `URLRequest`, `Process`, `posix_spawn`, `dlopen`, `try!` or
  unsafe pointer code. The only raw-memory call is `withUnsafeBytes(of:)` on a
  `UInt32` in `GainMapParts.patch`. `Package.swift` and `Scripts/` are
  unchanged.
- **What the parser reads.** `GainMapAttachment.attach` has one caller,
  `ExportRenderer.write` (`ExportRenderer.swift:234`). Its `base` is the file
  ImageIO just wrote from our `CGImage`. Its `source` is
  `CIContext.jpegRepresentation` output (`ExportRenderer.swift:151-155`). The
  master is read only through ImageIO and Core Image (`GainMap.read`,
  `CGImageSourceCopyPropertiesAtIndex`), never by this code.

## Findings

### L1. Low: the HDR path re-reads its hidden file by path, following a symbolic link

`Sources/PhotoCore/Export/ExportRenderer.swift:234`
(`GainMapAttachment.attach(base: Data(contentsOf: written), …)`), with the
writes at `:217`/`:229` (ImageIO) and `:241` (attached file) and the move at
`:251`/`:253`.

Before this branch, the hidden `.<name>.<UUID>.partial` file was only written
and then renamed into place. A rename moves a symbolic link without following
it. The HDR path also reads the file back by path after
`CGImageDestinationFinalize`, and `Data(contentsOf:)` follows a link.

Scenario: another local account (or another client of a shared folder) can
create and rename entries in the export destination, and the folder has no
sticky bit. That party watches the folder, sees the hidden file appear (its
name is random but listed), and while ImageIO encodes it, renames a symbolic
link over it. The link points to a JPEG the user can read and the other party
can't. The read follows the link. If the target parses (a baseline JPEG ending
in EOI with no MPF index, which most camera and editor JPEGs are), its bytes
plus the gain map are written to the second hidden file and moved into place
as the export, readable by others under the default umask. That copies a
private picture into the shared folder. The other party could already replace
the export itself, so only the read is new.

The preconditions are narrow: a second principal with write access to a
non-sticky destination folder, which isn't the default for folders made under
a home folder or `/Users/Shared`. Confidence: high that the path exists (read
from the code, not reproduced). Low that the setup occurs on this owner's
machine.

Fix: when attaching, have ImageIO write to memory
(`CGImageDestinationCreateWithData` into an `NSMutableData`), attach in memory,
and write the result once to the hidden name with `.withoutOverwriting`
(already O_EXCL, so it refuses a planted link). Then move it as today. This
also removes the second hidden file and settles code review C3, because
nothing is read back. A smaller fix is to read through a descriptor opened with
`O_NOFOLLOW` and check that it is a regular file.

## Checked and sound

- **Segment walker** (`GainMapAttachment.swift:204-230`). It needs SOI and 4
  bytes, and checks `at < count` before each marker byte and `at + 4 <= count`
  before a length. It refuses lengths under 2 and segments past the end. Each
  step advances at least 4 bytes, so the loop ends. It stops at the first SOS
  and never walks scan data. Standalone markers before the scan throw.
- **MPF index read** (`:88-150`). Every IFD read goes through `ByteReader`,
  which checks `offset >= 0` and `offset + 2 <= count`. The IFD and entry
  offsets go through `offset(_:_:within:)`, which uses
  `addingReportingOverflow` and needs 4 bytes in range. `entries + 32 <=
  segment.count` covers both 16-byte entries, so the reads at `entries + 20`
  and `+ 24` are in bounds. The gain map's start and size are checked against
  the whole source (`start + Int(size) <= data.count`, no overflow on 64-bit).
  `size >= 4` comes before the SOI and EOI test. The gain map picture must
  parse and carry an ISO 21496-1 segment. The directory loop is bounded by
  65535 entries.
- **Index patch and output** (`:56-70`, `:162-173`). The tooLarge check bounds
  `total + gainMap.count` by `UInt32.max` before any `UInt32(...)` conversion,
  so none can trap. `patch` re-checks `entriesOffset + 32` and indexes through
  `startIndex`. Offsets count from the inserted segment's TIFF header
  (`insertAt + 8`), and the primary size counts both inserted segments. The
  other offsets in the copied segment are relative to that segment, and
  nothing else in the base refers to absolute file positions (Exif thumbnail
  offsets are relative to APP1), so they stay valid.
- **Slices.** `Data` slices are re-based (`Data(source)`, `Data(data[range])`)
  or indexed through `startIndex` (`base`, `isAPP2(…in:)`), which matches the
  0-based offsets `JPEGSegments` records from `[UInt8](data)`.
- **Hostile metadata cannot inject or confuse segments.** `ExportMetadata.make`
  carries only the master's Exif, ExifAux, GPS, TIFF and IPTC dictionaries, by
  level. It carries no MakerApple, MPF or auxiliary data, and builds XMP from
  library fields. ImageIO writes these into APP1 and APP13 segments with their
  own lengths. The walker skips payloads by length and never looks inside one,
  so bytes like `FF D9` or `MPF\0` in a caption or Exif string are never read
  as structure. A base that does hold an MPF index is refused (`:47`). The
  failure is closed: `hdrFailed`, and no file is written.
- **Temporary files and cleanup** (`ExportRenderer.swift:204-255`). Both hidden
  names sit beside the target and carry a fresh UUID. The second is created
  with `.withoutOverwriting` (O_CREAT|O_EXCL: no overwrite, no following a
  planted link). Each path removes what it made: the first `defer` removes the
  ImageIO file, a failed write removes the attached file in its `catch`, and
  the second `defer` removes it after a failed move. Only a complete file is
  renamed or replaced into place. A crash can leave hidden `.partial` files
  (two on this path, one before), as before, and never touches a master.
- **Master protection** (`ExportJob.swift:198-229`). The masters, the
  content-hash check and the `ExportNaming` plan are computed before any
  render, as before. The HDR path writes to the same planned `url` with the
  same `replacing` flag. `writesHDR` needs JPEG (`HDRExportRule`), so the
  planned `.jpg` name matches what is written. HDR adds render time between the
  plan and the move, which widens an already-accepted window a little but adds
  no new way to replace a master.
- **`photocli export --settings`.** `hdr` decodes through the existing
  tolerant `value(_:_:)`. Merging a preset with overrides goes through the new
  hand-written `encode(to:)`, which keeps every key the synthesized one wrote.
  The new output (`hdr.files`) lists only paths the job wrote. There is no new
  argv-derived path and no catalog write.
- **Publishing.** `ItemContext` always passes `hdr: false`
  (`PublishJob.swift:682`). `pictureDigest` clears `hdr` (`:225`), and
  `firstRun` turns it off. A preset's `hdr: true` stays in the locally stored
  `remotePublishSettings` and never reaches a request: the upload body is
  still date, name and visibility. The new debug `publish preset apply` runs
  only under `--debug-script`. Nothing new is sent.
- **Fault injection.** `ExportRenderer.hdrFault` is set only by the debug
  script's `export hdrfail`. It throws before anything is written.

## Not verified (no finding)

- **What the gain map picture holds.** The picture is copied from Core Image's
  file byte for byte, its own segments included. The spike's dump of such a
  picture shows only APP2 ISO 21496-1, APP2 ICC, APP10 and the table segments,
  with no Exif, XMP or IPTC. No test checks this, though: AC8's read-back sees
  only the primary picture's metadata. A test at metadata None and No location,
  with a master that has GPS and the library fields set, asserting that the
  appended picture has no APP1 or APP13 segment, would make R8 hold for the
  whole file. Rejecting such segments in `GainMapParts` would also do it.
- **The master's headroom is used only after checking it exceeds 1.**
  `GainMap.read` (`GainMap.swift:82-83`) checks `> 1` but not `isFinite`, and
  the value goes into the file through `settingContentHeadroom`
  (`ExportRenderer.swift:154`). A hostile master could state an extreme
  headroom. The effect is limited to that photo's own HDR rendition (Core Image
  fails, which gives `hdrFailed`, or writes an extreme value), and the SDR base
  is unaffected. This is a robustness point and predates this branch (#282).
- **Logging.** `ExportRenderer.swift:236` logs `String(describing: error)` as
  public. With the read inside the `do`, a read error's description includes
  the hidden file's full path. That matches `ExportJob`'s existing public log
  of export names. The C3 fix in the working tree moves the read out, so the
  error goes to that existing log instead.
