import Foundation

/// A Help Book built from the user guide for one audience: its topics and the pages that
/// show them. Pure text in, text out; `HelpBookWriter` puts the pages in a folder.
public struct HelpBook: Equatable, Sendable {
    /// One file of the book, by path relative to the book's language folder.
    public struct Page: Equatable, Sendable {
        public let path: String
        public let html: String
    }

    /// A topic as the contents page lists it.
    public struct TopicSummary: Equatable, Sendable {
        public let title: String
        public let path: String
        public let description: String
    }

    /// The book's title, "‹name› Help": its contents page, its `AppleTitle`, its window.
    public let title: String
    public let pages: [Page]
    public let topics: [TopicSummary]

    /// The guide's placeholder for the app's name ("**Help ▸ ‹app name› Help**"). The guide is
    /// brand-neutral, so each book fills it with its own name. No other `‹…›` is touched: the
    /// guide's others stand for the variable part of a menu label and are meant literally.
    public static let appNameToken = "‹app name›"

    /// The contents page, the book's access page.
    public static let contentsPath = "index.html"
    public static let stylesheetPath = "help.css"

    /// Builds the book `audience` gets from the guide's text.
    ///
    /// - Parameters:
    ///   - name: The app's display name, from the build's brand values. It is the only place
    ///     the product's name enters the book: the title of the contents page, and wherever the
    ///     guide's text has `appNameToken` (the contents page's opening line).
    /// - Throws: `HelpBookError` for a guide that cannot be made into a book (a marker that
    ///   never closes, a link to a topic that is not in this book, a table that is not
    ///   rectangular, a topic with no text).
    public static func build(guide source: String, audience: BookAudience, name: String) throws -> HelpBook {
        let guide = try GuideParser.parse(source, for: audience)
        guard !guide.topics.isEmpty else { throw HelpBookError("the guide has no topics for the \(audience.rawValue) book") }
        let title = "\(name) Help"

        let slugs = Set(guide.topics.map(\.slug))
        var pages: [Page] = []
        var summaries: [TopicSummary] = []
        let renderer = Renderer(slugs: slugs, book: audience, name: name)

        let topics = guide.topics
        for (index, topic) in topics.enumerated() {
            let body = try renderer.topicBody(topic)
            let description = try renderer.description(of: topic)
            let previous = index > 0 ? topics[index - 1] : nil
            let next = index + 1 < topics.count ? topics[index + 1] : nil
            pages.append(Page(path: "\(topic.slug).html", html: Renderer.page(
                title: topic.title, description: description, body: body, previous: previous, next: next)))
            summaries.append(TopicSummary(title: topic.title, path: "\(topic.slug).html", description: description))
        }
        pages.insert(Page(path: contentsPath, html: try renderer.contents(guide, title: title)), at: 0)
        pages.append(Page(path: stylesheetPath, html: stylesheet))
        // The token is filled in text, code and descriptions; one left anywhere else (a heading)
        // would ship as the placeholder, so the build says so.
        if let page = pages.first(where: { $0.html.contains(appNameToken) }) {
            throw HelpBookError("\(appNameToken) is left in \(page.path); the guide may use it in running text only, not in a heading")
        }
        return HelpBook(title: title, pages: pages, topics: summaries)
    }
}

/// Turns parsed blocks into the book's HTML.
struct Renderer {
    let slugs: Set<String>
    let book: BookAudience
    /// The app's display name, for the guide's `HelpBook.appNameToken`.
    let name: String

    /// `text` with the app-name token replaced by the name. Not yet escaped.
    func filled(_ text: String) -> String {
        text.replacingOccurrences(of: HelpBook.appNameToken, with: name)
    }

    // MARK: Inline

    func html(_ inline: [Inline], line: Int) throws -> String {
        try inline.map { try html($0, line: line) }.joined()
    }

    private func html(_ inline: Inline, line: Int) throws -> String {
        switch inline {
        case .text(let text): return Renderer.escape(filled(text))
        case .code(let text): return "<code>\(Renderer.escape(filled(text)))</code>"
        case .strong(let inner): return "<strong>\(try html(inner, line: line))</strong>"
        case .emphasis(let inner): return "<em>\(try html(inner, line: line))</em>"
        case .link(let inner, let anchor):
            guard slugs.contains(anchor) else {
                throw HelpBookError("link to #\(anchor): there is no such topic in the \(book.rawValue) book "
                                    + "(a topic's anchor is its heading in lowercase with hyphens)", line: line)
            }
            return "<a href=\"\(anchor).html\">\(try html(inner, line: line))</a>"
        }
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: Blocks

    /// `tableLabel` names a table's scrolling region for assistive technology (the page's title).
    func blocks(_ blocks: [LocatedBlock], tableLabel: String) throws -> String {
        try blocks.map { located in
            let line = located.line
            switch located.block {
            case .paragraph(let inline):
                return "<p>\(try html(inline, line: line))</p>"
            case .subheading(let inline):
                return "<h2>\(try html(inline, line: line))</h2>"
            case .bullets(let items):
                let list = try items.map { "<li>\(try html($0, line: line))</li>" }.joined(separator: "\n")
                return "<ul>\n\(list)\n</ul>"
            case .table(let header, let rows):
                let head = try header.map { "<th scope=\"col\">\(try html($0, line: line))</th>" }.joined()
                let body = try rows.map { row in
                    "<tr>" + (try row.map { "<td>\(try html($0, line: line))</td>" }.joined()) + "</tr>"
                }.joined(separator: "\n")
                // A scrolling area is a region a keyboard can reach (tabindex) and VoiceOver can name.
                let wrapper = "<div class=\"table\" role=\"region\" aria-label=\"\(Renderer.escape(tableLabel))\" tabindex=\"0\">"
                return "\(wrapper)<table>\n<thead><tr>\(head)</tr></thead>\n<tbody>\n\(body)\n</tbody>\n</table></div>"
            }
        }.joined(separator: "\n")
    }

    func topicBody(_ topic: Topic) throws -> String {
        "<h1>\(Renderer.escape(topic.title))</h1>\n" + (try blocks(topic.blocks, tableLabel: topic.title))
    }

    // MARK: Descriptions

    /// The first sentence of the topic's first text, cut at a word to at most 150 characters.
    /// Help Viewer shows it under the title in search results.
    func description(of topic: Topic) throws -> String {
        for located in topic.blocks {
            let text: String
            switch located.block {
            case .paragraph(let inline): text = inline.plain
            case .bullets(let items): text = items.first?.plain ?? ""
            // A table has no sentence: its columns say what it is.
            case .table(let header, _): text = "Columns: " + header.map(\.plain).joined(separator: ", ") + "."
            case .subheading: continue
            }
            if !text.isEmpty { return Renderer.firstSentence(of: filled(text), limit: 150) }
        }
        return topic.title
    }

    static func firstSentence(of text: String, limit: Int) -> String {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var sentence = text
        var searchFrom = text.startIndex
        while let stop = text[searchFrom...].firstIndex(where: { ".!?".contains($0) }) {
            let after = text.index(after: stop)
            let before = text[..<stop].suffix(3).lowercased()
            // A full stop followed by a space ends the sentence, unless it ends "e.g." or "i.e."
            if after == text.endIndex || (text[after] == " " && !(text[stop] == "." && (before.hasSuffix("e.g") || before.hasSuffix("i.e")))) {
                sentence = String(text[..<after])
                break
            }
            searchFrom = after
        }
        guard sentence.count > limit else { return sentence }
        let room = limit - 1
        var cut = sentence.prefix(room)
        if let space = cut.lastIndex(of: " ") { cut = cut[..<space] }
        while let last = cut.last, ",;:- (".contains(last) { cut = cut.dropLast() }
        return cut + "…"
    }

    // MARK: Pages

    static func page(title: String, description: String, body: String,
                     previous: Topic?, next: Topic?) -> String {
        var footer = "<a href=\"\(HelpBook.contentsPath)\">Contents</a>"
        if let previous { footer += "\n<a href=\"\(previous.slug).html\" rel=\"prev\">Previous: \(escape(previous.title))</a>" }
        if let next { footer += "\n<a href=\"\(next.slug).html\" rel=\"next\">Next: \(escape(next.title))</a>" }
        return document(title: title, head: "<meta name=\"description\" content=\"\(escape(description))\">", main: """
            <nav class="top" aria-label="Book"><a href="\(HelpBook.contentsPath)">Contents</a></nav>
            \(body)
            <nav class="foot" aria-label="Topics">
            \(footer)
            </nav>
            """)
    }

    func contents(_ guide: Guide, title: String) throws -> String {
        var main = "<h1>\(Renderer.escape(title))</h1>\n"
        main += try blocks(guide.lead, tableLabel: title) + "\n"
        main += "<nav aria-label=\"Contents\">\n"
        for chapter in guide.chapters {
            main += "<h2>\(Renderer.escape(chapter.title))</h2>\n<ul>\n"
            for topic in chapter.topics {
                main += "<li><a href=\"\(topic.slug).html\">\(Renderer.escape(topic.title))</a></li>\n"
            }
            main += "</ul>\n"
        }
        main += "</nav>"
        // The access page names the book (`AppleTitle`) and keeps out of its own search, which
        // it would match for every word a title has.
        return Renderer.document(title: title, head: """
            <meta name="AppleTitle" content="\(Renderer.escape(title))">
            <meta name="robots" content="noindex">
            """, main: main)
    }

    static func document(title: String, head: String, main: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <title>\(escape(title))</title>
        \(head)
        <link rel="stylesheet" href="\(HelpBook.stylesheetPath)">
        </head>
        <body>
        <main>
        \(main)
        </main>
        </body>
        </html>

        """
    }
}

extension HelpBook {
    /// The one stylesheet, for both books (design §4): the system font and colors, relative
    /// sizes (so Help Viewer's text size controls scale the page), one column, light and dark.
    static let stylesheet = """
        :root { color-scheme: light dark; }
        html { font-family: -apple-system, system-ui, sans-serif; }
        body { margin: 0; background: Canvas; color: CanvasText; font-size: 1rem; line-height: 1.5; }
        main { max-width: 40rem; margin: 0 auto; padding: 1rem 1.5rem 3rem; }
        h1 { font-size: 1.75rem; font-weight: 600; line-height: 1.2; margin: 1rem 0 0.75rem; }
        h2 { font-size: 1.25rem; font-weight: 600; margin: 1.75rem 0 0.5rem; }
        h3 { font-size: 1.05rem; font-weight: 600; margin: 1.25rem 0 0.4rem; }
        p, ul { margin: 0.75em 0; }
        ul { padding-left: 1.5rem; }
        li { margin: 0.25em 0; }
        strong { font-weight: 600; }
        a { color: LinkText; text-decoration: underline; }
        code, td { overflow-wrap: anywhere; }
        code { font: 0.9em ui-monospace, "SF Mono", Menlo, monospace; background: rgba(127, 127, 127, 0.15); padding: 0.1em 0.3em; border-radius: 0.25em; }
        nav.top, nav.foot { font-size: 0.9em; color: GrayText; }
        nav.foot { margin-top: 2rem; padding-top: 0.75rem; border-top: 1px solid rgba(127, 127, 127, 0.3); }
        nav.foot a + a { margin-left: 1.25em; }
        .table { overflow-x: auto; margin: 0.75em 0; }
        table { border-collapse: collapse; width: 100%; }
        th, td { text-align: left; vertical-align: top; padding: 0.4em 0.6em; border-bottom: 1px solid rgba(127, 127, 127, 0.3); }
        th { font-weight: 600; }

        """
}
