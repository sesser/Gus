---
paths:
  - "Tests/**"
---

# Opt-in tests

These suites are skipped unless their environment variable is set. They need
large renders or real camera files that are not in the repository.

```bash
LARGE_RENDER_TESTS=1 swift test --filter "LargeRenderTests|LargeBrushTests"
CAMERA_RAW_SAMPLE=path/to/file.RW2 swift test --filter CameraRAWMaskTests
RAW_EDGE_SAMPLES=wide.RW2:longer.RW2 swift test --filter RAWEdgeSmearTests
RAF_SAMPLE=path/to/file.RAF swift test --filter LibRawFallbackTests
RAW_CONTEXT_SOAK=12000 swift test --filter RAWContextSoakTests
XTRANS_SAMPLES=a.RAF:b.RAF swift test --filter DemosaicXTransSampleTests
BAYER_SAMPLES=a.RW2:b.CR2 swift test --filter DemosaicTruthTests
LUT_SAMPLE_MONO=path/to/black-and-white.cube swift test --filter LookTableBrowserTests
```

`RAWEdgeSmearTests` must run on every new macOS (see Rendering in `CLAUDE.md`).
`GOLDENS_REPORT=1` prints every golden difference.
