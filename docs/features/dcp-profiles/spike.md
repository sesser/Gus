# Camera profiles (.dcp): the spike (R1, AC1)

Issue #89. Run 2026-11-16 on macOS 27.2 (system RAW decoder versions 7 and 8,
as each file got them), Lightroom Classic 16.0 (process version 15.4) for the
references, the vendored LibRaw 0.22.3. Written from the DNG Specification
1.7.1.0 (chapter 4's profile tags, chapter 6, `ProfileDynamicRange`) and from
measurement; the Adobe DNG SDK was not opened (#170 ruling C1). The
measuring code is throwaway (`Sources/PhotoBench/DCPSpike/`; `status.md`
says what to keep).

## Verdict

**AC1 is not met.** On the system decode, a profile's hue/sat map, look
table and tone curve applied after the decoder come close to Lightroom for
the Canon EOS 5D Mark II only (all three profiles pass: median 0.8 to 1.0,
95th percentile 2.7 to 3.2, each closer than unprofiled). For the Panasonic
GX85 and the Olympus E-M5 Mark III, every color profile fails, most of them
far worse than applying no profile: **GX85 Camera Vivid, the PRD's own
case, goes from median 1.66 unprofiled to 7.90 with the profile** (95th
percentile 3.1 to 19.3). Only the two monochrome profiles improve, and the
Olympus one still misses the bar. 4 of 10 photo-profile pairs pass.

The cause is measured, not guessed: **the system decoder's linear colors
for the Panasonic and Olympus are not Adobe's.** A profile's look tables
were made for the colors its own matrices give; the system decoder's are
much more saturated for these two makers (a least-squares 3×3 from its
linear output to Adobe Standard's matrices has off-diagonal terms of 0.1 to
0.3), so the tables push colors that are already too strong further
(magenta flowers go purple, blue sky goes violet). For the Canon the two
agree (that matrix is nearly diagonal) and the method works. The decoder
offers no stage in camera colors to fix this at:
`CIRAWFilter.linearSpaceFilter` sees the output working space (probed with
constant colors: identity times a scale).

**The method itself is right.** With LibRaw supplying camera colors and the
profile's own matrices (c), the same code reproduces Lightroom almost
exactly: median 0.07 to 1.17 for every profile, 95th percentile 0.13 to
2.80. A per-photo 3×3 correction of the system decode, fitted against a
LibRaw decode of the same file (b′, a diagnostic), gets as close as (c).

Recommendation (PRD Open question 1): see **Options**, below. Briefly: not
(a) or (d); (c) works today but costs the owner's Micro Four Thirds lens
corrections and the system decoder's speed and noise reduction; a new
option (e), the system decode corrected per photo by a matrix fitted against
a small LibRaw decode, reached (c)'s accuracy here and keeps the system
decoder, but needs a second short spike before anyone builds on it.

## Inputs, and how they differ from what R1 asked for

The owner's folder `~/Desktop/Export/gus-dcp-samples` (not copied, not
committed): one raw per camera and Lightroom's exports of each.

| Raw | Camera (EXIF make, model) | Exports (profile) | As shot in Lightroom |
|---|---|---|---|
| `GX85.RW2` | Panasonic, DMC-GX7MK2 (the GX85's Japanese name), 12-32 mm | Adobe Standard, Camera Vivid, Camera L Monochrome | 4700 K, +12 |
| `Canon5DMkII.CR2` | Canon, Canon EOS 5D Mark II, ISO 200 | Adobe Standard, Camera Standard, Camera Landscape | 5350 K, +10 |
| `EM5MarkIII.ORF` | OLYMPUS CORPORATION, E-M5MarkIII, adapted Canon FD 300 mm | Adobe Standard, Camera Natural, Camera Vivid, Camera Monotone+Ye Filter | 5400 K, +15 |

What the exports' metadata says (ExifTool; each of the ten checked):

- **16-bit TIFF, sRGB IEC61966-2.1 embedded**, not ProPhoto: colors outside
  sRGB are clipped (or mapped) by Lightroom's export. Every render of ours
  is therefore converted to linear sRGB and clipped to 0 … 1 before it is
  measured (see Method). The Olympus scene (saturated magenta azaleas) is
  largely outside sRGB.
- All Basic, Presence, HSL, grading, curve (`ToneCurveName2012` Linear,
  point curves 0,0 to 255,255), vignette, grain and dehaze values at 0;
  white balance As Shot; no crop (`HasCrop` False; the frames are
  5616×3744, 5184×3888 and 3448×4592, the same size and framing as the
  system decoder's, which the alignment confirms: scale 1, shift 0);
  lens profile off (`LensProfileEnable` 0).
- **Not at 0, unlike R1's wording: Sharpening 40 (radius 1.0, detail 25)
  and Color Noise Reduction 25**, Lightroom's defaults. Both keep a block's
  mean, so at 16-pixel blocks of a 320-pixel picture they should move ΔE
  very little; not separately measured.
- **The GX85 export has the RW2's built-in distortion and lateral color
  correction applied** (`DistortionCorrectionAlreadyApplied` True; Lightroom
  always applies it for Micro Four Thirds). The system decoder applies it
  too (`isLensCorrectionEnabled` true; aligned at scale 1). LibRaw does not:
  its GX85 frame needed a scale of 0.989 and a radial term of −0.068 to line
  up, and still lines up less well (normalized cross-correlation 0.965
  against 0.993), which is most of why (c) is at 1.2 for the GX85 and 0.2
  for the Olympus. The Canon and Olympus files had no lens correction
  anywhere (the system decoder reports none supported).
- The two monochrome exports have `ConvertToGrayscale` True (Lightroom sets
  it with a monochrome profile).

**Fewer files than R1 asked for.** R1 wanted at least three GX85 RW2 files;
there is one GX85 file and one each of two other cameras. That widens what
was learned about makers (the decisive finding is a per-maker difference)
but limits: one scene per camera, so nothing on how a camera's numbers
vary between scenes, lights or ISOs; one white balance per camera (4700 to
5400 K), so the two-light interpolation of hue/sat maps was exercised only
near daylight; no low-key or flare-heavy scene for `DefaultBlackRender`; no
HDR profile (none of these cameras has one).

The `.dcp` files read (`/Applications/Adobe Lightroom Classic/Adobe
Lightroom Classic.app/Contents/Resources/CameraProfiles`, read only):

| Profile | Hue/sat map | Look table (encoding) | Tone curve | BaselineExposureOffset | DefaultBlackRender | Policy |
|---|---|---|---|---|---|---|
| GX85 Adobe Standard | 90×30×1, two | 36×8×16 (linear) | none | 0 | 0 Auto | 0 |
| GX85 Camera Vivid | none | 90×16×16 (sRGB) | 117 points | 0 | 1 None | 0 |
| GX85 Camera L Monochrome | none | 90×16×16 (sRGB) | 124 points | 0 | 1 None | 0 |
| 5D Mark II Adobe Standard | none | 36×8×16 (linear) | none | 0 | 0 Auto | 0 |
| 5D Mark II Camera Standard | none | 36×16×16 (linear) | 109 points | 0 | 0 Auto | 1 |
| 5D Mark II Camera Landscape | none | 36×16×16 (linear) | 109 points | 0 | 0 Auto | 1 |
| E-M5 III Adobe Standard | 90×30×1, two | 36×8×16 (linear) | none | 0 | 0 Auto | 0 |
| E-M5 III Camera Natural, Vivid, Monotone+Ye | none | 90×16×16 (sRGB) | 128 points | −0.32 | 1 None | 1 |

All have two calibrations (Standard A and D65) and forward matrices. The
Camera profiles carry their look in the 3D look table, not in a hue/sat map.

## Method

`photobench dcpspike --mode compare --neutral --matrix --bands` (commands in
`status.md`).

- **Pictures.** Every image is resampled (Lanczos) to 1280 pixels on its
  long edge in the working space (linear Rec. 2020), the profile steps run
  on the CPU per pixel at that size, then the result goes to linear sRGB,
  is clipped to 0 … 1 (what an sRGB export can hold), and is box-averaged
  4×4 to 320 pixels. Lightroom's TIFF is read by Core Image through its ICC
  profile, the same way.
- **The measure** is `LibRawAgainstSystemTests`': CIELAB (D65 white) of the
  mean of each 16-pixel block, a 16-pixel border left out, ΔE 1976 per
  block; median and 95th percentile over 198 to 234 blocks. The one
  difference: the clip is to sRGB, not Rec. 2020, because the references
  are sRGB.
- **The gain** is one exposure per photo and variant, the value (0.1 EV
  grid over ±2.5, then 0.01 around the best) that gives the lowest median.
  For (a) it is the decoder's own `exposure` (before its tone curve). For
  (b) and (c) it is applied where the specification puts exposure: after
  the hue/sat map, before the look table and the tone curve.
- **Alignment.** Each source is lined up with Lightroom's export by a
  search over scale, a radial term and shift (normalized cross-correlation
  of luminance); results in the table of inputs above.
- **(a)** The system decode as the app shows it today (default settings).
- **(b)** The system decode with `boostAmount` 0 and, with `--neutral`,
  gamut mapping off, `shadowBias` 0 and local contrast 0 (the decoder's own
  additions a profile would replace; the default settings at boost 0 gave
  numbers within 1 ΔE of these), taken to linear ProPhoto (D50, Bradford
  from D65), then the profile's hue/sat map (read between its two by the
  system decoder's as-shot Kelvin), the gain, the look table, the tone curve,
  back to the working space.
- **(c)** LibRaw's camera colors through PhotoCore's own `CameraColor` with
  the profile's matrices (`CameraColor.with(profile:)`: the as-shot white
  found by the specification's iteration, forward matrices), then the same
  steps as (b), the map read at that white's Kelvin.
- **(b′)** A diagnostic, not an option as such: (b) after a least-squares
  3×3 matrix fitted per photo from the system decode to (c)'s linear image.
- **Table procedure** (`SpikeColor.applyTable`): as chapter 6 words it.
  HSV with hue in sixths, hue indexed with wrap-around, saturation over
  `SaturationDivisions − 1` steps, value over `ValueDivisions − 1`,
  tri-linear; hue shift added, saturation multiplied and clipped at 1, value
  multiplied and (SDR) clipped at 1; with encoding 1 the value is sRGB-encoded
  for indexing and scaling, then decoded. HDR encoding and decoding are
  written but no HDR profile was measured.
- **Tone curve**: a natural cubic spline through the points (the
  specification asks for "a cubic spline" and names none), applied in
  linear ProPhoto either to each channel or hue-preserving (to the largest
  and smallest channel, the middle one kept at its place between them).

## Results

ΔE76 median / 95th percentile, with the fitted gain in EV. The bar (AC1):
median ≤ 4, 95th percentile ≤ 10, and (b) closer than (a). Curves
hue-preserving (see **Findings**). For the Adobe Standard rows, which have
no tone curve, (b) and (c) use our own `BaselineLook` curve as the default
curve (Finding 2; the same rows without a curve are in the next table).

| Raw | Profile | (a) system, no profile | (b) system + profile's look | AC1 on (b) | (c) LibRaw + profile's matrices and look | (b′) system × fitted matrix + look |
|---|---|---|---|---|---|---|
| GX85 | Adobe Standard | 2.80 / 5.83 (−0.04) | 10.21 / 22.06 (−0.12) | **fail** | 0.91 / 2.39 (+0.00) | 0.85 / 2.65 |
| GX85 | Camera Vivid | 1.66 / 3.14 (−0.13) | 7.90 / 19.34 (−0.02) | **fail** | 1.17 / 2.61 (+0.01) | 1.30 / 3.22 |
| GX85 | Camera L Monochrome | 9.81 / 26.54 (−0.48) | 0.78 / 2.05 (−0.02) | pass | 0.74 / 1.78 (+0.05) | 0.69 / 1.89 |
| 5D Mark II | Adobe Standard | 2.58 / 6.16 (+0.10) | 1.02 / 3.24 (+0.08) | pass | 0.57 / 1.40 (+1.38) | 0.59 / 1.57 |
| 5D Mark II | Camera Standard | 2.42 / 5.98 (+0.02) | 0.82 / 2.71 (+0.02) | pass | 0.51 / 1.17 (+1.34) | 0.45 / 1.30 |
| 5D Mark II | Camera Landscape | 4.46 / 11.76 (+0.04) | 0.91 / 2.96 (+0.02) | pass | 0.68 / 1.43 (+1.33) | 0.56 / 1.55 |
| E-M5 III | Adobe Standard | 9.40 / 16.19 (−0.02) | 19.17 / 38.29 (−0.83) | **fail** | 0.78 / 2.80 (+0.34) | 0.90 / 2.71 |
| E-M5 III | Camera Natural | 8.23 / 13.62 (−0.07) | 13.79 / 28.15 (−0.72) | **fail** | 0.21 / 0.46 (+0.03) | 0.25 / 0.49 |
| E-M5 III | Camera Vivid | 11.39 / 17.56 (+0.19) | 14.39 / 28.38 (−0.75) | **fail** | 0.20 / 0.52 (+0.03) | 0.28 / 0.53 |
| E-M5 III | Camera Monotone+Ye | 31.79 / 56.74 (−0.51) | 4.84 / 14.70 (−0.30) | **fail** (better than (a), over the bar) | 0.07 / 0.13 (+0.03) | 0.08 / 0.14 |

Without a tone curve (the PRD's assumption for profiles that have none):

| Raw, Adobe Standard | (b) no curve | (c) no curve | (c) curve measured on another camera | (c) `BaselineLook` curve |
|---|---|---|---|---|
| GX85 | 8.91 / 18.31 (+0.50) | 3.55 / 6.79 (+0.84) | 0.92 / 2.57 (5D II's), 0.95 / 3.52 (E-M5's) | 0.91 / 2.39 |
| 5D Mark II | 3.76 / 9.35 (+0.93) | 4.00 / 8.88 (+2.24) | 0.69 / 2.19 (GX85's), 1.02 / 3.80 (E-M5's) | 0.57 / 1.40 |
| E-M5 III | 12.39 / 34.27 (+0.13) | 4.19 / 10.56 (+1.31) | 1.79 / 2.72 (GX85's), 3.85 / 7.76 (5D II's) | 0.78 / 2.80 |

The system decoder's linear output against Adobe Standard's matrices alone
(no map, no look; both through one curve, gain fitted): GX85 4.98 / 14.40,
5D Mark II 0.79 / 3.35, E-M5 III 17.94 / 33.93. The least-squares matrix from
the system's linear output to Adobe Standard's (rows):

- GX85: [0.486 0.283 0.175] [0.048 0.682 0.215] [0.068 0.213 0.663]
- 5D Mark II: [0.416 −0.027 0.011] [0.027 0.355 0.019] [0.005 0.000 0.395]
- E-M5 III: [0.433 0.185 0.146] [0.086 0.499 0.181] [0.076 0.088 0.602]

(The overall scale is the two decoders' different brightness; the shape is
what matters: nearly diagonal for the Canon, strongly mixing for the other two.)

Side-by-side sheets (Lightroom, (a), best (b), best (c), one row per profile)
were written to the spike's scratch folder, not the repository; rerun with
`--output DIR` to see them. By eye they agree with the numbers: (b) for the
Olympus turns the pink flowers violent magenta and the GX85's sky violet.

## Findings

1. **Lightroom applies the profile's tone curve hue-preserving, not to each
   channel.** (c) median per channel → hue-preserving: E-M5 Natural 0.82 →
   0.21, Vivid 1.20 → 0.20, 5D II Standard 0.89 → 0.51, Landscape 1.38 →
   0.68, GX85 Vivid 1.52 → 1.17. Monochrome is the same either way. R7 and
   R17's CPU reference should use the hue-preserving form (applied to the
   largest and smallest channel, the middle one kept proportionally between
   them; written here from that description and chosen by measurement).
2. **"No ProfileToneCurve" does not mean linear in Lightroom** (the PRD's
   assumption is wrong). Without a curve, (c) is at median 3.55 to 4.19 and
   95th percentile up to 10.56; with a curve measured on another camera it
   drops to 0.69 to 1.79, so Lightroom applies one fixed default curve to
   such profiles (1,447 of the 1,503 Adobe Standard profiles have no curve).
   **Our own `BaselineLook` curve** (#170, measured from the system decoder)
   **is that curve to within ΔE 0.6 to 0.9 median** for all three cameras, at
   the same exposure as the camera's curve-carrying profiles (gains below).
   So R7 can use `BaselineLook.toneCurve` as the default curve for a profile
   without one, with no Adobe data and no new measurement.
3. **BaselineExposureOffset behaves as the specification says.** Within a
   camera the fitted (c) gains differ by the offsets: E-M5 III Camera
   profiles (−0.32) +0.03, Adobe Standard (0) +0.34: 0.31 EV apart. 5D II
   Standard and Landscape (0) +1.34 and +1.33 against Adobe Standard (0)
   +1.38; GX85 +0.01 and +0.05 against +0.00. Lightroom's exposure is a
   per-camera baseline (not in a non-DNG raw; Lightroom has its own) plus the
   offset. Relative to LibRaw's white-level scale that per-camera baseline is
   +1.34 EV (5D II), +0.34 (E-M5 III) and 0.0 (GX85); the system decoder's
   boost-0 output is brighter than LibRaw's by +1.29, +0.34 and +0.03 EV
   (`--mode ratio`), so **the system decoder's brightness matches
   Lightroom's per-camera baseline to within 0.05 EV** on all three, and (b)'s
   gains are near 0 where (b) works.
4. **DefaultBlackRender: no black subtraction was measurable.** In the
   darkest band (L* 0 to 20), (c)'s lightness is within −0.9 to +1.4 L* of
   Lightroom for Auto (0) and None (1) profiles alike, with no pattern by
   value. These scenes have few dark blocks (one for the Canon); a low-key or
   hazy scene is needed before treating Auto as "no subtraction".
5. **The system decoder against an unprofiled Adobe Standard render.** Its
   default render (a) is 2.6 to 2.8 from Lightroom's Adobe Standard for the
   Canon and the GX85 and 9.4 for the Olympus. Its tone (boost) curve is
   Lightroom's default curve (Finding 2) and its brightness is Lightroom's
   (Finding 3); its **colors** differ by maker (the matrices above). So what
   a profile's look must replace on a system decode is the tone curve only
   for the Canon, and the colors as well for the Panasonic and Olympus,
   which no step after the decoder can know without camera colors.
6. **Camera names do not match R9's rule.** The GX85 file's EXIF says
   make "Panasonic", model "DMC-GX7MK2" (LibRaw says the same), its
   profiles say `UniqueCameraModel` "Panasonic DMC-GX85". The Olympus file
   says "OLYMPUS CORPORATION" / "E-M5MarkIII" against "Olympus E-M5 Mark
   III" (inner spaces differ). The Canon says "Canon" / "Canon EOS 5D Mark
   II" (the make is repeated in the model) against "Canon EOS 5D Mark II".
   So "make and model against UniqueCameraModel, without case or extra
   spaces" offers none of the owner's three cameras its profiles.
7. **Lightroom's as-shot Kelvin agrees with ours where the matrices are
   Adobe's.** With the GX85's Adobe Standard matrices our `CameraColor`
   finds 4688 K, +11.8; Lightroom shows 4700 K, +12. The 5D II: 5122 K, +7
   against 5350, +10; E-M5 III: 5714 K, +21 against 5400, +15 (4% and 6%).
   The system decoder says 5387, 5561 and 5560 K.
8. **A surprise for #170**: on this 5D Mark II file (ISO 200), the system
   decoder's boost-0 output is 1.29 EV brighter than LibRaw's through the
   built-in step without its look (`--mode ratio`; 0.03 EV for the GX85,
   0.34 for the E-M5 III). #170's `BaselineLook` records 0.52 EV for "a
   Canon EOS 5D Mark II" file. If it holds for other files, a 5D Mark II raw
   that only LibRaw decodes opens about 1.2 EV darker than the system decoder
   would show it, not 0.45 (see Proposed issues).

## The install: what the `.dcp` files carry (R4, R11)

`photobench dcpspike --mode survey` over the Lightroom Classic 16.0
`CameraProfiles` folder: 4,439 `.dcp` files (1,503 in `Adobe Standard/`,
2,936 in `Camera/<model>/`) and `Index.dat`. All parsed; nothing copied.

**ProfileEmbedPolicy** (present in every file):

| Value | All | Adobe Standard | Camera |
|---|---|---|---|
| 0 "allow copying" (the specification: not for non-DNG files) | 2,590 | 1,501 | 1,089 |
| 1 "embed if used" | 1,849 | 2 | 1,847 |
| 2 "embed never" | 0 | 0 | 0 |
| 3 "no restrictions" | 0 | 0 | 0 |

Policy 1 is on the Camera profiles of Sony (635), Canon (478), Nikon (474),
Olympus (186) and OM (68), among others; policy 0 on those of Panasonic
(412), Nikon (366), Canon (180), Ricoh, Leica, Pentax and Sigma. **Lightroom
uses policy 0 profiles on non-DNG raws**: all three Adobe Standard exports
and the GX85 Camera exports are of CR2, ORF and RW2 files with policy 0
profiles (Open question 2).

**Structure**:

- Byte order: all `II`. One IFD each (next-IFD offset 0 in every file); at
  most 20 entries; largest file 401,348 bytes.
- Calibrations: two in all 4,439 (none with one or three). Illuminant pairs:
  Standard A and D65 (17, 21) in 4,431; A and flash (17, 4) in 4; D65 and A
  in reverse order (21, 17) in 2; flash and tungsten (4, 3) in 1; D55 and D75
  (20, 22) in 1. Every one maps to a temperature in
  `CameraProfile.kelvin(ofLightSource:)`.
- Color matrices: 9 values in 4,431; **12 values in 8** (four-color sensors:
  Nikon Coolpix 5000 and 5700, Canon PowerShot G1, Pro70, Pro90 IS, A5, A50,
  Sony DSC-F828). Forward matrices in 4,425 (absent in 14).
- Hue/sat maps in 1,191 files: 90×30×1 (1,149), 8×2×1 (22), 90×25×1 (7),
  36×10×1 (7), 180×8×1 (3), 18×6×1 (2) and one 3D, 36×20×20 (an OPPO
  phone's Adobe Standard); two tables in 1,187, one in 4. Largest 14,400
  cells. `ProfileHueSatMapEncoding` is never present.
- Look tables in 4,434: 90×16×16 (2,547), 36×8×16 (1,523), 36×16×16 (354),
  45×8×8 (10); largest 23,040 cells. `ProfileLookTableEncoding` 1 (sRGB)
  in 2,534, absent (linear) in 1,905.
- Tone curves: in 2,934 of 2,936 Camera profiles, in 56 of 1,503 Adobe
  Standard ones; 7 to 256 points (128 most often).
- `BaselineExposureOffset` (SRATIONAL): in 2,294 files; non-zero in 5 Adobe
  Standard and most Camera ones, −1.20 to +0.83 EV (43 values).
- `DefaultBlackRender`: 1 (None) in 2,518 Camera and 16 Adobe Standard; absent
  (Auto) elsewhere.
- `ProfileDynamicRange`: 30 files, all version 1, HDR, `HintMaxOutputValue` 0
  (no hint): Nikon Z 5II (6), Z f, Z 50II, Z 5IIC, ZR, Z 8, Z 6III (3 each),
  Panasonic S1M2, S1M2ES, L10 (2 each). `ProfileGroupName` in 60 (Camera
  Standard, Monochrome, Flat, and "v2" of each).
- `ProfileGainTableMap2` in 1 file (Samsung Galaxy Z Flip7 front camera,
  Adobe Standard); `RGBTables` and three-calibration tags in none.
- `ProfileCalibrationSignature` "com.adobe" in 4,418. `UniqueCameraModel`
  differs from its folder name in 135 Camera profiles, all by case (NIKON,
  RICOH, PENTAX, SIGMA) except three Leica M8 variants.

**Caps proposed for R11** (each several times what the install needs):

| Item | Largest seen | Proposed cap |
|---|---|---|
| File size | 401,348 bytes | 2 MiB |
| IFD entries | 20 | 64; one IFD, the next-IFD offset ignored |
| Cells in one hue/sat or look table | 23,040 | 65,536 (768 KiB of floats); hue ≤ 360, saturation ≤ 256, value ≤ 256 divisions |
| Tone curve points | 256 | 4,096 |
| Strings (name, model, copyright, group) | under 100 bytes | 1 KiB |
| Calibrations | 2 | 1 or 2 (3 refused, per the PRD) |
| Color matrix values | 9 (12 in 8 files) | exactly 9; 12 refused ("four-color sensor") |

Also refuse: any value not finite; a calibration illuminant with no
temperature (0, 255, reserved codes); a tone curve whose x is not strictly
increasing in 0 … 1; and, until it is supported, a profile with
`ProfileGainTableMap` or `ProfileGainTableMap2` (1 file), since rendering it
without would be wrong.

## Options (PRD Open question 1)

| Option | What the spike says | Costs |
|---|---|---|
| (a) Profiles for LibRaw photos only | Accurate (c): median 0.07 to 1.17 | None of the owner's files are LibRaw photos; as the PRD says, little use |
| (b) Accept a looser bar | The system-decode numbers for the Panasonic and Olympus are 7.9 to 19 median, worse than no profile; no bar makes them right | Profiles that make the photo less like Lightroom's |
| (c) A photo with a profile decodes through LibRaw | Accurate: (c) column | LibRaw is single-threaded and slower (#161: about 0.6 s half size, 9 s full for a 24 MP raw); no machine learning denoise or system noise reduction; **no Micro Four Thirds lens corrections** (the GX85's frame and distortion change when a profile is chosen, unless the RW2/ORF corrections are added for LibRaw as #161 did for Fujifilm); the exposure per camera must come from somewhere (Finding 3/8: the system decoder's brightness could supply it) |
| (d) Drop | | |
| **(e) New: the system decode, corrected by a 3×3 fitted per photo against a small LibRaw decode, then the look** | (b′): median 0.08 to 1.30, 95th percentile 0.14 to 3.22, every row passing | One LibRaw decode per photo with a profile (small or half size is enough for a fit), held or its matrix cached; a refit when white balance changes (both decoders' matrices move with Kelvin); only for cameras LibRaw reads. Unproven: one photo per camera, so the fit's stability across scenes (a near-gray scene constrains a 3×3 poorly), lights, highlight recovery and the two decoders' clipping is unknown |

**Recommendation: (e), after a second short spike**, with (c) as the
fallback if (e)'s fit proves unstable. (e) keeps everything the system
decoder does for the owner's cameras (lens corrections, noise reduction,
speed) and changes only colors, which is all a profile should change. The
second spike would need from the owner: three or more files per camera
(R1's GX85 request still stands), including a low-color scene, a tungsten
or shade scene, and a low-key scene, with Lightroom exports as before (16-bit
TIFF; sRGB is fine, ProPhoto would be better), plus answers to the questions
below. It would measure (e) with the matrix fitted on one photo and applied
to the others of the same camera, and at a changed white balance. If the
owner prefers not to spend that, (c) is buildable now; R7 as written (the
look after the system decoder, no correction) should not be built.

## Requirements issues (for the product manager)

- **RI-1 (AC1, AC2).** AC1 is not met; the owner chooses among the options
  above (Open question 1). Nothing after R2 is built until then.
- **RI-2 (Assumptions, R7).** "Without `ProfileToneCurve`, a profile applies
  no curve" is false for Lightroom (Finding 2). Proposed: R7 applies
  `BaselineLook.toneCurve` (ours, from #170) to a profile without a curve,
  hue-preserving, and R17's reference does the same. The tone curve is
  applied hue-preserving in every case (Finding 1).
- **RI-3 (R9).** Matching by `UniqueCameraModel` against make and model
  fails for all three of the owner's cameras (Finding 6). R9 needs a
  normalization (drop a make repeated in the model, map makers' corporate
  names, ignore all spaces and case) and an alias list for regional names
  (GX85 = GX80 = GX7 Mark II; Canon's Rebel/Kiss/number trios, and so on),
  or another way to decide which camera a profile is for. Who maintains the
  alias list, and what the user sees when no profile matches, are for the
  PRD (and the designer).
- **RI-4 (R1).** The spike had one GX85 file, not three, and the exports
  had Lightroom's default sharpening (40) and color noise reduction (25), and
  sRGB output; see Inputs for what that limits.
- **RI-5 (R11, R2).** Eight four-color-sensor profiles (12-value matrices)
  and one with a gain table map exist in the install; proposed: refused at
  import with a reason (caps above).
- **RI-6 (R8).** 30 HDR profiles exist, none for the owner's cameras; the
  HDR math is unmeasured against Lightroom (no samples). AC10 can still be
  met against the CPU reference.

## Questions for the owner

1. Open question 1: which option, given the numbers ((e) with a second
   spike, (c), or another)?
2. Open question 2: policy 0 is on 2,590 of 4,439 profiles, including every
   Adobe Standard but two, and Lightroom uses them on CR2, ORF and RW2 files.
   Use them on non-DNG raws as Lightroom does, or refuse them?
3. Can you supply, for a second spike, three or more files per camera
   (above), with Lightroom exports as before?
4. Finding 8 (a 5D Mark II raw 1.3 EV brighter from the system decoder than
   from LibRaw on this file, against #170's 0.52 EV): file it as a bug to
   look into (proposed below)?

## Proposed issues (for the main session to file)

- **bug: LibRaw photos of a Canon EOS 5D Mark II may open about 1.2 EV
  darker than the system decoder shows them.** Body: the #89 spike measured
  the system decoder's boost-0 output at 1.29 EV over LibRaw's (built-in
  step, no look) on an ISO 200 5D Mark II CR2 (`photobench dcpspike --mode
  ratio`); `BaselineLook` (#170) records 0.52 EV for a 5D Mark II file and
  applies one exposure for every maker. Check with several 5D Mark II files
  at several ISOs whether the gap depends on the file (ISO-dependent white
  levels) and whether `LibRawAgainstSystemTests`' limits still hold. Slug
  `libraw-canon-exposure`.
