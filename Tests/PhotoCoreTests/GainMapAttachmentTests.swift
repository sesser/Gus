import CoreImage
import Foundation
import ImageIO
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #286, path B: the gain map attached to today's export by our own
/// code. The file keeps every byte of the SDR export, reads back with an ISO
/// 21496-1 gain map, and every malformed input throws before anything is
/// built from it.
@Suite("HDR export: attaching the gain map (issue #286)", .enabled(if: HDRExportFidelityTests.isAvailable))
struct GainMapAttachmentTests {
    /// An SDR JPEG as the export writes it and Core Image's JPEG of the same
    /// picture with a gain map.
    static func inputs() throws -> (base: Data, source: Data) {
        let picture = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        let brighter = picture.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
        ])
        let context = CIContext(options: [.workingColorSpace: RenderEngine.workingColorSpace, .workingFormat: CIFormat.RGBAh])
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let base = try #require(context.jpegRepresentation(of: picture, colorSpace: space, options: [:]))
        // As the export asks: the HDR picture tagged with the headroom the file states.
        guard #available(macOS 26, *) else { throw CocoaError(.featureUnsupported) }
        let source = try #require(context.jpegRepresentation(of: picture, colorSpace: space,
                                                             options: [.hdrImage: brighter.settingContentHeadroom(2)]))
        return (base, source)
    }

    @Test("The SDR export's bytes are kept, two segments inserted and the gain map appended; it reads back as a gain-map photo")
    func attachesAndReadsBack() throws {
        let (base, source) = try Self.inputs()
        let file = try GainMapAttachment.attach(base: base, from: source)
        let segments = try JPEGSegments(base)
        let at = try #require(segments.segments.first { $0.marker != 0xE0 && $0.marker != 0xE1 }).range.lowerBound
        let parts = try GainMapParts(source)
        let inserted = parts.index.count + parts.versionMarker.count
        #expect(file.prefix(at) == base.prefix(at))
        #expect(file[at + inserted..<at + inserted + base.count - at] == base[at...])
        #expect(file.suffix(parts.gainMap.count) == parts.gainMap)

        let read = try #require(CGImageSourceCreateWithData(file as CFData, nil))
        #expect(CGImageSourceCopyAuxiliaryDataInfoAtIndex(read, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil)
        let expanded = try #require(CIImage(data: file, options: [.expandToHDR: true]))
        #expect(expanded.contentHeadroom > 1)
        // The index names the whole first picture and where the gain map starts.
        let index = try #require(try JPEGSegments(file).segments.first { $0.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: file) })
        #expect(index.range.lowerBound == at)
    }

    @Test("Malformed inputs throw: no start, a truncated segment, no end, an index already there, a gain map outside the file")
    func malformedInputsThrow() throws {
        let (base, source) = try Self.inputs()
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: Data([0, 1, 2, 3]), from: source) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base.prefix(40), from: source) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base.dropLast(2), from: source) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base, from: base) }
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: base, from: source.prefix(source.count / 2)) }
        // A base that already holds an index (an HDR file attached again).
        let once = try GainMapAttachment.attach(base: base, from: source)
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: once, from: source) }
        // A segment length that runs past the end.
        var long = base
        long[4] = 0xFF
        long[5] = 0xFF
        #expect(throws: GainMapAttachment.Failure.self) { try GainMapAttachment.attach(base: long, from: source) }
        // Every truncation of the source either throws or yields a readable file, never a crash.
        let lengths = Array(stride(from: 0, to: source.count, by: max(1, source.count / 97)))
        var refused = 0
        for length in lengths {
            if try Self.refusedOrReadable(base: base, from: source.prefix(length), "truncated to \(length)") {
                refused += 1
            }
        }
        // The gain map picture ends the source, so every truncation cuts it short: all refused.
        #expect(refused == lengths.count)
    }

    @Test("Corrupt bytes in the gain map index are refused or give a file that still reads; never a read past the data (the same 300 every run)")
    func corruptedIndexIsRefused() throws {
        let (base, source) = try Self.inputs()
        let parsed = try JPEGSegments(source)
        let index = try #require(parsed.segments.first { $0.isAPP2(starting: GainMapAttachment.mpfIdentifier, in: source) })
        // Seeded, and positions and values taken straight from the generator's words (not
        // `random(in:using:)`, whose mapping may change between Swift releases): a failure
        // names the case, and the same case fails again.
        var generator = SplitMix64(seed: 286)
        var refused = 0
        for trial in 0..<300 {
            var corrupt = source
            let at = index.payload.lowerBound + Int(generator.next() % UInt64(index.payload.count))
            let value = UInt8(truncatingIfNeeded: generator.next())
            corrupt[at] = value
            if try Self.refusedOrReadable(base: base, from: corrupt, "trial \(trial): byte \(at) = \(value)") {
                refused += 1
            }
        }
        // Most bytes of the index are its offsets, sizes, counts and identifiers: some are refused.
        #expect(refused > 0)
    }

    /// True when attaching throws `GainMapAttachment.Failure`. Otherwise the
    /// result must keep the base's bytes around the two inserted segments
    /// and read back through ImageIO as a picture; any other error fails.
    static func refusedOrReadable(base: Data, from source: Data, _ comment: String,
                                  sourceLocation: SourceLocation = #_sourceLocation) throws -> Bool {
        let file: Data
        do {
            file = try GainMapAttachment.attach(base: base, from: source)
        } catch is GainMapAttachment.Failure {
            return true
        }
        let at = try #require(try JPEGSegments(base).segments.first { $0.marker != 0xE0 && $0.marker != 0xE1 }).range.lowerBound
        let inserted = try GainMapParts(source)
        let tail = at + inserted.index.count + inserted.versionMarker.count
        #expect(file.prefix(at) == base.prefix(at), "\(comment)", sourceLocation: sourceLocation)
        #expect(file[tail..<tail + base.count - at] == base[at...], "\(comment)", sourceLocation: sourceLocation)
        let read = CGImageSourceCreateWithData(file as CFData, nil)
        #expect(read.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } != nil, "\(comment): unreadable",
                sourceLocation: sourceLocation)
        return false
    }
}
