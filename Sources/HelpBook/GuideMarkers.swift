import Foundation

/// The two Help Books built from the one guide.
public enum BookAudience: String, Sendable, CaseIterable {
    /// The library app's book: every topic except the importer's own.
    case library
    /// The standalone importer's book: the import topics only.
    case importer
}

/// One line of the guide that survived the markers, with its place in the file.
struct GuideLine: Equatable {
    /// One-based, in `docs/USER_GUIDE.md`, so errors point at the guide whatever was cut.
    let number: Int
    let text: String
}

/// The guide's line-level markers: HTML comments on a line of their own, which GitHub
/// renders as nothing. A region runs from an opening marker to `<!-- /book -->`:
///
///     <!-- book: library-only -->     left out of the importer's book
///     <!-- book: importer-only -->    left out of the library app's book
///     <!-- book: not-in-book -->      left out of both (text for people who build the app)
///     <!-- /book -->                  ends the region
///
/// Every region is closed, and a region inside another is in a book only if both are (a
/// not-in-book sentence inside a library-only chapter). Text outside a region is in both
/// books. A region can hold whole topics and headings, or a few lines of a paragraph (the
/// markers are removed and the paragraph is joined again in the book).
enum GuideMarkers {
    enum Kind: String {
        case libraryOnly = "library-only"
        case importerOnly = "importer-only"
        case notInBook = "not-in-book"

        func isIn(_ audience: BookAudience) -> Bool {
            switch self {
            case .libraryOnly: audience == .library
            case .importerOnly: audience == .importer
            case .notInBook: false
            }
        }
    }

    /// `<!-- book: kind -->` or `<!-- /book -->`; nothing else on the line.
    private static let marker = try! NSRegularExpression(
        pattern: #"^\s*<!--\s*(/?)book\s*(?::\s*([A-Za-z-]+))?\s*-->\s*$"#)
    /// Any other comment on a line of its own is dropped.
    private static let comment = try! NSRegularExpression(pattern: #"^\s*<!--.*-->\s*$"#)

    /// The guide's lines as `audience`'s book sees them: markers removed, regions that
    /// belong to the other book cut out.
    static func lines(of source: String, for audience: BookAudience) throws -> [GuideLine] {
        var result: [GuideLine] = []
        var open: [(kind: Kind, line: Int)] = []
        for (index, text) in source.components(separatedBy: "\n").enumerated() {
            let number = index + 1
            let whole = NSRange(text.startIndex..., in: text)
            if let match = marker.firstMatch(in: text, range: whole) {
                let closes = !text[Range(match.range(at: 1), in: text)!].isEmpty
                let word = Range(match.range(at: 2), in: text).map { String(text[$0]) }
                if closes {
                    guard !open.isEmpty else { throw HelpBookError("<!-- /book --> closes nothing", line: number) }
                    guard word == nil else { throw HelpBookError("a closing marker takes no kind", line: number) }
                    open.removeLast()
                } else {
                    guard let word, let kind = Kind(rawValue: word) else {
                        throw HelpBookError("unknown book marker; use library-only, importer-only or not-in-book",
                                            line: number)
                    }
                    open.append((kind, number))
                }
                continue
            }
            if comment.firstMatch(in: text, range: whole) != nil { continue }
            if open.contains(where: { !$0.kind.isIn(audience) }) { continue }
            result.append(GuideLine(number: number, text: text))
        }
        if let unclosed = open.last {
            throw HelpBookError("the \(unclosed.kind.rawValue) region is never closed with <!-- /book -->", line: unclosed.line)
        }
        return result
    }
}
