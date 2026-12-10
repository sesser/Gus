import CoreImage
import Foundation
import PhotoCore
import Testing

/// The look-up table browser's choice, and a Lightroom-exported table read
/// as written (issue #369: the owner double-clicked a black-and-white table
/// on a video, and Apply then gave it the colour table clicked earlier).
@Suite("Look-up table browser")
struct LookTableBrowserTests {
    static let colour = LookTableEntry(rowID: 1, identifier: String(repeating: "a", count: 64), name: "Fuji Astia 100F")
    static let mono = LookTableEntry(rowID: 2, identifier: String(repeating: "b", count: 64), name: "Agfa Scala 200")

    /// The owner's steps: a click on one table, a double-click on another,
    /// then Apply. The double-clicked table is applied, and Apply applies it
    /// again, never the one clicked before. (The browser's double-click used
    /// to apply its table without choosing it, so Apply applied the colour one.)
    @Test func applyAppliesTheTableDoubleClickedLast() {
        var choice = LookTableBrowserChoice()
        #expect(choice.applying == nil, "Apply is dimmed before a choice")
        choice.click(Self.colour)
        #expect(choice.applying == Self.colour)
        let applied = choice.doubleClick(Self.mono)
        #expect(applied == Self.mono)
        #expect(choice.applying == Self.mono)
        #expect(choice.selection == Self.mono, "the double-clicked tile is the highlighted one")
        // A later click chooses again.
        choice.click(Self.colour)
        #expect(choice.applying == Self.colour)
    }

    @Test func aRemovedTableIsNoLongerChosen() {
        var choice = LookTableBrowserChoice(selection: Self.mono)
        choice.removed(rowID: 1)
        #expect(choice.applying == Self.mono)
        choice.removed(rowID: 2)
        #expect(choice.applying == nil)
    }

    /// Design §17.13: closing the sheet, by any route, leaves nothing chosen,
    /// so the next opening starts with Apply dimmed.
    @Test func closingTheSheetLeavesNothingChosen() {
        var choice = LookTableBrowserChoice()
        choice.click(Self.colour)
        choice.reset()
        #expect(choice.applying == nil && choice.selection == nil)
        _ = choice.doubleClick(Self.mono)
        choice.reset()
        #expect(choice.applying == nil)
    }

    /// Code review C5: after the library is read again, the choice is the
    /// table as it is listed now (its color space changed in Manage, its
    /// name changed), found by its row; gone from the list, nothing is chosen.
    @Test func aReloadRefreshesTheChoiceOrDropsIt() {
        var choice = LookTableBrowserChoice()
        choice.click(Self.colour)
        var changed = Self.colour
        changed.colorSpace = .proPhoto
        changed.name = "Astia"
        choice.refresh(from: [Self.mono, changed])
        #expect(choice.applying == changed)
        #expect(choice.applying?.lookTable().colorSpace == .proPhoto, "Apply takes the color space set in Manage")
        // Its collection deleted: the table is listed no more.
        choice.refresh(from: [Self.mono])
        #expect(choice.applying == nil)
        // The same file in another collection is another row, not the chosen one.
        choice.click(Self.colour)
        var elsewhere = Self.colour
        elsewhere.rowID = 9
        choice.refresh(from: [elsewhere])
        #expect(choice.applying == nil)
    }

    /// A built-in table has no row: it is found again by its identifier.
    @Test func aBuiltInChoiceSurvivesAReload() throws {
        let builtIn = try #require(BuiltInLookTables.all.first)
        let entry = LookTableEntry(identifier: builtIn.identifier, name: "Warm", builtInKey: builtIn.key)
        var choice = LookTableBrowserChoice()
        choice.click(entry)
        choice.refresh(from: [Self.mono, entry])
        #expect(choice.applying == entry)
        choice.refresh(from: [Self.mono])
        #expect(choice.applying == nil)
    }

    /// A table in the layout the owner's black-and-white table has (a
    /// Lightroom plugin's export: `#` comments, `LUT_3D_SIZE 32`,
    /// `DOMAIN_MIN` and `DOMAIN_MAX`, equal channels) imports, renders a
    /// coloured image grey, and keeps its own identity beside a colour table
    /// of the same layout. So the file is not the cause.
    @Test func aLightroomExportedTableReadsAsWritten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let monoFile = root.appending(path: "Agfa Scala 200.cube")
            let colourFile = root.appending(path: "Fuji Astia 100F.cube")
            try Self.exportedCube(preset: "S - Agfa Scala 200", mono: true).write(to: monoFile, atomically: true, encoding: .utf8)
            try Self.exportedCube(preset: "S - Fuji Astia 100F", mono: false).write(to: colourFile, atomically: true, encoding: .utf8)
            let monoTable = try store.importFile(at: monoFile)
            let colourTable = try store.importFile(at: colourFile)
            #expect(monoTable.identifier != colourTable.identifier)
            let lut = try CubeLUT(contentsOf: monoFile)
            #expect(lut.size == 32 && lut.isThreeDimensional)
            #expect(lut.domainMin == SIMD3(0, 0, 0) && lut.domainMax == SIMD3(1, 1, 1))

            let tinted = CIImage(color: CIColor(red: 0.6, green: 0.2, blue: 0.05, colorSpace: RenderEngine.workingColorSpace)!)
                .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
            let monoID = try #require(monoTable.identifier)
            let monoCube = try #require(store.cube(for: monoID))
            let grey = Self.srgb(AdjustmentRenderer.lookTable(tinted, monoCube, intensity: 1, colorSpace: .sRGB))
            #expect(abs(grey[0] - grey[1]) < 1e-3 && abs(grey[1] - grey[2]) < 1e-3, "grey: \(grey)")
            let colourID = try #require(colourTable.identifier)
            let colourCube = try #require(store.cube(for: colourID))
            let colour = Self.srgb(AdjustmentRenderer.lookTable(tinted, colourCube, intensity: 1, colorSpace: .sRGB))
            #expect(abs(colour[0] - colour[2]) > 0.1, "colour: \(colour)")
        }
    }

    /// A 32-point table as the Lightroom export plugin writes it: grey by
    /// luminance (Rec. 709 weights) for `mono`, a warm shift otherwise.
    static func exportedCube(preset: String, mono: Bool) -> String {
        let size = 32
        var lines = ["# Created by Adobe Lightroom plugin Export LUT (1.17.0)", "# www.example.com/exportlut.htm",
                     "# Preset: \(preset)", "# Color profile: /System/Library/ColorSync/Profiles/AdobeRGB1998.icc",
                     "LUT_3D_SIZE \(size)", "DOMAIN_MIN 0.0 0.0 0.0", "DOMAIN_MAX 1.0 1.0 1.0"]
        let scale = Double(size - 1)
        for b in 0..<size {
            for g in 0..<size {
                for r in 0..<size {
                    let (red, green, blue) = (Double(r) / scale, Double(g) / scale, Double(b) / scale)
                    let out: (Double, Double, Double) = if mono {
                        { let y = 0.2126 * red + 0.7152 * green + 0.0722 * blue; return (y, y, y) }()
                    } else {
                        (min(1, red * 1.1 + 0.02), green, blue * 0.8)
                    }
                    lines.append(String(format: "%.6f %.6f %.6f", out.0, out.1, out.2))
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static let engine = RenderEngine()

    /// The first pixel of `image` in sRGB, as floats.
    static func srgb(_ image: CIImage) -> [Float] {
        var pixel = [Float](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            engine.withContext {
                $0.render(image, toBitmap: bytes.baseAddress!, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                          format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            }
        }
        return pixel
    }

    /// The same check on a real black-and-white table, when one is given:
    /// `LUT_SAMPLE_MONO=path/to/table.cube` (opt-in: such files are not ours
    /// to commit; `.claude/rules/testing.md`).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LUT_SAMPLE_MONO"] != nil, "LUT_SAMPLE_MONO is not set"))
    func aRealBlackAndWhiteTableRendersGrey() async throws {
        let file = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["LUT_SAMPLE_MONO"]))
        try await RepositoryFiles.withTemporaryDirectory { root in
            let store = LookTableStore(directory: root.appending(path: "LUTs"))
            let table = try store.importFile(at: file)
            let tinted = CIImage(color: CIColor(red: 0.6, green: 0.2, blue: 0.05, colorSpace: RenderEngine.workingColorSpace)!)
                .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
            let id = try #require(table.identifier)
            let cube = try #require(store.cube(for: id))
            let grey = Self.srgb(AdjustmentRenderer.lookTable(tinted, cube, intensity: 1, colorSpace: .sRGB))
            #expect(abs(grey[0] - grey[1]) < 1e-3 && abs(grey[1] - grey[2]) < 1e-3, "\(table.name): \(grey)")
        }
    }
}
