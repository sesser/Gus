import Compression
import Foundation
import Testing
@testable import HelpBook

/// The Help Book converter on small guides (issue #107; R3, R7, R8, R11; AC6, AC9, AC10):
/// markers, the guide's Markdown subset, links between topics, and the book on disk with its
/// index. `InAppHelpTests` builds the real guide.
@Suite("Help Book converter")
struct HelpBookTests {
    /// A guide with one chapter and two topics, and the markers a test needs added by the caller.
    static func guide(_ body: String) -> String {
        "# User guide\n\nLead text.\n\n## Chapter\n\n" + body
    }

    static func pages(_ source: String, _ audience: BookAudience = .library, name: String = "Test") throws -> [String: String] {
        let book = try HelpBook.build(guide: source, audience: audience, name: name)
        return Dictionary(uniqueKeysWithValues: book.pages.map { ($0.path, $0.html) })
    }

    static func message(_ source: String, _ audience: BookAudience = .library) -> String {
        do {
            _ = try HelpBook.build(guide: source, audience: audience, name: "Test")
            return ""
        } catch {
            return "\(error)"
        }
    }

    // MARK: App name placeholder

    static let withToken = """
        # User guide

        Open **Help ▸ ‹app name› Help**, or `‹app name›` itself. Pick ‹name› or ‹n› & ‹server name›.

        ## Chapter

        ### Topic

        Labels like **Show ‹name›** and “‹app name› & Co” stay readable in ‹app name›'s own text.
        """

    @Test("The guide's app-name placeholder becomes each book's own name, escaped, in text, code and descriptions",
          arguments: BookAudience.allCases)
    func appNameIsFilled(audience: BookAudience) throws {
        let name = audience == .library ? "Fab <&> \"Lab\"" : "Fab Importer"
        let escaped = audience == .library ? "Fab &lt;&amp;&gt; &quot;Lab&quot;" : "Fab Importer"
        let book = try HelpBook.build(guide: Self.withToken, audience: audience, name: name)
        let contents = try #require(book.pages.first { $0.path == "index.html" }).html
        #expect(contents.contains("<strong>Help ▸ \(escaped) Help</strong>"))
        #expect(contents.contains("<code>\(escaped)</code>"))
        let topic = try #require(book.pages.first { $0.path == "topic.html" }).html
        #expect(topic.contains("“\(escaped) &amp; Co” stay readable in \(escaped)'s own text."))
        // The description is plain text, filled too (and escaped once, in the attribute).
        #expect(topic.contains("content=\"Labels like Show ‹name› and “\(escaped) &amp; Co” stay readable in \(escaped)'s own text.\""))
        #expect(book.topics.first?.description.contains(name) == true)
        for page in book.pages { #expect(!page.html.contains(HelpBook.appNameToken), "\(page.path)") }
    }

    @Test("Placeholders for the variable part of a menu label are not touched")
    func otherPlaceholdersStay() throws {
        let contents = try #require(try Self.pages(Self.withToken, name: "Zed")["index.html"])
        #expect(contents.contains("Pick ‹name› or ‹n› &amp; ‹server name›."))
        let topic = try #require(try Self.pages(Self.withToken, name: "Zed")["topic.html"])
        #expect(topic.contains("<strong>Show ‹name›</strong>"))
    }

    @Test("A heading with the app-name placeholder fails the build rather than ship it")
    func tokenInHeadingFails() {
        let source = "# User guide\n\nLead.\n\n## Chapter\n\n### About ‹app name›\n\nText.\n"
        #expect(Self.message(source).contains("‹app name›"))
    }

    // MARK: Markers (R11)

    static let marked = """
        one
        <!-- book: library-only -->
        two library
        <!-- /book -->
        <!-- book: importer-only -->
        three importer
        <!-- /book -->
        <!-- book: not-in-book -->
        four nowhere
        <!-- /book -->
        five
        """

    @Test("R11: each marker keeps text for its own book, and not-in-book text is in neither")
    func markersChooseTheBook() throws {
        let library = try GuideMarkers.lines(of: Self.marked, for: .library).map(\.text)
        let importer = try GuideMarkers.lines(of: Self.marked, for: .importer).map(\.text)
        #expect(library == ["one", "two library", "five"])
        #expect(importer == ["one", "three importer", "five"])
    }

    @Test("R11: a line keeps its place in the guide whatever was cut, so an error names the right line")
    func linesKeepTheirNumbers() throws {
        let lines = try GuideMarkers.lines(of: Self.marked, for: .importer)
        #expect(lines.map(\.number) == [1, 6, 11])
    }

    @Test("R11: a region inside another is in a book only if both are")
    func regionsCompose() throws {
        let source = """
            a
            <!-- book: library-only -->
            b
            <!-- book: not-in-book -->
            c
            <!-- /book -->
            d
            <!-- /book -->
            e
            """
        #expect(try GuideMarkers.lines(of: source, for: .library).map(\.text) == ["a", "b", "d", "e"])
        #expect(try GuideMarkers.lines(of: source, for: .importer).map(\.text) == ["a", "e"])
    }

    @Test("R7: a marker that is never closed, closes nothing or is unknown is an error naming its line", arguments: [
        ("a\n<!-- book: library-only -->\nb", "USER_GUIDE.md:2:"),
        ("a\n<!-- /book -->\nb", "USER_GUIDE.md:2:"),
        ("a\n<!-- book: nowhere -->\nb\n<!-- /book -->", "USER_GUIDE.md:2:"),
        ("a\n<!-- book -->\nb", "USER_GUIDE.md:2:"),
    ])
    func brokenMarkers(source: String, place: String) {
        do {
            _ = try GuideMarkers.lines(of: source, for: .library)
            Issue.record("expected an error")
        } catch {
            #expect("\(error)".contains(place), "\(error)")
        }
    }

    @Test("R11: other comments on a line of their own are dropped; a comment inside a line is text")
    func otherComments() throws {
        let lines = try GuideMarkers.lines(of: "a\n<!-- a note for the author -->\nb <!-- kept -->", for: .library)
        #expect(lines.map(\.text) == ["a", "b <!-- kept -->"])
    }

    @Test("R11: text cut out of the middle of a paragraph leaves one paragraph in the book")
    func paragraphJoinsAfterACut() throws {
        let source = Self.guide("""
            ### Topic

            First sentence.
            <!-- book: not-in-book -->
            Developer sentence.
            <!-- /book -->
            Last sentence.
            """)
        let page = try #require(try Self.pages(source)["topic.html"])
        #expect(page.contains("<p>First sentence. Last sentence.</p>"))
        #expect(!page.contains("Developer"))
    }

    // MARK: Markdown subset (R3)

    @Test("Inline markup: code, bold, emphasis and links, with text escaped")
    func inline() throws {
        let source = Self.guide("""
            ### Alpha

            Use **File ▸ Open…** and `{name}` with *care* & see [Beta](#beta) <now>.

            ### Beta

            Text.
            """)
        let page = try #require(try Self.pages(source)["alpha.html"])
        #expect(page.contains("<p>Use <strong>File ▸ Open…</strong> and <code>{name}</code> with <em>care</em> &amp; see "
                              + "<a href=\"beta.html\">Beta</a> &lt;now&gt;.</p>"))
    }

    @Test("Inline markup: a backslash and an asterisk in code are text, a lone asterisk stays")
    func inlineEdges() throws {
        let source = Self.guide("""
            ### Alpha

            Original (`\\`) and `a*b` and 2 * 3.
            """)
        let page = try #require(try Self.pages(source)["alpha.html"])
        #expect(page.contains("<p>Original (<code>\\</code>) and <code>a*b</code> and 2 * 3.</p>"))
    }

    @Test("Bullets keep their continuation lines, and a table gets a header row")
    func listsAndTables() throws {
        let source = Self.guide("""
            ### Alpha

            - first item
              goes on
            - second **item**

            | key | grid |
            |---|---|
            | A | one |
            | B | |
            """)
        let page = try #require(try Self.pages(source)["alpha.html"])
        #expect(page.contains("<li>first item goes on</li>"))
        #expect(page.contains("<li>second <strong>item</strong></li>"))
        #expect(page.contains("<th scope=\"col\">key</th><th scope=\"col\">grid</th>"))
        #expect(page.contains("<tr><td>B</td><td></td></tr>"))
        #expect(page.contains("<div class=\"table\" role=\"region\" aria-label=\"Alpha\" tabindex=\"0\"><table>"))
    }

    @Test("A table's scrolling wrapper is a named, keyboard-reachable region, and long tokens in code and cells wrap")
    func tableWrapperAndWrapping() throws {
        let source = Self.guide("### Fish & Chips\n\n| key | grid |\n|---|---|\n| A | one |\n")
        let pages = try Self.pages(source)
        let page = try #require(pages["fish--chips.html"])
        // The label is the topic's title, escaped; the wrapper takes the keyboard focus.
        #expect(page.contains("role=\"region\" aria-label=\"Fish &amp; Chips\" tabindex=\"0\""))
        #expect(page.components(separatedBy: "class=\"table\"").count == 2, "one wrapper for one table")
        let css = try #require(pages["help.css"])
        #expect(css.contains("code, td { overflow-wrap: anywhere; }"))
        // The focus ring is the system's: nothing in the stylesheet removes it (design §4.4).
        #expect(!css.contains("outline"))
    }

    @Test("R7: a table row with the wrong number of cells is an error naming the line")
    func ragged() {
        let message = Self.message(Self.guide("### Alpha\n\n| a | b |\n|---|---|\n| 1 | 2 | 3 |\n"))
        #expect(message.contains("USER_GUIDE.md:") && message.contains("3 cells"), "\(message)")
    }

    // MARK: Structure and links (R7, R8; AC9, AC10)

    @Test("A topic's anchor is its heading as GitHub makes it, and its page is named after it")
    func slugs() {
        #expect(Topic.slug(of: "Export") == "export")
        #expect(Topic.slug(of: "Black & White") == "black--white")
        #expect(Topic.slug(of: "Raw files macOS can't decode") == "raw-files-macos-cant-decode")
        #expect(Topic.slug(of: "RAW+JPEG pairs") == "rawjpeg-pairs")
        #expect(Topic.slug(of: "Editing at 100%") == "editing-at-100")
    }

    @Test("AC9: a link to a topic that is not in the book fails, naming the line and the anchor")
    func missingTarget() {
        let message = Self.message(Self.guide("### Alpha\n\nSee [Gone](#gone) for more.\n"))
        #expect(message.contains("USER_GUIDE.md:9:"), "\(message)")
        #expect(message.contains("#gone"), "\(message)")
    }

    @Test("AC9: a link to a topic the other book has fails in this one")
    func linkToTheOtherBooksTopic() {
        let source = Self.guide("""
            ### Shared

            See [Only here](#only-here).

            <!-- book: library-only -->
            ### Only here

            Text.
            <!-- /book -->
            """)
        #expect(Self.message(source, .library) == "")
        #expect(Self.message(source, .importer).contains("#only-here"))
    }

    @Test("R6: a link that leaves the book is an error")
    func linkLeavesTheBook() {
        for target in ["../README.md", "https://example.com", "PROFILING.md"] {
            let message = Self.message(Self.guide("### Alpha\n\nSee [there](\(target)).\n"))
            #expect(message.contains("leaves the book"), "\(target): \(message)")
        }
        // Marked as not for the book, the same link is fine.
        let marked = Self.guide("### Alpha\n\nText.\n<!-- book: not-in-book -->\nSee [README](../README.md).\n<!-- /book -->\n")
        #expect(Self.message(marked) == "")
    }

    @Test("R7: two topics with one anchor, a topic with no text, text under a chapter heading and a topic outside a chapter fail")
    func structureErrors() {
        #expect(Self.message(Self.guide("### Same\n\nA.\n\n### same\n\nB.\n")).contains("same anchor"))
        #expect(Self.message(Self.guide("### Empty\n\n### Other\n\nB.\n")).contains("has no text"))
        #expect(Self.message("# G\n\n## Chapter\n\nLoose text.\n\n### T\n\nText.\n").contains("belongs in a topic"))
        #expect(Self.message("# G\n\n### T\n\nText.\n").contains("not under a chapter"))
        #expect(Self.message("# G\n\nOnly a lead.\n").contains("no topics"))
    }

    @Test("R3, R7: a topic whose page would be the contents page, or would have no name, fails naming its line")
    func reservedSlugs() {
        for title in ["Index", "index", "INDEX"] {
            let message = Self.message(Self.guide("### \(title)\n\nText.\n"))
            #expect(message.contains("USER_GUIDE.md:") && message.contains("index.html"), "\(title): \(message)")
        }
        for title in ["???", "&"] {
            let message = Self.message(Self.guide("### \(title)\n\nText.\n"))
            #expect(message.contains("USER_GUIDE.md:") && message.contains("no letters or digits"), "\(title): \(message)")
        }
        #expect(Self.message(Self.guide("### Indexes\n\nText.\n")) == "")
    }

    @Test("A chapter with no topics for a book is left off its contents page")
    func emptyChapterIsDropped() throws {
        let source = """
            # User guide

            Lead.

            ## Shared chapter

            ### Shared

            Text.

            <!-- book: library-only -->
            ## Library chapter

            ### Library topic

            Text.
            <!-- /book -->
            """
        let importer = try #require(try Self.pages(source, .importer)["index.html"])
        #expect(importer.contains("Shared chapter") && !importer.contains("Library chapter"))
        let library = try #require(try Self.pages(source, .library)["index.html"])
        #expect(library.contains("Library chapter") && library.contains("library-topic.html"))
    }

    // MARK: Pages (R3, R4, R10)

    @Test("R3: the contents page links every topic; every topic page links back to it, and to its neighbours")
    func contentsAndTopicPages() throws {
        let source = Self.guide("### Alpha\n\nA.\n\n### Beta\n\nB.\n\n### Gamma\n\nC.\n")
        let pages = try Self.pages(source)
        let contents = try #require(pages["index.html"])
        for slug in ["alpha", "beta", "gamma"] { #expect(contents.contains("<a href=\"\(slug).html\">")) }
        #expect(contents.contains("<h1>Test Help</h1>"))
        #expect(contents.contains("<title>Test Help</title>"))
        #expect(contents.contains("<meta name=\"AppleTitle\" content=\"Test Help\">"))
        let beta = try #require(pages["beta.html"])
        #expect(beta.contains("<a href=\"index.html\">Contents</a>"))
        #expect(beta.contains("href=\"alpha.html\" rel=\"prev\">Previous: Alpha"))
        #expect(beta.contains("href=\"gamma.html\" rel=\"next\">Next: Gamma"))
        let alpha = try #require(pages["alpha.html"])
        #expect(!alpha.contains("Previous:"))
    }

    @Test("R3: each page has one title of its own, one h1, and a description of at most 150 characters")
    func pageMetadata() throws {
        let long = String(repeating: "word ", count: 80)
        let source = Self.guide("### Alpha\n\n\(long)\n\n### Beta\n\nShort one. Second sentence.\n")
        let book = try HelpBook.build(guide: source, audience: .library, name: "Test")
        for topic in book.topics {
            let page = try #require(book.pages.first { $0.path == topic.path }).html
            #expect(page.components(separatedBy: "<h1>").count == 2)
            #expect(page.contains("<title>\(topic.title)</title>"))
            #expect(topic.description.count <= 150, "\(topic.description)")
        }
        #expect(try #require(book.topics.last).description == "Short one.")
        #expect(try #require(book.topics.first).description.hasSuffix("…"))
    }

    @Test("A topic that opens with a table is described by its columns")
    func tableDescription() throws {
        let book = try HelpBook.build(guide: Self.guide("### Keys\n\n| key | grid |\n|---|---|\n| A | one |\n"),
                                      audience: .library, name: "Test")
        #expect(try #require(book.topics.first).description == "Columns: key, grid.")
    }

    @Test("First sentence: stops at a full stop and a space, not inside e.g. or a number")
    func firstSentence() {
        #expect(Renderer.firstSentence(of: "Use a key, e.g. an API key. Then go.", limit: 150) == "Use a key, e.g. an API key.")
        #expect(Renderer.firstSentence(of: "Version 3.2 is needed. Next.", limit: 150) == "Version 3.2 is needed.")
        #expect(Renderer.firstSentence(of: "No stop at all", limit: 150) == "No stop at all")
    }

    @Test("R4, R10: no page loads anything from outside the book; the stylesheet is local, relative and follows the appearance")
    func noRemoteResources() throws {
        let book = try HelpBook.build(guide: Self.guide("### Alpha\n\nText with `https://example.com/x` in code.\n"),
                                      audience: .library, name: "Test")
        for page in book.pages {
            let lowered = page.html.lowercased()
            #expect(!lowered.contains("<script"), "\(page.path)")
            #expect(!lowered.contains("@import"), "\(page.path)")
            #expect(!lowered.contains("@font-face"), "\(page.path)")
            #expect(!lowered.contains("url("), "\(page.path)")
            for attribute in ["src=\"http", "href=\"http", "src=\"//", "href=\"//", "action="] {
                #expect(!lowered.contains(attribute), "\(page.path): \(attribute)")
            }
        }
        let css = try #require(book.pages.first { $0.path == "help.css" }).html
        #expect(css.contains("color-scheme: light dark"))
        #expect(css.contains("Canvas") && css.contains("CanvasText") && css.contains("LinkText"))
        // Text sizes are relative, so Help Viewer's own text size controls scale the page.
        #expect(css.range(of: #"font-size:\s*[0-9.]+px"#, options: .regularExpression) == nil)
    }

    // MARK: On disk (R3, R7; AC5)

    @Test("AC5: the book is written with its Info.plist and an index that lists the topics and holds their words")
    func writtenBook() throws {
        let source = Self.guide("### XMP sidecars\n\nRatings are written to sidecar files next to originals.\n\n### Other\n\nUnrelated words.\n")
        let book = try HelpBook.build(guide: source, audience: .library, name: "Test")
        let directory = FileManager.default.temporaryDirectory.appending(path: "help-book-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let folder = try HelpBookWriter.write(book, identity: HelpBookIdentity(identifier: "test.app.help", version: "1.2", build: "34"),
                                              into: directory)
        #expect(folder.lastPathComponent == HelpBookWriter.folderName)

        let plistData = try Data(contentsOf: folder.appending(path: "Contents/Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any])
        #expect(plist["CFBundleIdentifier"] as? String == "test.app.help")
        #expect(plist["HPDBookTitle"] as? String == "Test Help")
        #expect(plist["HPDBookAccessPath"] as? String == "index.html")
        #expect(plist["HPDBookCSIndexPath"] as? String == "search.cshelpindex")
        #expect(plist["HPDBookType"] as? String == "3")
        #expect(plist["CFBundleShortVersionString"] as? String == "1.2" && plist["CFBundleVersion"] as? String == "34")

        let pages = folder.appending(path: "Contents/Resources/en.lproj")
        for page in book.pages {
            #expect(FileManager.default.fileExists(atPath: pages.appending(path: page.path).path), "\(page.path)")
        }
        let index = pages.appending(path: "search.cshelpindex")
        let listing = try HelpIndexer.listing(of: index)
        // The contents page keeps out of the index: it would match every title word.
        #expect(listing.map(\.path).sorted() == ["/other.html", "/xmp-sidecars.html"])
        #expect(listing.first { $0.path == "/xmp-sidecars.html" }?.title == "XMP sidecars")
        #expect(listing.first { $0.path == "/xmp-sidecars.html" }?.description == "Ratings are written to sidecar files next to originals.")
        // The index holds each page's text, not only its title: a word from the body is in it.
        #expect(try Self.indexHolds("sidecar files next to originals", at: index))
        #expect(try Self.indexHolds("Unrelated words", at: index))
        #expect(try !Self.indexHolds("a phrase no page has", at: index))
    }

    /// Whether the index holds `phrase`: the file is a compressed archive of Spotlight items,
    /// each with its title, description and page text in a binary blob. Plain ASCII is stored
    /// as UTF-8 and text with other characters (a ▸, a ⌘) as UTF-16, so both are searched.
    static func indexHolds(_ phrase: String, at index: URL) throws -> Bool {
        let compressed = try Data(contentsOf: index)
        let data = try (compressed as NSData).decompressed(using: .lzfse) as Data
        let encoded = [Data(phrase.utf8), phrase.data(using: .utf16LittleEndian)].compactMap { $0 }
        return encoded.contains { data.range(of: $0) != nil }
    }

    @Test("R7: an index that cannot be built fails with the tool's message")
    func indexFailure() {
        let missing = FileManager.default.temporaryDirectory.appending(path: "no-such-\(UUID().uuidString)")
        do {
            try HelpIndexer.index(pages: missing, into: missing.appending(path: "x.cshelpindex"))
            Issue.record("expected an error")
        } catch {
            #expect("\(error)".contains("hiutil"), "\(error)")
        }
    }
}
