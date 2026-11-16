Issue: #89

# Camera profiles (.dcp): implementation status

Feature, branch `feature/dcp-profiles`, cut from `develop` at `7218154`.
PRD: the body of #89. No `design.md` yet (the designer's turn comes after
the owner rules on the spike).

**Status: Blocked (AC2).** The spike (R1) is done and **AC1 is not met**:
on the system decode, profiles come close to Lightroom for the Canon EOS
5D Mark II only; for the Panasonic GX85 and the Olympus E-M5 Mark III every
color profile fails, most of them worse than no profile (GX85 Camera Vivid:
median ΔE 1.66 without, 7.90 with). Per AC2, nothing after R2 is built
until the owner chooses among PRD Open question 1's options; `spike.md`
adds an option (e) and recommends it after a second short spike.

The report, with every number, the install survey (embed policies,
structure, proposed R11 caps), findings, options, Requirements issues and
owner questions: **`spike.md`** in this folder.

| Item | State |
|---|---|
| R1 spike | Done (`spike.md`) |
| AC1 | Not met (4 of 10 photo-profile pairs pass on the system decode; all 10 pass with LibRaw's camera colors) |
| AC2 | In effect: waiting for the owner |
| R2 reader | Not started. Blocked on AC2 (the PRD lets R2 proceed, but its shape depends on the option: (c) and (e) also need the matrices, (b) did not) |
| R3 to R18 | Not started (blocked on AC2) |

## Build and tests

| When | `swift build` | `swift test` |
|---|---|---|
| Baseline, `develop` at `7218154` (2026-11-16) | green | 1047 tests in 156 suites passed |
| Spike commit (2026-11-16) | green, no new warnings (debug; `-c release --product photobench` too) | see the commit's run below |

Spike commit run: 1047 tests in 156 suites passed (no tests added: the
spike is measurement, not product code; R17's tests come with R2 and R7).

One test changed, for code review to look at: the tripwire
`RAWDecodeGraphTests.rawFiltersAreMadeInKnownPlaces` failed on the spike
(it makes `CIRAWFilter`s in two new files and takes `raw.outputImage`
without `RAWDecodeGraph`, which is internal to PhotoCore and so out of
`photobench`'s reach). The test's own instruction is to check the new place
and list it: the two spike files are listed in `dcpSpike`, as not rendering
through the app's contexts, and exempt from the keyed-image rule, with the
reason (every spike render has a `CIContext` of its own, so no prepared
graph is shared between decodes, which the #55 smear needs; the probe was
changed to do the same). The exemption goes with the spike.

## Spike code: what to keep and what to delete

The spike lives where it cannot ship: a `photobench` subcommand
(`photobench` is in neither app bundle). It reads the owner's files in
place and writes nothing unless `--output` is given.

- `Sources/PhotoBench/DCPSpike/` (`SpikeDCP.swift` the minimal reader,
  `SpikeColor.swift` the table, curve and measure math, `DCPSurvey.swift`,
  `DCPSpike.swift` and `DCPCompare.swift` the comparison, the
  `linearSpaceFilter` probe and the brightness ratio) and the `dcpspike`
  line in `Sources/PhotoBench/main.swift`, and `dcpSpike` with its two uses
  in `Tests/PhotoCoreTests/RAWDecodeGraphTests.swift`: **delete** when R2's reader and
  R7's renderer exist (or when the owner drops the feature). Nothing in
  PhotoCore or the apps depends on them.
- Keep as a reference while building R2 and R7, not as code to move over:
  `SpikeColor.applyTable` (chapter 6's procedure with both encodings and
  the HDR functions) and `applyCurve(.huePreserving)`; and the comparison
  harness, if the owner wants AC1 measured again against the real renderer
  or a second spike for option (e) (it already has the (b′) fit).
- Delete in any case: `--mode probe` and `--mode ratio` once their answers
  (in `spike.md`) are accepted.

Commands (zsh; the two folders are the owner's, outside the repository):

```
swift build -c release --product photobench
```

```
.build/release/photobench dcpspike --mode survey --profiles "/Applications/Adobe Lightroom Classic/Adobe Lightroom Classic.app/Contents/Resources/CameraProfiles"
```

```
.build/release/photobench dcpspike --mode compare --neutral --matrix --bands --samples ~/Desktop/Export/gus-dcp-samples --profiles "/Applications/Adobe Lightroom Classic/Adobe Lightroom Classic.app/Contents/Resources/CameraProfiles" --output /tmp/dcp-sheets
```

```
.build/release/photobench dcpspike --mode ratio --samples ~/Desktop/Export/gus-dcp-samples
```

The comparison takes about 25 minutes for the ten exports (the exposure fit
of (a) decodes the raw once per tried value).

## Requirements issues and questions

In `spike.md`: RI-1 (AC1 not met, the owner's choice), RI-2 (no tone curve
is not linear in Lightroom; use `BaselineLook.toneCurve`; curves
hue-preserving), RI-3 (R9's camera matching fails for all three of the
owner's cameras), RI-4 (fewer files than R1 asked for), RI-5 (four-color
and gain-table-map profiles), RI-6 (HDR unmeasured); owner questions 1 to 4;
one proposed issue (Canon exposure through LibRaw).

## README

Nothing for the README yet (no behavior, build command or layout change
beyond a throwaway `photobench` mode).
