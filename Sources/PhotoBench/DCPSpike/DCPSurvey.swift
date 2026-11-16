import Foundation
import PhotoCore

// SPIKE for issue #89 (R1): throwaway. What the `.dcp` files of an install
// carry: embed policies, calibrations, tags, table sizes, encodings, dynamic
// range, tone curves, exposure offsets, black render. Prints counts only;
// nothing is copied.
//
// `photobench dcpspike survey --profiles DIR`
enum DCPSurvey {
    static func run(_ arguments: Arguments) throws -> [String: any Sendable] {
        let root = try arguments.url("profiles")
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else {
            throw BenchError("cannot list \(root.path)")
        }
        var files: [URL] = []
        for case let url as URL in walker where url.pathExtension.lowercased() == "dcp" { files.append(url) }
        files.sort { $0.path < $1.path }

        var counts: [String: [String: Int]] = [:]
        func count(_ key: String, _ value: String) { counts[key, default: [:]][value, default: 0] += 1 }
        var failures: [String] = []
        var maxSize = 0, maxEntries = 0, maxHueSatCells = 0, maxLookCells = 0, maxCurvePoints = 0
        var minCurvePoints = Int.max
        var hdrExamples: [String] = []
        var noCurveExamples: [String] = []

        for url in files {
            let folder = url.pathComponents.dropLast().last ?? ""
            let top = url.path.replacingOccurrences(of: root.path + "/", with: "").split(separator: "/").first.map(String.init) ?? ""
            do {
                let data = try Data(contentsOf: url)
                let dcp = try SpikeDCP(data: data)
                maxSize = max(maxSize, data.count)
                maxEntries = max(maxEntries, dcp.entryCount)
                count("byteOrder", dcp.littleEndian ? "II" : "MM")
                count("embedPolicy", "\(dcp.embedPolicy)\(dcp.entries[SpikeDCP.Tag.embedPolicy] == nil ? " (absent)" : "")")
                count("embedPolicy[\(top)]", "\(dcp.embedPolicy)")
                count("calibrations", "\(dcp.illuminants.count)")
                count("illuminants", dcp.illuminants.map(String.init).joined(separator: ","))
                count("nextIFD", dcp.nextIFD == 0 ? "0" : "nonzero")
                for tag in dcp.entries.keys.sorted() {
                    count("tags", SpikeDCP.tagNames[tag] ?? "unknown \(tag)")
                    if let e = dcp.entries[tag] { count("type[\(SpikeDCP.tagNames[tag] ?? "\(tag)")]", "\(e.type)") }
                }
                let fm = [SpikeDCP.Tag.forwardMatrix1, SpikeDCP.Tag.forwardMatrix2].filter { dcp.entries[$0] != nil }.count
                count("forwardMatrices", "\(fm)")
                if let d = dcp.dims(SpikeDCP.Tag.hueSatDims) {
                    count("hueSatDims", "\(d.0)x\(d.1)x\(d.2)")
                    maxHueSatCells = max(maxHueSatCells, d.0 * d.1 * d.2)
                    count("hueSatTables", "\(dcp.hueSatMaps.count)")
                } else { count("hueSatDims", "none") }
                if let d = dcp.dims(SpikeDCP.Tag.lookDims) {
                    count("lookDims", "\(d.0)x\(d.1)x\(d.2)")
                    maxLookCells = max(maxLookCells, d.0 * d.1 * d.2)
                } else { count("lookDims", "none") }
                count("hueSatEncoding", dcp.int(SpikeDCP.Tag.hueSatEncoding).map(String.init) ?? "absent")
                count("lookEncoding", dcp.int(SpikeDCP.Tag.lookEncoding).map(String.init) ?? "absent")
                if let curve = dcp.toneCurve {
                    count("toneCurve[\(top)]", "present")
                    maxCurvePoints = max(maxCurvePoints, curve.count)
                    minCurvePoints = min(minCurvePoints, curve.count)
                    count("toneCurvePoints", "\(curve.count)")
                } else {
                    count("toneCurve[\(top)]", "absent")
                    if noCurveExamples.count < 6 { noCurveExamples.append("\(top)/\(folder)/\(url.lastPathComponent)") }
                }
                count("baselineExposureOffset[\(top)]", String(format: "%.2f", dcp.baselineExposureOffset))
                count("defaultBlackRender[\(top)]", "\(dcp.defaultBlackRender)\(dcp.entries[SpikeDCP.Tag.defaultBlackRender] == nil ? " (absent)" : "")")
                if let dr = dcp.dynamicRange {
                    count("dynamicRange", "v\(dr.version) range \(dr.range) hint \(dr.hint)")
                    if dr.range == 1, hdrExamples.count < 6 { hdrExamples.append("\(top)/\(folder)/\(url.lastPathComponent)") }
                } else { count("dynamicRange", "absent") }
                count("groupName", dcp.string(SpikeDCP.Tag.groupName) == nil ? "absent" : "present")
                count("copyright", dcp.string(SpikeDCP.Tag.copyright) ?? "absent")
                count("calibrationSignature", dcp.string(SpikeDCP.Tag.profileCalibrationSignature) ?? "absent")
                // Does the profile's camera match its folder's name (Camera/<model>/)?
                if top == "Camera", let camera = dcp.camera {
                    count("cameraMatchesFolder", camera == folder ? "yes" : "no")
                    if camera != folder { count("cameraFolderMismatch", "\(folder) → \(camera)") }
                }
                let name = "\(top)/\(url.lastPathComponent)"
                if dcp.entries[SpikeDCP.Tag.gainTableMap2] != nil || dcp.entries[SpikeDCP.Tag.gainTableMap] != nil {
                    count("gainTableMapFiles", name)
                }
                if let d = dcp.dims(SpikeDCP.Tag.hueSatDims), d.2 > 1 { count("threeDHueSatFiles", name) }
                if dcp.illuminants != [17, 21] { count("otherIlluminantFiles", "\(dcp.illuminants): \(name)") }
                if dcp.matrix(SpikeDCP.Tag.forwardMatrix1) == nil { count("noForwardMatrixFiles", name) }
                count("colorMatrix1Values", "\(dcp.numbers(SpikeDCP.Tag.colorMatrix1)?.count ?? 0)")
                if dcp.dynamicRange?.range == 1 { count("hdrCameras", folder) }
                if dcp.string(SpikeDCP.Tag.groupName) != nil { count("groupNames", dcp.string(SpikeDCP.Tag.groupName)!) }
                if dcp.embedPolicy == 1 { count("policy1Makers", String(url.lastPathComponent.split(separator: " ").first ?? "")) }
                if dcp.embedPolicy == 0 && top == "Camera" { count("policy0CameraMakers", String(url.lastPathComponent.split(separator: " ").first ?? "")) }
            } catch {
                failures.append("\(url.lastPathComponent): \(error)")
            }
        }

        print("files: \(files.count), failures: \(failures.count)")
        for failure in failures.prefix(20) { print("  ", failure) }
        for key in counts.keys.sorted() {
            let values = counts[key]!.sorted { $0.value > $1.value }
            let shown = values.prefix(key == "copyright" || key == "illuminants" || key.hasPrefix("type") ? 12 : 40)
            print("\(key): " + shown.map { "\($0.key)=\($0.value)" }.joined(separator: "; ") + (values.count > shown.count ? " … (\(values.count) values)" : ""))
        }
        print("largest file \(maxSize) bytes; most IFD entries \(maxEntries); largest hue/sat table \(maxHueSatCells) cells; "
              + "largest look table \(maxLookCells) cells; tone curve points \(minCurvePoints == .max ? 0 : minCurvePoints)…\(maxCurvePoints)")
        print("HDR examples: \(hdrExamples)")
        print("no-curve examples: \(noCurveExamples)")
        return ["files": files.count, "failures": failures, "counts": counts.mapValues { $0 as [String: Int] },
                "maxSize": maxSize, "maxHueSatCells": maxHueSatCells, "maxLookCells": maxLookCells]
    }
}
