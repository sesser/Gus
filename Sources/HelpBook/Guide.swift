import Foundation

/// A block of a topic's text.
enum Block: Equatable {
    case paragraph([Inline])
    case bullets([[Inline]])
    case table(header: [[Inline]], rows: [[[Inline]]])
    /// A heading inside a topic (`####`), shown as an `h2`.
    case subheading([Inline])
}

/// A block with the guide line it starts on (for errors about its links).
struct LocatedBlock: Equatable {
    let line: Int
    let block: Block
}

/// One page of the book: a `###` heading and what follows it.
struct Topic: Equatable {
    let title: String
    let line: Int
    let blocks: [LocatedBlock]

    /// The page's file stem, which is also the topic's anchor. The same rule GitHub uses for a
    /// heading's anchor, so `[Export](#export)` works in the book and on GitHub.
    var slug: String { Topic.slug(of: title) }

    static func slug(of title: String) -> String {
        var slug = ""
        for scalar in title.lowercased() {
            if scalar.isLetter || scalar.isNumber || scalar == "-" || scalar == "_" {
                slug.append(scalar)
            } else if scalar == " " {
                slug.append("-")
            }
        }
        return slug
    }
}

/// A `##` heading and its topics, one section of the contents page.
struct Chapter: Equatable {
    let title: String
    let line: Int
    var topics: [Topic]
}

/// The guide as one audience's book sees it.
struct Guide: Equatable {
    /// The guide's opening paragraphs, before the first chapter: the contents page's lead.
    var lead: [LocatedBlock]
    var chapters: [Chapter]

    var topics: [Topic] { chapters.flatMap(\.topics) }
}

/// Reads the guide's structure: `#` is the title, the text before the first `##` is the
/// contents page's lead, `##` starts a chapter (a section of the contents page), `###` a topic
/// (one page; its heading is its title and its anchor, as on GitHub) and `####` a subheading
/// inside a topic. All text lives in a topic. Titles must be unique, since a topic's anchor is
/// what `[text](#anchor)` links to. Markers (`GuideMarkers`) are applied before this.
enum GuideParser {
    static func parse(_ source: String, for audience: BookAudience) throws -> Guide {
        try parse(lines: GuideMarkers.lines(of: source, for: audience))
    }

    static func parse(lines: [GuideLine]) throws -> Guide {
        var guide = Guide(lead: [], chapters: [])
        // The topic being read: its heading, and the lines under it.
        var chapter: (title: String, line: Int, topics: [Topic])?
        var topic: (title: String, line: Int, body: [GuideLine])?

        func endTopic() throws {
            guard let current = topic else { return }
            let blocks = try parseBlocks(current.body)
            guard !blocks.isEmpty else { throw HelpBookError("the topic “\(current.title)” has no text", line: current.line) }
            chapter?.topics.append(Topic(title: current.title, line: current.line, blocks: blocks))
            topic = nil
        }
        func endChapter() throws {
            try endTopic()
            if let current = chapter, !current.topics.isEmpty {
                guide.chapters.append(Chapter(title: current.title, line: current.line, topics: current.topics))
            }
            chapter = nil
        }

        var leadLines: [GuideLine] = []
        var sawTitle = false
        for line in lines {
            if let (level, title) = heading(line.text) {
                switch level {
                case 1:
                    guard !sawTitle, chapter == nil else { throw HelpBookError("a second title (#) heading", line: line.number) }
                    sawTitle = true
                case 2:
                    try endChapter()
                    chapter = (title, line.number, [])
                case 3:
                    guard chapter != nil else { throw HelpBookError("the topic “\(title)” is not under a chapter (##) heading", line: line.number) }
                    try endTopic()
                    topic = (title, line.number, [])
                default:
                    guard topic != nil else { throw HelpBookError("the subheading “\(title)” is not inside a topic (###)", line: line.number) }
                    topic?.body.append(line)
                }
            } else if topic != nil {
                topic?.body.append(line)
            } else if chapter == nil {
                leadLines.append(line)
            } else if !line.text.trimmingCharacters(in: .whitespaces).isEmpty {
                throw HelpBookError("text between a chapter heading and its first topic belongs in a topic (###)", line: line.number)
            }
        }
        try endChapter()
        guide.lead = try parseBlocks(leadLines)

        // One page per topic: a title or an anchor used twice would send a link to the wrong one.
        // The slug is also the page's file name, so it must not be empty (`.html`) or the contents
        // page's own name (`index.html`), which the topic would overwrite.
        var seen: [String: Topic] = [:]
        for topic in guide.topics {
            if topic.slug.isEmpty {
                throw HelpBookError("the topic “\(topic.title)” has no letters or digits to name its page after", line: topic.line)
            }
            if topic.slug == "index" {
                throw HelpBookError("the topic “\(topic.title)” would be named index.html, the contents page's file; give it another title", line: topic.line)
            }
            if let first = seen[topic.slug] {
                throw HelpBookError("the topic “\(topic.title)” has the same anchor as “\(first.title)” (line \(first.line))", line: topic.line)
            }
            seen[topic.slug] = topic
        }
        return guide
    }

    /// `###` and the heading's text, outside the text of a table or list.
    private static func heading(_ text: String) -> (Int, String)? {
        guard text.hasPrefix("#") else { return nil }
        let hashes = text.prefix { $0 == "#" }
        guard hashes.count <= 4, text.dropFirst(hashes.count).first == " " else { return nil }
        return (hashes.count, text.dropFirst(hashes.count + 1).trimmingCharacters(in: .whitespaces))
    }

    static func parseBlocks(_ lines: [GuideLine]) throws -> [LocatedBlock] {
        var blocks: [LocatedBlock] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let text = line.text
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                i += 1
            } else if let (_, title) = heading(text) {
                blocks.append(LocatedBlock(line: line.number, block: .subheading(try InlineParser.parse(title, line: line.number))))
                i += 1
            } else if text.hasPrefix("|") {
                var rows: [GuideLine] = []
                while i < lines.count, lines[i].text.hasPrefix("|") { rows.append(lines[i]); i += 1 }
                blocks.append(LocatedBlock(line: line.number, block: try table(rows)))
            } else if text.hasPrefix("- ") {
                var items: [[GuideLine]] = []
                while i < lines.count {
                    let next = lines[i].text
                    if next.hasPrefix("- ") {
                        items.append([GuideLine(number: lines[i].number, text: String(next.dropFirst(2)))])
                    } else if next.hasPrefix("  "), !items.isEmpty, !next.trimmingCharacters(in: .whitespaces).isEmpty {
                        items[items.count - 1].append(GuideLine(number: lines[i].number, text: next))
                    } else if next.trimmingCharacters(in: .whitespaces).isEmpty,
                              i + 1 < lines.count, lines[i + 1].text.hasPrefix("- ") {
                        // A blank line between items keeps the one list.
                    } else {
                        break
                    }
                    i += 1
                }
                let parsed = try items.map { item in try InlineParser.parse(joined(item), line: item[0].number) }
                blocks.append(LocatedBlock(line: line.number, block: .bullets(parsed)))
            } else {
                var paragraph: [GuideLine] = []
                while i < lines.count {
                    let next = lines[i].text
                    if next.trimmingCharacters(in: .whitespaces).isEmpty || heading(next) != nil
                        || next.hasPrefix("|") || next.hasPrefix("- ") { break }
                    paragraph.append(lines[i])
                    i += 1
                }
                blocks.append(LocatedBlock(line: line.number, block: .paragraph(try InlineParser.parse(joined(paragraph), line: line.number))))
            }
        }
        return blocks
    }

    private static func joined(_ lines: [GuideLine]) -> String {
        lines.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }

    private static func table(_ rows: [GuideLine]) throws -> Block {
        func cells(_ line: GuideLine) throws -> [[Inline]] {
            var text = line.text.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("|") { text.removeFirst() }
            if text.hasSuffix("|") { text.removeLast() }
            return try text.split(separator: "|", omittingEmptySubsequences: false).map {
                try InlineParser.parse($0.trimmingCharacters(in: .whitespaces), line: line.number)
            }
        }
        guard rows.count >= 2, rows[1].text.allSatisfy({ "|-: ".contains($0) }) else {
            throw HelpBookError("a table needs a header row and a |---| row", line: rows[0].number)
        }
        let header = try cells(rows[0])
        let body = try rows.dropFirst(2).map { try cells($0) }
        for (row, line) in zip(body, rows.dropFirst(2)) where row.count != header.count {
            throw HelpBookError("a table row has \(row.count) cells; the header has \(header.count)", line: line.number)
        }
        return .table(header: header, rows: body)
    }
}
