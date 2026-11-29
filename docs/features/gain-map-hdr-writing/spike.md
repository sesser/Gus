Issue: #311 · Complexity: Spike

# Spike: what macOS can write for an HDR export with a gain map

Status: Done (2026-11-28, 31 of 40 tool calls). Serves the PRD of #286
(`gain-map-hdr-export`). Follows spike #285 (`docs/features/gain-map-hdr/spike.md`,
section 5).

Terms: the **base** is the ordinary SDR picture in the file; the **gain map** is
the extra picture that says how much brighter each part is in HDR; **ISO
21496-1** is the standard way to store one. **MPF** (Multi-Picture Format) is
the JPEG convention for holding a second picture in one file, which is how a
JPEG carries its gain map.

## Question

What can macOS write for #286's HDR export, and does the approved PRD hold?
Seven points: one JPEG with base, ISO gain map, metadata at each level, profile,
pixels per inch and quality (1); sRGB and Display P3 (2); fidelity against AC3
and AC4 (3); the watermark (4); HDR-off sameness (5); size, time, memory (6);
sample files (7).

## Short answer

1. **Yes, two ways.** Path A, system API only: write the base with ImageIO as
   today and add the gain map with `CGImageDestinationAddAuxiliaryDataInfo`; the
   gain map itself comes from Core Image (`.hdrImage`). Path B: keep today's
   export file byte for byte and append the gain map picture by hand (two JPEG
   segments inserted, one picture appended). Both read back with an ISO gain
   map, the color profile, 144 ppi where 144 was asked, and the quality's
   quantization tables. Core Image alone and ImageIO's own HDR encoding are not
   usable.
2. **Yes.** sRGB and Display P3 both work. Adobe RGB and ProPhoto RGB also
   write and read back with the same numbers, so R7's limit is a product
   choice, not something macOS forces.
3. **The tolerances hold only if the PRD names the measure and the reference.**
   Compared pixel by pixel at full size, today's SDR export already differs
   from its own unencoded render by 0.033 to 0.056 stops RMS on a real photo
   (JPEG at quality 0.9), so no second encoding can be within 0.03 of it.
   Compared on means of 8 × 8 pixel blocks, path A's base is within 0.006 stops
   of the SDR export and its HDR reading within 0.010 of the intended HDR
   picture (0.013 on synthetic files). Path B's base is the SDR export's
   (0.0000). Black & White stays exactly gray.
4. **Yes**, by drawing the watermark over the HDR picture before the gain map is
   derived: under its opaque parts the HDR and SDR readings differ by at most
   0.003 stops RMS, with a gain map as large as the picture.
5. **Yes.** The same ImageIO calls without a gain map give today's file byte for
   byte; an implementation that branches only for HDR photos leaves it alone.
6. A 12.5 megapixel photo: 0.17 s against 0.09 s, 617 MB against 431 MB peak,
   3.48 MB against 2.98 MB (+17%).
7. 26 files, listed under **Sample files**.

Findings that touch the PRD: AC3 and AC4 (measure and reference), AC8 (path A
drops one metadata block and adds a few fields), R8's "quality" (the gain map's
own compression does not follow it), and one thing the PRD does not say: which
headroom the file states. See **What this means for #286**.

## What was tried

Environment: macOS 27.2.1 (26B131), Apple M4 Pro, 24 GB, Swift 6.4.2. A copy of
`develop` at ce5aaa2 under the session scratchpad (`git archive`), with a probe
file added to PhotoCore and two commands to `photobench` (debug build; PhotoCore
is optimized in debug). Nothing under `Sources/`, `Tests/`, `Scripts/` or
`Package.swift` is committed. No app was launched, no library opened, nothing
uploaded.

Source files:

| Name here | What it is | Gain map as macOS reports it |
| --- | --- | --- |
| `pixel` | The public Ultra HDR JPEG #285 used (`MishaalRahmanGH/Ultra_HDR_Samples`, `Originals/Ultra_HDR_Samples_Originals_01.jpg`, 4080 × 3072) | ISO, 1020 × 768, headroom 6.31 |
| `iso6` | Synthetic HEIC, 4032 × 3024, orientation 6 (`HDRTestImages.writePatternedGainMap`, `.iso`) | ISO, full size, headroom 2.71, ceiling 4.00 |
| `apple6` | Synthetic HEIC, orientation 6, `.apple` | Apple's only, half size, headroom 4.0 |
| `applejpeg` | Synthetic JPEG, orientation 1, `.apple` | Apple's only, half size, headroom 4.0 |

**The owner's three iPhone files were not available.** #285 names them
(`IMG_0546`, `IMG_0542`, `IMG_0561`) without a place; the one full path the
repository records (`docs/features/heic-exposure-bright/qa.md`) and three
sibling paths in the same QA folder do not exist any more. Nothing else was
searched. So no real iPhone HEIC was measured here: the real photo is the Pixel
file, and Apple-only gain maps are synthetic.

Pictures written, per source (`edited` is exposure +0.4, contrast +20, a crop
with a quarter turn and 3° of Straighten, Distortion 60 and one heal spot):
plain full size in Display P3 and in sRGB; edited full size in Display P3 and
in sRGB; plain at 2048 pixels with and without output sharpening (Standard,
screen); Black & White; a watermark at 2048 pixels and at full size; for
`pixel` also Adobe RGB and ProPhoto RGB at 2048. The edited pictures of `pixel`,
`iso6` and `applejpeg` are smaller than 2048 pixels after the crop, so their
"2048, sharpened" case was not resized; only `apple6`'s was (2419 × 1512 to
2048 × 1280).

How the two pictures are made (the order matters for R4, R5 and R6):

```swift
// rendered: the stack over the decode; placed: the gain map through Distortion and the crop (GainMap.placed)
var base = rendered.transformed(by: shift)                 // to the origin, as ExportRenderer
var gain = placed.transformed(by: shift).settingProperties(placed.properties)
if size != extent.size {
    base = base.resized(to: size)
    if let sharpen = ExportRenderer.outputSharpening(settings) {
        base = AdjustmentRenderer.sharpen(base, sharpen, scale: 1, extent: target)
    }
    gain = gain.resized(to: size).settingProperties(placed.properties)
}
var hdr = map.fullHDR(base, placed: gain)                  // gain last, on the export's own base
if watermark { base = mark.composited(over: base); hdr = mark.composited(over: hdr) }
```

Core Image derives the gain map (macOS 26 for `settingContentHeadroom`):

```swift
let options: [CIImageRepresentationOption: Any] = [
    .hdrImage: hdr.settingContentHeadroom(map.ceiling),
    CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): settings.jpegQuality,
]
let data = engine.withContext { $0.jpegRepresentation(of: base, colorSpace: space, options: options) }
let source = CGImageSourceCreateWithData(data! as CFData, nil)!
let aux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap) as! [CFString: Any]
```

Path A, the calls of `ExportRenderer.write` plus one:

```swift
CGImageDestinationAddImageAndMetadata(destination, cgBase, metadata.xmp, properties as CFDictionary)
CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeISOGainMap, aux as CFDictionary)
guard CGImageDestinationFinalize(destination) else { throw Failure.writeFailed }
```

Path B is in the appendix (35 lines of Python, run on two files).

Measures, all in linear Display P3 relative to SDR white, on every pixel of the
file (not a reduced copy, not windows):

- **Per pixel**: RMS over pixels of log2 of the two luminances' ratio, pixels
  under 0.005 in either skipped (#285's rule).
- **8 × 8 means**: the same after averaging linear light over 8 × 8 pixel blocks
  (a JPEG block; what a viewer at one eighth size shows).
- **Intended HDR**: `hdr` above, the gain map applied last to the export's own
  base. **App's HDR**: `GainMap.fullHDR` of the full-size render, resized (no
  output sharpening, no watermark). The two are the same picture at full size.
- SDR reading: `CIImage(data:)`. HDR reading: `CIImage(data:options:
  [.expandToHDR: true])`.

## Findings

### 1. One JPEG with everything

What each path gives (`pixel`, 2048 pixels, 144 ppi, made-up metadata: creator,
keywords, caption, contact, GPS, IPTC city and country):

| | Path A: ImageIO base + auxiliary gain map | Path B: today's file + appended gain map | Core Image alone, metadata as image properties | ImageIO's `EncodeToISOGainmap` |
| --- | --- | --- | --- | --- |
| ISO gain map read back, headroom | Yes, 6.31; no Apple gain map | Yes, 6.31 | Yes | Yes |
| Base against the SDR export | Another encoding of the same pixels (see 3) | The same bytes | Another encoding | 0.585 stops RMS off: its own tone mapping |
| Color profile | Same bytes (Display P3); none for sRGB, as today | Same bytes | Same bytes | — |
| Pixels per inch | 144 | 144 | **72** at every level but None | — |
| Quality | Same quantization tables as the SDR export, at 0.9 and at 0.5 | Same bytes | — | — |
| Metadata against the SDR export | Differences below | Identical | XMP-only fields lost (alt text, extended description, contact) | — |

- **Core Image alone is out**: it takes no XMP packet, and it wrote 72 ppi.
- **ImageIO's own HDR encoding is out**, as #285 found: it makes its own base.
  The macOS 26 option `kCGImageDestinationEncodeGenerateGainMapWithBaseImage`,
  given our base as a `CGImage`, made `CGImageDestinationFinalize` fail; the
  header documents no value type and nothing else was tried.
- **Path A changes how ImageIO writes the base.** With auxiliary data it takes
  another JPEG writer. Segments of the two files (metadata level All):

  ```text
  SDR export  APP0 JFIF · APP1 Exif · APP1 XMP · APP13 Photoshop (IPTC) · APP2 ICC · SOF0 · DHT ×4 · DQT ×2 · DRI · SOS
  Path A      APP0 JFIF+"AMPF" · APP1 Exif · APP1 XMP · APP2 MPF · APP2 urn:iso:std:iso:ts:21496:-1 · APP2 ICC · APP10 "AROT" · DQT · DRI · SOF0 · DHT · SOS
              then the gain map: APP2 urn:iso:… (its metadata) · APP2 ICC (13 KB) · APP10 "AROT" · DQT · DRI · SOF0 (one component) · DHT · SOS
  ```

  Both are baseline JPEGs with 4:2:0 color and identical quantization tables.
- **Path A's metadata differences** (fields as ImageIO reads them back), the
  same for sRGB and Display P3:

  | Level | Missing in the HDR file | Extra in the HDR file | Changed |
  | --- | --- | --- | --- |
  | All | IPTC city and country, and the XMP `photoshop:City`, `photoshop:Country` ImageIO made from them; IPTC `DateCreated`, `TimeCreated`, `DigitalCreationDate`, `DigitalCreationTime`; `xmp iio:hasIIM`; the JFIF dictionary (version, density) | `PrimaryImage`; EXIF `ComponentsConfiguration`; EXIF `ColorSpace` = 1 on a Display P3 file | none |
  | No location | The four IPTC date fields, `iio:hasIIM`, JFIF | as All | none |
  | Copyright only | `iio:hasIIM`, JFIF | as All, and EXIF `ExifVersion`, `FlashPixVersion`, `SceneCaptureType` and their XMP copies (15 in all) | none |
  | None | JFIF | as Copyright only | none |

  The cause is one block: the HDR file has no APP13 (the IPTC "IIM" record).
  Fields that the export also puts in its XMP packet (keywords, caption, title,
  creator, copyright) still read back as IPTC, because ImageIO fills the IPTC
  dictionary from XMP. Fields that reach the file only through the master's
  IPTC dictionary (place names at level All, anything else a master's IPTC
  holds) are gone. Putting them into the XMP packet should bring them back; it
  is implied by the above and **not shown**: two attempts with
  `CGImageMetadataSetValueMatchingImageProperty` crashed the probe (signal 11,
  cause not found).
- EXIF `ColorSpace` = 1 means sRGB; on a Display P3 file it is wrong, though
  the embedded profile is right. Whether passing 65535 overrides it was not
  tried.
- **Path B** keeps every byte of today's file and adds two APP2 segments (MPF
  and the 34-byte ISO version marker) plus the gain map picture after the end.
  ImageIO reads it as a gain-map photo: ISO gain map present, headroom 6.31,
  SDR reading equal to the SDR export's (0.0000), HDR reading within 0.0035
  (8 × 8) of path A's file. Tried on two files (full size without metadata, and
  2048 pixels with every field). The gain map picture was cut out of a path A
  file; a real implementation would have ImageIO encode it the same way or
  write the gray JPEG and its ISO metadata itself. **Only ImageIO read it**: no
  other viewer was tried, and Apple's own files carry an extra "AMPF" note in
  APP0 that path B's do not.
- **The gain map** Core Image derives: one channel, 8 bit, as large as the base
  (4080 × 3072 for `pixel`), with this metadata (values in stops):

  ```text
  HDRToneMap:Version=1  BaseHeadroom=0  AlternateHeadroom=2.6567 (log2 of 6.31)  BaseColorIsWorkingColor=True
  ChannelMetadata[0]: GainMapMin, GainMapMax, Gamma=1, BaseOffset=0.00001, AlternateOffset=0.00001
  ```

  ImageIO accepts a gain map of another size: one derived from half-size
  pictures (2016 × 1512) attached to the full-size base read back correctly.

### 2. Color spaces

`pixel` at 2048 pixels, path A, 8 × 8 means (stops RMS):

| Color space | Base against SDR export | HDR against intended |
| --- | --- | --- |
| Display P3 | 0.0058 | 0.0066 |
| sRGB (full size) | 0.0051 | 0.0099 |
| Adobe RGB | 0.0063 | 0.0075 |
| ProPhoto RGB (8 bit) | 0.0064 | 0.0095 |

sRGB's HDR figure is higher because the intended picture is not clipped to
sRGB first (the SDR export itself is 0.009 from its unencoded render there).
All four files read back with an ISO gain map and headroom 6.31.

### 3. Fidelity

**The per-pixel measure cannot carry AC3's 0.03.** `pixel`, stops RMS:

| Case | SDR export against its own unencoded render (per pixel / 8 × 8) | Path A base against SDR export (per pixel / 8 × 8) | Path A HDR against intended (per pixel / 8 × 8) | Path A HDR against the app's, resized (8 × 8) |
| --- | --- | --- | --- | --- |
| Plain, full, Display P3 | 0.0333 / 0.0026 | 0.0344 / 0.0035 | 0.0367 / 0.0042 | 0.0042 |
| Plain, full, sRGB | 0.0355 / 0.0090 | 0.0353 / 0.0051 | 0.0387 / 0.0099 | 0.0099 |
| Edited, full, Display P3 | 0.0508 / 0.0122 | 0.0516 / 0.0046 | 0.0546 / 0.0070 | 0.0070 |
| Edited, sRGB | 0.0510 / 0.0123 | — / 0.0046 | — / 0.0071 | 0.0071 |
| Plain, 2048 | 0.0548 / 0.0121 | 0.0604 / 0.0058 | 0.0604 / 0.0066 | 0.0113 |
| Plain, 2048, sharpened | 0.0557 / 0.0162 | 0.0622 / 0.0063 | 0.0617 / 0.0071 | **0.0525** |
| Black & White, full | 0.0349 / 0.0084 | 0.0346 / 0.0034 | 0.0382 / 0.0095 | 0.0095 |

- The first column is today's export, with no HDR in it: JPEG at quality 0.9
  moves a real photo's pixels by 0.03 to 0.06 stops RMS, mostly in the shadows
  (above 0.05 of white it is 0.015 to 0.025). Two encodings of one picture
  differ by about as much. #285's 0.016 to 0.021 were measured on renders
  reduced to 480 pixels, which is why they looked small.
- On 8 × 8 means path A is within **0.0063** (base) and **0.0099** (HDR) on the
  real photo in every case.
- **The reference matters when the export is resized.** Against the app's HDR
  version resized, an export with output sharpening is 0.053 off: that is the
  sharpening, which the SDR export has against the loupe too. Without
  sharpening it is 0.011 (gain applied before or after the resize). Against
  the intended picture (gain last on the export's own base) both are 0.007.
- Synthetic sources, path A, every case: per pixel base 0.004 to 0.013, HDR
  0.004 to 0.016; 8 × 8 base 0.001 to 0.012, HDR against intended 0.002 to
  0.013; against the app's resized 0.011 to 0.028 at 2048 pixels. ISO, Apple
  only in a HEIC with orientation 6, Apple only in a JPEG: no kind stands out.
  Crop, turn, Straighten, Distortion and the spot: no case stands out.
- **Black & White**: the RMS of log2(R/G) and log2(B/G) is 0.00000 in the SDR
  export, the SDR reading and the HDR reading, for all four sources.
- **A half-size gain map** costs fidelity at edges: HDR against intended 0.011
  to 0.021 (8 × 8) on `pixel`, largest single pixel 1.5 to 1.8 stops against
  0.4 to 0.5 with a full-size one (pixels above 0.05 of white).
- Path B's base is the SDR export; its HDR reading was compared only with path
  A's (0.0035 and 0.0059 on 8 × 8 means, two files).
- The stated headroom read back as written (6.31; 4.00 for the synthetic
  files). The brightest value read back was up to 14% over it (7.19 against
  6.31): JPEG overshoot under the gain.

### 4. Watermark

A test mark of three opaque bands (white, mid gray, red) and one white band at
50%, drawn over the base and over the HDR picture before Core Image derives the
gain map. Path A, HDR reading against SDR reading of the same file, per pixel:

| | Opaque area, RMS (largest) | Opaque area 8 pixels in from its edge |
| --- | --- | --- |
| Full-size gain map, `pixel` | 0.0009 (0.03) and 0.0030 (0.02) | 0.0000 and 0.0029 |
| Full-size gain map, synthetic | 0.0003 to 0.0021 (0.06) | 0.0000 to 0.0015 |
| Half-size gain map, all sources | 0.004 to 0.027 (0.07 to 0.28) | 0.0008 to 0.0039 |

- AC6 holds with a full-size gain map. With a half-size one the picture's
  brightening bleeds into the mark's edge.
- Under the half-transparent band the HDR reading is within 0.009 to 0.014
  stops of the intended composite on the ISO sources and 0.04 to 0.09 on the
  synthetic Apple-only ones, with a color shift (0.03 to 0.06): a one-channel
  gain map cannot say "a white veil over a brighter colored picture". A
  three-channel map (`.hdrGainMapAsRGB`) was not tried. AC6 names opaque parts
  only.

### 5. HDR off

`ExportRenderer.write`'s calls made by the probe, without the auxiliary data,
gave `ExportRenderer.write`'s file byte for byte, in every case of every source.
The gain map is one added call for photos that take the HDR branch; nothing
else in the writer needs to change. AC1 holds for an implementation shaped that
way. (#302's record order was not looked at.)

### 6. Size, time, memory

`pixel`, 4080 × 3072, no edits, Display P3, quality 0.9, one process per run
(`/usr/bin/time -l`), debug build:

| | Time | Peak memory footprint | File |
| --- | --- | --- | --- |
| SDR export today | 0.09 s | 431 MB | 2,983,279 bytes |
| Path A, full-size gain map | 0.17 s | 617 MB | 3,481,483 (+17%) |
| Path A, half-size gain map | 0.17 s | 790 MB | 3,314,445 (+11%) |
| Path B, full-size gain map | not timed | not measured | 3,555,835 (+19%) |

- Path A's 0.17 s is 0.08 s render, 0.05 s Core Image writing a whole JPEG only
  to obtain the gain map, 0.03 s ImageIO writing the file.
- Single runs; the half-size run's higher footprint is unexplained and #285
  found footprint readings noisy. Treat memory as "about 200 MB more".
- **Quality does not reach the gain map.** At 2048 pixels the HDR file is 230
  KB larger than the SDR one at quality 0.9 (998 KB to 1,228 KB, +23%) and 246
  KB larger at 0.5 (419 KB to 666 KB, +59%).
- Synthetic sources grow more in proportion (+45% to +53%): their bases are
  small.

### 7. Sample files

Under `…/scratchpad/samples` (the full path is in the report for #311; the
scratchpad does not survive a restart, so the owner should copy the folder).
26 files and a `README.txt`: an SDR export and its HDR twin (path A) for each
case of `pixel` and the plain case of each synthetic source; path B twice
(`pixel-plain-full-p3-hdr-mux.jpg`, `pixel-meta-displayP3-all-q90-hdr-mux.jpg`);
a half-size gain map; Adobe RGB and ProPhoto RGB; the source photo. None comes
from the owner's photos. The probe's source (`HDRWriteProbe.swift`, `mux.py`,
`jpegdump.py`) is beside it under `…/scratchpad/probe`.

## What this means for #286

| Criterion | Holds? | Note |
| --- | --- | --- |
| R1 to R3, AC1 | Yes | HDR as a branch; the SDR path is untouched (finding 5) |
| AC2 | Yes | ISO gain map, headroom above 1, no Apple gain map |
| AC3 (0.03) | **Needs a revision** | Not per pixel (today's export is 0.033 to 0.056 from its own render). On 8 × 8 means path A is within 0.0063. Path B is exact |
| AC4 (0.05) | **Needs a revision** | The reference must be the gain map applied last to the export's own base (after resize and output sharpening), not the loupe's picture resized, and the measure 8 × 8 means: then within 0.013 everywhere measured |
| AC5 | By construction; not run on displays | The pictures never ask the display; Black & White is exactly neutral |
| AC6 | Yes, with a full-size gain map | 0.003 at most |
| R7, AC7 | Yes | sRGB and Display P3 work. Adobe RGB and ProPhoto would too: the reason shown to the person is a choice, not "macOS can't" |
| R8 "quality" | **Partly** | The base follows quality; the gain map's compression does not (finding 6) |
| R8, AC8 metadata | **Path A: no, as written. Path B: yes** | Path A loses the IPTC record and adds encoding fields (finding 1) |
| R9 | Not run | Both paths can write to today's hidden temporary name before the move |
| Not in the PRD | **Open** | Which headroom the file states (below) |

## Recommendation

1. **Revise AC3 and AC4 before design**, whichever path is taken: name the
   measure (stops RMS over means of 8 × 8 pixel blocks of linear luminance,
   blocks under 0.005 skipped) and AC4's reference (the gain map applied last
   to the export's own base). The numbers 0.03 and 0.05 can then stay, with
   room to spare.
2. **Choose the path with the samples in hand.** The options:
   - **Path B (recommended if the owner's viewers show its sample in HDR)**: the
     export is written exactly as today, then the gain map is added to the
     finished temporary file before it is moved into place. AC1, AC3 and AC8
     hold by construction, and "a viewer without HDR sees today's export" is
     literally true. Cost: about 100 lines of our own JPEG segment code (find
     the insertion point, write the MPF segment with two sizes and one offset,
     append), tests against hand-built files, and a compatibility risk no
     system API carries: only ImageIO has read such a file so far.
   - **Path A**: system calls only, about 30 lines. Cost: AC8 must allow the
     encoding fields, and the IPTC-only fields must be moved into the XMP
     packet (not shown to work here); EXIF says sRGB on a Display P3 file
     unless that can be overridden; the base is a second encoding (invisible:
     0.006 on block means).
   - Either way the gain map comes from Core Image's `.hdrImage` on the pair of
     pictures in **What was tried**, full size, one channel.
3. **Decide the stated headroom** (a Requirements issue for the product
   manager): the probe wrote the app's ceiling, `max(headroom, ceiling)`. For
   the synthetic ISO file that says 4.00 while the source file says 2.71 and
   the brightest pixel is 2.16. The stated value decides how a display with
   less headroom fits the picture, so R5's "at the file's full brightness"
   needs one sentence on it.
4. **Say in the PRD that quality sets the base only**, or ask for the gain map
   to follow it (possible only by encoding the gain map picture ourselves).
5. Keep the gain map full size: half size saves 6% of the file and costs the
   watermark's edges and fine highlights.

Proposed Complexity for the implementation: **Hard** (as #286 already is): it
writes files beside masters through the export path, and path B adds a writer
of a file structure.

## Not checked

- Real iPhone HEICs (both gain maps, and Apple's only): the owner's files were
  not available. The opt-in real-file tests of #282 show the app's HDR version
  agrees with the system's decode on them, so the risk is in the writing step,
  which does not depend on the source's kind once the two pictures exist.
- Any viewer other than ImageIO on this Mac: Preview, Photos, an iPhone,
  Android, browsers, Immich. The samples are for that.
- macOS 26; any display; `ExportJob` (naming, existing files, Stop);
  `photocli`; the publish path.
- A three-channel gain map; a gain map at reduced quality; mirrored
  orientations; memory with edits; a release build.
- Whether IPTC-only fields survive path A through the XMP packet; whether EXIF
  `ColorSpace` can be set on path A.

## Appendix: path B as run

`mux.py SDR.jpg PATH_A.jpg OUT.jpg`: takes today's export, and from a path A
file of the same picture the two APP2 segments and the gain map picture.

```python
import sys,struct
sdr=open(sys.argv[1],'rb').read(); hdr=open(sys.argv[2],'rb').read(); out=sys.argv[3]
def segs(b):                       # segments before the first scan: (offset, marker, bytes)
    i=2; L=[]
    while b[i]==0xFF and b[i+1]!=0xDA:
        n=struct.unpack('>H',b[i+2:i+4])[0]; L.append((i,b[i+1],b[i:i+2+n])); i+=2+n
    return L,i
def end(b,i):                      # the byte after the primary picture's EOI
    n=struct.unpack('>H',b[i+2:i+4])[0]; j=i+2+n
    while not (b[j]==0xFF and b[j+1]==0xD9): j+=1
    return j+2
hs,hsos=segs(hdr); hend=end(hdr,hsos); second=hdr[hend:]
mpf=[s for s in hs if s[1]==0xE2 and s[2][4:8]==b'MPF\0'][0]
iso=[s for s in hs if s[1]==0xE2 and s[2][4:8]==b'urn:'][0]
m=bytearray(mpf[2]); t=8           # t: the TIFF header inside the segment ("MM\0*")
ifd=t+struct.unpack('>I',m[t+4:t+8])[0]; n=struct.unpack('>H',m[ifd:ifd+2])[0]
for k in range(n):
    e=ifd+2+12*k; tag,typ,cnt,val=struct.unpack('>HHII',m[e:e+12])
    if tag==0xB002: ent=t+val      # MP Entry: 16 bytes per picture (attributes, size, offset, 2 × dependent)
e0=struct.unpack('>IIIHH',m[ent:ent+16]); e1=struct.unpack('>IIIHH',m[ent+16:ent+32])
ss,ssos=segs(sdr); k=0
while k<len(ss) and ss[k][1] in (0xE0,0xE1): k+=1      # after JFIF, Exif and XMP
at=ss[k][0]; newlen=len(sdr)+len(mpf[2])+len(iso[2]); Tn=at+8
m[ent:ent+16]=struct.pack('>IIIHH',e0[0],newlen,0,e0[3],e0[4])
m[ent+16:ent+32]=struct.pack('>IIIHH',e1[0],len(second),newlen-Tn,e1[3],e1[4])   # offset from the MPF's TIFF header
open(out,'wb').write(sdr[:at]+bytes(m)+iso[2]+sdr[at:]+second)
```

In Apple's own file the second entry's offset equals the primary picture's end
minus the position of the MPF's TIFF header (2,908,817 = 2,909,053 − 236),
which is the rule the script applies.

## Traps found

1. **Adding auxiliary data switches ImageIO's JPEG writer**: same tables, other
   bytes, no APP13. A test that expects the SDR export's bytes in an HDR file
   fails on path A.
2. **A per-pixel tolerance in stops measures JPEG, not the gain map.** Use block
   means, or compare decoded files with their own unencoded render first.
3. **Core Image alone writes 72 ppi** when the image carries metadata
   properties at any level but None.
4. `settingContentHeadroom` and the ImageIO base-image keys are macOS 26 API
   (fine for #286, which needs 26).
5. sRGB exports carry no color profile today (EXIF `ColorSpace` only); the HDR
   file is the same.
6. A segment walker that stops at the first `FF` pair inside scan data misreads
   today's SDR files; skip `FF00`, `FFD0` to `FFD7` and fill bytes.
