import Foundation
import PhotoCore

// Synthetic library generator and headless profiling for the catalog, importer
// and preview pipeline. Every command prints a human-readable report; --json adds
// a machine-readable one.

let usage = """
    usage: photobench <command> [options]

      generate   --output DIR [--jpeg N] [--dng N] [--heic N] [--pairs N] [--videos N] [--per-folder N]
                 [--jpeg-size WxH] [--dng-size WxH] [--heic-size WxH] [--video-seconds N]
                 [--dng-without-color N] [--brackets N] [--bracket-size WxH]
                 Writes a synthetic library with unique pixels and EXIF dates. The first
                 --dng-without-color DNGs have no color matrix or as-shot neutral. --brackets
                 adds N of each HDR merge series under Brackets/ (raws, JPEGs, a mixed set,
                 another scene, a read-only folder, and one in two folders whose default
                 reference is in a read-only one).

      import     --library-root ROOT --source DIR [--imageio] [--chunk N] [--hash-concurrency N]
                 Imports DIR into the catalog under ROOT and reports stage timings.

      previews   --library-root ROOT [--tier thumbnail|preview] [--concurrency N] [--limit N]
                 [--format EXT] [--fresh]
                 Generates cached renditions for every version and reports per-format timings.

      read-cache --library-root ROOT [--tier thumbnail|preview] [--pixel-size N] [--limit N]
                 Decodes cached renditions the way the grid does and reports latency.

      query      --library-root ROOT
                 Times library queries and culling writes.

      suggest    --library-root ROOT [--limit N]
                 Runs on-device keyword analysis and reports per-stage timings.

      sidecars   --library-root ROOT [--limit N]
                 Writes sidecars for N photos, checks the library for outside changes, cleans up.

      copy       --source DIR --dest DIR [--limit N]
                 Copies N shots with verification and compares with a plain copy.

      edits      --library-root ROOT [--limit N] [--frames N] [--under-load [N]]
                 Renders previews with a typical set of adjustments and times the loupe's live frames.
                 With --under-load, times only the live frames while N preview renders run
                 in the background (default: the preview service's generate concurrency).

      kernels    [--size WxH] [--sigma N] [--runs N]
                 Times the runtime-compiled kernel spike against the stock filters at preview
                 size (2560 px) and full size (default 6000x4000), first call and steady state.

      masks      [--size WxH] [--frames N]
                 Live frames with zero to three masks on a synthetic DNG (default 6000x4000) at
                 the loupe's size, per-module costs, brush rasterization, memory, and the stack's
                 size and hashing time while a stroke is painted.

      viewport   [--size WxH] [--frames N] [--windows WxH[,WxH...]]
                 Live frames at 100%: regions of a full-resolution render of a synthetic DNG (default
                 6000x4000) for loupe canvases of those sizes in pixels, capped by the photo (default
                 3024x1800 and 3872x2592): typical stack and three masks, first frame, footprint and raw
                 decode cost.

      compare    [--size WxH] [--runs N] [--sources FILE:FILE]
                 Side by side comparison at 100%: the full-resolution renders of two raws (default two
                 synthetic 6000x4000 DNGs) one after the other, as the two panes get them, without
                 adjustments and with a typical stack: time until each is sharp, and the memory two hold.

      demosaic   --mode truth|real|timing|memory --files FILE[:FILE...] [--crop N] [--runs N] [--libraw]
                 Our GPU demosaic against LibRaw's own (issue #196): against a known truth, on
                 real frames, decode and GPU times, and one decode's peak memory.

      rawcompare --files FILE[:FILE...] [--output DIR] [--runs N]
                 The system RAW decoder against LibRaw on real raws: decode and render to 8-bit sRGB at
                 full size (LibRaw also at half size), each as the first run and the best of N (default 3;
                 the system decoder's best is a warm run), mean brightness and difference of the two, and
                 with --output both as 1600 px PNGs.

      denoise    [--size WxH] [--source FILE] [--runs N]
                 A raw (default a synthetic 6000x4000 DNG with noise) with machine learning noise
                 reduction off and on: thumbnail, 2560 px preview and full-resolution export times.

      blend-error
                 For each local control: the largest difference between blending the adjusted
                 image by alpha and running the module at alpha times the value (test scenes).

      merge      --files FILE:FILE[:FILE...] --output DIR [--format tiff|dng|both] [--reference N]
                 [--no-align] [--no-deghost]
                 HDR merge of a bracket without a library (issue #150): step times, the measured
                 exposures, clipping levels, movement and ghosts, peak memory, and the files written.
                 --reference counts from 0 in --files order; --no-align and --no-deghost as the sheet's boxes.

      mattes     --output DIR [--size WxH]
                 Writes synthetic photos with camera mattes (issue #332): a drawn portrait as a HEIC and a JPEG
                 with all five kinds (Teeth empty), a HEIC with Skin and Hair only, a turned HEIC, a plain JPEG,
                 and a DNG+HEIC pair (default 1200x1600, as shown).

      scenes     --output DIR [--size WxH]
                 Writes the chromatic aberration test scenes (fringes, fringe subjects, pixel grid, lateral color
                 at two amounts) and the spots' dusty sky as TIFFs, the fringes and the dusty sky as DNGs and
                 the dusty sky as a JPEG (default 1536x1152).

      synthesize --library-root ROOT --count N
                 Grows the catalog to N versions by cloning existing rows with new content
                 hashes and hard-linking their cached thumbnails (grid-scale testing).

      --json FILE  also write the results as JSON
    """

struct Arguments {
    var command: String
    var values: [String: String] = [:]
    var flags: Set<String> = []

    init(_ arguments: [String]) {
        command = arguments.first ?? "help"
        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            if argument.hasPrefix("--") {
                let name = String(argument.dropFirst(2))
                if index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") {
                    values[name] = arguments[index + 1]
                    index += 2
                    continue
                }
                flags.insert(name)
            }
            index += 1
        }
    }

    func url(_ name: String) throws -> URL {
        guard let value = values[name] else { throw BenchError("missing --\(name)") }
        return URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
    }

    func int(_ name: String, default fallback: Int) -> Int {
        values[name].flatMap(Int.init) ?? fallback
    }

    func size(_ name: String, default fallback: (Int, Int)) -> (Int, Int) {
        guard let value = values[name] else { return fallback }
        let parts = value.split(separator: "x").compactMap { Int($0) }
        return parts.count == 2 ? (parts[0], parts[1]) : fallback
    }
}

struct BenchError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

let arguments = Arguments(Array(CommandLine.arguments.dropFirst()))
do {
    let report: [String: any Sendable]
    switch arguments.command {
    case "generate": report = try await Generate.run(arguments)
    case "import": report = try await ImportBenchmark.run(arguments)
    case "previews": report = try await PreviewBenchmark.generate(arguments)
    case "read-cache": report = try await PreviewBenchmark.readCache(arguments)
    case "query": report = try await QueryBenchmark.run(arguments)
    case "synthesize": report = try await Synthesize.run(arguments)
    case "suggest": report = try await SuggestionBenchmark.run(arguments)
    case "sidecars": report = try await SidecarBenchmark.run(arguments)
    case "copy": report = try await CopyBenchmark.run(arguments)
    case "edits": report = try await EditBenchmark.run(arguments)
    case "kernels": report = try await KernelBenchmark.run(arguments)
    case "masks": report = try await MaskBenchmark.run(arguments)
    case "blend-error": report = try await BlendErrorReport.run(arguments)
    case "viewport": report = try await ViewportBenchmark.run(arguments)
    case "compare": report = try await ComparisonBenchmark.run(arguments)
    case "denoise": report = try await DenoiseBenchmark.run(arguments)
    case "rawcompare": report = try await RawCompareBenchmark.run(arguments)
    case "demosaic": report = try await DemosaicBenchmark.run(arguments)
    case "scenes": report = try await SceneFiles.run(arguments)
    case "mattes": report = try await MatteFiles.run(arguments)
    case "merge": report = try await MergeBenchmark.run(arguments)
    default:
        print(usage)
        exit(arguments.command == "help" || arguments.flags.contains("help") ? 0 : 64)
    }
    if let path = arguments.values["json"] {
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
    }
} catch {
    FileHandle.standardError.write(Data("photobench: \(error)\n".utf8))
    exit(1)
}
