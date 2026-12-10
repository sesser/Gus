import CoreGraphics
import Foundation
import GRDB

/// Which versions the browser shows.
public struct LibraryFilter: Hashable, Sendable {
    public enum Scope: Hashable, Sendable {
        case allPhotos
        case project(Int64)
        case album(Int64)
        case keyword(Int64)
        /// A smart album's rules, optionally limited to one project.
        case rules(SmartAlbumRules, projectID: Int64?)
        case importRun(Int64)
        /// Capture days from `start` up to, not including, `end` (`YYYY-MM-DD`).
        case captureDays(start: String, end: String)
        /// Photos whose sidecar or file another app changed, waiting for review.
        case changedOnDisk
    }

    public enum RatingRule: Hashable, Sendable {
        case any
        case unrated
        case atLeast(Rating)
        case exactly(Rating)

        /// Stars lit in the filter bar: the minimum of an "at least" rule.
        public var litStars: Int {
            if case .atLeast(let minimum) = self { minimum.rawValue } else { 0 }
        }

        /// The rule after clicking star `stars` (1–5) in the filter bar:
        /// "at least that many", or no rule when it was already the highest lit star.
        public func clickingStar(_ stars: Int) -> RatingRule {
            stars == litStars ? .any : .atLeast(Rating(clamping: stars))
        }
    }

    public enum FlagRule: Hashable, Sendable, CaseIterable {
        case any
        case picked
        case rejected
        case unflagged
        case notRejected
    }

    public var scope: Scope
    public var rating: RatingRule
    public var flag: FlagRule
    /// Text typed in the browser's search field (see `searchTerms`).
    public var search: String
    public var sort: LibrarySort
    /// Show one item per RAW+JPEG pair instead of both files.
    public var groupsPairs: Bool

    public init(scope: Scope = .allPhotos, rating: RatingRule = .any, flag: FlagRule = .any, search: String = "",
                sort: LibrarySort = LibrarySort(), groupsPairs: Bool = true) {
        self.scope = scope
        self.rating = rating
        self.flag = flag
        self.search = search
        self.sort = sort
        self.groupsPairs = groupsPairs
    }

    /// `search` split into alternatives at commas, each a list of words that
    /// must all match: "orf, sony a7" is `[["orf"], ["sony", "a7"]]`.
    public var searchTerms: [[String]] {
        search.split(separator: ",").map { alternative in
            alternative.split(whereSeparator: \.isWhitespace).map(String.init)
        }.filter { !$0.isEmpty }
    }

    /// True when `item` passes the rating and flag rules (scope is not checked).
    public func matchesCulling(_ item: CatalogItem) -> Bool {
        let ratingOK: Bool = switch rating {
        case .any: true
        case .unrated: item.rating == .unrated
        case .atLeast(let minimum): item.rating >= minimum
        case .exactly(let value): item.rating == value
        }
        let flagOK: Bool = switch flag {
        case .any: true
        case .picked: item.flag == .picked
        case .rejected: item.flag == .rejected
        case .unflagged: item.flag == .none
        case .notRejected: item.flag != .rejected
        }
        return ratingOK && flagOK
    }
}

/// The browser's order.
public struct LibrarySort: Hashable, Sendable {
    public enum Key: String, CaseIterable, Sendable {
        case captureDate, rating, fileName
    }

    public var key: Key
    public var ascending: Bool

    public init(key: Key = .captureDate, ascending: Bool = true) {
        self.key = key
        self.ascending = ascending
    }

    /// `ORDER BY` terms over `version` joined with `image`. Ties fall back to
    /// capture order, which is always ascending so equal ratings read in time.
    var orderTerms: String {
        let direction = ascending ? "ASC" : "DESC"
        let captureOrder = "image.sortDate, image.id, version.versionNumber"
        return switch key {
        case .captureDate:
            "image.sortDate \(direction), image.id \(direction), version.versionNumber"
        case .rating:
            "version.rating \(direction), \(captureOrder)"
        case .fileName:
            "image.fileName COLLATE NOCASE \(direction), \(captureOrder)"
        }
    }
}

/// One thing edited on a video, as the grid names it (`CatalogItem.videoEditParts`).
public enum VideoEditPart: Hashable, Sendable {
    case trimmed
    case look
    /// The sound is changed (issue #370): the original off or at another
    /// level, or a file added.
    case audio
    /// Edits this build can't read: only "Edited" is known.
    case unreadable
}

/// A compact row for the browser: everything a grid cell and the preview pipeline
/// need, nothing more, so that 50k of them stay cheap to fetch and hold.
public struct CatalogItem: Hashable, Sendable, Identifiable {
    public let versionID: Int64
    public let imageID: Int64
    public let volumeID: Int64
    public var rating: Rating
    public var flag: Flag
    public var colorLabel: ColorLabel
    public let contentHash: String
    /// Changes when the version is edited.
    public var editStackHash: String
    public let relativePath: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let orientation: Int
    /// The other half's default version when this is the default version of one
    /// half of a RAW+JPEG pair.
    public var partnerVersionID: Int64? = nil
    public var partnerKind: FileKind? = nil
    /// True when pairs are grouped and this item stands for both files.
    public var representsPair = false
    /// Seconds, for videos.
    public var duration: Double? = nil
    /// 1 for the version made at import, then counting up per master.
    public var versionNumber = 1
    /// A copy made with Duplicate: a version that is not its master's default
    /// one. It is never half of a pair, and no sidecar holds its values.
    public var isCopy = false
    /// The version's HDR choice (`HDRChoice`, issue #282): its stack asks
    /// for the HDR version in the loupe. The catalog's copy of the stack's
    /// value (`version.hdr`).
    public var hdr = false
    /// A video's trim (`VideoTrim`, issue #368); nil for a photo, a video
    /// without one, or a video whose stack this build can't read.
    public var videoTrim: VideoTrim? = nil
    /// A video with a look (`VideoLook`, issue #369); false for a photo, a
    /// video without one, or a video whose stack this build can't read.
    public var videoHasLook = false
    /// A video whose sound is changed (`VideoAudio`, issue #370); false for
    /// a photo, a video without an audio edit, or one whose stack this
    /// build can't read.
    public var videoHasAudioEdit = false
    /// A video whose stack holds any edit, readable or not (the grid's
    /// edited mark, video-editing-export design §6).
    public var videoIsEdited = false
    /// A video whose stack this build can't read (it doesn't decode, or
    /// holds edits this build doesn't know for videos): its edits can't be
    /// changed, and every command leaves it as it is.
    public var videoEditsAreUnreadable = false

    /// What is edited on a video, in the order the grid's tooltip and
    /// VoiceOver say it (video-editing-export design §6, §17.4, §17.11):
    /// the trim, the look, then the sound; `.unreadable` alone for a stack this build
    /// can't read, whatever it holds; empty for a photo or an unedited video.
    public var videoEditParts: [VideoEditPart] {
        guard isVideo, videoIsEdited else { return [] }
        var parts: [VideoEditPart] = []
        if videoTrim != nil { parts.append(.trimmed) }
        if videoHasLook { parts.append(.look) }
        if videoHasAudioEdit { parts.append(.audio) }
        return parts.isEmpty ? [.unreadable] : parts
    }

    /// The length the grid and VoiceOver show: a video's trimmed length.
    public var shownDuration: Double? {
        guard let duration else { return nil }
        return videoTrim?.duration(ofClipLasting: duration) ?? duration
    }

    /// Reads a video's edits from its stored stack (the item queries, and
    /// the window after it saves one).
    public mutating func setVideoEdits(fromStackJSON json: String) {
        setVideoEdits(try? EditStack.decode(from: json))
    }

    /// As above, from a stack; nil: one that doesn't decode (edited, unreadable).
    public mutating func setVideoEdits(_ stack: EditStack?) {
        guard let stack else {
            videoTrim = nil
            videoHasLook = false
            videoHasAudioEdit = false
            videoIsEdited = true
            videoEditsAreUnreadable = true
            return
        }
        let edits = VideoEdits.read(stack)
        videoTrim = edits?.trim
        videoHasLook = edits?.look != nil
        videoHasAudioEdit = edits.map { !$0.audio.isDefault } ?? false
        videoIsEdited = !stack.operations.isEmpty
        videoEditsAreUnreadable = edits == nil
    }

    /// Which of its master's copies this is, from 1 ("copy", "copy 2"…); nil
    /// for an original (`CopyNaming`).
    public var copyNumber: Int? { CopyNaming.copyNumber(versionNumber: versionNumber, isCopy: isCopy) }

    public var isVideo: Bool { fileKind == .video }

    public var id: Int64 { versionID }

    public var fileName: String { (relativePath as NSString).lastPathComponent }

    /// File name without its extension.
    public var baseName: String { (fileName as NSString).deletingPathExtension }

    public var fileKind: FileKind? {
        // Scanning the UTF-8 view avoids bridging to NSString, which showed up when
        // resolving 50k pair halves.
        let utf8 = relativePath.utf8
        guard let dot = utf8.lastIndex(of: UInt8(ascii: ".")),
              !utf8[dot...].contains(UInt8(ascii: "/")) else { return nil }
        return FileKind(pathExtension: String(relativePath[relativePath.index(after: dot)...]))
    }

    /// Displayed size after EXIF orientation, or nil when unknown.
    public var orientedSize: CGSize? {
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        return ImageMetadata.swapsDimensions(orientation)
            ? CGSize(width: pixelHeight, height: pixelWidth)
            : CGSize(width: pixelWidth, height: pixelHeight)
    }
}

extension Catalog {
    /// `WHERE …` for `filter` over `version` joined with `image` (empty when it
    /// matches everything).
    static func whereClause(for filter: LibraryFilter, now: Date = Date()) -> (sql: String, arguments: StatementArguments) {
        var clauses: [String] = []
        var arguments = StatementArguments()
        switch filter.scope {
        case .allPhotos:
            break
        case .project(let id):
            clauses.append("image.projectId = ?")
            arguments += [id]
        case .album(let id):
            clauses.append("version.id IN (SELECT versionId FROM albumMember WHERE albumId = ?)")
            arguments += [id]
        case .keyword(let id):
            clauses.append("version.id IN (SELECT versionId FROM versionKeyword WHERE keywordId = ?)")
            arguments += [id]
        case .rules(let rules, let projectID):
            if let projectID {
                clauses.append("image.projectId = ?")
                arguments += [projectID]
            }
            if let condition = rules.sqlCondition(now: now) {
                clauses.append(condition.sql)
                arguments += condition.arguments
            }
        case .importRun(let id):
            clauses.append("image.importRunId = ?")
            arguments += [id]
        case .captureDays(let start, let end):
            clauses.append("image.localDate >= ? AND image.localDate < ?")
            arguments += [start, end]
        case .changedOnDisk:
            // Originals only: the sidecar is the default version's, and a
            // copy has no part in its review (virtual-copies design D-V1).
            let owners = "SELECT imageId FROM metadataSync WHERE status = \(MetadataSyncRecord.Status.changedOnDisk.rawValue)"
            clauses.append("version.isDefault AND (image.id IN (\(owners)) OR image.id IN (SELECT companionImageId FROM imagePair WHERE rawImageId IN (\(owners))))")
        }
        switch filter.rating {
        case .any:
            break
        case .unrated:
            clauses.append("version.rating = 0")
        case .atLeast(let minimum):
            clauses.append("version.rating >= ?")
            arguments += [minimum.rawValue]
        case .exactly(let value):
            clauses.append("version.rating = ?")
            arguments += [value.rawValue]
        }
        switch filter.flag {
        case .any: break
        case .picked: clauses.append("version.flag = 1")
        case .rejected: clauses.append("version.flag = -1")
        case .unflagged: clauses.append("version.flag = 0")
        case .notRejected: clauses.append("version.flag >= 0")
        }
        if let search = searchCondition(filter.searchTerms) {
            clauses.append(search.sql)
            arguments += search.arguments
        }
        return (clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND "), arguments)
    }

    /// Alternatives OR'd, words within one AND'd; a word matches when the file
    /// name (extension included), camera make or model, lens or a keyword
    /// contains it, ignoring case.
    private static func searchCondition(_ terms: [[String]]) -> (sql: String, arguments: StatementArguments)? {
        guard !terms.isEmpty else { return nil }
        let like = "LIKE ? ESCAPE '\\'"
        let columns = ["image.fileName", "image.cameraMake", "image.cameraModel", "image.lensModel"]
        let keyword = """
            EXISTS (SELECT 1 FROM versionKeyword JOIN keyword ON keyword.id = versionKeyword.keywordId
                    WHERE versionKeyword.versionId = version.id AND keyword.name \(like))
            """
        let wordMatch = "(" + (columns.map { "\($0) \(like)" } + [keyword]).joined(separator: " OR ") + ")"
        var arguments = StatementArguments()
        let alternatives = terms.map { words in
            for word in words {
                let escaped = word.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
                arguments += StatementArguments(Array(repeating: "%\(escaped)%", count: columns.count + 1))
            }
            return "(" + Array(repeating: wordMatch, count: words.count).joined(separator: " AND ") + ")"
        }
        return ("(" + alternatives.joined(separator: " OR ") + ")", arguments)
    }

    /// Versions matching `filter`, in its sort order.
    public func libraryItems(matching filter: LibraryFilter) async throws -> [CatalogItem] {
        let (whereClause, arguments) = Self.whereClause(for: filter)
        let sql = """
            SELECT version.id, version.imageId, image.volumeId, version.rating, version.flag,
                   version.colorLabel, image.contentHash, version.editStackHash, image.relativePath,
                   image.pixelWidth, image.pixelHeight, image.orientation, image.duration,
                   version.versionNumber, version.isDefault, version.hdr, \(Self.videoStackColumn)
            FROM version
            JOIN image ON image.id = version.imageId
            \(whereClause)
            ORDER BY \(filter.sort.orderTerms)
            """
        let finalArguments = arguments
        let grouped = filter.groupsPairs
        return try await database.read { db in
            let hasPairs = try ImagePairRecord.fetchCount(db) > 0
            var items: [CatalogItem] = []
            var defaultIndexByImage: [Int64: Int] = [:]
            let rows = try Row.fetchCursor(db, sql: sql, arguments: finalArguments)
            while let row = try rows.next() {
                let item = Self.item(from: row)
                if hasPairs, !item.isCopy { defaultIndexByImage[item.imageID] = items.count }
                items.append(item)
            }
            guard hasPairs else { return items }
            var pairs: [(raw: Int64, companion: Int64, showsCompanion: Bool)] = []
            let pairRows = try Row.fetchCursor(db, sql: "SELECT rawImageId, companionImageId, showsCompanion FROM imagePair")
            while let row = try pairRows.next() { pairs.append((row[0], row[1], row[2])) }
            Self.resolvePairs(in: &items, defaultIndexByImage: defaultIndexByImage, grouped: grouped, pairs: pairs)
            return items
        }
    }

    /// Links the two halves of each pair in `items` and, when `grouped`, drops the
    /// hidden half. A half whose partner did not match the filter stands alone, so
    /// a filter that matches only the JPEG still shows it.
    ///
    /// Only the pair table is read for this; joining pairs into the main query
    /// doubled its time on a 50k library.
    private static func resolvePairs(in items: inout [CatalogItem], defaultIndexByImage: [Int64: Int], grouped: Bool,
                                     pairs: [(raw: Int64, companion: Int64, showsCompanion: Bool)]) {
        var hidden = [Bool](repeating: false, count: grouped ? items.count : 0)
        var hiddenCount = 0
        for pair in pairs {
            guard let raw = defaultIndexByImage[pair.raw], let companion = defaultIndexByImage[pair.companion] else { continue }
            items[raw].partnerVersionID = items[companion].versionID
            items[raw].partnerKind = items[companion].fileKind
            items[companion].partnerVersionID = items[raw].versionID
            items[companion].partnerKind = items[raw].fileKind
            if grouped {
                let showsCompanion = pair.showsCompanion
                hidden[showsCompanion ? raw : companion] = true
                hiddenCount += 1
                items[showsCompanion ? companion : raw].representsPair = true
            }
        }
        guard hiddenCount > 0 else { return }
        var kept = 0
        for index in items.indices where !hidden[index] {
            items.swapAt(kept, index)
            kept += 1
        }
        items.removeLast(items.count - kept)
    }

    /// Items for the given versions, in no particular order, without pair links.
    public func libraryItems(versionIDs: [Int64]) async throws -> [CatalogItem] {
        guard !versionIDs.isEmpty else { return [] }
        return try await database.read { db in
            var items: [CatalogItem] = []
            for chunk in versionIDs.chunked(into: 10_000) {
                let rows = try Row.fetchCursor(db, sql: """
                    SELECT version.id, version.imageId, image.volumeId, version.rating, version.flag,
                           version.colorLabel, image.contentHash, version.editStackHash, image.relativePath,
                           image.pixelWidth, image.pixelHeight, image.orientation, image.duration,
                           version.versionNumber, version.isDefault, version.hdr, \(Self.videoStackColumn)
                    FROM version
                    JOIN image ON image.id = version.imageId
                    WHERE version.id IN (\(databaseQuestionMarks(count: chunk.count)))
                    """, arguments: StatementArguments(Array(chunk)))
                while let row = try rows.next() { items.append(Self.item(from: row)) }
            }
            return items
        }
    }

    /// A video's edit stack (only videos have a duration), for its trim;
    /// nothing for photos, whose stacks can be large and are not needed here.
    static let videoStackColumn = "CASE WHEN image.duration IS NOT NULL THEN version.editStack END"

    /// Decodes the seventeen columns of the item queries.
    static func item(from row: Row) -> CatalogItem {
        var item = CatalogItem(
            versionID: row[0], imageID: row[1], volumeID: row[2],
            rating: Rating(clamping: row[3]),
            flag: Flag(rawValue: row[4]) ?? .none,
            colorLabel: ColorLabel(rawValue: row[5]) ?? .none,
            contentHash: row[6], editStackHash: row[7], relativePath: row[8],
            pixelWidth: (row[9] as Int?) ?? 0, pixelHeight: (row[10] as Int?) ?? 0,
            orientation: row[11])
        item.duration = row[12]
        item.versionNumber = row[13]
        item.isCopy = !(row[14] as Bool)
        item.hdr = row[15]
        if let json = row[16] as String? {
            item.setVideoEdits(fromStackJSON: json)
        }
        return item
    }

    /// How many items `libraryItems(matching:)` would return, without building them.
    public func itemCount(matching filter: LibraryFilter) async throws -> Int {
        let (whereClause, arguments) = Self.whereClause(for: filter)
        return try await database.read { db in
            let rows = try Row.fetchCursor(db, sql: """
                SELECT version.imageId, version.isDefault FROM version JOIN image ON image.id = version.imageId
                \(whereClause)
                """, arguments: arguments)
            var count = 0
            var defaults: Set<Int64> = []
            while let row = try rows.next() {
                count += 1
                if filter.groupsPairs, row[1] as Bool { defaults.insert(row[0]) }
            }
            guard filter.groupsPairs, !defaults.isEmpty else { return count }
            // A grouped pair shows once when both halves match.
            let pairs = try Row.fetchCursor(db, sql: "SELECT rawImageId, companionImageId FROM imagePair")
            while let pair = try pairs.next() {
                if defaults.contains(pair[0]) && defaults.contains(pair[1]) { count -= 1 }
            }
            return count
        }
    }

    /// Number of versions in the whole library; with `groupingPairs` a RAW+JPEG
    /// pair counts once.
    public func versionCount(groupingPairs: Bool = true) async throws -> Int {
        try await database.read { db in
            try VersionRecord.fetchCount(db) - (groupingPairs ? try ImagePairRecord.fetchCount(db) : 0)
        }
    }

    /// Chooses which file represents each pair among `versionIDs` when pairs are
    /// grouped: the JPEG or HEIC (`showsCompanion`) or the RAW.
    public func setPairsShowCompanion(_ showsCompanion: Bool, forVersions versionIDs: [Int64]) async throws {
        guard !versionIDs.isEmpty else { return }
        try await database.write { db in
            for chunk in versionIDs.chunked(into: 10_000) {
                let placeholders = databaseQuestionMarks(count: chunk.count)
                try db.execute(sql: """
                    UPDATE imagePair SET showsCompanion = ?
                    WHERE rawImageId IN (SELECT imageId FROM version WHERE isDefault AND id IN (\(placeholders)))
                       OR companionImageId IN (SELECT imageId FROM version WHERE isDefault AND id IN (\(placeholders)))
                    """, arguments: StatementArguments([showsCompanion as (any DatabaseValueConvertible)?]
                                                         + (Array(chunk) + Array(chunk)).map { $0 }))
            }
        }
    }
}
