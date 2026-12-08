import AVFoundation
import CoreVideo
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// TEMPORARY (issue #368, CI on macOS 26): prints what an MP4 written by
/// AVAssetWriter holds, box by box, and what AVFoundation reads back, for
/// several ways of giving it the same fields. Removed once the cause is known.
@Suite("Video metadata diagnostic (temporary)")
struct VideoMetadataDiagnosticTests {
    static func makeItem(_ identifier: AVMetadataIdentifier, _ value: String, language: Bool = false,
                     dataType: String? = nil) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        if language { item.extendedLanguageTag = "und" }
        if let dataType { item.dataType = dataType }
        return item
    }

    static func makeKeyed(_ keySpace: AVMetadataKeySpace, _ key: String, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.keySpace = keySpace
        item.key = key as NSString
        item.value = value as NSString
        return item
    }

    static func write(_ url: URL, items: [AVMetadataItem]) async throws -> String {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = items
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64,
        ])
        writer.add(input)
        guard writer.startWriting() else { return "startWriting failed: \(String(describing: writer.error))" }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<5 {
            while !input.isReadyForMoreMediaData { await Task.yield() }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool else { return "no pool" }
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { return "no buffer" }
            adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 5, timescale: 10))
        await writer.finishWriting()
        return writer.status == .completed ? "completed" : "failed: \(String(describing: writer.error))"
    }

    static func boxes(_ data: Data, _ start: Int, _ end: Int, _ depth: Int, into lines: inout [String]) {
        let containers: Set<String> = ["moov", "udta", "meta", "ilst"]
        var offset = start
        while offset + 8 <= end {
            var size = Int(data[offset]) << 24 | Int(data[offset + 1]) << 16 | Int(data[offset + 2]) << 8
                | Int(data[offset + 3])
            let type = String(data[(offset + 4)..<(offset + 8)].map { Character(Unicode.Scalar($0)) })
            if size == 1, offset + 16 <= end {
                size = (8..<16).reduce(0) { $0 << 8 | Int(data[offset + $1]) }
            }
            if size == 0 { size = end - offset }
            if size < 8 || offset + size > end { lines.append("DIAG   bad box at \(offset)"); return }
            var bytes = ""
            if depth >= 2, !containers.contains(type) {
                bytes = " " + String(data[(offset + 8)..<min(offset + size, offset + 72)]
                    .map { $0 >= 32 && $0 < 127 ? Character(Unicode.Scalar($0)) : "." })
            }
            if depth == 0 || type == "udta" || depth >= 2 || type == "meta" {
                lines.append("DIAG   " + String(repeating: "  ", count: depth) + "\(type) \(size)" + bytes)
            }
            if containers.contains(type) {
                boxes(data, offset + (type == "meta" ? 12 : 8), offset + size, depth + 1, into: &lines)
            }
            offset += size
        }
    }

    static func report(_ name: String, _ url: URL, status: String) async throws -> [String] {
        var lines = ["DIAG == \(name): \(status)"]
        let asset = AVURLAsset(url: url)
        let (metadata, formats) = try await asset.load(.metadata, .availableMetadataFormats)
        for item in metadata {
            lines.append("DIAG   read \(item.identifier?.rawValue ?? "-") = \((try? await item.load(.stringValue)) ?? "nil")"
                + " type \(item.dataType ?? "-")")
        }
        for format in formats {
            let items = try await asset.loadMetadata(for: format)
            lines.append("DIAG   format \(format.rawValue): \(items.compactMap { $0.identifier?.rawValue })")
        }
        let data = try Data(contentsOf: url)
        boxes(data, 0, data.count, 0, into: &lines)
        return lines
    }

    @Test func printsWhatAnMP4Holds() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            var lines = ["DIAG macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"]

            let source = root.appending(path: "meta.mov")
            try await SyntheticVideo.write(to: source, options: .init(seconds: 1, creationDate: "2024-05-01T10:00:00+02:00",
                                                                      make: "Apple", model: "iPhone 16 Pro",
                                                                      location: "+37.3317-122.0302+012.000/"))
            let values = SidecarValues(keywords: ["beach"], creator: "R. S.", rights: "© 2024 R. S.", caption: "Fetch",
                                       title: "Morning")
            for level in [ExportSettings.Metadata.all, .copyright] {
                let product = root.appending(path: "product-\(level.rawValue).mp4")
                try await VideoExporter().export(source: source, edits: .none, values: values,
                                                 settings: .init(format: .mp4, size: .original), metadata: level,
                                                 to: product, replacing: false)
                lines += try await Self.report("product \(level.rawValue)", product, status: "exported")
            }

            let utf8 = kCMMetadataBaseDataType_UTF8 as String
            let variants: [(String, [AVMetadataItem])] = [
                ("itunes", [diagItem(.iTunesMetadataSongName, "Morning"), diagItem(.iTunesMetadataCopyright, "© 2024 R. S."),
                            diagItem(.iTunesMetadataArtist, "R. S."), diagItem(.iTunesMetadataReleaseDate, "2024-05-01T08:00:00Z")]),
                ("itunes-utf8", [diagItem(.iTunesMetadataSongName, "Morning", dataType: utf8),
                                 diagItem(.iTunesMetadataCopyright, "© 2024 R. S.", dataType: utf8)]),
                ("itunes-keyspace", [diagKeyed(.iTunes, "\u{A9}nam", "Morning"), diagKeyed(.iTunes, "cprt", "© 2024 R. S.")]),
                ("common", [diagItem(.commonIdentifierTitle, "Morning"), diagItem(.commonIdentifierCopyrights, "© 2024 R. S."),
                            diagItem(.commonIdentifierCreator, "R. S."), diagItem(.commonIdentifierDescription, "Fetch"),
                            diagItem(.commonIdentifierCreationDate, "2024-05-01T08:00:00Z")]),
                ("iso-3gp", [diagItem(.identifier3GPUserDataTitle, "Morning", language: true),
                             diagItem(.identifier3GPUserDataCopyright, "© 2024 R. S.", language: true),
                             diagItem(.identifier3GPUserDataAuthor, "R. S.", language: true),
                             diagItem(.identifier3GPUserDataDescription, "Fetch", language: true),
                             diagItem(.isoUserDataDate, "2024-05-01T08:00:00Z")]),
                ("mdta", [diagItem(.quickTimeMetadataTitle, "Morning"), diagItem(.quickTimeMetadataCopyright, "© 2024 R. S."),
                          diagItem(.quickTimeMetadataCreationDate, "2024-05-01T08:00:00Z")]),
            ]
            for (name, items) in variants {
                let url = root.appending(path: "\(name).mp4")
                let status = try await Self.write(url, items: items)
                lines += try await Self.report(name, url, status: status)
            }
            print(lines.joined(separator: "\n"))
        }
    }
}

private func diagItem(_ identifier: AVMetadataIdentifier, _ value: String, language: Bool = false,
                      dataType: String? = nil) -> AVMetadataItem {
    VideoMetadataDiagnosticTests.makeItem(identifier, value, language: language, dataType: dataType)
}

private func diagKeyed(_ keySpace: AVMetadataKeySpace, _ key: String, _ value: String) -> AVMetadataItem {
    VideoMetadataDiagnosticTests.makeKeyed(keySpace, key, value)
}
