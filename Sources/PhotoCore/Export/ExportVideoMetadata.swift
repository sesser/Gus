import AVFoundation
import Foundation

/// The metadata an exported video gets (video-editing-export PRD R25): the
/// four levels of photo export, as far as the file has a field for each.
///
/// - `all`: the capture date, camera make and model, software and location of
///   the original, with the library's title, caption, keywords, creator and
///   copyright, which win over the original's.
/// - `noLocation`: the same without the location.
/// - `copyright`: only the creator and the copyright.
/// - `none`: nothing.
///
/// A MOV file takes QuickTime metadata (`mdta` keys), as an iPhone writes
/// it. An MP4 file has no room for those: it takes the iTunes keys for the
/// title, caption, creator, copyright, software and date (`©day`), the ISO
/// user-data date (`udta/date`, which AVFoundation reads as the file's
/// creation date) and the ISO 6709 location as user data. AVFoundation writes
/// the iTunes keys' 3GPP twins into the user data itself (`titl`, `dscp`,
/// `perf`, `cprt`). On macOS 26 it writes only those twins and no iTunes
/// list (`ilst`) at all (issue #368, CI): the user-data date is what keeps
/// the capture date there, and the software is lost (no 3GPP field).
/// Keywords, camera make and model have no MP4 field AVFoundation keeps and
/// are left out, and the movie header's own creation time is the export's
/// (AVFoundation has no way to set it). Ratings, flags and color labels are
/// never written.
public enum ExportVideoMetadata {
    /// Fields an exported video can hold, before they are given a file type's keys.
    enum Field: CaseIterable {
        case creationDate, make, model, software, location, title, caption, keywords, creator, copyright

        func identifiers(for format: VideoExportSettings.Format) -> [AVMetadataIdentifier] {
            if self == .creationDate, format == .mp4 { return [.iTunesMetadataReleaseDate, .isoUserDataDate] }
            return identifier(for: format).map { [$0] } ?? []
        }

        private func identifier(for format: VideoExportSettings.Format) -> AVMetadataIdentifier? {
            switch (self, format) {
            case (.creationDate, .mov): .quickTimeMetadataCreationDate
            case (.make, .mov): .quickTimeMetadataMake
            case (.model, .mov): .quickTimeMetadataModel
            case (.software, .mov): .quickTimeMetadataSoftware
            case (.location, .mov): .quickTimeMetadataLocationISO6709
            case (.title, .mov): .quickTimeMetadataTitle
            case (.caption, .mov): .quickTimeMetadataDescription
            case (.keywords, .mov): .quickTimeMetadataKeywords
            case (.creator, .mov): .quickTimeMetadataAuthor
            case (.copyright, .mov): .quickTimeMetadataCopyright
            case (.creationDate, .mp4): nil // both of `identifiers(for:)`
            case (.make, .mp4), (.model, .mp4): nil
            case (.software, .mp4): .iTunesMetadataEncodingTool
            case (.location, .mp4): .quickTimeUserDataLocationISO6709
            case (.title, .mp4): .iTunesMetadataSongName
            case (.caption, .mp4): .iTunesMetadataDescription
            case (.keywords, .mp4): nil
            case (.creator, .mp4): .iTunesMetadataArtist
            case (.copyright, .mp4): .iTunesMetadataCopyright
            }
        }

        /// Where the original keeps it, most specific first.
        var sourceIdentifiers: [AVMetadataIdentifier] {
            switch self {
            case .creationDate: [.quickTimeMetadataCreationDate]
            case .make: [.quickTimeMetadataMake, .commonIdentifierMake]
            case .model: [.quickTimeMetadataModel, .commonIdentifierModel]
            case .software: [.quickTimeMetadataSoftware, .commonIdentifierSoftware]
            case .location: [.quickTimeMetadataLocationISO6709, .quickTimeUserDataLocationISO6709]
            case .title, .caption, .keywords, .creator, .copyright: []
            }
        }
    }

    public static func items(source: [AVMetadataItem], creationDate: AVMetadataItem?, values: SidecarValues,
                             level: ExportSettings.Metadata, format: VideoExportSettings.Format) async -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []
        func add(_ field: Field, _ value: (any NSCopying & NSObjectProtocol)?) {
            guard let value else { return }
            if let text = value as? String, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
            for identifier in field.identifiers(for: format) where !items.contains(where: { $0.identifier == identifier }) {
                let item = AVMutableMetadataItem()
                item.identifier = identifier
                item.value = value
                // 3GPP fields are written only with a language.
                if identifier.rawValue.hasPrefix("udta/") {
                    item.extendedLanguageTag = "und"
                }
                items.append(item)
            }
        }
        func text(_ value: String?) -> NSString? {
            guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
            return value as NSString
        }
        func sourceValue(_ field: Field) async -> (any NSCopying & NSObjectProtocol)? {
            for identifier in field.sourceIdentifiers {
                guard let item = AVMetadataItem.metadataItems(from: source, filteredByIdentifier: identifier).first,
                      let value = try? await item.load(.value) else { continue }
                return value
            }
            return nil
        }

        switch level {
        case .none:
            return []
        case .copyright:
            add(.creator, text(values.creator))
            add(.copyright, text(values.rights))
            return items
        case .all, .noLocation:
            break
        }
        // The library's fields first: they win over the original's.
        add(.title, text(values.title))
        add(.caption, text(values.caption))
        if !values.keywords.isEmpty { add(.keywords, values.keywords.joined(separator: ", ") as NSString) }
        add(.creator, text(values.creator))
        add(.copyright, text(values.rights))

        var date = await sourceValue(.creationDate)
        if date == nil, let creationDate, let instant = try? await creationDate.load(.dateValue) {
            // A camera that keeps the date only in the movie header or user data.
            date = ISO8601DateFormatter().string(from: instant) as NSString
        }
        add(.creationDate, date)
        for field in [Field.make, .model, .software] { add(field, await sourceValue(field)) }
        if level == .all { add(.location, await sourceValue(.location)) }
        return items
    }
}
