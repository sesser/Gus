Issue: #286 · Complexity: Hard

# Export gain-map photos in HDR: implementation status

Owner: swift-macos-engineer. Branch `feature/gain-map-hdr-export`, from
`develop` at ce5aaa2 (plus the roadmap move d430fc3, the design b45f367 and the
docs-only merge 5563f3b that brought in spike #311's
`docs/features/gain-map-hdr-writing/spike.md`).
Spec: the PRD (issue #286's body, approved and revised 2026-11-28 for RI-1 to
RI-4), the owner's ruling on RI-E1 below, and `design.md`.

**State: Done** (2026-11-29, step 7: RI-E4 built as ruled, code review C13
fixed; CI run 46320101992's one failure, a `noUsableGainMap` on macOS 26.7.2,
is unexplained and now explains itself on its next occurrence; see **Step 7**
below). No open Requirements issue.
Before that: Done (2026-11-29, after QA's fourth pass: Q9, a blocker, and Q10
fixed; see **Step 6** below), with RI-E4 open.
Before that: Done (2026-11-29, after the second security review's L2 and the
eighth code review's C11 and C12; see **Step 5** below). CI run 46311290885
(2f7055e, macOS 26.7.2) was green, but from 2f7055e to a0bac7b every HDR
export of a picture of 3,000,000 pixels or more failed on macOS 27.2.1 (Q9).
Before that: Done (2026-11-29, after the seventh code review's C9 and C10 and
the product manager's ruling that AC19 is enforced in the ISO form too; see
**Step 4** below). CI run 46308386047 (54514a6, macOS 26.7.2): the XMP-only
export works; its 28 issues were all `added ["Headroom"]`, which the owner
accepted under O3 the same day (step 4, last item).
Before that: Done (2026-11-29, ruling 17 built: where Core Image writes no ISO
21496-1 data the export carries its XMP gain-map metadata; see **CI failure on
macOS 26** below, steps 2 and 3).
Before that: In progress (2026-11-29): CI on macOS 26 failed every HDR export.
Before that: **Done** (2026-11-29, after
the fifth code review's nit C8, a test
comment only; see **Code review, fifth pass**). Before that: Done (2026-11-29,
after the owner ruled QA's Q7: AC8's test and the
user guide brought up to the revised AC8, tests and docs only; see **QA
findings, second pass**). Before that: Done (2026-11-28, after the third code
review pass's nits C5 to C7 were fixed; see **Code review, third pass**), and
Done after the
owner ruled RI-E3 option (a): AC8 tested as ruled, the user guide says it; see
**RI-E3** and the AC8 row.
Before that: Done except AC8, Blocked on RI-E3, after QA at 5a20e94 (Q2 to Q5
fixed, Q1 was RI-E3, Q6 is #316 and the fixtures it weakened were replaced; see
**QA findings**); and Done after the first code review and the security review
(see **Code review, first pass, and security review**). Every criterion is
built and tested except AC15 and AC18, the owner's by-eye checks (steps under
**For the owner**).

States: Not started · In progress · Done · Blocked · Deferred.

## CI failure on macOS 26 (PR #319, run 46300911569)

Job "Build and test (macos-26)", runner macOS 26.7.2, Xcode 26.3: 1712 tests,
76 issues, all in the three HDR export suites. Every one traces to one cause:
`GainMapAttachmentTests` (2 issues) throw `malformedSource("no ISO 21496-1
version marker")` on Core Image's `.hdrImage` JPEG, and the other 74 are
`hdrFailed` from the same attach or what follows from it (empty
`writtenInHDR`, failures listing `hdrFailed`, photocli's `written` 0). No
other cause in the log; the XMP pins of `qa.md`'s "Watch on CI" never ran (the
exports failed first). That JPEG still has an MPF index there
(`corruptedIndexIsRefused` passed), and reading gain maps works on 26 (the
#282 suites passed). So as built the feature writes no HDR file on macOS 26.

Step 1, ruling out the toolchain (2026-11-29): `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
swift test --scratch-path .build-xcode26.3 --filter GainMapAttachmentTests`
passes here (macOS 27.2.1; the test binary records SDK 26.2, as CI's), and the
diagnostic below prints byte-for-byte the same under both toolchains. The
difference is the OS's Core Image or ImageIO.

A temporary diagnostic (`TemporaryGainMapWriteDiagnosticTests.swift`, commit
55289f4) printed, from synthetic files only, every segment of Core Image's
`.hdrImage` JPEG (made as the export makes it, per original kind) and of its
gain map picture, the MPF entries, the XMP, what ImageIO and Core Image read
back, and alternatives. It recorded no expectations and is deleted in step 3.

Step 2, what macOS 26.7.2 writes (CI run 46304172577, the diagnostic; compared
with its output here on 27.2.1):

- Core Image's `.hdrImage` JPEG, for every original kind (ISO only, Apple's
  map only as HEIC and as JPEG, both maps) and for the flat test picture of
  `GainMapAttachmentTests`: primary picture APP0 JFIF (ending "AMPF", as on
  27.2.1), APP1 Exif, APP2 MPF (90 bytes, two entries, big-endian, as on
  27.2.1), APP2 color profile; **no** ISO 21496-1 version marker. Gain map
  picture: one APP1 XMP packet (1189 bytes) with the nine
  `http://ns.adobe.com/hdr-gain-map/1.0/` parameters (Version, GainMapMin,
  GainMapMax, Gamma, OffsetSDR, OffsetHDR, BaseHeadroom, AlternateHeadroom,
  BaseRenditionIsHDR) and Apple's three `http://ns.apple.com/pixeldatainfo/1.0/`
  tags (AuxiliaryImageType `urn:com:apple:photo:2020:aux:hdrgainmap`,
  NativeFormat and StoredFormat 1278226488), an APP2 color profile (13318
  bytes), then its coding segments; **no** ISO metadata. On 27.2.1 the same
  call writes a 36-byte marker in the primary and, in the gain map picture, a
  93-byte ISO 21496-1 segment and a color profile, and no XMP.
- macOS 26.7.2 reads Core Image's file back with both an ISO and an Apple
  gain map (ImageIO derives both from the XMP) and the stated headroom (2,
  2.35352, 4 for the kinds above), and reports a top-level `Headroom` property
  27.2.1 does not.
- Every other JPEG writing tried that wrote a gain map wrote the same form
  there (a HEIF from Core Image held ISO data; not a format the export
  writes): Core Image without the
  headroom tag, with an RGB map, another quality, sRGB,
  `writeJPEGRepresentation`; ImageIO's auxiliary-data writes (path A; their
  HDR and SDR readings within 0.0016 stops of the intended pictures); ImageIO's
  HDR encode requests (wrong by 0.10 and 0.50 stops, or nothing written). Core
  Image's file with a version marker we insert reads back, but our code then
  found no ISO metadata in the gain map picture: the marker alone is not the
  ISO form.
- Not measured there: the file our code assembles from Core Image's (path B
  in the XMP-only form). Only CI shows that (step 3).

**Ruling 17** (owner, 2026-11-29, "C. Just accept the xmp only"; the PRD
revised the same day: R2, R8, AC2, AC19 new, AC15 and AC18 scoped, O1 to O5
at their defaults): where macOS writes no ISO 21496-1 gain map the export
carries the XMP gain-map metadata macOS writes in the gain map picture, with no
ISO data. Where it writes ISO, the file must hold it, as before.

Step 3, the change (2026-11-29):

- `GainMapAttachment` / `GainMapParts` decide by the content of Core Image's
  file, never the system's version. Any ISO 21496-1 segment in the primary
  picture or the gain map picture: the ISO form, exactly as before (both
  halves required, the marker at most 256 bytes; the output is byte for byte
  what it was, and nothing more is checked in that form; step 4 adds AC19's
  segment rule there). Neither: the XMP-only
  form, attached with the index and the gain map picture and no marker
  (`GainMapParts.form`, `versionMarker` empty). Part of the ISO data, or
  neither ISO nor valid XMP, refuses the source (O4's default: the photo fails
  with `hdrFailed` under R11, nothing written).
- AC19 enforced in the product, XMP-only form: the gain map picture may hold
  exactly one XMP packet, color profile segments, and the segments that code
  its pixels (SOFn, DHT, DAC, DQT, DRI); any other segment (Exif, IPTC, JFIF,
  another APPn, a comment, extended XMP, a second packet) refuses the source.
  The packet (`GainMapXMP`, new) is read with Foundation's `XMLParser`
  (namespaces processed, external entities off), after refusing any `<!`
  (document type, entity, comment, CDATA), at most one segment long. It may
  declare only the XMP wrapper, RDF and the two namespaces above; hold only
  AC19's twelve properties (as elements or attributes of `rdf:Description`,
  each once; a channel list of at most three for the five per-channel
  parameters); values by form only (decimal numbers, 0/1/True/False, an
  unsigned 32-bit code, a `urn:` of letters, digits and `:._-`), so no text can
  ride in a value; `rdf:about` empty; the wrapper's `x:xmptk` (the toolkit
  name, not a property) and the `xpacket` instructions outside it. It must
  hold Version, GainMapMax and AlternateHeadroom (without them there is no map
  to apply). Anything else refuses the source, as the PRD's "Any other property
  or namespace fails" says.
- The temporary diagnostic is deleted.
- Tests: `GainMapFormTests` (new) builds both forms and every refusal byte by
  byte (an ImageIO JPEG of a flat color, fixed segments, macOS 26.7.2's packet
  as CI printed it, which is whitespace collapsed, not verbatim: code review
  C10, step 4), so the XMP-only path runs on any Mac; deterministic by
  construction (fixed inputs, no timing, randomness or shared state). The
  existing tests now expect the form this Mac's Core Image writes (AC2, AC19
  rows below), ISO kept strict on macOS 27 or later; their failure messages
  name the file's segments.

Step 4, the seventh code review (C9, C10) and AC19 in the ISO form
(2026-11-29; the product manager's ruling of the same day, R8 and AC19
revised):

- **C10, the packet the tests use.** CI run 46308386047 (54514a6, macOS
  26.7.2) is the first parse of the real bytes: Core Image's packet was
  accepted and the XMP-only export works there (the coordinator's reading of
  the log; its 28 issues are all `added ["Headroom"]`, O3). So the 2 bytes the
  reviewer could not explain (1,158 real against 1,156 for ImageIO's indented
  form here) are something 54514a6's reader accepts: not a NUL (refused by
  `XMLParser`), so most likely whitespace. Their exact value is still not
  known here. The constant is now `macOS26CollapsedPacket`, documented as
  whitespace collapsed (1,005 bytes, pinned). `macOS27IndentedPacket` is
  ImageIO's serialization of the same twelve properties on 27.2.1, byte for
  byte (1,156 bytes, pinned; the same form ImageIO writes in the gain map
  picture of its own Apple gain map JPEG here), and
  `acceptsTheGainMapsOwnDescription` also feeds `GainMapXMP` whatever this
  Mac's ImageIO serializes for those properties, so on CI it reads macOS 26's
  serialization. Accepted besides: CR LF and tab whitespace, extra trailing
  line breaks, a leading UTF-8 byte order mark, a UTF-8 XML declaration, the
  wrapper with single quotes, padding and `end="r"`, no toolkit name, and
  `XMP  Core 6.1`.
- **C9, `GainMapXMP` checks what its comment says.** The packet must be UTF-8
  (`String(validating:as:)`) with no NUL byte, and an XML declaration, if any,
  must name version 1.0 and at most `encoding="UTF-8"` (any case) and
  `standalone`, so the parser reads the bytes as UTF-8 and the `<!` search
  sees what it parses (no UTF-16, UTF-32, UTF-7 or EBCDIC). The `xpacket`
  instructions: the begin only before the first element and the end only after
  the root, each once, with exactly `begin` (empty or U+FEFF) and
  `id="W5M0MpCehiHzreSzNTczkc9d"`, and `end="w"` or `"r"`. The toolkit name
  must read `XMP Core` and a version of digits and dots (any whitespace
  between), at most 32 characters. The doc comment lists what is checked.
  Why this can't refuse what 26.7.2 writes: the real packet was accepted by
  54514a6's reader, so it is well-formed XML with no NUL and none of the
  constructs refused before; CI printed it whitespace-collapsed as
  `macOS26CollapsedPacket`, which holds no XML declaration, no `xpacket`
  instruction and the toolkit name `XMP Core 6.0.0`, and a run of whitespace
  can hide none of those; it decoded as UTF-8 text, and a leading UTF-8 byte
  order mark (the one invisible prefix a collapse would keep) is allowed.
- **AC19 in the ISO form** (product manager's ruling, R8, R11, O6's default):
  `GainMapParts.checkPicture` now runs in both forms. In the ISO form the gain
  map picture may hold exactly one ISO 21496-1 segment, color profile segments
  and the coding segments (SOFn, DHT, DAC, DQT, DRI); XMP (even with only AC19's
  properties), Exif, IPTC, JFIF, another APPn, a comment, an index or a second
  ISO segment refuses the source: the photo fails with `hdrFailed`, nothing is
  written. What 27.2.1 writes there (ISO segment, profile, DQT, DRI, SOF0, DHT,
  probed again today) is inside the rule. **Corrected in step 6 (QA Q9): only
  for pictures under 3,000,000 pixels, the only sizes probed.** From 3,000,000
  pixels (2000 x 1500) 27.2.1 also writes an APP10 `AROT` segment there, which
  this rule refused, so every larger HDR export failed with `hdrFailed`.
- **A source built for the purpose through the job.** `ExportRenderer.HDRFault`
  gained `gainMapSource(Data)`, used by tests only (the debug script sets only
  the two existing faults): the job attaches the gain map from that file
  instead of Core Image's. `gainMapPictureBreakingAC19Fails` runs the real
  export job with XMP beside ISO data, Exif beside ISO data and an XMP-only
  source with text in its toolkit name: `iso.heic` and `apple.jpg` fail with
  `hdrFailed`, `plain.jpg` is written, the folder holds only it and nothing
  hidden. Its control, the same purpose-built ISO source without the extra
  segment, is written in HDR with that gain map picture.
- **No byte of 27.2.1's output changed** (**false as worded; corrected in step
  6, QA Q9**). What was shown: exports of the job fixtures
  (`iso.heic`, `apple.jpg`, `off.heic`, `plain.jpg`, all 320 x 240) at the four
  metadata levels and qualities 0.9 and 0.5, 32 files, captured before and
  after the change by a temporary test (deleted): the 20 files that are
  byte-identical between two runs of the old code are byte-identical after the
  change; the other 12 (levels All and No Location, where the IPTC block's order
  varies between runs, #302) have, for each HDR file, the same MPF index, ISO
  version marker, appended gain map picture and length before and after. That
  holds for those small pictures only: this change made every HDR export of a
  picture of 3,000,000 pixels or more fail on 27.2.1 (no file written), where
  f50607d wrote one. Real files: no opt-in sample path was set, so not checked
  on real files; the Ultra HDR sample would have shown it.
- **O3, ImageIO's `Headroom`** (owner, 2026-11-29, "Accept it"; the product
  manager is revising AC8 and O3). On 26.7.2 ImageIO reports a top-level
  `Headroom` for an HDR export in the XMP-only form and not for its SDR twin
  (run 46308386047: 28 issues at `HDRExportJobTests.swift` 405, 446 and 646,
  all through `expectSameMetadata`). That helper now allows it only when the
  file's gain map is in the XMP-only form (`GainMapParts(file).form`) and only
  as a headroom, a finite number of at least 1 (`xmpFormKeys`,
  `unexpectedAdditions`); the ISO form allows exactly `gainMapKeys`, as
  measured on 27.2.1, and nothing else is added anywhere. Here every export is
  the ISO form, so the job tests run the strict branch; `headroomOnlyInTheXMPForm`
  checks both branches on fixed dictionaries (allowed for `.xmp` at 1 and 2;
  refused for `.iso`, an unreadable form, text, 0.5, infinity, and any other
  key). The value check is narrower than what was seen (only the key's name was
  logged), so the next CI run on macOS 26 is its first test against a real
  value.

Step 5, the second security review (L2) and the eighth code review (C11,
C12) (2026-11-29, on 2f7055e; its CI run 46311290885 on macOS 26.7.2 was
green, so 2f7055e's reader took the real packet and the real `Headroom`):

- **L2: ASCII only.** `XMLParser` drops a leading U+FEFF from the names it
  reports, so an attribute named with one hid its twin's real text from
  `GainMapXMP` and that text reached the export. `GainMapXMP.nonASCII` now
  refuses, after the UTF-8 and NUL checks and before the declaration and `<!`
  checks, any byte above 0x7F except a byte order mark as the packet's first
  character or right after `<?xpacket begin="` (or `'`), and any character
  reference (`&#`). Those bytes always open the wrapper: a `<` can't stand in
  a value or in text. The refusal names the offset and up to four bytes from
  it (`non-ASCII byte at offset 61: c2 a0 3c 72`), so a release that writes
  something else is explained by one CI run. This also closes the whitespace
  channel the review lists (U+00A0 and other non-ASCII spaces, written or as
  references) and C12 through a reference.
- **Whether ASCII-only could refuse what 26.7.2 writes.** It can't, on the
  evidence. The diagnostic of run 46304172577 printed the real packet decoded
  as UTF-8 and split only on space, line feed, carriage return and tab (its
  `collapsed`; a CR LF pair is one Swift `Character` and would have stayed,
  breaking the log line, which is whole). All five full prints of the gain map
  packet in that log are 1,005 bytes with no byte above 0x7F (checked in the
  downloaded log; the log's only non-ASCII bytes are the "…" that function
  added to one cut-short print of another packet). So the real 1,158-byte packet
  is those ASCII characters plus 153 bytes of ASCII whitespace, and the 2
  bytes not explained against ImageIO's indented form here are ASCII
  whitespace too. Nothing else was refused on that release by 2f7055e's
  reader (run 46311290885).
- **C12.** `isToolkitName` compares the version by Unicode scalar against
  ASCII `0` to `9`, so `6` with a combining mark is no digit (and the packet
  rule above refuses the mark's bytes and `&#x301;` anyway).
- **C11.** The ISO 21496-1 segment in the gain map picture is refused over
  `isoMetadataLimit`, 256 bytes for the whole segment as for the marker (macOS
  27.2.1 writes 93; the layout takes about 150). Its binary content is still
  not read; the doc comment says so.
- **Tests.** `refusesEverythingElse` has 69 sources now; the 10 new ones
  each refused for their own reason, with the offset and bytes pinned: a byte
  order mark before a property attribute (the review's probe), before the
  toolkit name, before `rdf:about`, as the second character; a no-break space
  between elements; a combining mark in the toolkit version; a character
  reference in the toolkit version and between elements; an ISO segment of
  60,109 bytes holding text, and one of 257. `acceptsTheGainMapsOwnDescription`
  adds a byte order mark first and as the wrapper's `begin` with single quotes,
  an ISO segment of exactly 256 bytes, and `isToolkitName` on `6\u{301}` and an
  Arabic-Indic digit (refused) and `XMP Core 6.0.0` (accepted).
- **Fail without the change** (`GainMapXMP.swift` and `GainMapAttachment.swift`
  from 2f7055e, with only the name `isoMetadataLimit` added so the tests
  compile): 9 of the 10 new sources accepted, the tenth (a byte order mark
  second) refused by `XMLParser` for another reason, and the combining-mark
  toolkit name accepted: 11 issues in 2 tests.
- **No byte of 27.2.1's output changed** (**false as worded; corrected in step
  6, QA Q9**). What was shown: the same 32 small exports as step 4, captured
  again (temporary test, deleted) and compared with the captures made before
  step 4: every file that is stable between runs is byte-identical (21 of 32
  this time), and the 8 HDR files at All and No Location have the same index,
  marker, gain map picture and length. Pictures of 3,000,000 pixels or more
  still failed, as since step 4. Not checked on real files (no opt-in sample
  path set here).

Step 6, QA's fourth pass (Q9, blocker; Q10) (2026-11-29, on a0bac7b):

- **Q9, the cause, confirmed.** For a picture of 3,000,000 pixels or more
  (2000 x 1500 and 1733 x 1732 have it, 1999 x 1500, 2000 x 1499 and 1732 x
  1732 don't), Core Image on 27.2.1 writes an APP10 segment starting `AROT` in
  the gain map picture (and in its own primary picture, which is not carried).
  Step 4's rule refused it, in both forms.
- **What the segment holds**, measured with a scratch probe of Core Image's
  `.hdrImage` JPEG (the export's call, the export's context options), 70 files
  (29 sizes in sRGB and in Display P3; 3 sizes at Core Image quality 0.3 and
  1.0, flat at headroom 1.5 and colored at 8) and more by hand:
  2000 x 1500 to 14142 x 10607 (150 MP) and 10607 x 14142,
  12, 24 and 48 MP landscape and portrait, odd sizes (4033 x 3025, 4031 x 3023,
  4001 x 3001, 3025 x 4033), 1:48 and 48:1 (250 x 12000, 12000 x 250), tall
  pictures around multiples of 1,024 rows of blocks (400 x 8192 to 400 x
  40000), sRGB and Display P3, textured, flat and colored pictures, headroom
  1.5 to 8, Core Image quality 0.3, default and 1.0. Always: `AROT`, two zero
  bytes, a big-endian 32-bit count, that many little-endian 32-bit offsets,
  zeros; the segment a multiple of 16 bytes (16 x ceiling((14 + 4 x markers) /
  16)); each offset is a restart marker's FF measured from the first byte of
  the scan's coded data (after the start-of-scan segment). The gain map has one
  restart marker per row of 8 x 8 blocks. **QA's reading holds only below
  1,024 markers**: at 1,024 or more the count is the number of markers modulo
  1,024 and the entries are the last that many markers' offsets (400 x 8201:
  1,025 markers, count 1, the last one listed; 250 x 12000: 1,499 markers,
  count 475, markers 1,024 to 1,498 listed; 400 x 8193: 1,024 markers,
  count 0; 150 MP landscape: 1,325 markers, count 301; portrait: 1,767, count
  743), the rest zeros. So a gain map taller than 8,192 pixels (every 150 MP
  photo, a 48 MP portrait is not) has a table that does not list every marker.
  Every file had exactly one scan, the end-of-image marker as its last two
  bytes, and nothing after it.
- **The rule** (`GainMapParts.checkRestartTable`, `JPEGScan`, both forms): at
  most one `AROT` segment; its entries must be the offsets of the scan's last
  `count` restart markers, in order, each equal (so Core Image's table, or one
  listing every marker, passes), every byte after them zero, and the payload no
  longer than a table of every marker and one more plus 16 bytes. The count can
  only name a number of the picture's own markers and the offsets their own
  places: no text, nothing about the photo (AC19), so no PRD wording changes
  (QA's reading; no Requirements issue). The table is carried unchanged.
  Considered and not taken: requiring the count to be exactly the markers
  modulo 1,024 (a fixed Core Image would then fail every tall photo, for no
  gain: any count is a number of the picture's markers).
- **The whole of what attach accepts was checked for the same class of miss.**
  The source's primary picture: only its index and version marker are used,
  checked as before. The SDR base: the export's own file (ImageIO's writer,
  which writes no `AROT`, measured at 2000 x 1500 and 16 x 8400). The gain map
  picture after its first start-of-scan was never read before: an APPn or
  comment between the scan and the end, a second scan, or an end-of-image
  marker before the last two bytes was carried unread. `JPEGScan` now walks the
  scan (bounded, every index checked; stuffed bytes and restart markers only,
  then the end of the picture as its last two bytes) and refuses anything else,
  naming the marker, its offset and 8 bytes. It also gives the restart offsets
  the table is checked against, keeping only the count, the first three and the
  last 16,384 (more than an APP10 payload can list: 16,380), so memory is
  bounded whatever the scan holds. Every file probed: one scan, nothing after
  it. **One other structure found** (not by size up, by
  size down): for a picture 1 to 3 pixels wide, 1 pixel high, or of a few
  pixels (seen up to 5 x 2), Core Image writes a different gain map picture with an APP0 JFIF segment (version 1.02, 72 dpi, no
  thumbnail), refused since step 4 (step 4's rule refuses JFIF), so such an HDR export
  fails where f50607d wrote it (`photocli export` with a fit
  box of 3: f50607d writes it, this build `hdrFailed`; box 4: both write it,
  byte for byte equal). Left as it is: **RI-E4** below.
- **If another release writes the table another way**, the refusal names the
  reason, the payload's length and first 26 bytes, the number of restart
  markers and the first and last three offsets, for example: `gain map
  picture's APP10 'AROT' entry 5 of 377 is 101238 (bytes 76 8b 01 00), but
  restart marker 5 is at 101239; payload 1532 bytes starting 41 52 4f 54 00 00
  00 00 01 79 c7 42 …, 377 restart markers at [17095, 33759, 50869, …,
  6229231, 6245820, 6262208]`. Whether macOS 26.7.2 writes the segment is not
  known here: CI on the new tests is the first measurement (their messages list
  the gain map picture's segments).
- **Q10, tests at real sizes.** `GainMapAttachmentTests.realSizesAttach`: Core
  Image's file on this Mac for 4032 x 3024, 3025 x 4033 and 400 x 8201 (3.3 MP,
  1,025 markers: the modulo case) is accepted in the form this Mac writes, its
  gain map picture carried byte for byte and read back with headroom above 1;
  on macOS 27 or later the picture must hold the table (so the check of it
  runs); the same picture in the other form (its description swapped) is
  accepted too, so both forms' reader logic runs on real Core Image pictures on
  any Mac. `HDRExportJobTests.realSizesAreWrittenInHDR` (through `ExportJob`):
  12 MP ISO HEIC, 3025 x 4033 Apple-only JPEG and 400 x 8201 both-maps JPEG,
  Full Size in Display P3 at 0.9 and sRGB at 0.5: every photo in HDR (AC2),
  each the SDR export of the same run byte for byte once its gain map is taken
  out (AC3, metadata None), its gain map picture holding only its description,
  profile and table (AC19), the table present on 27 or later.
  `largePhotoIsWrittenInHDR`: the same for 8064 x 6048 (48 MP).
  `otherFormAtRealSizeThroughTheJob`: Core Image's 12 MP file and the same
  picture in the other form, each attached through the job
  (`HDRFault.gainMapSource`): written, in that form, with that gain map
  picture, read back with headroom above 1. On CI these measure macOS 26's
  form at real size for the first time. `GainMapFormTests`
  (byte-built, any Mac): `restartTableIsAccepted` (both forms: 5 markers;
  1,049 markers with the last 25 listed; exactly 1,024 with none; 1,049 all
  listed), `scanWalkIsBounded` (a hand-built scan of 40,000 markers: the count,
  the first three and the last 16,384 kept; Core Image's layout accepted, an
  entry off by one refused, a count no payload holds refused with the whole
  message pinned), and `refusesEverythingElse` has 84 sources now, the 15 new ones each
  refused for its reason: a table entry off by one, text after the entries
  (both forms), a count over the markers, a table cut short, one 100 bytes too
  long, text in its header, a tall picture's first 25 markers listed instead
  of its last, two tables, an APP10 that is not a table; Exif (both forms) or a
  comment after the scan's coded data, a second scan, text after an
  end-of-image marker inside the picture.
- **Fail without the change** (`GainMapAttachment.swift` from a0bac7b, tests as
  committed): 6 tests failed, 32 issues: `refusesEverythingElse` 14 (the 5 scan
  sources accepted, the 9 table sources refused for another reason),
  `restartTableIsAccepted` 8 (every table refused), `realSizesAttach` 3 (Core
  Image's file refused at each size), `realSizesAreWrittenInHDR`,
  `largePhotoIsWrittenInHDR` and `otherFormAtRealSizeThroughTheJob` (each photo
  `hdrFailed`); restored after. `scanWalkIsBounded`, added after that run,
  calls `JPEGScan` and `checkRestartTable`, which a0bac7b doesn't have.
- **Output equal to f50607d's.** f50607d built in a scratch copy (`git
  archive`, `swift build -c release --product photocli`), this tree likewise;
  one scratch library (`photobench import`) of 10 synthetic gain-map photos
  written by `PhotoFixtures` (ISO 1200 x 900, 2000 x 1500, 4032 x 3024, 6000 x
  4000, 8064 x 6048 and 400 x 8201; Apple-only 1600 x 1200 and 4032 x 3024;
  both maps 1900 x 1425 and 3025 x 4033) and the public Ultra HDR sample of
  spike #311 (4080 x 3072, `~/gus-qa286/samples`, not downloaded again), HDR on
  for all, copied for each build. `photocli export` of all 11 with six
  settings (Display P3 at All and None, sRGB at All, quality 0.5, long edge
  1600, and HDR off): **66 of 66 files byte for byte equal**; both builds wrote
  all 55 HDR files; the 30 HDR files of 3,000,000 pixels or more carry the table
  (counts 187 to 755, the tall photo 1, the Ultra HDR sample 383). The
  product's `GainMapParts` (compiled into a scratch checker) over the probe's
  70 files: 66 accepted (150 MP and the modulo cases included), the 4 refused
  are 1 x 1 and 3 x 100 in both color spaces (RI-E4).
- **The Ultra HDR sample through the fidelity tests**: `ULTRAHDR_SAMPLE=<copy of
  00-source-pixel-ultrahdr.jpg> swift test --filter HDRExportFidelityTests`:
  8 tests passed (116 s). AC4 for the sample 0.0028 (full, Display P3, plain
  and with all metadata), 0.0093 (full, sRGB), 0.0067 (edited, full), 0.0107
  (900 px), 0.0092 (1000 px); AC16 0.0025 to 0.0027; AC6 0.0033; AC5 chroma
  0.00000. As in the first pass.
- **Test time added**: the seven new and changed tests take 4.6 s alone
  (nearly all of it the three job tests, which run serialized); the full
  suite's wall clock is within its run-to-run spread (113 to 116 s against 115
  to 118 s before).
- **Determinism**: the new tests take fixed inputs (Core Image's encode of
  fixed generator images, fixtures with fixed seeds, byte-built sources);
  whether a source is accepted is a function of its bytes; the job
  comparisons are within one run at metadata None, where exports are
  byte-identical (no IPTC block, #302). No timing, randomness or shared
  state. Also 10 of 10 runs of the six tests passed before `scanWalkIsBounded`
  was added (that rules out only a frequent flake); `scanWalkIsBounded` is pure
  computation on fixed bytes.

Step 7, RI-E4 as ruled, code review C13, and CI run 46320101992 (2026-11-29,
on fa54f05):

- **RI-E4, what Core Image writes** (scratch probe, the export's call: Metal
  context, extended linear Rec. 2020 working space, RGBAh, `.hdrImage` with a
  headroom; 17 sizes in Display P3 and in sRGB, macOS 27.2.1): for 1 x 1, 2 x
  1, 3 x 1, 3 x 3, 3 x 100, 4 x 2, 5 x 2, 6 x 2, 17 x 1, 50 x 1 and 2000 x 1
  the gain map picture's first segment, straight after its start-of-image
  marker (byte 2), is exactly `ff e0 00 10 4a 46 49 46 00 01 02 01 00 48 00
  48 00 00` (JFIF 1.02, dots per inch, 72 x 72, no thumbnail, nothing after),
  then the ISO 21496-1 segment, the profile and the coding segments; 4 x 4, 4
  x 100, 100 x 2, 100 x 3, 2000 x 2 and 64 x 48 have no APP0. The same bytes
  in both color spaces and at every size that has it.
- **The rule** (`GainMapParts.checkPicture`, both forms): an APP0 segment
  starting `JFIF\0` is accepted only when it starts at byte 2 of the gain map
  picture and its 18 bytes are exactly `GainMapAttachment.coreImageJFIF`.
  Anything else starting `JFIF\0` (another version, density, units, a
  thumbnail, a byte after the fields, the header anywhere but first, a second
  one) is refused with its length, its place and its first 24 bytes, so a
  release that writes another header is explained by one log; any other APP0
  (a JFIF extension `JFXX`, say) is refused as before. The PRD's AC19 text is
  followed as written: version 1.02, 72 x 72 dpi, no thumbnail, nothing after,
  where Core Image places it. Nothing else changed in what is accepted; the
  security review's optional writer-only hardening (restart order, fill
  bytes, header lengths) was not taken (main session's decision).
- **Tests.** `GainMapFormTests.coreImageJFIFHeaderIsAccepted` (byte-built,
  both forms, any Mac): the header first, before the description and profile,
  with and without a restart table, accepted, carried byte for byte, of its
  form, and the file reads back with a gain map (ISO 21496-1 in the ISO form)
  and headroom above 1; the test's own copy of the 18 bytes equals the
  product's. `refusesEverythingElse` has 94 sources now, the 10 new ones each
  refused for its reason, the place and bytes pinned: the header after the ISO
  metadata, after the XMP, twice; version 1.01, 300 dpi, no units, a 1 x 1
  thumbnail, a byte after, text after; a JFIF extension after the header. The
  two earlier JFIF sources (version 1.01, no units, first) are still refused,
  now with the bytes in the reason. `GainMapAttachmentTests.tinySizesAttach`
  (Core Image's real file at 1 x 1, 3 x 2, 2 x 3, 3 x 100, 5 x 2 and 2000 x 1):
  accepted in the form this Mac writes, the gain map picture carried byte for
  byte, read back with a gain map and headroom above 1, the same picture in
  the other form accepted; on macOS 27 or later the header must be there (so
  the check of it runs), elsewhere it need not be, and the failure message
  prints every APP0's place and bytes (`describe` now does for any APP0), so
  one CI run says what macOS 26 writes. `HDRExportJobTests.tinyExportIsWrittenInHDR`
  (through `ExportJob`): `iso.heic` (turned, 240 x 320) and `apple.jpg`
  exported into a fit box of 3 x 3 at metadata None: both written in HDR,
  each meets AC2, each at most 3 pixels on its long side, each the SDR export
  of the same run byte for byte once its gain map is taken out (AC3), its gain
  map picture holding only its own segments (AC19; `expectOnlyItsOwnSegments`
  now allows exactly the header, first), and on 27 or later the header there.
- **C13** (`expectTableListsFewerThanTheScan`): on macOS 27 or later, the
  tall case (`realSizesAttach` at 400 x 8201 and `tall.jpg` in
  `realSizesAreWrittenInHDR`) must have more than 1,024 restart markers in its
  gain map's scan, counted by the tests' own walk (`restartOffsets`), and a
  restart-marker table whose count is lower than that. Not asserted on
  earlier releases (what macOS 26 writes there is not measured; the titles say
  "on macOS 27, checked there").
- **CI run 46320101992** (1383ba8, macOS 26.7.2, Xcode 26.3; read with `gh
  run view --log-failed`): 1725 tests, 2 issues, both in
  `otherFormAtRealSizeThroughTheJob`, its second iteration only ("the other
  form"): `summary.failures == [iso.heic: noUsableGainMap]`, then the
  `#require` of the written file. Everything else passed there, the first
  real-size measurement on macOS 26: `realSizesAttach` (Core Image's file at
  4032 x 3024, 3025 x 4033 and 400 x 8201 accepted in the XMP-only form, its
  gain map picture carried byte for byte, read back with headroom above 1, the
  other form too), `realSizesAreWrittenInHDR` (12 MP, 3025 x 4033 and 400 x
  8201 through the job in Display P3 and sRGB), `largePhotoIsWrittenInHDR`
  (48 MP, 51 s) and the first iteration of the failing test.
- **What the failure is, from the code.** `noUsableGainMap` comes from one
  place in an export that isn't made to fail (`hdrFault` is
  `.gainMapSource(…)`, not `.noUsableGainMap`): `ExportRenderer.export`'s
  `GainMap.read(source)` of the **original** returning nil, before any render
  and before the attach source is used. So the purpose-built source the
  second iteration attaches can't cause it. `read` returns nil when the
  original is readable and one of these gives nothing: the image source
  (`CGImageSourceCreateWithURL`, its type, its count), the HDR-encoding check,
  both `CGImageSourceCopyAuxiliaryDataInfoAtIndex` calls (which decode the
  gain map's pixels), `CIImage(contentsOf:)` of the gain map or of the HDR
  decode, or a headroom of 1 or less. Every one is a pure function of the
  file, and the file is the same one the first iteration read a moment before
  in the same test and library: the test writes it once, the job only reads
  it, and the export writes into another folder (`Out-the other form`). So a
  call into ImageIO or Core Image gave nothing once for a file it read before,
  on the runner, while other suites ran beside this serialized one (the log
  shows `HDRExportFidelityTests`' full-size Display P3 decodes interleaved,
  right after the 48 MP export). Which call, and why (memory pressure on the
  runner's virtual machine, a decoder session refused, something else), the
  log can't say: unexplained. Not a defect found in this branch's code; no
  test was loosened, skipped or retried.
- **Making the next one explain itself.** `HDRExportJobTests.explain(_:in:)`:
  when a job test that expects no failures gets `noUsableGainMap`, its
  message now adds, for that original read again right then, each step
  `GainMap.read` takes (readable and size, image source type and count, HDR
  encoding, ISO and Apple gain map info present, the gain map image's extent,
  the HDR decode's headroom) and what `GainMap.read` itself returns. Used in
  `otherFormAtRealSizeThroughTheJob`, `realSizesAreWrittenInHDR`,
  `largePhotoIsWrittenInHDR` and `tinyExportIsWrittenInHDR`. If the read
  succeeds again there, the failure was transient.
- **Product consequence, if it is a transient decoder failure:** a user's HDR
  export could fail a photo the same way, listed as having no usable gain
  map (the advice to turn off Include HDR), with no file written (R11 holds:
  never SDR in its place). Proposed as a follow-up, not changed here: it
  needs the cause first.
- **Equal to f50607d.** f50607d and this tree's `photocli` (release, scratch
  copies) exported one scratch library each of six gain-map photos with HDR
  on, the Ultra HDR sample among them, with seven settings, four of them
  tiny (fit boxes of 3, 2 and 1): 42 of 42 files byte for byte equal, every
  HDR file written by both (see **Latest results**). So RI-E4 restores
  f50607d's output for these exports, as the ruling asks.

- **RI-E1** (owner, 2026-11-28, option (a), accept as measured): AC16's fitted
  half (display headroom 1.5 and 2) applies to sources with an ISO gain map.
  For sources with Apple's map only, the export may show up to about 0.07 stops
  brighter than the loupe between SDR and the photo's headroom (exact at SDR and
  at full brightness), and the user guide says so in a sentence. AC16's headroom
  half and AC4 apply to every source kind. The 0.05 limit is unchanged wherever
  it applies. (The PRD on the issue may not carry this ruling yet.)
- **RI-E3** (owner, 2026-11-28, option (a), accept and document; no product
  change): AC8 is about the metadata the HDR file holds. The SDR export's IPTC
  (IIM) block is in it with the same records; macOS's ImageIO not reading that
  block in a gain-map JPEG, so not reporting the fields that reach the export
  only through it and the IPTC dates it derives from Exif, is accepted. The
  test pins exactly those fields per original and level; the user guide says it
  in the Export HDR item. (The PRD's AC8 line may not carry this ruling yet.)
- **Q7** (owner, 2026-11-29, "Yes, extend it"; the PRD's AC8 revised the same
  day): RI-E3's option (a) extends to Category, Supplemental Category, Urgency,
  Original Transmission Reference (job identifier), Writer/Editor (caption
  writer), Subject Reference (subject code) and Object Attribute Reference
  (genre), at All and All except location, with their XMP tags and the
  `iio:hasIIM` marker; Spotlight may not list the caption writer among the
  authors. No product change. The ruling covers the fields named only. By the
  product manager, AC8 also allows Core Image's missing `{JPEG}` dictionary (no
  new test asked for).

## Baseline

| What | Command | Result |
|---|---|---|
| Build, tests included | `swift build --build-tests` | clean (pre-existing warnings in `SmartAlbumTests` and `VirtualCopiesTests` only) |
| Full suite, before any change | `swift test` | 1678 tests in 229 suites passed, 105 s |

## What was built

PhotoCore:

- `Export/HDRExport.swift`: `HDRExportRule` (R1, R7: offered on macOS 26 or
  later; available for JPEG in sRGB or Display P3; `writesHDR`, `sdrReason`)
  and `HDRExportNotice` (R10, design §5.1: the header line's case from the
  settings, the photos exported and those with HDR on). Pure functions; the
  platform answer is a parameter, so tests cover "before macOS 26" (§6).
- `ExportJob`: the export writes HDR when `HDRExportRule.writesHDR`; each photo
  then follows its own choice (`EditStack.hdrChoice`). `ExportSummary` counts
  `writtenInHDR`; `Failure.Reason` gains `hdrFailed` and `noUsableGainMap`
  (R11, never written in SDR instead). `hdrOffered` is injectable for tests.
- `ExportActivityReport.suggestsSDR`: a failure in HDR, listed or not, ends the
  row with the SDR advice once (design §9).
- `ExportRenderer` (from the first pass, reviewed again): the HDR picture is the
  gain map placed over the same decode, resized with the base, applied last at
  full brightness after resize and output sharpening, the watermark drawn over
  both; `gainMapSource` has Core Image derive the gain map stating the
  original's headroom; `write(…, attaching:)` encodes the export to memory,
  attaches the gain map there with `GainMapAttachment` (path B), writes the
  result once to the hidden name (exclusive create) and moves it into place
  (since security review L1; before, it re-read a first hidden file). The
  `hdrFault` switch is now wired to the debug script.
- `photocli export`: an `hdr` object (`requested`, `written`, `files`, and when
  the setting is on but ruled out, `sdrReason` (`format`, `colorSpace`,
  `formatAndColorSpace`, `system`) and a `message` saying what to choose).
- Publishing (R14): `PublishJob.pictureDigest` sets `hdr` false before
  encoding, so the setting never changes the digest; the upload calls the
  renderer with `hdr: false` explicitly; `PublishChoices.firstRun` turns the
  setting off for a server never published to (design §8, DQ-1).

PhotoApp:

- `ExportSettingsSections` takes a required `offersHDR` (Export true, the
  publish sheet's File Settings false). **Include HDR**, last in File Type, a
  system check box with its caption 4 pt below, dimmed with its stored value
  and §4's caption when the format or color space rules HDR out, absent before
  macOS 26 or where the host doesn't offer it. The caption is the box's
  VoiceOver hint (the caption text itself is hidden from VoiceOver so it isn't
  read twice). One function, `HDRText.includeHDRControl`, decides what the view
  shows and what the debug script prints.
- `ExportHeader`: the line from `ExportModel.hdrNotice` (information, or
  `IssueText` with the triangle when the setting is on and ruled out),
  announced at medium priority when it appears or its words change while the
  sheet is up, not when it opens (design §12).
- `ExportModel`: Activity lines for the two failures, the SDR advice once, and
  `hdrFault` for the debug script.
- Publish sheet: the information line under Files' Settings row while the
  settings have Include HDR on (`PublishText.hdrSettingLine`).
- `HDRText.checkboxHelp`: §10's new text (the Adjust tab's HDR check box help
  tag and VoiceOver hint).
- Strings (§11): 13 added, the two "Exports are SDR" strings replaced; plural
  forms as the design gives.
- Debug script (§13.2): `export set hdr=on|off`, `export hdrfail
  on|nogainmap|off`, `export print` (`hdr control …` and `hdr notice
  info|warning|none '…'`, replacing the old notice line), `export run` (adds
  `hdr <n>`, each HDR file, and the SDR advice), `publish preset apply <name>`,
  `publish print` (adds `hdrSettingLine '…'`), `publish settings open` (prints
  `hdr control absent`).

Tests: `HDRExportRuleTests` and `HDRExportJobTests` (new),
`HDRExportFidelityTests` (RI-E1 ruling, end points, all-metadata case, spot
area), `GainMapAttachmentTests` (first pass).

`docs/USER_GUIDE.md`: Export's HDR item, the header line, failures in
Activity, the Apple-only sentence (RI-E1), what macOS's readers don't read from
an HDR file's IPTC block (RI-E3), publishing's File Settings, the
gain-map HDR section and `photocli export`'s `hdr` object.

## Acceptance criteria

Environment for every number: macOS 27.2.1, Apple M4 Pro. Tests in
`Tests/PhotoCoreTests/`: `HDRExportFidelityTests` (fidelity),
`HDRExportJobTests` (files through the job, `photocli`, publishing),
`HDRExportRuleTests` (rules), `GainMapAttachmentTests` (the writer).

| AC | Status | Test or check |
|---|---|---|
| AC1 (R1, R3) | Done | Against the previous build: `develop` at ce5aaa2 built in a scratch copy (`swift build -c release --product photocli`) and this branch's `photocli` exported the same six photos of one scratch library (three gain-map photos, two with HDR on, one with an exposure edit; three plain JPEGs, one edited), long edge 800 with Standard sharpening, at metadata **None** and **All**: with Include HDR off, all 12 files were byte for byte equal to the previous build's in that run; with it on, the four photos without HDR on too. At All that equality is what happened, not something the export guarantees: the IPTC block's record order can differ between two exports, even in one process (code review C1, #302), so at All AC1's own terms (picture and profile byte for byte, the same fields and values) are what holds. Within one run: `HDRExportJobTests.onlyPhotosWithHDROnGetAGainMap` (metadata None: the whole files byte for byte; All: picture from the frame header to the end, profile and JFIF segments byte for byte, the same metadata blocks at the same sizes, the same ImageIO fields and values; library fields on three of the four photos, so the IPTC block has six records to reorder). |
| AC2 (R2) | Done here; macOS 26 on CI (ruling 17) | Every HDR file is checked by `HDRExportJobTests.meetsAC2`: a gain map read back with headroom above 1, in the form this Mac's Core Image writes (`GainMapAttachmentTests.macOSForm`, taken from Core Image's own file for a test picture), and in the ISO form read by ImageIO as ISO 21496-1. `macOSFormIsAccepted`: Core Image's file is accepted, and on macOS 27 or later it must be the ISO form (the PRD's "on macOS 27.2.1 a file without it fails"). `onlyPhotosWithHDROnGetAGainMap`: the two photos with HDR on (headroom the original's within 1%), the others with none; `commandLine` (AC13), `sameFileWhateverTheLoupeShowed`, `stoppedMidwayLeavesOnlyWholeFiles`, `neverReadsBackTheDestination` too. The XMP-only form on any Mac: `GainMapFormTests` (both forms attach, the bytes as R2 and AC3 want them, no ISO data in the XMP-only form; `xmpFormReadsBack`: an XMP-only file built by hand, attached, reads back here with a gain map and headroom above 1). Here (27.2.1) every export is the ISO form; the XMP-only export through the job runs first on CI (macOS 26.7.2). Debug script S2: `hdr 2`. At real sizes (QA Q9, Q10, step 6): `realSizesAttach` (Core Image's file at 4032 x 3024, 3025 x 4033 and 400 x 8201, in this Mac's form and the other), `realSizesAreWrittenInHDR` (12 MP, an odd portrait and a tall photo through the job, Display P3 and sRGB), `largePhotoIsWrittenInHDR` (48 MP), `otherFormAtRealSizeThroughTheJob`; against f50607d, 55 HDR files up to 48 MP and the public Ultra HDR sample written by both builds and byte for byte equal. Tiny exports (RI-E4, step 7): `tinyExportIsWrittenInHDR` (a fit box of 3 through the job: both photos meet AC2), `tinySizesAttach` (Core Image's file at six sizes from 1 x 1 to 2000 x 1, read back with a gain map and headroom above 1), `coreImageJFIFHeaderIsAccepted` (both forms); against f50607d, 30 tiny HDR files byte for byte equal, each reading back with an ISO gain map and headroom above 1. On CI (run 46320101992, macOS 26.7.2) every real-size test passed but one iteration of `otherFormAtRealSizeThroughTheJob` (`noUsableGainMap`, unexplained; step 7). |
| AC3 (R4) | Done | `keepsTheSDRExport` (every metadata level, two qualities, Display P3, 240 ppi) and `onlyPhotosWithHDROnGetAGainMap`: the HDR file with its two inserted segments and its gain map taken out has the SDR export's compressed picture (frame header, Huffman and quantization tables, restart interval, scan) and color profile byte for byte; at metadata None the whole stripped file is the SDR export byte for byte (no IPTC block is written there). Also against the previous build's files (AC1's check): the stripped files were byte for byte equal at None and All in that run. At real sizes (step 6): `realSizesAreWrittenInHDR` (12 MP, 3025 x 4033 and 400 x 8201, Display P3 at 0.9 and sRGB at 0.5) and `largePhotoIsWrittenInHDR` (48 MP), metadata None, the stripped file is the SDR export byte for byte. Tiny (step 7): `tinyExportIsWrittenInHDR`, a fit box of 3, the stripped file is the SDR export byte for byte. |
| AC4 (R5) | Done | `readsBackAsTheReference`: 5 source kinds × 6 cases (the first pass's five and a full-size Display P3 case at metadata All), largest 0.0134 (limit 0.05). Tables below. Where the brightening lands, independently of the renderer's own `pictures().hdr` (QA Q2): `brighteningFollowsThePicture` (3 sources × 3 geometries × full size and 400 px with sharpening, below). Turned sources decode upright (`turnedSourcesDecodeUpright`, QA Q6). |
| AC5 (R5) | Done | No display, View setting or headroom of the screen reaches `ExportRenderer` or `ExportJob` (structural); the only shared state is the library's `PreviewGenerator`, which the app's export and the loupe both use: `sameFileWhateverTheLoupeShowed` renders the loupe's SDR version (SDR display, or HDR hidden; to a `CGImage` through the generator's engine since code review C5, before which only a lazy graph was built) and its HDR version fitted to displays of 2 and 4 through that generator between exports, and every export is the same file byte for byte (QA Q4). `sameFileWhateverTheDisplay`: two HDR exports of one photo are the same file. Black & White: `blackAndWhiteStaysGray`, chroma 0.00000 for every kind. |
| AC6 (R6) | Done | `watermarkKeepsItsBrightness`: 0.0022 to 0.0033 under the opaque parts. |
| AC7 (R7) | Done | `ruledOutWritesSDR` (TIFF + P3, JPEG + Adobe RGB, JPEG + ProPhoto, TIFF + ProPhoto: no file with a gain map, `hdr.written` 0, `sdrReason` set), `commandLine` (TIFF: `sdrReason` `format`, message "…choose JPEG."), `commandLineObject` (each reason's words, never "can't"). Sheet: debug script S1 (dimmed, checked, each caption; header warning). S2: TIFF and Adobe RGB runs `hdr 0`. |
| AC8 (R8) | Done, as ruled (RI-E3, QA Q1; Q7 and O3, ruled 2026-11-29) | `iptcBlockKeptThoughImageIODoesNotReadIt` (every metadata level, Display P3): two originals with HDR on, **dated** (Exif capture and digitized dates with offsets, one library keyword, no IPTC of its own) and **iptc** (the original's IPTC City, Province/State, Country and its code, Sub-location, Headline, Credit, Source, Special Instructions, and Q7's Category, Supplemental Category (two), Urgency, Original Transmission Reference, Writer/Editor, Subject Reference and Object Attribute Reference; Object Name, which the import makes the library's title, so the photo has a library field, asserted, and the SDR export's XMP view carries `dc:title`; no date). For each, the HDR file against the SDR export: picture, profile and JFIF segment byte for byte, the same metadata blocks at the same sizes, and the same IPTC block (`IIMBlock`: the same records, compared sorted so their order is not, #302; the same other Photoshop resources byte for byte; the records' digest, which follows their order, by size). Then ImageIO's fields and values are the SDR export's except exactly the `{IPTC}` keys pinned in `unreadIPTC` per original and level (the test fails if that set grows or shrinks; every other key and value, including the rest of `{IPTC}`, must match, and nothing is added but the gain map's entries): **dated** at All and All except location: DateCreated, TimeCreated, DigitalCreationDate, DigitalCreationTime; **iptc** at All: City, Province/State, Country/PrimaryLocationName, Country/PrimaryLocationCode, SubLocation, Headline, Credit, Source, SpecialInstructions, Category, SupplementalCategory, Urgency, OriginalTransmissionReference, Writer/Editor, SubjectReference, ObjectAttributeReference; at All except location the same without the five place fields; Copyright only and None: none for either. ImageIO's XMP view (`xmpView`: every top-level tag with its value, an unordered array's items and a structure's fields sorted, qualifiers included) is compared the same way (since Q7, in every caller of `expectSameExport`): no tag added, exactly the tags pinned in `unreadXMP` missing, every other tag with the same value. Pinned: **iptc** at All `photoshop:City`, `State`, `Country`, `Iptc4xmpCore:CountryCode`, `Location`, `photoshop:Headline`, `Iptc4xmpExt:Headline`, `photoshop:Credit`, `Source`, `Instructions`, `Category`, `SupplementalCategories`, `Urgency`, `TransmissionReference`, `CaptionWriter`, `Iptc4xmpCore:SubjectCode`, `IntellectualGenre` and `iio:hasIIM`; at All except location the same without the five place tags; **dated** at All and All except location `iio:hasIIM` only (ImageIO's `photoshop:DateCreated` comes from Exif and reads from both); Copyright only and None nothing. For the **iptc** original at All and All except location the SDR export reads back the original's value of every field left out (lists in any order). Each of the fields left out but the four dates has its record (IIM 4.2 dataset number) in the HDR file's and the SDR export's IPTC block; the four dates are in neither (ImageIO derives them from Exif). The Exif capture date reads the same from the HDR file. `keepsTheSDRExport`, at every metadata level (both HDR photos carry library fields: keywords, creator, copyright, caption, usage terms, title; no date, no IPTC of their own): nothing left out of the properties, the XMP view lacking only `iio:hasIIM` at All, All except location and Copyright only (`unreadXMPWithLibraryFields`; the marker is allowed at any level by AC8's XMP sentence), the same IPTC block (as above), the same metadata blocks at the same sizes, profile name and 240 ppi; nothing added but what describes the gain map. As the PRD words AC8 since RI-E2 was ruled: the SDR export's JFIF segment is in the HDR file byte for byte (`ExportParts.jfif`, asserted present in the SDR export, so the comparison is never of two absences), and ImageIO's `{JFIF}` entry is compared when it reports one and allowed to be absent (measured on macOS 27.2.1: it is absent for any file ImageIO reads as having a gain map). `onlyPhotosWithHDROnGetAGainMap` makes the same checks at None and All in sRGB. Core Image's missing `{JPEG}` dictionary (allowed by AC8) has no test of its own, as agreed. Spotlight's authors (Q7) are not tested (no API test reads Spotlight's importer); QA's B10 measured them. All pins measured on macOS 27.2.1 only; CI run 46308386047 found them the same on 26.7.2 except ImageIO's top-level `Headroom` for the XMP-only form, accepted by the owner under O3 (2026-11-29) and allowed only there, only as a headroom (`unexpectedAdditions`, `headroomOnlyInTheXMPForm`; step 4). |
| AC9 (R9) | Done | `mastersAndStop`: into the masters' folder with Replace, the master's name is numbered (`apple-2.jpg`, `protectedMasters` 1), the master unchanged, no hidden file left; a stopped export writes nothing and leaves nothing. `mastersByLinkAndByContent` (QA Q4), with HDR on: Replace through a symbolic link to the masters' folder numbers `apple-2.jpg`, and Replace into a folder holding `apple.jpg`'s master renamed `iso.jpg` numbers `iso-2.jpg` (content match); masters and the copy unchanged, both exports HDR. `stoppedMidwayLeavesOnlyWholeFiles` (QA Q4): six HDR photos, two renders at a time, Stop as the first file is done: the export reads as stopped, 1 or 2 files written, each whole (its gain map picture parses to its end, ImageIO reads its ISO gain map), nothing else and nothing hidden in the folder. A file being written can't be cut short by Stop: it is written once and moved, or not started. `failedHDRWritesNothing`: no partial or hidden file, an existing file under Replace left as it was. `neverReadsBackTheDestination` (security review L1, QA Q3). The existing master-protection suites pass unchanged (the HDR file goes through the same `ExportNaming` plan and the same hidden-name-then-move write). |
| AC10 (R10) | Done | `notice`: 2 HDR + 3 others gives "2 … in HDR, 3 in SDR"; off gives "2 photos have HDR on. This export is SDR."; only HDR photos; none; ruled out. Debug script S1 on two HDR photos and three others: `hdr notice info '2 photos will be written in HDR, 3 in SDR.'` with the setting on, `'2 photos have HDR on. This export is SDR.'` off, the warning with each caption when ruled out. |
| AC11 (R11) | Done | `failedHDRWritesNothing` (both faults), `originalWithoutAGainMapFails` (a real file without its gain map now), `originalGoneIsUnreadable`; `activityReport` (the advice once, listed or not). Debug script S2: `export hdrfail on` and `nogainmap`: the two photos listed with §9's lines, the advice once, the three others written, no file for the two. |
| AC12 (R12) | Done | `presets`: a preset saved with it on restores it; the previous build's JSON (pinned) and a row written straight into `exportPreset` load with it off; the default settings encode exactly as before. Debug script S3: presets HDR and Plain saved and applied. |
| AC13 (R13) | Done | `commandLine`: `photocli develop --set hdr.on=true`, then `export --settings '{"hdr": true}'`: `a.jpg` meets AC2, `hdr.written` 1, `files` names it; the plain JPEG is written SDR. |
| AC14 (R14) | Done | `publishing` (rules): the picture digest with it on equals the digest with it off and the previous build's formula over the pinned JSON; the metadata digest ignores it; `firstRun` turns it off. `publishingStaysSDR`: a photo with HDR on published with it on uploads a file with no gain map and no MPF index; the record's picture digest is the one with it off. Debug script S3: the publish sheet's line appears with the HDR preset and goes with Plain; a new server starts without it; File Settings has no Include HDR (`hdr control absent`); published with the HDR preset, `GM_0001.jpg` uploaded 55,850 bytes, the SDR export's size (its HDR export is 83,158). |
| AC15 (owner, by eye) | Reported done by the owner 2026-11-29 (ISO form only; ruling 17 scopes it) | Steps under **For the owner**. |
| AC16 (R5) | Done, as ruled (RI-E1) | `statesTheOriginalsHeadroom`: stated headroom equals the original's exactly for every kind; at display headroom 1 and at the photo's headroom every kind is within 0.05 (0.0014 to 0.0115); at 1.5 and 2, ISO-map kinds within 0.05 (ISO only 0.0014, both maps 0.0113, Ultra HDR 0.0025 in the first pass); Apple-only kinds 0.052 to 0.068, within the ruled allowance (0.075, "about 0.07"), and always brighter than the loupe, never darker (0.047 to 0.062 stops on average). `appleOnlyMapsAreFittedByAnotherRule` keeps the cause measured. User guide: one sentence. |
| AC17 (R8) | Done | `keepsTheSDRExport`: at 0.9 and 0.5 the HDR file's quantization tables are the SDR export's, byte for byte, and differ between the two qualities (they are also inside the picture compared for AC3). |
| AC18 (owner, by eye) | Reported done by the owner 2026-11-29 (ISO form only; ruling 17 scopes it) | Steps under **For the owner**. No file in the XMP-only form was checked in any viewer, and none is required (O5). |
| AC19 (R8) | Done; the XMP-only export through the job passed on CI (run 46308386047, macOS 26.7.2); at real sizes on 27.2.1 since step 6 (Q9), on CI next | Product, both forms (step 4, step 6): `GainMapParts.checkPicture` refuses a source whose gain map picture holds anything but its one description (the ISO 21496-1 segment in the ISO form, the XMP packet in the XMP-only form), color profile, coding segments and Core Image's restart-marker table (`AROT`, written from 3,000,000 pixels; accepted only when every entry is the offset of the scan's restart marker it stands for and every byte after them is zero, `checkRestartTable`), or anything after the scan's coded data but the end of the picture (`JPEGScan`); `GainMapXMP` refuses any other property, namespace or construct, a packet that is not UTF-8 or holds a NUL, an XML declaration naming another encoding, wrapper data other than the standard, a toolkit name other than `XMP Core <ASCII version>`, any non-ASCII byte but the two byte order mark places, and any character reference (steps 3 to 5); an ISO segment over 256 bytes is refused (step 5). `GainMapFormTests.refusesEverythingElse`: 84 sources, each refused for its named reason: step 6's 15 (a restart table with an entry off by one, text after its entries in both forms, a count over the markers, cut short, too long, text in its header, a tall picture's first markers listed, two tables, another APP10; Exif in both forms or a comment after the scan, a second scan, text after an end-of-image marker inside the picture; `restartTableIsAccepted` takes Core Image's layout below, at and above 1,024 markers, and a table of every marker), step 5's 10 (L2's byte order marks before names and as the second character, a no-break space, a combining mark, character references, two ISO segments over 256 bytes), and step 3's 36 (O4's partial ISO data and neither form; Exif, IPTC, JFIF, APP3, a comment, extended XMP, a second packet, an index in the picture; another namespace used or only declared, another property as element or attribute, an attribute with no namespace, text in a number, a pixel format or the picture's type, a repeated property, no headroom, another resource, nesting, a list for a single value, four channels, a comment, document types and entities, a processing instruction, CDATA, cut short, not XML, empty), C9's 15 (six bad wrapper forms, two toolkit names, UTF-16 with and without a byte order mark and a document type, bytes not UTF-8, declarations naming UTF-7 or UTF-16 or holding another attribute, a trailing NUL) and the ISO form's 8 (XMP with only AC19's properties, Exif, IPTC, a comment, JFIF, APP3, an index, a second ISO segment, each beside ISO data). Without step 4's product change 23 of those 23 fail: 17 accepted, 6 refused for another reason (run 2026-11-29, `GainMapXMP.swift` and `GainMapAttachment.swift` from 4b38d70). `acceptsTheGainMapsOwnDescription`: ImageIO's indented form (pinned, 1,156 bytes) and this Mac's live serialization, macOS 26.7.2's packet whitespace-collapsed (C10), the wrapper, a UTF-8 mark or declaration, other whitespace, values as attributes, a three-channel list, no profile segment, no or a spaced toolkit name. Through the job: `gainMapPictureBreakingAC19Fails` (step 4: a purpose-built source with XMP or Exif beside ISO data, or text in an XMP-only toolkit name, fails those photos with `hdrFailed` and writes no file for them; the control is written), and `gainMapPictureHoldsNoMetadata` (every metadata level, a master with GPS, Exif, IPTC and library fields, on this Mac's Core Image file): no IPTC; ISO form: no APP1; XMP-only form: exactly one APP1, the XMP packet, no other APPn or comment but the profile, its properties as ImageIO's own XMP parser reads them within AC19's twelve; none of the master's or library's values in the picture. RI-E4 (step 7): Core Image's 18-byte JFIF header is accepted only first and exactly (`coreImageJFIFHeaderIsAccepted`, `tinySizesAttach`, `tinyExportIsWrittenInHDR`); `refusesEverythingElse` has 94 sources now, the 10 new ones every other JFIF form (the header elsewhere or twice, version 1.01, 300 dpi, no units, a thumbnail, a byte or text after, a JFIF extension), each refused for its pinned reason. |

The PRD's open question on a healed spot: `spotAreaFollowsTheFix` measures the
spot's area alone. A Clone spot copied from the × 4 part is brightened 1.999
stops (its source 1.999, beside it 0.588); a Heal spot there 0.596 (its
surroundings 0.596), as Heal matches the fix to them; read back, the spot's
blocks are within 0.0009 (Clone) and 0.0095 (Heal) of the reference.

### Measurements (after QA, `swift test --filter HDRExportFidelityTests`)

The `iso` source is now written by ImageIO and decodes upright, 1200 × 1600
(QA Q6, #316); before, Core Image's file decoded in its unturned frame with a
black band, so its blocks covered less picture. Its rows changed; the other
kinds' numbers are the same as before.

AC4, stops (limit 0.05):

| Source | plain, full, P3 | plain, full, sRGB | edited, full, P3 | edited, 900 px, sharpened, sRGB | plain, 1000 px, sharpened, P3 | plain, full, P3, all metadata |
|---|---|---|---|---|---|---|
| iso | 0.0015 | 0.0134 | 0.0086 | 0.0093 | 0.0111 | 0.0015 |
| appleHEIC | 0.0093 | 0.0025 | 0.0074 | 0.0063 | 0.0085 | 0.0093 |
| appleJPEG | 0.0108 | 0.0028 | 0.0084 | 0.0090 | 0.0114 | 0.0108 |
| both | 0.0112 | 0.0021 | 0.0109 | 0.0090 | 0.0127 | 0.0112 |

(The Ultra HDR sample was measured in the first pass only, 0.0028 to 0.0107: it
isn't in the repository and was not downloaded again.)

AC16, stops:

| Source | Display 1 | Display 1.5 | Display 2 | Display = the photo's headroom |
|---|---|---|---|---|
| iso | 0.0015 | 0.0014 | 0.0014 | 0.0014 |
| appleHEIC | 0.0093 | 0.0516 (brighter by 0.047) | 0.0651 (0.059) | 0.0094 |
| appleJPEG | 0.0102 | 0.0548 (0.049) | 0.0683 (0.062) | 0.0109 |
| both | 0.0115 | 0.0113 | 0.0113 | 0.0113 |

Where the brightening lands (`brighteningFollowsThePicture`, QA Q2): a gray
800 × 600 picture with one blue rectangle, the only part the gain map
brightens (× 4). Read from the exported file alone: where its SDR picture is
blue against where its HDR reading is more than twice its SDR reading,
intersection over union (limit 0.9) and pixels in one and not the other
farther than 4 px from the rectangle's edge (limit 0):

| Source | unedited, full / 400 px | crop, ¼ turn, Straighten 3°, Distortion 60 | crop, ¾ turn, Straighten −4°, Distortion −40 constrained |
|---|---|---|---|
| ISO, upright HEIC | 0.979 / 0.960 | 0.983 / 0.976 | 0.982 / 0.975 |
| ISO, HEIC turned by EXIF 6 | 0.979 / 0.960 | 0.983 / 0.976 | 0.982 / 0.974 |
| Apple only, JPEG turned by EXIF 6 | 0.979 / 0.960 | 0.977 / 0.970 | 0.977 / 0.968 |

Far pixels: 0 in all 18 exports. The 400 px exports have output sharpening.
With the gain map placed without its crop, turns, Straighten and Distortion
(a mutation in a scratch copy: `GainMap.placed` returning the stretched map),
this test failed for all 12 edited exports while `readsBackAsTheReference`
(AC4) still passed: AC4 compares with the renderer's own picture, which the
same mistake moves too. Leaving out the export's resize of the gain map (a second
mutation) passed both: by that measurement Core Image's `applyingGainMap`
stretches a smaller map over the picture it brightens, so the resize changes
nothing a reader can see.

## Debug-script checks

A copy of `build/Gus.app` with the identifier `me.sesser.gus.debugtest.qa286`
(ad hoc signed again), run as `<copy>/Contents/MacOS/Gus --library-root
<scratch>/dslib --debug-script "…"`, never activated. `dslib`: `photobench
import` of five files written by a scratch generator (Core Image, ISO gain
maps): `GM_0001.heic`, `GM_0002.heic`, `GM_0003.jpg` and two plain JPEGs; HDR
turned on for `GM_0001` and `GM_0003` with `photocli develop --set
hdr.on=true`. Every export went to scratch folders (`export set dest=…`).

- **S1** (R1, R7, AC7, AC10, design §3 to §5): `selectall; export window;
  export print`, then `export set hdr=on`, `color=adobe`, `color=prophoto`,
  `format=tiff`, `color=p3`, `format=jpeg`, `hdr=off`, printing after each.
  Fresh: `hdr control enabled checked false`, the description, `notice info '2
  photos have HDR on. This export is SDR.'`. On: `'2 photos will be written in
  HDR, 3 in SDR.'`. Adobe RGB and ProPhoto RGB: `dimmed checked true caption
  'To export HDR, choose sRGB or Display P3.'`, `notice warning '2 photos have
  HDR on. This export is SDR. To export HDR, choose sRGB or Display P3.'`;
  TIFF with ProPhoto: "…choose JPEG and sRGB or Display P3."; TIFF with P3:
  "…choose JPEG.". Snapshots (`export windowshot`): the box checked with its
  caption under Color space; dimmed with the ProPhoto banding line above it and
  the header's warning wrapping to two lines. Pass.
- **S2** (AC2, AC7, AC11): `export run` with the setting on: 5 written, `hdr
  2` (`GM_0001.jpg`, `GM_0003.jpg`; read back with an ISO gain map and their
  originals' headroom); `export hdrfail on`: 3 written, the two listed with
  "…the HDR version could not be made, so no file was written.", the advice
  once, Activity "Exported 3 of 5 photos. 2 could not be written." as a warning
  with those lines; `hdrfail nogainmap`: the same with "…the original has no
  usable gain map…"; TIFF and Adobe RGB runs: 5 written, `hdr 0`. Pass.
- **S3** (AC12, AC14, design §8): presets HDR and Plain saved; with Export's
  remembered setting on, a new server's sheet prints `hdrSettingLine '-'`;
  `publish preset apply HDR`: the line; `publish settings open`: `hdr control
  absent`; `apply Plain`: `-`. Published 5 photos with the HDR preset to the
  fake server (permissions `all`): every upload SDR (sizes above). Pass.

Not checked by script: Tab order and Space with Keyboard Navigation, the
VoiceOver hint and the announcement (VoiceOver isn't attached to scripted
launches), Light appearance.

## Code review, first pass, and security review

Findings from `code-review.md` (C1 to C4), `review.md` (N1) and
`security-review.md` (L1, and its "Not verified" gain map check).

- **C1 (Blocker): fixed, test only.** `onlyPhotosWithHDROnGetAGainMap` and
  `keepsTheSDRExport` no longer compare whole files byte for byte above metadata
  None. They compare what AC1, AC3, AC8 and AC17 define, through two helpers in
  `HDRExportJobTests`: `ExportParts` (the compressed picture from the first
  segment that isn't APPn or a comment through the scan to the end, the ICC
  profile's segments and the JFIF segment byte for byte; the metadata segments
  by marker and size) and `expectSameMetadata` (ImageIO's fields and values,
  only gain-map keys added, `{JFIF}` compared when ImageIO lists it). At None
  the whole files are still compared byte for byte (nothing is reordered there:
  no IPTC records). Nothing a criterion requires was dropped: AC17's tables are
  compared byte for byte as before and are inside the picture too. To make the
  comparison mean something, `makeLibrary` now puts library fields (two
  keywords, creator, copyright, caption, usage terms, title) on both HDR photos
  as well as the plain one, so at every level above None the IPTC block has
  records to reorder. Evidence: see **Determinism** below. `status.md`'s AC1
  line no longer claims byte equality within one run at All; AC3's says what
  the test compares.
- **C2 (Should fix): fixed.** `corruptedIndexIsRefused` uses `SplitMix64(seed:
  286)`, and takes the position and value straight from the generator's words
  (not `random(in:using:)`, whose mapping isn't promised across Swift
  releases), so the same 300 corruptions run every time and a failure names
  its trial, byte and value. Each outcome is asserted (`refusedOrReadable`):
  either `GainMapAttachment.Failure` is thrown, or the result keeps the base's
  bytes around the two inserted segments and ImageIO decodes it; any other
  error fails the test; at least one is refused. The same weakness was in
  `malformedInputsThrow`'s truncation loop (`_ = try?`): it now asserts the
  same per case and that every truncation is refused (the gain map picture
  ends the source, so every truncation cuts it short). The other tests this
  branch added were checked for the same weakness: `HDRExportFidelityTests`
  compares pixels within derived limits, `sameFileWhateverTheDisplay` is at
  metadata None, the rest compare values, not file bytes.
- **C3 (Nit): fixed, by L1's fix.** Nothing is read back from the
  destination now, so a failing write or move reports the system's reason, as
  an SDR export's does; only `GainMapAttachment` failing gives `hdrFailed`.
- **C4 (Nit): fixed.** `PublishChoices.firstRun`'s two paragraphs are one.
- **N1 (nit): fixed.** `ExportTargets.hdrCount`'s comment says the header line
  counts the photos (`HDRExportNotice`), not that exports are SDR.
- **L1 (Low): fixed.** `ExportRenderer.write`, for an HDR export only, encodes
  the JPEG into memory (`CGImageDestinationCreateWithData`, the same
  destination calls, image, XMP and properties as the file path), attaches the
  gain map there and writes the result once to the hidden name with
  `.withoutOverwriting` (an exclusive create, so never through a link planted
  at that name), then moves it into place as before. The destination is never
  read, and the second hidden file is gone. The SDR path is `develop`'s code
  unchanged. AC1 and AC3 still hold: the base encoded to memory is the SDR
  export's bytes (at None the stripped HDR file equals the SDR file byte for
  byte, and above None the picture, profile and JFIF segment do, in
  `onlyPhotosWithHDROnGetAGainMap` and `keepsTheSDRExport`).
- **Security review, "Not verified": now tested.**
  `gainMapPictureHoldsNoMetadata`: a master with GPS, Exif (lens), TIFF (make)
  and IPTC (city) and the library fields, exported in HDR at every metadata
  level: the appended gain map picture has no APP1 or APP13 segment and none
  of those values' text; at No Location and None the primary has no GPS, at
  None no IPTC and no lens. Result: see **Latest results**; no metadata found
  in the gain map picture, so nothing in `GainMapParts` needed to reject it.

## Code review, third pass (`code-review.md`, at 3096d87)

Three nits, all fixed, tests and docs only.

- **C5: fixed.** `sameFileWhateverTheLoupeShowed`'s SDR step now renders:
  `generator.cgImage(source:stack:)` (the 1:1 path, `makeSurfaceImage`) in
  place of `generator.image(…)`, whose lazy graph never reached the engine's
  context. The AC5 row says so.
- **C6: fixed.** `stoppedMidwayLeavesOnlyWholeFiles` expects 1 or 2 files
  (`(1...2)`), not 1 to 5. The structural argument was checked against
  `ExportJob.run`: `progress(0, total)` comes first and doesn't stop; two
  renders start; the first outcome tallied makes `done` 1, `progress` cancels
  the run's own task in the group's loop, and `startNext` then sees
  `Task.isCancelled` before it adds a task, so only the render already running
  can still write (or return cancelled). Nothing else is written whatever the
  order. Runs below.
- **C7: fixed.** The user guide no longer says the four IPTC date fields are
  in the file: "The place names, headline, credit, source and instructions are
  still in the file, and the capture date the IPTC dates come from reads as
  usual…" (the reviewer's wording). `status.md` had no such claim (the AC8 row
  and RI-E3 say the dates are in neither file).

## QA findings (`qa.md`, at 5a20e94)

- **Q1 (AC8): RI-E3**, below, ruled (a) on 2026-11-28; closed, test and docs
  only. Investigated, no product change (as asked): ImageIO and the Apple
  readers checked by API don't read the HDR file's IIM block, so the fields
  that reach the export only through it, and the IPTC dates ImageIO derives
  when it reads one, are not shown. Measured with five originals, a throwaway
  prototype and the spike's own samples. After the ruling:
  `iptcBlockKeptThoughImageIODoesNotReadIt` pins the measured fields (AC8
  row), and the user guide's Export HDR item says what macOS's readers leave
  out.
- **Q2: fixed, test only.** `brighteningFollowsThePicture` (AC4 row and the
  table under **Measurements**): read from the exported file alone, so a gain
  map placed with the wrong geometry fails it although AC4's comparison with
  `pictures().hdr` would pass (shown with a mutation). New fixture
  `HDRTestImages.writeMarkedGainMap` (a gray picture with one blue rectangle,
  the only part brightened; ISO or Apple-only, upright or turned) and
  `writeAppleGainMap`'s optional `picture`.
- **Q3: fixed, test only, no hook.** `neverReadsBackTheDestination`: the
  destination folder gets an inherited access control entry (`chmod +a
  "everyone deny read,file_inherit,only_inherit"`) so no file made in it can
  be read; the test checks first that this holds (a file written there can't
  be read). An HDR export into it succeeds with both photos in HDR and nothing
  hidden left; with the entry taken off, each file has its gain map. Run
  against the code before the L1 fix (45ec3ac^'s `ExportRenderer.swift` in a
  scratch copy) it fails: both photos `hdrFailed`, because that code read its
  hidden file back. A planted link at the hidden name can't be tested without
  a hook (the name has a UUID in it), so the test catches what L1 was about,
  any read of the destination, rather than the link itself.
- **Q4: fixed, test only.** `stoppedMidwayLeavesOnlyWholeFiles` (Stop during
  an HDR export), `mastersByLinkAndByContent` (master protection with HDR on:
  through a link, and by content), `sameFileWhateverTheLoupeShowed` (AC5's
  display and View setting claim, through the generator the app's export
  shares with the loupe; see the AC5 row for why that is the only path).
- **Q5: fixed, docs.** **For the owner** now points at `qa.md`'s P1 to P4 and
  no longer says the spike's samples are gone (they are in the session
  scratchpad QA names; not moved or deleted), and the folders are made before
  photos are copied into them.
- **Q6: #316, not fixed here.** It did weaken evidence on this branch: the
  turned HEIC fixtures Core Image writes (`iso` in `HDRExportFidelityTests`,
  `iso.heic` in `HDRExportJobTests.makeLibrary`) decoded at 1600 × 1200 with a
  black band instead of 1200 × 1600, so the `iso` cases of AC4, AC5, AC6 and
  AC16 measured a cropped, unturned picture against a reference cropped the
  same way (still a fair encoding comparison, but not a turned photo). Measured
  in a scratch copy: Core Image's turned HEIC (fidelity and job) 1600 × 1200 and
  320 × 240 in the app's render and in `CIImage(contentsOf:)`, ImageIO's
  thumbnail 1200 × 1600 and 240 × 320; `appleHEIC` and `both` (written by
  ImageIO) 1200 × 1600 everywhere; `appleJPEG` is upright. Both fixtures now
  use `HDRTestImages.writeISOGainMapThroughImageIO` (Core Image writes the
  upright file, ImageIO writes picture and gain map again with EXIF 6), and
  `turnedSourcesDecodeUpright` pins 1200 × 1600 for the three turned kinds.
  The `iso` numbers moved slightly (tables above); every limit holds.
  `writePatternedGainMap` itself is unchanged, so #282's tests are untouched.

## QA findings, second pass (`qa.md`, at 286ea5e)

- **Q7 (AC8): ruled (owner, 2026-11-29), fixed, tests and docs only.** No
  product code changed.
  - Test: the **iptc** original of `iptcBlockKeptThoughImageIODoesNotReadIt`
    now also holds Q7's seven fields (QA's `wide.heic` is that fixture's method
    with more fields), and the test pins them (AC8 row). `expectSameMetadata`
    compares ImageIO's XMP view too (`xmpView`, `xmpText`), in every caller:
    nothing added, exactly the pinned tags missing, every other value equal.
    That changed `keepsTheSDRExport` and `onlyPhotosWithHDROnGetAGainMap` as
    well: their HDR files lack only `iio:hasIIM` at the levels that write an
    IPTC block (`unreadXMPWithLibraryFields`). Their earlier assertions are all
    kept; the derived dates and RI-E3's nine stay pinned as before.
  - The fixture exercises the condition QA found: Object Name becomes the
    library's title (asserted), so the export writes an XMP packet of library
    fields (`dc:title` asserted in the SDR export's XMP view). Measured on
    macOS 27.2.1 with Object Name taken out (a temporary mutation): the HDR file
    then reads back all sixteen IPTC fields from both files, and its XMP view
    lacks only `iio:hasIIM`. So without a library field nothing is left out,
    which is why the guide says "may not".
  - What was measured matches the revised AC8 exactly (properties and XMP
    view), at all four levels; no requirements issue. One reading to note: the
    HDR files of `makeLibrary`'s photos lack `iio:hasIIM` at Copyright only
    too. AC8 lists the marker in its XMP sentence without a level (its "At
    Copyright only and None it leaves out none of these" is about the
    `{IPTC}` fields, which hold at Copyright only), so it is pinned there.
  - Mutations, each run once and reverted (the test file restored from a copy
    and checked identical; `Sources/` restored with `git checkout` and clean):
    Urgency taken out of the pinned fields: fails at All and All except
    location (`unread == unreadIPTC`). `photoshop:CaptionWriter` taken out of
    the pinned tags: fails at both (`unreadTags == unreadXMP`). Object Name
    taken out of the fixture: the title check, both pins and the `dc:title`
    check fail. The SDR values check given a wrong Urgency and a one-item
    Supplemental Category: fails for both at both levels. `iio:hasIIM` taken out
    of `unreadXMPWithLibraryFields` at Copyright only: `keepsTheSDRExport`
    fails for both photos at both qualities. In `GainMapAttachment.attach`,
    the XMP segment's "Probe object" changed to "Probe objecu" (same size): the
    properties check and "XMP values" fail at All and All except location.
    `dc:title` renamed `dc:titlf` there: "XMP tags added", "XMP tags ImageIO
    has only for the SDR export" and "XMP values" fail in all three tests.
  - User guide: the Export HDR item's metadata sentences follow AC8's last
    sentence: Apple's apps and macOS may not show or report the place names,
    headline, credit, source, special instructions, category, supplemental
    categories, urgency, job identifier, caption writer, subject code and
    genre from the original's IPTC fields, nor the worked-out IPTC dates;
    Spotlight may not list the caption writer among the authors; the fields
    stay in the file and the capture date is unaffected.
- **Q8: not this branch's** (the SDR path drops a gain-map JPEG original's
  IIM-only fields, on `develop` too). QA proposes the issue.

### Determinism

Structural argument: what the file tests compare (picture, profile and JFIF
bytes, metadata block sizes, ImageIO dictionaries) doesn't depend on the order
of records inside a block, the one difference two exports of a photo were seen
to have (C1, #302). At None whole files are compared; there the export writes
an APP13 block of 58 bytes with no IPTC records, the same every run (below).
`GainMapAttachmentTests` is seeded or strided, with no shared state.

Runs, as evidence the comparisons are both exercised and stable: the three
suites (`HDRExportJobTests`, `HDRExportRuleTests`, `GainMapAttachmentTests`;
the review's "four" counted the file `HDRExportTests.swift`, which holds
`HDRExportRuleTests`) run alone, each run its own process: **100 of 100
passed** with the code before the L1 change and **60 of 60 passed** after it.
A temporary probe (a print, removed before the commit) counted how many of the
24 export comparisons per run differed byte for byte: 973 of 2,400 and 621 of
1,440, every run having at least 3, none at metadata None. So the old
whole-file assertions would have failed in all 160 runs, and the new ones held
in all 160. The reviewer saw the old test fail 4 of 5; 160 clean runs rule out
a residual failure rate above about 2% (3/160) at roughly 95%, beside the
structural argument. Commands:
`swift test --skip-build --filter "HDRExportJobTests|GainMapAttachmentTests|HDRExportRuleTests"`
in a loop, after `swift build --build-tests`.

Tests added after QA. Structural: `brighteningFollowsThePicture`,
`turnedSourcesDecodeUpright`, `sameFileWhateverTheLoupeShowed`,
`mastersByLinkAndByContent` and `neverReadsBackTheDestination` render or write
fixed inputs into folders of their own and share no state with other tests;
none waits on timing. `stoppedMidwayLeavesOnlyWholeFiles` does depend on
timing (how many renders finish after Stop), so its assertions are the ones
that hold for every order: Stop comes from the first `progress` call, after
which no render starts, and at most one other is running (two at a time), so
1 or 2 of 6 files are written; whatever is written is whole and nothing else
is left. Runs: `HDRExportJobTests` with
`brighteningFollowsThePicture` and `turnedSourcesDecodeUpright`, each run its
own process, **30 of 30 passed**. That bounds a failure rate above about 10%
(3/30) at roughly 95%; the argument above is the evidence for lower rates.
Command: `swift test --skip-build --filter
"HDRExportJobTests|HDRExportFidelityTests/(brighteningFollowsThePicture|turnedSourcesDecodeUpright)"`
in a loop, after `swift build --build-tests`.

After the RI-E3 ruling (`iptcBlockKeptThoughImageIODoesNotReadIt` new;
`expectSameExport` now also compares `IIMBlock`, so `keepsTheSDRExport` and
`onlyPhotosWithHDROnGetAGainMap` changed too). Structural: the IPTC block is
compared as its records sorted by their bytes, its other resources by id and
bytes, and its digest (resource 0x0425, which follows record order) by size
only, so
nothing compared depends on record order (#302); the ImageIO comparison is of
dictionaries and of a set of keys; the sources are fixed synthetic files in a
folder of the test's own, no shared state, no timing. That record order is
really exercised: in a temporary probe (a print, removed before the commit),
1 of 3 runs wrote the **iptc** original's HDR and SDR blocks at All with their
12 records in different orders, and passed; earlier, 973 of 2,400 export
comparisons differed byte for byte (above). Runs: the three tests, each run
its own process, **30 of 30 passed**, bounding a failure rate above about 10%
(3/30) at roughly 95%; an order-dependent comparison would fail at the
measured reorder rate (about 4 in 10 comparisons) in nearly every run. That
the pin is exact was seen on the first run: with DigitalCreationDate and
DigitalCreationTime pinned for an original without Exif's digitized date,
the test failed naming the two keys. Command: `swift test --skip-build
--filter "HDRExportJobTests/(iptcBlockKeptThoughImageIODoesNotReadIt|keepsTheSDRExport|onlyPhotosWithHDROnGetAGainMap)"`
in a loop, after `swift build --build-tests`.

After the third code review pass (C5, C6): `sameFileWhateverTheLoupeShowed`
stays structural (fixed inputs, its own generator and folder, no timing).
`stoppedMidwayLeavesOnlyWholeFiles` depends on timing only in which of 1 or 2
it writes; the bound holds for every order (C6 above). Runs, the two tests,
each run its own process: **30 of 30 passed**, bounding a failure rate above
about 10% (3/30) at roughly 95%; the argument is the evidence below that. In a
further 30 runs with a temporary print of the count (removed before the
commit), every run wrote 2: the second render, already running, always
finished before Stop could reach it on this Mac (M4 Pro), so the 1 case was not
seen here. Command: `swift test --skip-build --filter
"HDRExportJobTests/(sameFileWhateverTheLoupeShowed|stoppedMidwayLeavesOnlyWholeFiles)"`
in a loop, after `swift build --build-tests`.

After Q7 (the three tests that call `expectSameExport` changed): structural as
after RI-E3, and the XMP view adds no order dependence: it is a dictionary keyed
by tag, an unordered array's items and a structure's fields are sorted before
they are compared, and the file holds no value carrying the date of the run (the
export code sets no XMP date or instance id, and the **iptc** SDR export's XMP
view, listed whole in a mutation run, has no date of the run or id). The tags
ImageIO makes from the IIM block, whose record order varies (#302), are SDR-only
and set aside by the pin before values are compared. Runs: the three tests, each
run its own process, **30 of 30 passed**, bounding a failure rate above about
10% (3/30) at roughly 95%; the argument is the evidence below that. Command:
`swift test --skip-build --filter
"HDRExportJobTests/(onlyPhotosWithHDROnGetAGainMap|keepsTheSDRExport|iptcBlockKeptThoughImageIODoesNotReadIt)"`
in a loop, after `swift build --build-tests`.

## Code review, fifth pass (`code-review.md`, at 21edae0)

- **C8 (Nit): fixed, comment only.** The doc comment on `unreadIPTC`
  (`HDRExportJobTests.swift`) no longer says a gain-map segment sends ImageIO
  down a path that doesn't read the IIM block. It now says what was measured
  (Q7 above): the HDR file holds the block; ImageIO leaves out the IIM-only
  fields and the derived dates when the gain-map JPEG also has an XMP packet of
  library fields (both originals there have one), and without a library field
  it reads all sixteen back. No code, no assertion and no product change. The
  test's name (`iptcBlockKeptThoughImageIODoesNotReadIt`) is kept, since status,
  QA and the review name it; its title already says "leaves out exactly the
  pinned fields". After the change: `swift build --build-tests` clean,
  `swift test --skip-build --filter HDRExportJobTests` 16 tests passed, the CI
  toolchain build `Build complete!` (2026-11-29).

## Latest results

After step 7 (RI-E4, C13, CI run 46320101992; 2026-11-29, macOS 27.2.1, M4 Pro):

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean; no warning in the changed files (the earlier warnings in other test files only) |
| Full suite | `swift test` | 1728 tests in 234 suites passed, 116 s (three new tests: `coreImageJFIFHeaderIsAccepted`, `tinySizesAttach`, `tinyExportIsWrittenInHDR`) |
| HDR suites, repeated under load | `swift test --skip-build --filter "HDRExport\|GainMap"`, 8 runs in a row while other builds and tests ran | 8 of 8 passed (79 tests each, 64 to 68 s) |
| New tests fail without the change | the JFIF case of `checkPicture` removed, the rest as committed | 4 tests failed, 22 issues: `coreImageJFIFHeaderIsAccepted` 4 (both cases refused, both forms), `refusesEverythingElse` 10 (every new source refused by the old blanket rule at the first JFIF, without the pinned detail), `tinySizesAttach` 6 (Core Image's file refused at each size: "a segment other than its ISO 21496-1 metadata: APP0 'JFIF'"), `tinyExportIsWrittenInHDR` (both photos `hdrFailed`); restored after |
| CI run 46320101992's failure, locally | `otherFormAtRealSizeThroughTheJob`: 30 runs alone; 40 runs after `largePhotoIsWrittenInHDR` (48 MP) while the 8 suite runs above ran beside them; 20 more alone and under load (CI toolchain build); and once in each of the 8 suite runs | 98 of 98 passed: rules out a local failure rate above about 3% (3/98) at roughly 95%; says nothing about the runner |
| Output against f50607d | `photocli export`, f50607d and this tree (each `swift build -c release --product photocli` in a scratch copy), one scratch library each (`photobench import`) of 6 gain-map photos with HDR on (ISO 1200 x 900 and 320 x 240 turned, Apple-only 1600 x 1200, both maps 1900 x 1425, ISO 2000 x 1500, and spike #311's public Ultra HDR sample) | 7 settings (fit box 3 at None and All, fit box 3 sRGB, fit box 2, fit box 1, long edge 1600, and HDR off at fit box 3): both builds wrote all 36 HDR and 6 SDR files with no failure; **42 of 42 byte for byte equal** (at All the IPTC order happened to match, #302). Every tiny HDR file (30: 3 x 2, 2 x 3, 2 x 2, 1 x 1) has the 18-byte header first in its gain map picture and reads back here with an ISO gain map and headroom above 1 (2.36 to 6.31) |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | first run failed: "unable to type-check this expression in reasonable time" in the test helper `jfif(…)`; built in steps; then `Build complete!`; `swift test --skip-build` there, `GainMapAttachmentTests\|GainMapFormTests\|HDRExportJobTests`: 35 tests passed. `/Applications/Xcode_26.3.app` is a symlink to `/Applications/Xcode-26.3.0.app` |
| Bundle | `Scripts/build-app.sh` | built and signed (`build/Gus.app`) |

After step 6 (QA Q9, Q10; 2026-11-29, macOS 27.2.1, M4 Pro):

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean; only the earlier `SmartAlbumTests` and `VirtualCopiesTests` warnings |
| Full suite | `swift test` | 1725 tests in 234 suites passed, 120 s (1724 in 113 and 116 s on runs before `scanWalkIsBounded` and the bounded walk) |
| HDR suites | `swift test --filter "HDRExport\|GainMap"` | 76 tests in 9 suites passed, 63 s |
| New tests fail without the change | `GainMapAttachment.swift` from a0bac7b | 6 tests failed, 32 issues (step 6); restored after |
| Repeated | the six new and changed tests then, `--skip-build`, 10 runs | 10 of 10 passed, 4.5 to 4.6 s each |
| Ultra HDR sample | `ULTRAHDR_SAMPLE=<copy of spike #311's 00-source-pixel-ultrahdr.jpg> swift test --filter HDRExportFidelityTests` | 8 tests passed, 116 s (step 6) |
| Output against f50607d | `photocli export`, both builds, 11 photos × 6 settings | 66 of 66 byte for byte equal (step 6), run again on the final code |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | first run failed: "unable to type-check this expression in reasonable time" in `checkRestartTable`'s message; split into steps; then `Build complete!`, no warning in this branch's files; `swift test --skip-build` there, `GainMapAttachmentTests\|GainMapFormTests` and the three new job tests: 14 tests passed (final code). `/Applications/Xcode_26.3.app` is a symlink to `/Applications/Xcode-26.3.0.app` |
| Bundle | `Scripts/build-app.sh` | built and signed (`build/Gus.app`) |

After step 5 (L2, C11, C12; 2026-11-29, macOS 27.2.1):

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean; only the earlier `SmartAlbumTests` and `VirtualCopiesTests` warnings |
| Full suite | `swift test` | 1719 tests in 234 suites passed, 118 s |
| HDR suites | `swift test --filter "HDRExport\|GainMap"` | 70 tests in 9 suites passed, 63 s |
| New cases fail without the change | see step 5 | 11 issues in 2 tests; restored after |
| Output unchanged | temporary capture test, `cmp` | as step 5 says |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | `Build complete!`, no new warning; `swift test --skip-build` there, `GainMapAttachmentTests\|GainMapFormTests\|headroomOnlyInTheXMPForm`: 9 tests passed |
| Bundle | `Scripts/build-app.sh` | built and signed (`build/Gus.app`) |

After step 4 (C9, C10, AC19 in the ISO form, O3; 2026-11-29, macOS 27.2.1):

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean, no new warnings |
| Full suite | `swift test` | 1719 tests in 234 suites passed, 113 s (`gainMapPictureBreakingAC19Fails` and `headroomOnlyInTheXMPForm` added) |
| HDR suites | `swift test --filter "HDRExport\|GainMap"` | 70 tests in 9 suites passed, 63 s |
| New refusals fail without the change | `GainMapXMP.swift` and `GainMapAttachment.swift` from 4b38d70, the renderer's test hook kept, `swift test --filter "GainMapFormTests\|gainMapPictureBreakingAC19Fails"` | both tests failed, 32 issues: `refusesEverythingElse` 23 (17 of the 23 new sources accepted, 6 refused for another reason), `gainMapPictureBreakingAC19Fails` 9 (each of the three sources written in HDR); restored after |
| Output unchanged | temporary capture test, 32 exports before and after, `cmp` | the 20 run-stable files byte-identical; the 8 HDR files of the other 12 with the same index, marker, gain map picture and length (step 4) |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | `Build complete!`, only the earlier `VirtualCopiesTests` and `SmartAlbumTests` warnings; `swift test --skip-build` there, `GainMapAttachmentTests\|GainMapFormTests\|headroomOnlyInTheXMPForm`: 9 tests passed |
| Bundle | `Scripts/build-app.sh` | built and signed (`build/Gus.app`) |

Determinism of the new tests, by structure: `refusesEverythingElse`,
`acceptsTheGainMapsOwnDescription` and `headroomOnlyInTheXMPForm` take fixed
bytes or dictionaries and an ImageIO encode of a flat picture, with no timing,
randomness or shared state; `gainMapPictureBreakingAC19Fails` runs the job, but
whether a photo fails depends only on the fixed source attached (a pure
function of its bytes), not on render order or timing.

After ruling 17's change (2026-11-29, macOS 27.2.1):

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean; the only warnings are the earlier ones in `SmartAlbumTests` and `VirtualCopiesTests` |
| Full suite | `swift test` | 1717 tests in 234 suites passed, 114 s (the diagnostic's tests gone, `GainMapFormTests` added) |
| HDR suites | `swift test --filter "HDRExport\|GainMap"` | 68 tests in 9 suites passed, 62 s |
| New tests fail without the change | the XMP-only branch replaced by the old refusal, `swift test --filter "GainMapAttachmentTests\|GainMapFormTests"` | 4 of 8 tests failed, 38 issues: `bothFormsAttach` (xmp), `xmpFormReadsBack`, `acceptsTheGainMapsOwnDescription` (all four accepted packets refused), `refusesEverythingElse` (32 of 36 refused for another reason than their own); restored after |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | `Build complete!`, no warning in this branch's files; `swift test --skip-build` there with the same filter: 8 tests passed |
| Bundle | `Scripts/build-app.sh` | built and signed (`build/Gus.app`) |

Before ruling 17:

| What | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean, no new warnings (after Q7's test; also after the third review's fixes, C5 to C7, and the RI-E3 test; the only warnings are the earlier ones in `SmartAlbumTests` and `VirtualCopiesTests`) |
| Full suite | `swift test` | 1712 tests in 233 suites passed, 120 s (after Q7's test; 113 s after the third review's fixes; 114 s after the RI-E3 test; 1711 after the QA fixes, 1705 after the review fixes) |
| Fidelity | `swift test --filter HDRExportFidelityTests` | 8 tests passed alone, 62 s, numbers above (after the QA fixes; unchanged since) |
| New and changed suites, repeated | see **Determinism** | 30 of 30 passed (after Q7, the three tests changed); 30 of 30 after the third review's fixes (the two tests changed); 30 of 30 after the RI-E3 test; 30 of 30 after the QA fixes; earlier 160 of 160 |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | `Build complete!` after C8's comment fix (2026-11-29), after Q7's test (2026-11-29), after the third review's fixes and after the RI-E3 test, no warning in this branch's files (the same `SmartAlbumTests` and `VirtualCopiesTests` ones); also after the QA fixes, and after the review fixes, at 79e38cf and 173ea2c. `/Applications/Xcode_26.3.app` is a symlink to `/Applications/Xcode-26.3.0.app`. The first run at the first pass failed: `appleOnlyMapsAreFittedByAnotherRule` was too much for that type checker ("unable to type-check this expression in reasonable time"); its arithmetic moved to `rules(sdr:full:display:headroom:)` in steps (173ea2c). |
| Bundles | `Scripts/build-app.sh all` | both built and signed after the third review's fixes and after the RI-E3 test (`build/Gus.app`, `build/Gus Importer.app`); also after the QA fixes |
| Previous-build comparison | `develop` at ce5aaa2, `photocli export` | AC1 above |

## For the owner (AC15, AC18)

The steps are `qa.md`'s **For a person**, P1 to P4 (QA Q5: they replace the
ones this section had, which said spike #311's samples were gone and had you
copy photos into a folder before the command that makes it). In short: the
first command there copies the spike's samples, which still exist (27 files
with the Ultra HDR source and `README.txt`, path A files and the two path B
`-hdr-mux.jpg` files) in a session's temporary folder that does not survive a
restart, so run it soon; then make the folders, copy your own iPhone photos
into `~/gus-qa286/photos` (one taken upright, and one from before iOS 18 if you
have it), build, copy the bundle with an identifier of its own, import with
`photobench`, and run that copy with `--library-root ~/gus-qa286/library`.
P1 is AC15, P2 is AC18 (the samples first, then the build's own files: the
samples were made by the spike, not by this build).

One fact for P2 from RI-E3: the spike's path A files (`-hdr.jpg`) lose the
same IPTC fields in macOS's reader as the path B ones, so metadata is no
reason to prefer either; only what each viewer shows is.

## Known limits

- Apple-only gain maps: on a display between SDR and the photo's headroom the
  export can show up to about 0.07 stops brighter in mid-tones than the loupe
  (RI-E1, accepted; in the user guide).
- ImageIO reports no `{JFIF}` dictionary for the HDR file though the segment is
  there (AC8, RI-E2, accepted in the PRD).
- At any metadata level but None, two exports of one photo, in one process or
  two, can differ in the order of the IPTC block's records and in that block's
  digest (#302; code review C1). Between two exports of one kind, pictures,
  profiles and fields and values are the same; only metadata None gives
  byte-identical files. (An HDR file against the SDR export: see the next
  item.)
- RI-E3, accepted (owner, 2026-11-28): the HDR file holds the SDR export's
  metadata, but macOS's ImageIO, Core Image's properties and Spotlight don't
  read its IPTC (IIM) block, so they show no field that reaches the export
  only through it (place names, Headline, Credit, Source, Instructions from
  the original's IPTC) and ImageIO and Core Image none of the IPTC date fields
  ImageIO derives from Exif; the Exif capture date reads. So as ImageIO reads
  them, path B's metadata is not identical to the SDR export's for such
  originals. ExifTool reads all of it (QA). In the user guide; pinned by
  `iptcBlockKeptThoughImageIODoesNotReadIt`. Q7, accepted (owner,
  2026-11-29): the same for Category, Supplemental Category, Urgency, job
  identifier, caption writer, subject code and genre, with their XMP tags, and
  Spotlight may not list the caption writer as an author. In the cases measured
  (QA's and this test's), such fields were left out only when the photo also
  had a library field the export writes (title, creator, keyword); without one
  they read back. Other
  IPTC fields were not measured (ImageIO didn't carry them into the SDR
  export from QA's originals), and the ruling doesn't cover them. Core Image
  reports no `{JPEG}` dictionary for an HDR file (allowed by AC8).
- Viewers other than macOS's ImageIO and Core Image are untested until AC18.
- Ruling 17, the XMP-only form (where Core Image writes no ISO 21496-1 data,
  seen on macOS 26.7.2): the primary picture carries no gain-map XMP, so
  viewers outside Apple's will probably show such a file in SDR (untested;
  one sentence in the user guide, O1). No viewer check is tracked (O5). The
  file this build assembles in that form has been read back only on CI.
- AC19 is enforced by the export in both forms (step 4; before it, the ISO
  form's half was checked by `gainMapPictureHoldsNoMetadata` only). A macOS
  release that writes XMP or anything else beside ISO 21496-1 data in the gain
  map picture makes every HDR export there fail with `hdrFailed` until the app
  is updated (O6's default; Include HDR off still exports). Likewise a release
  whose XMP-only packet has a toolkit name other than `XMP Core <digits and
  dots>` or wrapper data other than the standard: `macOSFormIsAccepted` on that
  release says so.
- Core Image's restart-marker table (`AROT`, step 6) is accepted as measured
  on macOS 27.2.1 only: entries that are the scan's last restart markers, zeros
  after. On macOS 26.7.2 (CI run 46320101992) the real-size tests passed:
  Core Image's file at 4032 x 3024, 3025 x 4033 and 400 x 8201 is accepted
  and 12 MP, 3025 x 4033, 400 x 8201 and 48 MP photos are written in HDR
  through the job; whether that release writes the table is not shown (the
  tests require it on 27 or later only). A release that writes it another way
  fails every HDR export of 3,000,000 pixels or more, with the table's bytes
  in the reason (`realSizesAttach` on that release shows it).
- Core Image's JFIF header in a tiny gain map picture (an HDR export a few
  pixels across, e.g. a fit box of 3) is accepted as measured on macOS 27.2.1
  only: exactly those 18 bytes, first (RI-E4, step 7). A release that writes
  another JFIF header there makes those tiny HDR exports fail with
  `hdrFailed`, the header's bytes in the reason (`tinySizesAttach` on that
  release shows them). Whether macOS 26 writes one is unknown until CI runs
  `tinySizesAttach`.
- CI run 46320101992 (macOS 26.7.2): one export of a 12 MP ISO HEIC failed
  once with `noUsableGainMap` where the same original exported a moment
  before; unexplained (step 7). If the cause is a transient decode failure in
  `GainMap.read`, a user's HDR export can fail that way too, reported as "no
  usable gain map" (no SDR file is written, as R11 wants).

### Watch on the first CI run on macOS 26 after ruling 17

Result (run 46308386047 for 54514a6, as relayed by the main session): the
XMP-only export works there; 1717 tests, 28 issues, all `added ["Headroom"]`
(`HDRExportJobTests.swift` lines 405, 446 and 646 at 54514a6, the first item
below); AC4, AC6, AC16, AC19 and the exact XMP and IPTC pins passed. The
owner accepted `Headroom` under O3 (step 4); allowed in the XMP-only form only.

Most HDR tests run there for the first time (they failed at the export
before). Nothing below was changed ahead of a result (O2, O3: a miss goes
back to the owner, no pin or limit moved speculatively):

- AC8's "nothing added but what describes the gain map": on 26.7.2 ImageIO
  reported a top-level `Headroom` property for Core Image's file, which 27.2.1
  does not. If it does so for the HDR export, `expectSameMetadata` fails with
  `added ["Headroom"]` (it allows only `Groups` and `{MPF}`, `gainMapKeys`).
  It describes the gain map, so AC8's wording seems to allow it, but whether to
  add it is the owner's (O3).
- AC8's pinned unread IPTC and XMP fields, measured on 27.2.1 only (O3).
- AC4, AC6, AC16 in the XMP-only form (O2), and `xmpFormReadsBack`.
- Every failure message on a refused or mismatched file names its segments
  (`GainMapAttachmentTests.describe`, `HDRExportJobTests.explain`), so one run
  says what that release wrote.
- The Ultra HDR sample and real iPhone files were not measured in this pass
  (none in the repository; the owner's files are AC15's).
- An HDR export encodes the picture a second time to derive the gain map
  (Core Image's JPEG, of which only the gain map is kept): more time and
  memory per HDR photo, as spike #311 measured for path A (0.17 s against 0.09
  s, about 200 MB more, for 12.5 MP). Not measured again here.

## Requirements issues

### RI-E4 (non-blocking). JFIF in the gain map picture of a tiny export: closed

**Closed** (product manager, 2026-11-29; the PRD's AC19 revised): option (a)
with exactly 72 x 72 dpi: AC19 allows, in both forms, the plain JFIF header
Core Image writes in a gain map picture a few pixels across, exactly version
1.02, 72 x 72 dpi, no thumbnail and nothing after; any other JFIF segment
fails, and an HDR export that small is written and meets AC2. Built in step 7.
The question as it was raised:

What I hit (step 6, looking for Q9's kind of miss): for a picture 1 to 3
pixels wide, 1 pixel high, or of a few pixels (seen: 1 x 1, 3 x 3, 3 x 100,
4 x 2, 5 x 2, 50 x 1, 2000 x 1; not: 4 x 4, 4 x 100, 100 x 2, 100 x 3,
2000 x 2), Core Image's gain map picture is written by another encoder and opens
with an APP0 JFIF segment: `JFIF\0`, version 1.02, units dpi, 72 x 72, no
thumbnail (16 bytes in all; the density is Core Image's, not the export's
pixels per inch). Step 4's rule refuses any APPn but the description and the
profile, so such an HDR export fails with `hdrFailed`; f50607d wrote it. Only
an export that small is affected (a fit box, a percentage or a crop a few
pixels across).

AC19 names Exif, IPTC, XMP and values from the photo or library; a JFIF
header is none of them, but step 4's rule (reviewed, with JFIF in its refusal
tests) refuses it. Options:

- (a) Accept a JFIF segment in the gain map picture only when it is exactly
  that header: 16 bytes, version 1.x, no thumbnail (any density, or exactly 72
  x 72 dpi). Small code change and two test rows; the refusal tests "JFIF
  beside the XMP" and "JFIF beside ISO data" keep refusing other JFIF bytes.
- (b) Leave it: HDR exports that small fail with the existing message
  and the advice to turn off Include HDR. No change; one line in Known limits
  (there now).

Recommendation: (b) unless the owner wants f50607d's behavior back exactly;
nobody exports a 3-pixel HDR file, and every byte accepted is one more rule to
review. Either way it is the product manager's call, as it is about what AC19
lets through.

### RI-E3. Metadata macOS's readers don't read from the HDR file (QA Q1): closed

**Closed** (owner, 2026-11-28): option (a), accept and document, no product
code change. Done: `iptcBlockKeptThoughImageIODoesNotReadIt` pins the fields
below per original and level (with the derived dates measured again: they need
Exif's digitized date for DigitalCreationDate and DigitalCreationTime, which
the test's **dated** original carries as a camera's does), checks the IPTC
block is in the HDR file with the SDR export's records, and the user guide's
Export HDR item says what macOS's readers leave out, naming the two readers
checked and nothing more. The question as it was raised:

For the owner (through the product manager). Measured on macOS 27.2.1 with
this branch's writer, in a scratch copy (nothing committed): five ISO gain-map
HEICs with HDR on, exported in SDR and in HDR in Display P3 at every metadata
level. **dated**: Exif capture date 2024:05:01 10:15:30 +02:00 and one library
keyword. **IPTC**: the original's IPTC City, Province/State, Country and its
code, Sub-location, Headline, Credit, Source, Special Instructions, Object
Name; no date, no library fields. **library**: every library field (keywords,
creator and job title, copyright, usage terms, contact, title, caption, alt
text, extended description); no date, no IPTC. **everything**: all three.
**bare**: none.

What ImageIO (`CGImageSourceCopyPropertiesAtIndex`) reads from the SDR export
and not from the HDR file (`{IPTC}` entries; nothing else differs but
`{JFIF}`, RI-E2, and the gain map's own entries):

| Original | All | All except location | Copyright only | None |
|---|---|---|---|---|
| dated | DateCreated, TimeCreated, DigitalCreationDate, DigitalCreationTime | the same | nothing | nothing |
| IPTC | City, Province/State, Country/PrimaryLocationName, Country/PrimaryLocationCode, SubLocation, Headline, Credit, Source, SpecialInstructions | Headline, Credit, Source, SpecialInstructions | nothing | nothing |
| library | nothing | nothing | nothing | nothing |
| everything | both rows above (13) | both rows above (8) | nothing | nothing |
| bare | nothing | nothing | nothing | nothing |

(Object Name is the library's title at every level, so it is replaced in both.)
In ImageIO's XMP view (`CGImageSourceCopyMetadataAtIndex`) the HDR file also
lacks the XMP tags ImageIO makes from those IPTC fields (`photoshop:City`,
`State`, `Country`, `Headline`, `Credit`, `Source`, `Instructions`,
`Iptc4xmpCore:Location`, `CountryCode`, `Iptc4xmpExt:Headline`) and its own
marker `iio:hasIIM` (also for **library**).

- **Why.** Either segment that makes the file a gain-map JPEG (the MPF index or
  the ISO version marker) sends ImageIO down another path (it reports the type
  as `public.heic` after reading), and that path ignores the IPTC (IIM) block,
  which is in the file byte for byte as in the SDR export. Fields the export
  also writes as XMP (keywords, caption, title, creator, copyright, usage
  terms, contact) still read as IPTC, because ImageIO fills the IPTC
  dictionary from XMP. The four date fields are not stored in either file:
  ImageIO derives them from the Exif dates, only for a file whose IIM block it
  reads.
- **The capture date.** Exif `DateTimeOriginal` reads back the same from the
  HDR file at All and All except location (Copyright only and None drop Exif
  in both files, as today), and so does ImageIO's XMP `photoshop:DateCreated`,
  which it makes from Exif in both files.
- **Readers checked by API.** ImageIO (properties and XMP view); Core Image's
  `CIImage.properties`: the same fields missing, and also no `{JPEG}`
  dictionary (chroma subsampling, quantization tables) for any HDR file,
  None included; Spotlight's image importer (`mdimport -t -o`, test mode,
  nothing indexed): the HDR file has no `kMDItemCity`, `kMDItemStateOrProvince`,
  `kMDItemCountry`, `kMDItemHeadline`, `kMDItemInstructions`,
  `kMDItemXMPCredit`; `kMDItemContentCreationDate` is the same, so the
  **dated** case loses nothing there. Not checked: Preview's inspector, Photos,
  the Finder's Get Info, Quick Look, iOS; they may well read through ImageIO,
  but that wasn't verified. ExifTool reads every value from both (QA).
- **Path A is no way out.** The spike's own samples, read now: the path A
  file (`pixel-meta-displayP3-all-q90-hdr.jpg`) and the path B one (`-hdr-mux`)
  lose the same IPTC fields against the SDR file (City, Country, DateCreated,
  TimeCreated, DigitalCreationDate, DigitalCreationTime, `iio:hasIIM`); path A
  also adds `PrimaryImage`, Exif `ColorSpace` and `ComponentsConfiguration`.
  The spike's "Metadata against the SDR export: Identical" for path B was
  wrong: it missed this.
- **Prototype (throwaway).** On the HDR path only, the writer adds the IIM-only
  fields to the XMP packet under their IPTC Core names (`photoshop:City`,
  `State`, `Country`, `Headline`, `Credit`, `Source`, `Instructions`;
  `Iptc4xmpCore:Location`, `CountryCode`), from the same IPTC dictionary it
  writes into the IIM block. Result: ImageIO and Core Image read the same
  `{IPTC}` place, Headline, Credit, Source and Instructions values from the HDR
  file as from the SDR export at All and All except location, and Spotlight
  shows the same six attributes with the same values. The compressed picture,
  profile and JFIF segment stay the SDR export's byte for byte at every level
  and the IIM block keeps its size; only the XMP segment grows (183 to 394
  bytes here). It does not bring back the four date fields: an XMP
  `photoshop:DateCreated` is not turned into them, and ImageIO then also wrote
  new date records into the IIM block, so the prototype left dates out.
  `iio:hasIIM` (ImageIO's marker) can't be written; `Iptc4xmpExt:Headline`
  could be.

Options:

- **(a) Accept and document.** Extend RI-E2: AC8 is about the metadata the file
  holds; the IIM block is in the HDR file as in the SDR export, and macOS's
  readers not reading it (the fields above) is accepted. The user guide says
  that Apple's apps may not show place names, headline, credit, source and
  instructions that came from the original's IPTC data, and that the capture
  date is unaffected. Cost: the PRD's AC8 line, a user guide sentence, and
  `keepsTheSDRExport` gets the **dated** and **IPTC** originals with the
  missing fields named exactly (so any other difference still fails). No code
  risk. AC1, AC3, AC17 unchanged.
- **(b) Carry the IIM-only fields in the HDR file's XMP**, as the prototype
  did, and accept the four derived date fields. Cost: about 40 lines in
  `ExportMetadata` and `ExportRenderer.write` (a mapping table, HDR path only),
  tests with those originals, a user guide sentence for the dates. AC1
  unchanged (SDR path untouched), AC3 holds (measured), AC8 still needs an
  exception for the dates and the larger XMP segment (the test's "same
  metadata blocks at the same sizes" relaxed for that segment). Risks: only
  IPTC fields with an XMP equivalent can be carried (Content Location, Object
  Cycle, Edit Status, Release and Expiration dates and the like can't); the
  IIM standard limits field lengths (City to 32 bytes, for example) and XMP
  doesn't, so where a writer cuts a long value the two copies disagree (what
  ImageIO does with an over-long value was not checked); XMP-aware readers such as ExifTool see XMP
  copies the SDR export doesn't have, an addition AC8 doesn't allow today;
  it rests on ImageIO behavior observed on 27.2.1 only.
- **(c) Path A** (macOS writes the whole file): no help, measured above, and
  worse for AC3 and AC8.

Recommendation: **(a)**. The photos this feature is for (iPhone and Pixel
gain-map files) carry no IPTC of their own, so their commonest case is the
**dated** row, which (b) can't fix and which costs only ImageIO's derived IPTC
copies of a date the file still states in Exif (Spotlight's creation date is
unchanged). (b) helps originals that other software tagged with place names or
credits, at the price of a second copy of those fields that can drift from the
first; if that matters to the owner it fits better as its own issue (proposed
under **Follow-ups**, to file only if (a) is chosen and the owner wants it).

### RI-E2 (non-blocking). AC8 and ImageIO's JFIF dictionary: closed

**Closed** (product manager, 2026-11-28, in the PRD's Revisions): AC8 is about
the metadata the file holds; ImageIO leaving out its `{JFIF}` entry is accepted
as long as the SDR export's JFIF segment, where it has one, is in the HDR file
byte for byte. `keepsTheSDRExport` checks exactly that at every metadata level
(see AC8 above). The question as it was raised:

What I hit: read back by ImageIO, the HDR file lists the SDR export's fields
and values except the `{JFIF}` dictionary (JFIF version and density). The file
holds the JFIF segment byte for byte (AC3); ImageIO leaves the dictionary out
for any file it reads as having a gain map (measured: either inserted segment
alone hides it; an unknown APP2 segment doesn't). Its density is the
resolution, which reads back the same (`DPIWidth`, `DPIHeight`).

Options: (a) read AC8 as being about the file's metadata, met (the test checks
the segment is kept and the dictionary's absence, and compares everything
else); (b) treat it as a removal and change the writer: nothing in the file
can be changed to make ImageIO list it, short of dropping the gain map.

Recommendation: (a). Confirm, or say what AC8 should read.

## Design questions

None. Two implementation choices for the designer's review: the caption under
**Include HDR** is hidden from VoiceOver because it is the box's hint (§12), so
it is not read twice; and the header's warning wraps to two lines, so the form
moves down by one line when it appears (seen in the snapshot; §13.2 lists this
for a person to judge).

## README

Nothing: no requirement, build command or repository layout changed.

## Follow-ups (proposed issues)

- RI-E3 was ruled (a); file this only if the owner wants it: "HDR exports: carry the
  original's IPTC-only fields as XMP so macOS shows them" (enhancement). Body:
  macOS's readers don't read the IIM block of a gain-map JPEG (#286, RI-E3), so
  an HDR export of an original whose IPTC holds place names, headline, credit,
  source or instructions shows none of them in Apple's apps. Writing those
  fields into the HDR file's XMP packet as well brings them back in ImageIO,
  Core Image and Spotlight without changing the picture (prototype measured in
  `docs/features/gain-map-hdr-export/status.md`, RI-E3); the IPTC date fields
  ImageIO derives can't be. Risks as listed there.

- Step 7, only if a later run shows the cause: "HDR export: a gain map read
  that fails for a moment is reported as no usable gain map" (bug). Body: CI
  run 46320101992 (macOS 26.7.2, #286) failed one HDR export of a 12 MP ISO
  HEIC with `noUsableGainMap` where the same file exported a moment before;
  `GainMap.read` returns nil, not an error, when ImageIO or Core Image give
  nothing for a readable file, so a passing failure reads as the photo having
  no usable gain map. The job tests now print each read step when it happens
  (`HDRExportJobTests.explain`); if that shows a transient failure, read
  failures should be told apart from "no gain map" (and perhaps read again
  once). File only with that evidence.

Nothing else new; Q6 is already #316.
