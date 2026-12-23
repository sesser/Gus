import Foundation
import Testing
@testable import PhotoCore

/// Preset files come from other people (issue #401, part 7): what one can
/// make the app hold in memory is bounded, and so are the values it brings.
@Suite("Preset files from outside")
struct PresetFileLimitTests {
    private static let store = LookTableStore(directory: URL(fileURLWithPath: "/nonexistent/LUTs"))

    private static func file(_ operations: [EditOperation]) -> PresetFile {
        PresetFile(format: PresetFile.formatName, formatVersion: PresetFile.currentFormatVersion,
                   presets: [PresetFile.Preset(name: "P", collection: nil, groups: nil,
                                               settings: EditStack(operations: operations))], lookTables: [])
    }

    @Test("A small file that decompresses past the limit is refused as too large")
    func decompressionIsBounded() throws {
        let bomb = try (Data(count: 8 << 20) as NSData).compressed(using: .lzma) as Data
        #expect(bomb.count < 16 << 10)
        #expect(throws: PresetFile.Failure.tooLarge) { try PresetFile(data: bomb, contentLimit: 4 << 20) }
        #expect(throws: PresetFile.Failure.tooLarge) { try PresetFile.decompressed(bomb, limit: (8 << 20) - 1) }
        #expect(try PresetFile.decompressed(bomb, limit: 8 << 20) == Data(count: 8 << 20))
        #expect(PresetImport.describe(PresetFile.Failure.tooLarge) == "too large")
    }

    @Test("Decompressing in pieces gives the bytes written, over several pieces")
    func contentsAreUnchanged() throws {
        var generator = SystemRandomNumberGenerator()
        let contents = Data((0..<(3 << 20) + 7).map { _ in UInt8.random(in: 0...255, using: &generator) })
        let packed = try (contents as NSData).compressed(using: .lzma) as Data
        #expect(try PresetFile.decompressed(packed, limit: PresetFile.contentLimit) == contents)
    }

    @Test("A file cut short is not a preset file")
    func truncated() throws {
        let whole = try Self.file([EditOperation(kind: "exposure", parameters: ["ev": .number(1)])]).data()
        for count in [7, whole.count / 2, whole.count - 20] {
            #expect(throws: PresetFile.Failure.notAPresetFile) { try PresetFile(data: whole.prefix(count)) }
        }
    }

    @Test("A file that would be refused when read is not written")
    func exportHasTheSameLimit() throws {
        let file = Self.file([])
        let size = try PresetFile.decompressed(file.data(), limit: PresetFile.contentLimit).count
        #expect(try PresetFile(data: file.data(contentLimit: size), contentLimit: size).presets.count == 1)
        #expect(throws: PresetFile.Failure.tooLarge) { try file.data(contentLimit: size - 1) }
    }

    @Test("Values no control can give are brought into range")
    func valuesAreClamped() throws {
        let file = try PresetFile(data: Self.file([
            EditOperation(kind: "exposure", parameters: ["ev": .number(1e300)]),
            EditOperation(kind: "tone", parameters: ["contrast": .number(-4000), "shadows": .number(25)]),
            EditOperation(kind: "whiteBalance", parameters: ["temperature": .number(0), "tint": .number(12)]),
            EditOperation(kind: "sharpen", parameters: ["radius": .number(1e9)]),
        ]).data())
        let values = try #require(file.adjustmentPresets().first).adjustments
        #expect(values.exposure.ev == Exposure.range.upperBound)
        #expect(values.tone.contrast == -100)
        #expect(values.tone.shadows == 25)
        #expect(values.whiteBalance.temperature == WhiteBalance.temperatureRange.lowerBound)
        #expect(values.whiteBalance.tint == 12)
        #expect(values.sharpen.radius == Sharpen.radiusRange.upperBound)
    }

    /// Every described parameter at both ends of its range, far outside it,
    /// and just what the file holds for the rest.
    @Test("Only values out of range change")
    func onlyOutOfRangeValuesChange() {
        for module in Adjustments.moduleDescriptions {
            for parameter in module.parameters {
                func clamped(_ value: EditParameter, version: Int = 1) -> EditParameter? {
                    EditStack(operations: [EditOperation(kind: module.kind, kindVersion: version,
                                                         parameters: [parameter.name: value])])
                        .clampedToParameterRanges().operations[0].parameters[parameter.name]
                }
                var ends: (Double, Double)?
                switch parameter.type {
                case .number(let range): ends = (range.lowerBound, range.upperBound)
                case .integer(let range): ends = (Double(range.lowerBound), Double(range.upperBound))
                default: break
                }
                if let (low, high) = ends {
                    for value in [low, (low + high) / 2, high] { #expect(clamped(.number(value)) == .number(value)) }
                    #expect(clamped(.number(low - 1e6)) == .number(low))
                    #expect(clamped(.number(high + 1e6)) == .number(high))
                    // Another version's meaning isn't known.
                    #expect(clamped(.number(high + 1e6), version: 2) == .number(high + 1e6))
                }
                if let value = parameter.defaultValue { #expect(clamped(value) == value) }
                #expect(clamped(.string("other")) == .string("other"))
            }
        }
        #expect(AdjustmentParameter.ValueType.points.clamped(.list([.number(-1), .number(0.5), .number(1), .number(9)]))
            == .list([.number(0), .number(0.5), .number(1), .number(1)]))
        #expect(AdjustmentParameter.ValueType.okLabColor.clamped(.list([.number(-1), .number(-1), .number(0.7)]))
            == .list([.number(0), .number(-0.5), .number(0.5)]))
        let unknown = EditStack(operations: [EditOperation(kind: "later", parameters: ["a": .number(1e9)]),
                                             EditOperation(kind: "tone", parameters: ["later": .number(1e9)])])
        #expect(unknown.clampedToParameterRanges() == unknown)
    }

    /// The ruling this part keeps to: what is stored loads and renders as before.
    @Test("A stack in the catalog keeps an out-of-range value, and its render hash")
    func storedStacksAreUntouched() throws {
        let json = #"{"operations":[{"id":"00000000-0000-0000-0000-000000000001","isEnabled":true,"kind":"tone","kindVersion":1,"parameters":{"contrast":140}}],"schemaVersion":1}"#
        let stack = try EditStack.decode(from: json)
        #expect(try stack.jsonString() == json)
        #expect(Adjustments(stack: stack).tone.contrast == 140)
        #expect(Adjustments(stack: stack).editStack.renderHash == stack.renderHash)
    }
}
