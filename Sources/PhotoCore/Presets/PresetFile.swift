import Compression
import Foundation
import Synchronization

/// Presets written to a file to share them: each preset's settings as edit
/// stack JSON, and the look-up tables they use embedded, so the file renders
/// the same in any library. One file holds one preset or a whole collection.
/// Files are JSON compressed as xz (`xz -d` reads them); plain JSON files are
/// read too.
public struct PresetFile: Codable, Sendable {
    /// The extension written; it carries the product name (see `AppBranding`).
    public static var fileExtension: String { AppBranding.presetFileExtension }
    /// Every extension read: the current one, then earlier ones.
    public static var fileExtensions: [String] {
        [AppBranding.presetFileExtension] + AppBranding.previousPresetFileExtensions
    }
    static let formatName = "adjustmentPresets"
    public static let currentFormatVersion = 1

    public enum Failure: Error, Equatable {
        case notAPresetFile
        /// Written by a newer build than this one understands.
        case unsupportedFormatVersion(Int)
        /// More than `contentLimit` once decompressed.
        case tooLarge
    }

    /// The most a file may hold, decompressed: xz can turn a few kilobytes
    /// into gigabytes of memory (issue #401). Room for about 100 of the
    /// largest usual look-up tables (65 points a side, about 10 MB each here).
    static let contentLimit = 1 << 30

    public struct Preset: Codable, Sendable {
        public var name: String
        public var collection: String?
        /// `Adjustments.Group` names; nil for every group.
        public var groups: [String]?
        public var settings: EditStack
    }

    /// A `.cube` file, as it was imported.
    public struct Table: Codable, Sendable {
        /// SHA-256 of `data`, as the presets' settings refer to it.
        public var identifier: String
        public var name: String
        public var fileName: String
        public var colorSpace: String
        public var data: Data
    }

    public var format: String
    public var formatVersion: Int
    public var presets: [Preset]
    public var lookTables: [Table]

    /// A file for `presets`, with the tables they apply read from `store`.
    /// Tables missing from the store are left out (the presets keep naming them).
    public init(presets: [AdjustmentPreset], store: LookTableStore) {
        format = Self.formatName
        formatVersion = Self.currentFormatVersion
        self.presets = presets.map { preset in
            Preset(name: preset.name, collection: preset.collection.isEmpty ? nil : preset.collection,
                   groups: AdjustmentPreset.encodeGroups(preset.groups).map { $0.split(separator: ",").map(String.init) },
                   settings: preset.adjustments.editStack)
        }
        var tables: [Table] = []
        var seen = Set<String>()
        for preset in presets where preset.groups.contains(.lookTable) {
            let table = preset.adjustments.lookTable
            guard let identifier = table.identifier, seen.insert(identifier).inserted,
                  let data = store.fileData(for: identifier) else { continue }
            tables.append(Table(identifier: identifier, name: table.name, fileName: "\(table.name).cube",
                                colorSpace: table.colorSpace.rawValue, data: data))
        }
        lookTables = tables
    }

    public init(data: Data) throws {
        try self.init(data: data, contentLimit: Self.contentLimit)
    }

    init(data: Data, contentLimit: Int) throws {
        let data = try Self.decompressed(data, limit: contentLimit)
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == Self.formatName else {
            throw Failure.notAPresetFile
        }
        guard header.formatVersion <= Self.currentFormatVersion else {
            throw Failure.unsupportedFormatVersion(header.formatVersion)
        }
        self = try JSONDecoder().decode(PresetFile.self, from: data)
    }

    private struct Header: Decodable {
        var format: String
        var formatVersion: Int
    }

    /// The file's contents: sorted JSON, compressed. Embedded tables are text
    /// in base64, so they shrink by about seven times. Throws `tooLarge`
    /// rather than write a file that would be refused when read.
    public func data() throws -> Data {
        try data(contentLimit: Self.contentLimit)
    }

    func data(contentLimit: Int) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let contents = try encoder.encode(self)
        guard contents.count <= contentLimit else { throw Failure.tooLarge }
        return try (contents as NSData).compressed(using: .lzma) as Data
    }

    /// The xz stream header; Foundation's LZMA writes and reads xz.
    private static let xzMagic: [UInt8] = [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]

    /// `data` decompressed when it is xz, otherwise as it is. Decompressed a
    /// piece at a time, so a file over `limit` is refused before its contents
    /// are in memory.
    static func decompressed(_ data: Data, limit: Int) throws -> Data {
        guard data.starts(with: xzMagic) else { return data }
        let pieceSize = 1 << 20
        var contents = Data()
        do {
            var rest = data[...]
            let filter = try InputFilter(.decompress, using: .lzma) { (count: Int) -> Data? in
                defer { rest = rest.dropFirst(count) }
                return rest.isEmpty ? nil : Data(rest.prefix(count))
            }
            while let piece = try filter.readData(ofLength: pieceSize), !piece.isEmpty {
                guard contents.count + piece.count <= limit else { throw Failure.tooLarge }
                contents.append(piece)
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.notAPresetFile
        }
        return contents
    }

    /// Copies the embedded tables into `store` (each is checked and named by
    /// its contents, whatever the file claims). Returns the identifiers the
    /// presets use mapped to the ones installed; unreadable tables are left out.
    public func installTables(into store: LookTableStore) -> [String: String] {
        let readable = Self.readableTables(lookTables)
        var installed: [String: String] = [:]
        // Installed one after another, in the file's order, as before: only the checking is concurrent.
        for (index, table) in lookTables.enumerated() where readable[index] {
            guard let identifier = try? store.install(table.data) else { continue }
            installed[table.identifier] = identifier
        }
        return installed
    }

    /// Which tables parse as cubes, by position. Parsing a large cube is most
    /// of an import's time, so several are checked at once (issue #203, DQ-1);
    /// each result goes in its table's place, so the answer never depends on
    /// the order they finish in.
    static func readableTables(_ tables: [Table]) -> [Bool] {
        guard tables.count > 1 else { return tables.map { isReadableCube($0.data) } }
        let results = Mutex([Bool](repeating: false, count: tables.count))
        DispatchQueue.concurrentPerform(iterations: tables.count) { index in
            let readable = isReadableCube(tables[index].data)
            results.withLock { $0[index] = readable }
        }
        return results.withLock { $0 }
    }

    static func isReadableCube(_ data: Data) -> Bool {
        (try? CubeLUT(parsing: String(decoding: data, as: UTF8.self))) != nil
    }

    /// The presets, with table identifiers replaced through `tables` and
    /// numbers no control can give brought into range.
    public func adjustmentPresets(tables: [String: String] = [:]) -> [AdjustmentPreset] {
        presets.map { preset in
            var adjustments = Adjustments(presetStack: preset.settings.clampedToParameterRanges())
            if let identifier = adjustments.lookTable.identifier, let installed = tables[identifier] {
                adjustments.lookTable.identifier = installed
            }
            let groups = preset.groups.map { names in Set(names.compactMap(Adjustments.Group.init(rawValue:))) }
            return AdjustmentPreset(name: preset.name, collection: preset.collection ?? "",
                                    groups: groups ?? Set(Adjustments.Group.presetGroups), adjustments: adjustments,
                                    keepingStoredDecode: true)
        }
    }
}
