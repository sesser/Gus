import Foundation
import GRDB

/// A file on a card or in a folder being imported by copying.
public struct SourceFile: Hashable, Sendable {
    public var url: URL
    public var size: Int64
    public var modifiedAt: Date
    public var kind: FileKind
    public var metadata: ImageMetadata
    /// Already in the library (same content), so it is not copied.
    public var isDuplicate = false
    /// Where the library keeps it, for a file that is in the library.
    var libraryCopy: LibraryCopy?

    public var name: String { url.lastPathComponent }
}

/// One shot: a single file, or a RAW with the JPEG or HEIC taken with it.
/// Shots are what the import window shows and selects.
public struct SourceShot: Hashable, Sendable, Identifiable {
    /// RAW first when there is one.
    public var files: [SourceFile]

    public init(files: [SourceFile]) { self.files = files }

    public var id: URL { files[0].url }
    public var primary: SourceFile { files[0] }
    /// Capture date, or the file date, for sorting and templates.
    public var date: Date { primary.metadata.captureDate ?? primary.modifiedAt }
    public var isDuplicate: Bool { files.allSatisfy(\.isDuplicate) }
    public var byteCount: Int64 { files.filter { !$0.isDuplicate }.map(\.size).reduce(0, +) }
}

/// What a card or folder holds.
public struct SourceScan: Sendable {
    public var shots: [SourceShot]
    /// Folders and files that could not be read (`FileScan.unreadable`).
    public var unreadable: [ImportFailure]
    /// New and known videos left out of `shots` because videos aren't
    /// included: with a backup folder the import window counts them, and backs
    /// up those in the library (issue #97). Without metadata.
    public var hiddenVideos: [SourceFile] = []
    /// Videos left out that can't be looked at.
    public var unreadableHidden: [ImportFailure] = []
}

public enum SourceScanner {
    /// Every supported file under `root`, grouped into shots in capture order,
    /// with embedded metadata read (for templates and sorting).
    public static func scan(_ root: URL, reader: any MetadataReader, includingVideos: Bool = true) async throws -> [SourceShot] {
        try await scanSource(root, reader: reader, includingVideos: includingVideos).shots
    }

    /// As `scan`, with what could not be read: the import window says so.
    public static func scanSource(_ root: URL, reader: any MetadataReader,
                                  includingVideos: Bool = true) async throws -> SourceScan {
        let scan = try FileScanner.scan(root, includingVideos: true)
        func isHidden(_ url: URL) -> Bool { !includingVideos && FileKind(pathExtension: url.pathExtension) == .video }
        let metadata = try await reader.metadata(for: scan.files.map(\.url).filter { !isHidden($0) })
        var files: [SourceFile] = [], hidden: [SourceFile] = []
        for file in scan.files {
            guard let kind = FileKind(pathExtension: file.url.pathExtension) else { continue }
            let source = SourceFile(url: file.url, size: file.fileSize, modifiedAt: file.modifiedAt, kind: kind,
                                    metadata: metadata[file.url] ?? .empty)
            if isHidden(file.url) { hidden.append(source) } else { files.append(source) }
        }
        let hiddenFailures = scan.unreadable.filter { isHidden(URL(fileURLWithPath: $0.path)) }
        return SourceScan(shots: shots(from: files), unreadable: scan.unreadable.filter { !hiddenFailures.contains($0) },
                          hiddenVideos: hidden, unreadableHidden: hiddenFailures)
    }

    /// Groups files into shots: a RAW pairs with a JPEG (or else a HEIC) of the
    /// same name in the same folder, as in the catalog.
    static func shots(from files: [SourceFile]) -> [SourceShot] {
        let groups = Dictionary(grouping: files) { ImagePairing.key(forRelativePath: $0.url.path) }
        var shots: [SourceShot] = []
        for members in groups.values {
            var remaining = members.sorted { $0.name < $1.name }
            if let raw = remaining.firstIndex(where: { $0.kind == .raw }),
               let companion = remaining.firstIndex(where: { $0.kind == .jpeg }) ?? remaining.firstIndex(where: { $0.kind == .heic }) {
                shots.append(SourceShot(files: [remaining[raw], remaining[companion]]))
                remaining = remaining.enumerated().filter { $0.offset != raw && $0.offset != companion }.map(\.element)
            }
            shots += remaining.map { SourceShot(files: [$0]) }
        }
        // The path last, so which of two identical files is imported is always
        // the same one.
        return shots.sorted { ($0.date, $0.primary.name, $0.id.path) < ($1.date, $1.primary.name, $1.id.path) }
    }

    /// Marks files whose content is already in the library. Only a file whose
    /// size equals a master's can be a duplicate, so only those are hashed
    /// (usually a handful, not the whole card).
    public static func markDuplicates(in shots: [SourceShot], catalog: Catalog,
                                      hasher: any ContentHasher = SHA256ContentHasher()) async throws -> [SourceShot] {
        let sizes = Set(shots.flatMap(\.files).map(\.size))
        let known = try await catalog.contentHashes(forSizes: sizes)
        var result = shots
        var hashes: [(shot: Int, file: Int, hash: String)] = []
        for shotIndex in result.indices {
            for fileIndex in result[shotIndex].files.indices {
                let file = result[shotIndex].files[fileIndex]
                guard let candidates = known[file.size] else { continue }
                try Task.checkCancellation()
                let hash = try await hasher.contentHash(of: file.url)
                result[shotIndex].files[fileIndex].isDuplicate = candidates.contains(hash)
                if candidates.contains(hash) { hashes.append((shotIndex, fileIndex, hash)) }
            }
        }
        let copies = try await catalog.libraryCopies(withHashes: Set(hashes.map(\.hash)))
        for found in hashes { result[found.shot].files[found.file].libraryCopy = copies[found.hash] }
        return result
    }
}

extension Catalog {
    /// Content hashes of masters with each of the given sizes.
    public func contentHashes(forSizes sizes: Set<Int64>) async throws -> [Int64: Set<String>] {
        guard !sizes.isEmpty else { return [:] }
        return try await database.read { db in
            var result: [Int64: Set<String>] = [:]
            for chunk in Array(sizes).chunked(into: 10_000) {
                let rows = try Row.fetchCursor(db, sql: """
                    SELECT fileSize, contentHash FROM image WHERE fileSize IN (\(databaseQuestionMarks(count: chunk.count)))
                    """, arguments: StatementArguments(Array(chunk)))
                while let row = try rows.next() { result[row[0], default: []].insert(row[1]) }
            }
            return result
        }
    }
}
