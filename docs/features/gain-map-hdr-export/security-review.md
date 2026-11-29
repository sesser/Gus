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

## Second review, 2026-11-29: the XMP-only form

Date: 2026-11-29. `git diff cfbb2e5..2f7055e -- Sources`, read at 2f7055e:
the new `GainMapXMP.swift`, `GainMapAttachment.swift` (form detection and
`checkPicture`) and `ExportRenderer.swift` (the `gainMapSource` test hook). The
two parser files were also compiled on their own in a scratch folder (swiftc
6.4.2 at `-O`, which keeps bounds and overflow checks) and probed on this Mac
(macOS 27.2.1). Nothing in the worktree was built, run or changed except this
file. L1 above was fixed before this diff: the export is encoded in memory and
written once with `.withoutOverwriting` (`ExportRenderer.swift:242-252`).

### Verdict

No findings at High or Medium. One Low (L2): `XMLParser` drops a leading
U+FEFF from the names it reports, so a crafted packet can hide one attribute's
value from `GainMapXMP`, and that value is copied into the export. It is a hole
in AC19's check, not a path from a photo. Only Core Image writes the packet,
and nothing a photo or the library controls can make it write those bytes. The
parser setup is sound. No entity, document type or encoding switch gets
through, and 1.5 million mutated inputs caused no trap.

### Findings

#### L2. Low: a leading U+FEFF in an attribute name hides another attribute's value from the check

`Sources/PhotoCore/Export/GainMapXMP.swift:279-284` (`x:xmpmeta`) and
`:304-313` (`rdf:Description`), with the byte checks at `:85-96`.

Foundation's `XMLParser` turns the names and strings libxml2 reports into
`NSString`s, and that conversion drops a leading byte order mark. U+FEFF is a
legal first character of an XML name. So libxml2 sees `\u{FEFF}HDRToneMap:GainMapMax`
(the BOM written out here) as a separate attribute, but its key in the attribute dictionary is
`HDRToneMap:GainMapMax`. When two attributes share a key, the dictionary keeps
the first. In

`<rdf:Description rdf:about="" \u{FEFF}HDRToneMap:GainMapMax="1.5" HDRToneMap:GainMapMax="Pat Doe, 12 Shore Rd, Probetown">`

the reader sees only `1.5`. The second attribute is the real `GainMapMax`, and
its value can be any text up to the segment's size. `checkPicture` accepts the
packet, and the picture is appended unchanged. The same works for `x:xmptk`
and `rdf:about`. `XMLParser` reports no error, even with the BOM-named prefix
undeclared. Declaring that prefix, to the gain map namespace with a BOM in
front, makes the packet namespace-well-formed as well. The byte checks miss it:
U+FEFF is valid UTF-8, and the reader only ever sees the stripped string.

Reproduced: each of those three sources went through `GainMapAttachment.attach`,
and the text was in the export's bytes. ImageIO's XMP parser refuses such a
packet. A reader of the export would then find a gain map whose metadata
doesn't parse, and `strings` or a lenient reader would find the text.

Exploit path: none from outside today. The packet is the one Core Image writes
in its gain map picture, serialized by ImageIO, which puts no BOM inside a
packet and writes no duplicate attributes. A photo reaches Core Image only as
pixels and numbers, and the job tests show its metadata doesn't reach the gain
map picture. The hole matters only if a later macOS writes such bytes, or if
`GainMapXMP` is later used on a file from outside. Confidence: high that the
check can be bypassed (reproduced). Low that it can be reached.

Fix: refuse U+FEFF anywhere but the packet's first character and the standard
`begin="\u{FEFF}"` value (a byte search for `EF BB BF` with those two taken
out), with a refusal case. A stricter fix also closes code review C12 and the
whitespace channel below: refuse any byte above 0x7F outside those two places,
and any `&#` character reference. The packets the tests pin for 26.7.2 and
27.2.1 are plain ASCII.

### Checked and sound

- **Parser settings.** `XMLParser` runs with namespaces on and external
  entities off (`:97-100`). Before parsing, the packet is refused when it is
  longer than one segment (65,504 bytes after the identifier), not valid
  UTF-8, holds a NUL, has a declaration other than version 1.0 in UTF-8, or
  holds `<!` anywhere (`:83-96`). In that order the `<!` search sees what
  libxml2 parses. libxml2 leaves UTF-8 only for a UTF-16 or UTF-32 byte order
  mark (invalid UTF-8), NULs (refused), an EBCDIC signature (invalid UTF-8) or
  a declaration (only UTF-8 passes). Probes that were refused: a declaration
  after whitespace or after two BOMs, U+00A0 or a combining mark after `<?xml`,
  a combining mark on the declaration's closing quote, and `ENCODING=`. An
  undeclared entity reference reaches `resolveExternalEntityName` and is
  refused there. With no document type there is nothing to expand, so billion
  laughs can't happen, and nothing is fetched or read.
- **Budgets.** The size cap bounds all work. Depth is at most six frames, since
  an unexpected element anywhere ends the parse (5,000 nested elements are
  refused at the first). A list holds at most three items. The worst cases
  tried took 1 to 4 ms each: 4,000 namespace declarations, 64 KiB of
  whitespace, 10,000 character references, 2,000 empty descriptions.
- **No trap on hostile bytes.** The Swift code has no force unwrap and no
  unchecked arithmetic. The packet slice in `checkPicture`
  (`GainMapAttachment.swift:223-224`) lies inside the segment's checked payload,
  and `starts(with:)` checks the identifier fits first. A mutation fuzzer ran
  500,000 rounds with no trap. Each round fed a token-mutated packet and a
  byte-mutated packet to `GainMapXMP.read`, and a byte-mutated whole source to
  `attach`, plus slices with a non-zero start index. Nine tokens tried at every
  position of the packet found nothing accepted beyond L2 and the channels
  listed below.
- **Names.** `XMLParser` keeps namespace declarations out of the attribute
  dictionary and keys attributes by qualified name, as `resolve` assumes
  (checked). These were refused: `xml:lang`, `rdf:parseType`, an undeclared
  prefix, a prefix bound to another of the four namespaces, `rdf:li` outside a
  list, `rdf:Bag`, an attribute on `rdf:Seq`, a processing instruction inside
  the root, text after the root, and U+FFFF.
- **Form detection and bounds.** The index and picture reads are unchanged
  (first review). The XMP form needs no ISO segment on either side. The ISO
  form needs both, and `checkPicture` limits each form to its own description,
  its profile and the coding segments. In the XMP form `attach` appends an
  empty marker, and the offsets stay right because they count from the inserted
  index. `name(in:)` reads at most 40 bytes of a checked payload.
- **`HDRFault.gainMapSource`.** No shipped path can reach it. Only tests
  construct it. The debug script's `export hdrfail` sets only `.hdrFailed`,
  `.noUsableGainMap` or nil. `photocli export`, publishing, the export settings
  editor and PhotoBench build `ExportRenderer` without a fault. The case is
  `public` because the enum is. Its data still goes through
  `GainMapAttachment.attach`.

### Not findings: places a writer could hide data

These pass both forms' checks. Each one needs the writer of the gain map
picture to put the data there. Core Image writes none of them, and nothing a
photo controls reaches them. Together they show what AC19's check can promise:
it limits what Core Image may say, and it is not a sanitizer.

- **In the XMP packet:** namespace prefix names
  (`xmlns:Pat_Doe.Probetown-45.52N="http://ns.adobe.com/hdr-gain-map/1.0/"` is
  accepted, and so are 200 unused prefixes). Unicode spaces between elements
  and around values (Swift's `isWhitespace` and `.whitespacesAndNewlines` take
  U+00A0, U+2003, U+3000 and others that XML treats as text). The
  `AuxiliaryImageType` URN (`urn:PatDoe:Probetown:Oregon:beach:2026-11-29` is
  accepted). Digits in the numbers. Combining marks in the toolkit version (code
  review C12).
- **In the other segments:** the gain map picture's ICC profile, its
  quantization and Huffman tables (a quantization table redefined with text was
  accepted), the ISO segment's content (code review C11), and the index
  segment past its two entries.
- **After the first scan.** `JPEGSegments` stops at the first start-of-scan,
  and the picture is copied byte for byte. Each of these was attached with its
  text in the export, and ImageIO still found the gain map: a comment or an
  Exif APP1 before the final EOI, a comment between the scans of a progressive
  picture, and text after an inner EOI. This matters only for a writer that
  puts data there. Core Image's encoder writes its segments before a single
  baseline scan. If wanted: walk the entropy-coded data to the end, allow only
  `FF00`, restart markers and fill bytes, and refuse anything but one EOI as
  the picture's last two bytes.
- **Refusal reasons in the log.** `ExportRenderer.swift:249` logs the reason as
  public. Reasons now name namespace URIs and element names from the packet,
  and `name(in:)` quotes up to 40 printable characters of a segment, including
  a comment's text. Only Core Image's file reaches that line, and the photo
  then fails. Logging the reason as private would keep it out of shared logs.

### Not verified (no finding)

- **macOS 26.** This Mac writes the ISO form. The XMP-only path ran only on
  built packets, never on Core Image's own. Whether `XMLParser` strips the BOM
  the same way there was not checked; it is Foundation's string conversion, so
  it most likely does.
- **What Core Image copies.** `GainMap.receiving` sets the original's Apple
  maker data on the picture the HDR version is built from. Whether any release
  copies the properties of the pictures it is given into the gain map picture
  was not checked beyond the job tests.
- **Other readers.** ExifTool, browsers and other apps were not run against
  the probe files.
- The package was not built, and the repository's tests were not run. The
  probes compiled the two parser files on their own.

### L2 fix confirmed (a0bac7b)

2026-11-29. `git diff 84feeea..a0bac7b -- Sources Tests`, probed the same way
(the two parser files at a0bac7b compiled on their own). **L2 is fixed.**
`GainMapXMP.nonASCII` refuses any byte above 0x7F except a byte order mark as
the packet's first character or right after `<?xpacket begin="` (or `'`), and
any `&#`. It runs after the UTF-8 and NUL checks and before parsing.

- **The three bypasses are refused.** The `GainMapMax`, `rdf:about` and
  `x:xmptk` twins, and the form with the BOM-named prefix declared, all fail
  through `attach` as a non-ASCII byte at the BOM's offset.
- **The two exceptions hide nothing.** `<` can't appear in a start tag, an
  attribute value or text, and `<!` is refused, so the allowed BOM can only
  sit in processing instruction data. `XMLParser` reports that data whole,
  `isPacketWrapper` checks it exactly, and a PI inside the root is refused. A
  BOM inserted at every byte offset of a wrapped packet was accepted only at
  offset 0. Also refused: a second BOM after `begin="`, `begin = "` with spaces,
  the wrapper text inside a value, inside text, inside another PI and inside
  the root, and a character reference (an `&amp;#49;` spelling reads as the
  text `&#49;` and fails the value check).
- **Nothing else collides in ASCII.** Two prefixes bound to one namespace are
  refused as a repeat, and the same qualified name twice fails the parse.
  `isToolkitName` compares scalars now, and C11's 256-byte bound on the ISO
  segment holds at 256, 257 and 65,535 bytes.
- **No trap, and no byte outside the rule.** A fuzzer ran 300,000 rounds
  inserting BOMs, no-break and em spaces, U+0085, combining marks, emoji,
  `&#` forms and wrapper fragments. No input with a byte outside the rule was
  accepted, and nothing trapped.

Unchanged: the ASCII channels listed under "Not findings" (prefix names, the
URN, digits, spacing patterns, bytes after the first scan) still pass. As
before, each needs a writer that means to use it.

## Third review, 2026-11-29: the restart-marker table and the scan walk

Date: 2026-11-29. `git diff a0bac7b..1383ba8 -- Sources`, read at 1383ba8:
`GainMapAttachment.swift` (`checkPicture`, the new `checkRestartTable` and
`JPEGScan`). Probed the same way: the two parser files at 1383ba8 compiled on
their own (swiftc 6.4.2 at `-O`) with probes and a fuzzer, on this Mac (macOS
27.2.1), against Core Image's own `.hdrImage` files at 2000 × 1500, 4032 ×
3024, 400 × 8201 and 8000 × 6000, and synthetic scans. Other readers:
libjpeg-turbo 3.2.1 (`djpeg`) and ExifTool 13.55. Nothing in the worktree was
built, run or changed except this file.

### Verdict

No findings at any severity. The table check and the walk are bounded,
linear and trap-free on everything tried, and ImageIO's decode does not
depend on the table. The commit closes the three after-the-scan hiding
places this file listed. What still passes needs a writer that means to use
it, and Core Image writes none of it.

### Checked and sound

- **Bounds.** `JPEGScan.init` (`:473-518`) checks `scanStart` and 4 bytes
  before reading the scan header's length, the length against the data, and
  `next < count` before every marker byte. The one sum before a check
  (`scanStart + 4`) gets its value from `JPEGSegments`, so it is below the
  data's size. `checkRestartTable` (`:295-344`) reads the count only with 10
  bytes present. It compares the count with the marker count before
  `10 + 4 * count` (no overflow on 64-bit), and checks `count <= last.count`
  before indexing `last`. Every slice in the refusal messages lies within
  those checks. The table's payload slice (`:244-245`) is the segment's
  checked payload.
- **Time and memory.** Each byte is read once, and a run of fill bytes is
  skipped once. The kept offsets reach at most 2 × 16,384 during the walk
  (`:506`, trimmed in batches, so each is moved once) and 16,384 after it
  (`:474-476`). Measured: 120 MiB scans in 0.06 to 0.15 s (no FF, all
  `FF 00`, 42 and 63 million restart markers, one 120 MiB fill run, runs of
  4,095 fill bytes). The largest table a segment holds (65,533 bytes, 16,380
  entries) checks in under 0.1 ms. A refusal builds its message in under
  0.5 ms, at most about 340 characters. `attach` on Core Image's 8000 × 6000
  file (50 MiB) takes 34 ms. The walk adds one transient copy of the gain map
  picture, as the existing code makes. A Core Image picture can't reach the
  keep limit: a JPEG side is at most 65,535 pixels, and Core Image writes one
  restart interval per row of 8-pixel blocks, so at most 8,191 markers.
- **No trap and no wrong acceptance.** The fuzzer ran 500,000 rounds on four
  ImageIO-encoded gray pictures (5 to 149 restart markers), each with a table
  laid out as Core Image's. Each round made one to four edits: byte flips,
  deletions, length bytes, the table's count and entries, and inserted tokens
  (`FF`, `FF 00`, RSTs, EOI, SOS, COM, APP1, APP10, DNL, TEM, `FF FF`,
  `AROT`). Each round also called `JPEGScan` with an odd `scanStart`, and one
  round in four checked a random payload against a real scan. 62,673 sources
  were accepted. An independent re-walk passed every one: only stuffing,
  restart markers, fill bytes and one final EOI; entries equal to the last
  offsets; zero padding; the length bound. Nothing trapped.
- **What the table can say.** Its header is fixed, its entries follow from
  the scan, and its padding is zero. The writer chooses only the count (0 up
  to the marker count) and the payload's length (zeros after the entries, at
  most 30 bytes plus 4 per marker in all), a few bits each, like the digits
  in the XMP. The entries tell nothing the scan's bytes don't.
- **How other readers see it.** The walk splits the scan into tokens as
  libjpeg does: `FF 00` is a data byte, `FF FF` is fill, `FF xx` is a marker.
  One difference: libjpeg-turbo reads `FF FF 00` as a data byte, and the walk
  refuses it, which is the safe direction. ImageIO ignores the table's
  entries when decoding. Rotated, scrambled and zero-count tables gave the
  same auxiliary gain map data and the same picture, byte for byte, at 2000 ×
  1500 and 8000 × 6000. So no table the check accepts can make ImageIO see a
  different gain map from other readers.

### Writer-only hiding places: what this commit closes

Closed. Each was refused on Core Image's own 2000 × 1500 picture, and the
fuzzer's re-walk found none accepted:

- a comment or an Exif APP1 before the final EOI;
- a comment between scans (a second start-of-scan is refused);
- text after an inner EOI (the EOI must be the picture's last two bytes);
- also a comment between restart intervals, a DNL marker, and a second
  `AROT` table.

Still open. Core Image writes none of these. Its pictures at the three sizes
had no fill bytes, a start-of-scan length of 8 for one component, and
restart markers in order.

- **Text inside the coded data**, after an interval's last block and before
  its restart marker or the EOI. Accepted, with the text in the export once
  per interval (187 copies at 2000 × 1500), and nothing limits its size but
  the picture's. libjpeg-turbo decodes the same pixels and warns of
  "extraneous bytes". ImageIO's auxiliary gain map data is byte-identical.
  ImageIO's decode of the picture alone differs by at most 3 levels at 2000 ×
  1500 (another decode path). ExifTool warns of nothing. Closing it needs a
  Huffman decode of every interval, a larger parser for a writer-only
  channel. Not recommended.
- **Fill-byte counts**: any number of `FF` before each restart marker and
  before the EOI. Accepted and decoded identically everywhere, with no
  warning. A probe carried one byte of text per marker as counts. Cheap to
  close: refuse `FF FF` in the scan, and before header markers in
  `JPEGSegments`.
- **Restart numbers.** Markers out of order are accepted, at 3 bits each, and
  the gain map then decodes differently. Cheap to close: marker *k* must be
  `D0 + k mod 8`.
- **Header lengths.** The walk trusts the start-of-scan length, so text past
  its fields is skipped and carried. The same holds for the frame header and
  the restart interval, and for the quantization and Huffman segments (all
  probed). The code also accepts a second frame header (read, not probed).
  ImageIO and libjpeg-turbo refuse such a picture ("Bogus marker length"),
  so the export ships with the text and a gain map no reader decodes. A
  frame marker changed from `C0` to `C2` is accepted the same way. Cheap to
  close: require `Ls = 6 + 2·Ns`, `Lf = 8 + 3·Nf`, `Lr = 4` and one baseline
  frame. Or read the attached gain map back through ImageIO before writing,
  which catches this item but not the first two.
- Unchanged: the ICC profile, the quantization and Huffman tables, the ISO
  segment (at most 256 bytes), the index past its two entries, and the XMP's
  ASCII channels.

**Refusal reasons in the log.** They are still logged as public
(`ExportRenderer.swift:249`), and the new ones add hex. They hold up to 26
bytes of the table, 8 after a nonzero padding byte, 8 around an unexpected
marker in the scan (four characters of a comment's text, say), and marker
offsets. They are bounded and only ever Core Image's bytes. Logging the
reason as private remains the fix, if wanted.

### Not verified (no finding)

- macOS 26's Core Image: whether it writes the table, fill bytes or other
  restart intervals there.
- Whether another ImageIO decode path, or another release, uses the table's
  entries. Only the decodes these probes asked for were compared.
- A 150-million-pixel file from Core Image. Synthetic 120 MiB scans and Core
  Image's 48 MP file stood in.
- Readers other than ImageIO, libjpeg-turbo and ExifTool.
- The package was not built, and the repository's tests were not run.
