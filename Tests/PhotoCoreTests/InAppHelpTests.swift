import Foundation
import Testing
@testable import HelpBook
@testable import PhotoCore

/// The in-app help (issue #107; its PRD's R1 to R11 and AC1 to AC12): the real guide, turned
/// into the two books the way `Scripts/build-app.sh` does it. What needs Help Viewer, the
/// Help menu on screen or a bundle (AC3, AC4, AC11's menu) is in `status.md`'s manual checks and
/// the debug script's `helpmenu`.
@Suite("In-app help")
struct InAppHelpTests {
    static let guide: String = {
        // swiftlint:disable:next force_try
        try! String(contentsOf: RepositoryFiles.url("docs/USER_GUIDE.md"), encoding: .utf8)
    }()

    static func name(for audience: BookAudience) throws -> String {
        let branding = try RepositoryFiles.xcconfig("Branding.xcconfig")
        let key = audience == .library ? "PRODUCT_DISPLAY_NAME" : "IMPORTER_PRODUCT_DISPLAY_NAME"
        return try #require(branding[key])
    }

    static func book(_ audience: BookAudience, guide: String = InAppHelpTests.guide) throws -> HelpBook {
        try HelpBook.build(guide: guide, audience: audience, name: name(for: audience))
    }

    /// A page's text as a reader sees it: tags gone, entities decoded, one block per line.
    static func text(of html: String) -> String {
        var text = html
        for closer in ["</p>", "</li>", "</h1>", "</h2>", "</td>", "</th>", "</tr>", "</nav>", "</title>"] {
            text = text.replacingOccurrences(of: closer, with: "\n")
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.components(separatedBy: "\n")
            .map { $0.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ") }
            .joined(separator: "\n")
    }

    /// Every page's text, one string.
    static func allText(_ book: HelpBook) -> String {
        book.pages.filter { $0.path.hasSuffix(".html") }.map { text(of: $0.html) }.joined(separator: "\n")
    }

    /// A guide line as the book shows it: markup gone, whitespace collapsed. A table row is its cells.
    static func shown(_ line: String) -> [String] {
        var line = line
        if line.hasPrefix("|") {
            if line.allSatisfy({ "|-: ".contains($0) }) { return [] }
            return line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
                .flatMap { shown(String($0)) }
        }
        line = line.replacingOccurrences(of: #"^#{1,4} "#, with: "", options: .regularExpression)
        line = line.replacingOccurrences(of: #"^- "#, with: "", options: .regularExpression)
        line = line.replacingOccurrences(of: #"\[([^\]]*)\]\(#[^)]*\)"#, with: "$1", options: .regularExpression)
        line = line.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "`", with: "")
        let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        return words.isEmpty ? [] : [words]
    }

    // MARK: R1, AC1, AC2

    @Test("AC1: every line of the guide that belongs in a book is in it, text for text", arguments: BookAudience.allCases)
    func everyLineIsInTheBook(audience: BookAudience) throws {
        let book = try Self.book(audience)
        let text = Self.allText(book)
        let lines = try GuideMarkers.lines(of: Self.guide, for: audience)
        let name = try Self.name(for: audience)
        var checked = 0
        for line in lines where !line.text.hasPrefix("# ") { // the guide's own title: the book's is "‹name› Help"
            // The one placeholder the book fills is the app's name; every other is shown as written.
            for shown in Self.shown(line.text) {
                let fragment = shown.replacingOccurrences(of: HelpBook.appNameToken, with: name)
                checked += 1
                #expect(text.contains(fragment), "USER_GUIDE.md:\(line.number) is not in the \(audience.rawValue) book: \(fragment)")
            }
        }
        #expect(checked > (audience == .library ? 1500 : 10))
    }

    @Test("AC1: editing a sentence in the guide changes that sentence in the book and nothing else")
    func editFlowsThrough() throws {
        let old = "Every copy is read back and compared by hash before it counts."
        #expect(Self.guide.components(separatedBy: old).count == 2, "the sentence this test edits has moved")
        let edited = Self.guide.replacingOccurrences(of: old, with: "Every copy is checked twice.")
        for audience in BookAudience.allCases {
            let before = try Self.book(audience)
            let after = try Self.book(audience, guide: edited)
            let changed = zip(before.pages, after.pages).filter { $0.html != $1.html }.map(\.0.path)
            #expect(changed == ["importing-from-a-card-or-folder.html"], "\(audience)")
            #expect(Self.allText(after).contains("Every copy is checked twice."))
            #expect(!Self.allText(after).contains("compared by hash"))
        }
    }

    @Test("AC2: no generated page or index is tracked by git, and the build folder they go to is ignored")
    func generatedFilesAreNotTracked() throws {
        let tracked = try Self.git(["ls-files"]).split(separator: "\n").map(String.init)
        let generated = tracked.filter { $0.contains(".help/") || $0.hasSuffix(".cshelpindex") || $0.hasSuffix(".helpindex") }
        #expect(generated.isEmpty, "\(generated)")
        // The books are written inside `build/<app>.app/Contents/Resources`.
        let ignored = try Self.git(["check-ignore", "build/Example.app/Contents/Resources/Help.help/Contents/Info.plist"])
        #expect(ignored.contains("Help.help"))
    }

    static func git(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", RepositoryFiles.root.path] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return text
    }

    // MARK: R3, AC5

    @Test("AC5: the contents page lists every topic and each links to its page", arguments: BookAudience.allCases)
    func contentsListsEveryTopic(audience: BookAudience) throws {
        let book = try Self.book(audience)
        let contents = try #require(book.pages.first { $0.path == "index.html" }).html
        let pages = Set(book.pages.map(\.path))
        #expect(!book.topics.isEmpty)
        for topic in book.topics {
            #expect(contents.contains("<a href=\"\(topic.path)\">\(Renderer.escape(topic.title))</a>"), "\(topic.title)")
            #expect(pages.contains(topic.path))
            let page = try #require(book.pages.first { $0.path == topic.path }).html
            #expect(page.contains("<a href=\"index.html\">Contents</a>"), "\(topic.path) has no way back to the contents")
            #expect(page.components(separatedBy: "<h1>").count == 2, "\(topic.path): one h1")
        }
        // index.html, help.css and one page per topic: nothing else, so no page holds two topics.
        #expect(book.pages.count == book.topics.count + 2)
        #expect(Set(book.topics.map(\.title)).count == book.topics.count)
        #expect(Set(book.topics.map { Renderer.escape($0.title) }).count == book.topics.count)
    }

    @Test("AC5: titles and descriptions are the topics' own, and a description is at most 150 characters")
    func titlesAndDescriptions() throws {
        let book = try Self.book(.library)
        for topic in book.topics {
            let page = try #require(book.pages.first { $0.path == topic.path }).html
            #expect(page.contains("<title>\(Renderer.escape(topic.title))</title>"), "\(topic.path)")
            #expect(page.contains("<meta name=\"description\" content=\"\(Renderer.escape(topic.description))\">"), "\(topic.path)")
            #expect(topic.description.count <= 150, "\(topic.path): \(topic.description.count)")
            #expect(!topic.description.isEmpty, "\(topic.path)")
        }
    }

    @Test("AC5: the written book has a search index that lists the topics and holds a word from the guide")
    func indexedBook() throws {
        let book = try Self.book(.library)
        let directory = FileManager.default.temporaryDirectory.appending(path: "in-app-help-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let folder = try HelpBookWriter.write(book, identity: HelpBookIdentity(identifier: "test.help", version: "1", build: "1"),
                                              into: directory)
        let index = folder.appending(path: "Contents/Resources/en.lproj/search.cshelpindex")
        let listing = try HelpIndexer.listing(of: index)
        #expect(listing.count == book.topics.count, "every topic and no contents page")
        let sidecars = try #require(listing.first { $0.path == "/xmp-sidecars.html" })
        #expect(sidecars.title == "XMP sidecars")
        // The page's own text, not only its title: a phrase from the topic's body.
        #expect(try HelpBookTests.indexHolds("a moment after they change", at: index))
        #expect(try !HelpBookTests.indexHolds("photocli", at: index), "nothing marked not-in-book is searchable")
    }

    // MARK: R4, R10, AC6

    @Test("AC6: no page or stylesheet of either book loads anything from the network", arguments: BookAudience.allCases)
    func nothingIsLoadedFromOutside(audience: BookAudience) throws {
        let book = try Self.book(audience)
        for page in book.pages {
            let html = page.html.lowercased()
            for needle in ["<script", "@import", "@font-face", "url(", "<img", "<iframe", "<object", "<embed", "<video", "<audio",
                           "src=", "action=", "<form", "http-equiv"] {
                #expect(!html.contains(needle), "\(page.path): \(needle)")
            }
            // The only things a page refers to are the book's own files.
            for match in html.matches(of: /(?:href|src)="([^"]*)"/) {
                let target = String(match.output.1)
                #expect(book.pages.contains { $0.path == target }, "\(page.path): \(target)")
            }
        }
    }

    // MARK: R5, AC7

    /// The one topic that names it is Data locations, where the by-hand steps
    /// give the library folder's path (issue #395, design §8).
    @Test("AC7: the product name is in the contents page and the library folder's path and nowhere else, whatever it is",
          arguments: BookAudience.allCases)
    func nameComesFromTheBuildValues(audience: BookAudience) throws {
        let name = try Self.name(for: audience)
        let book = try Self.book(audience)
        func path(_ name: String) -> String { "<code>~/Library/Application Support/\(name)/Library</code>" }
        for page in book.pages where page.path != "index.html" {
            let text = page.path == HelpBookDeclaration.dataLocationsPage ? page.html.replacingOccurrences(of: path(name), with: "") : page.html
            #expect(!text.contains(name), "\(page.path) names the product")
        }
        let contents = try #require(book.pages.first { $0.path == "index.html" }).html
        #expect(contents.contains("<h1>\(name) Help</h1>") && contents.contains("<title>\(name) Help</title>"))
        // A different name changes those and nothing else.
        let other = try HelpBook.build(guide: Self.guide, audience: audience, name: "Zyxwv")
        #expect(other.title == "Zyxwv Help")
        for (before, after) in zip(book.pages, other.pages) where before.path != "index.html" {
            #expect(before.html.replacingOccurrences(of: path(name), with: path("Zyxwv")) == after.html, "\(before.path)")
        }
        #expect(try #require(other.pages.first { $0.path == "index.html" }).html.contains("Zyxwv Help"))
    }

    @Test("R5: the contents page's opening names this book's menu item, from the build values", arguments: BookAudience.allCases)
    func openingNamesTheHelpItem(audience: BookAudience) throws {
        let name = try Self.name(for: audience)
        let book = try Self.book(audience)
        let contents = try #require(book.pages.first { $0.path == "index.html" }).html
        #expect(contents.contains("<strong>Help ▸ \(name) Help</strong> opens this guide"), "\(audience)")
        // Each book names only its own menu item (the importer's name starts with the library's,
        // so compare whole items).
        let other = try Self.name(for: audience == .library ? .importer : .library)
        if other != name { #expect(!contents.contains("Help ▸ \(other) Help")) }
        for page in book.pages where page.html.contains(HelpBook.appNameToken) {
            Issue.record("\(page.path) still has \(HelpBook.appNameToken)")
        }
        // Menu labels with a variable part are meant literally and survive in the topics.
        let text = Self.allText(book)
        for placeholder in ["‹name›", "‹n›", "‹bundle id›", "‹server name›"] where audience == .library {
            #expect(text.contains(placeholder), "\(placeholder) is gone from the library book")
        }
    }

    @Test("R5: the guide itself never names the product")
    func guideDoesNotNameTheProduct() throws {
        let branding = try RepositoryFiles.xcconfig("Branding.xcconfig")
        let name = try #require(branding["PRODUCT_DISPLAY_NAME"])
        #expect(!Self.guide.contains(name), "the guide says “the app”; the book's title comes from the build values")
    }

    // MARK: R6, AC8

    @Test("AC8: no page links outside its book, and nothing is left of the developer sections", arguments: BookAudience.allCases)
    func nothingForDevelopers(audience: BookAudience) throws {
        let book = try Self.book(audience)
        let files = Set(book.pages.map(\.path))
        for page in book.pages where page.path.hasSuffix(".html") {
            for match in page.html.matches(of: /href="([^"]*)"/) {
                #expect(files.contains(String(match.output.1)), "\(page.path) links to \(match.output.1)")
            }
        }
        let text = Self.allText(book).lowercased()
        for word in ["photocli", "swift run", "development options", "scripting", "--library-root", "debug-script", "readme"] {
            #expect(!text.contains(word), "\(audience.rawValue) book contains “\(word)”")
        }
        let titles = book.topics.map { $0.title.lowercased() }
        #expect(!titles.contains("development options") && !titles.contains("scripting"))
        #expect(titles.contains("data locations") == (audience == .library), "Data locations stays in the library book (owner ruling)")
    }

    // MARK: R8, AC10

    @Test("AC10: the guide's links between topics resolve, and no cross-reference is left as bold words")
    func crossReferencesAreLinks() throws {
        for audience in BookAudience.allCases { _ = try Self.book(audience) } // an unresolved link throws
        let topicTitles = Set(try Self.book(.library).topics.map(\.title)).union(try Self.book(.importer).topics.map(\.title))
        let links = Self.guide.matches(of: /\]\(#([a-z0-9_-]+)\)/).map { String($0.output.1) }
        #expect(links.count >= 13, "the thirteen cross-references the design lists")
        // "see **Export**" names a topic by its bold title: it is a link now.
        for match in Self.guide.matches(of: /(?:[Ss]ee|in) \*\*([^*]+)\*\*/) {
            let title = String(match.output.1)
            #expect(!topicTitles.contains(title), "“\(title)” is a topic and should be a link")
        }
    }

    // MARK: R9, AC11

    @Test("AC11: the importer's book is its import topics only")
    func importerTopics() throws {
        let book = try Self.book(.importer)
        #expect(book.topics.map(\.title) == ["About the importer", "Importing from a card or folder", "Import options",
                                                 "Backing up during an import"])
        let contents = try #require(book.pages.first { $0.path == "index.html" }).html
        let libraryName = try Self.name(for: .library)
        let importerName = try Self.name(for: .importer)
        #expect(contents.contains("\(importerName) Help") && !contents.contains("<h1>\(libraryName) Help</h1>"))
        #expect(try Self.book(.library).title != book.title, "the two books must not collide in Help Viewer")
    }

    @Test("AC11: no page of the importer's book mentions a feature the importer lacks")
    func importerMentionsNothingItLacks() throws {
        let book = try Self.book(.importer)
        let general = ["publish", "album", "immich", "keyword", "adjust", "export", "stack", "sidebar", "loupe", "mask", "crop",
                       "hdr"]
        for page in book.pages where page.path.hasSuffix(".html") {
            let text = Self.text(of: page.html).lowercased()
            let isAbout = page.path == "about-the-importer.html"
            for word in general {
                #expect(!text.contains(word), "\(page.path) mentions “\(word)”")
            }
            // Only the About page may say what the importer has no (library, servers, Settings, catalog).
            for word in ["library", "server", "settings", "catalog", "project", "in library"] where !isAbout {
                // Apple's Photos library is not the app's: the import passes over one.
                let text = text.replacingOccurrences(of: "a photos library", with: "")
                #expect(!text.contains(word), "\(page.path) mentions “\(word)”")
            }
            // The one preset it has is the Metadata preset.
            for match in text.matches(of: /(.{0,9})preset/) {
                #expect(match.output.1.hasSuffix("metadata ") || page.path == "index.html", "\(page.path): “\(match.output.0)”")
            }
        }
    }

    /// The summary of a backup says nothing about a Photos library in the
    /// source, so both books do (issue #97, design §16.15).
    @Test("Both books say that an import passes over a Photos library")
    func photosLibraryIsPassedOver() throws {
        for kind in [BookAudience.library, .importer] {
            let page = try #require(try Self.book(kind).pages.first { $0.path == "backing-up-during-an-import.html" })
            #expect(Self.text(of: page.html).contains("The import never looks inside a Photos library"))
        }
    }

    // MARK: R11, AC12

    @Test("AC12: every marker is a comment on a line of its own, so GitHub shows nothing for it")
    func markersAreInvisibleOnGitHub() {
        let lines = Self.guide.components(separatedBy: "\n")
        let valid = /<!-- (?:book: (?:library-only|importer-only|not-in-book)|\/book) -->/
        var opened = 0
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("<!-- Author's note:") && line.hasSuffix("-->") && !line.dropFirst(4).contains("<!--") {
                continue // one comment for people who edit the guide: the converter drops it
            }
            if line.contains("<!--") || line.contains("-->") {
                #expect(line.wholeMatch(of: valid) != nil, "USER_GUIDE.md:\(index + 1): a comment that is not a marker, or not alone on its line: \(line)")
                opened += line.contains("/book") ? -1 : 1
            }
        }
        #expect(opened == 0)
    }

    /// The marker regions a line is in, read here with a scanner of its own, not the converter's.
    static func regions(of lines: [String]) -> [[String]] {
        var stack: [String] = []
        var result: [[String]] = []
        for line in lines {
            if let match = line.wholeMatch(of: /<!-- book: ([a-z-]+) -->/) {
                stack.append(String(match.output.1)); result.append([]); continue
            }
            if line == "<!-- /book -->" { stack.removeLast(); result.append([]); continue }
            result.append(stack)
        }
        return result
    }

    @Test("AC12: library-only text is only in the library book, importer-only text only in the importer's, and marked text in neither")
    func regionsLandInTheirBook() throws {
        let lines = Self.guide.components(separatedBy: "\n")
        let regions = Self.regions(of: lines)
        let library = Self.allText(try Self.book(.library))
        let importer = Self.allText(try Self.book(.importer))
        var counts = ["library-only": 0, "importer-only": 0, "not-in-book": 0]
        for (index, line) in lines.enumerated() where !regions[index].isEmpty {
            // Short fragments (a table header, "Next") could occur anywhere; judge sentences.
            let filled = line.replacingOccurrences(of: "‹app name›", with: AppBranding.displayName)
            for fragment in Self.shown(filled) where fragment.count >= 30 && !line.hasPrefix("#") {
                let kinds = regions[index]
                let inLibrary = !kinds.contains("importer-only") && !kinds.contains("not-in-book")
                let inImporter = !kinds.contains("library-only") && !kinds.contains("not-in-book")
                #expect(library.contains(fragment) == inLibrary, "USER_GUIDE.md:\(index + 1) library book: \(fragment)")
                #expect(importer.contains(fragment) == inImporter, "USER_GUIDE.md:\(index + 1) importer book: \(fragment)")
                for kind in kinds { counts[kind, default: 0] += 1 }
            }
        }
        #expect(counts.values.allSatisfy { $0 > 0 }, "\(counts)")
    }

    @Test("RI-2: the developer-facing sentences are marked, eight of them, and stay in the guide")
    func developerSentencesAreMarked() throws {
        let lines = Self.guide.components(separatedBy: "\n")
        let regions = Self.regions(of: lines)
        let unmarked = lines.indices.filter {
            (lines[$0].contains("photocli") || lines[$0].contains("`swift run`")) && !regions[$0].contains("not-in-book")
        }
        #expect(unmarked.isEmpty, "unmarked developer text at \(unmarked.map { $0 + 1 })")
        // The eight sentences sit in the topics, before the two chapters about development, which
        // hold many more `photocli` lines of their own and would make a bare count pass.
        let development = lines.firstIndex(of: "## Development options") ?? lines.endIndex
        #expect(development < lines.endIndex, "the Development options chapter is where the topics end")
        let inTopics = lines.indices.filter {
            $0 < development && (lines[$0].contains("photocli") || lines[$0].contains("`swift run`"))
        }
        #expect(inTopics.count >= 8, "the eight sentences the design names are still in the guide: \(inTopics.map { $0 + 1 })")
        let markedInTopics = inTopics.filter { regions[$0].contains("not-in-book") }
        #expect(markedInTopics == inTopics, "developer sentences in topics that are not marked: \(Set(inTopics).subtracting(markedInTopics).sorted().map { $0 + 1 })")
        // And none of them reached either book.
        let text = Self.allText(try Self.book(.library)) + Self.allText(try Self.book(.importer))
        #expect(!text.contains("photocli") && !text.contains("swift run"))
    }

    // MARK: Data locations: backup copies (issue #395)

    @Test("#395: the damaged-library alerts' Help button has its page in the library app's book")
    func dataLocationsPageExists() throws {
        let page = try #require(try Self.book(.library).pages.first { $0.path == HelpBookDeclaration.dataLocationsPage })
        #expect(page.html.contains("<h1>Data locations</h1>"))
        let help = try String(contentsOf: RepositoryFiles.url("Sources/PhotoUI/Help/LibraryHelp.swift"), encoding: .utf8)
        #expect(help.contains("HelpBookDeclaration.dataLocationsPage") && help.contains("NSApp.showHelp(nil)"))
    }

    /// `‹app name›` in the path is the book's display name; the folder is `AppBranding`'s.
    @Test("#395: the library folder the by-hand steps name is the app's")
    func byHandPathIsTheLibraryFolder() throws {
        #expect(Self.guide.contains("`~/Library/Application Support/‹app name›/Library`"))
        #expect(AppBranding.appSupportDirectoryName == AppBranding.displayName)
    }

    /// AC20: each point of R19, by the words that make it.
    @Test("#395 AC20: Data locations says what is copied, when, where, how many, what isn't covered or is lost, and both ways to restore")
    func dataLocationsCoversTheCopies() throws {
        let topic = try #require(Self.guide.components(separatedBy: "\n### Data locations\n").last?
            .components(separatedBy: "\n## Development options").first).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for words in ["the library's catalog, the one file that holds your projects, albums, ratings, keywords, edits",
                      "before an update of the app changes the catalog", "the newest copy is more than a week old",
                      "in `Backups`, in the library folder beside the catalog", "the newest \(CatalogBackups.keptCopies), of both kinds",
                      "Your photos and videos, their sidecars, LUT files, previews", "The loss of the disk",
                      "The library goes back to the day of the copy", "changes nothing and quits", "the app warns you, each time you open it",
                      "and `catalog.sqlite-wal` and `catalog.sqlite-shm` if they are there",
                      "Rename the pasted file to exactly `catalog.sqlite`", "except one you locked in the Finder",
                      "turn off **Locked**", "copy **all** the files in \"Old catalog\" back to the library folder", "photocli backup list", "photocli backup restore "] {
            #expect(topic.contains(words), "\(words)")
        }
        // The names it shows are names the app gives.
        for name in ["catalog-2026-12-21-143005-weekly.sqlite", "catalog-2026-12-21-143005-before-update.sqlite"] {
            #expect(topic.contains(name) && CatalogBackup.parse(name) != nil)
        }
    }

    @Test("#432: the guide spells out look-up table once, where the LUTs topic opens")
    func lookUpTableIsSpelledOutOnce() throws {
        let spelledOut = try NSRegularExpression(pattern: #"look[- ]?up[\s-]+table"#, options: .caseInsensitive)
        let guide = Self.guide
        #expect(spelledOut.numberOfMatches(in: guide, range: NSRange(guide.startIndex..., in: guide)) == 1)
        #expect(guide.contains("\n### LUTs\n\nA LUT (look-up table, a `.cube` file) "))
    }

    @Test("#395: the guide gives the statuses and codes the app and photocli use")
    func statusesAndCodesAreDocumented() throws {
        let damage = DamagedCatalog(problem: "", backupFolder: URL(filePath: "/"), copyCount: 0, newestCopy: nil)
        let failure = CatalogBackupFailure(reason: .failedCheck, folder: URL(filePath: "/"))
        #expect(Self.guide.contains("| \(LibraryOpening.Refusal.damagedCatalog(damage).exitStatus) | has a damaged catalog |"))
        #expect(Self.guide.contains("| \(LibraryOpening.Refusal.backupFailed(failure).exitStatus) | has to be updated, and a backup copy"))
        let codes: [CommandError.Code] = [.damagedCatalog, .backupFailed, .damagedBackup, .incompatibleBackup, .backupNotFound, .libraryLocked, .writeFailed]
        for code in codes { #expect(Self.guide.contains("`\(code.rawValue)`"), "\(code)") }
    }

    // MARK: R2, R5, R9 wiring

    @Test("R1, R9: both Info.plist templates declare the book and name it after the app's bundle identifier")
    func plistsDeclareTheBook() throws {
        for path in ["Support/Info.plist", "Support/Importer-Info.plist"] {
            let text = try String(contentsOf: RepositoryFiles.url(path), encoding: .utf8)
            #expect(text.contains("<key>CFBundleHelpBookFolder</key>\n\t<string>\(HelpBookWriter.folderName)</string>"), "\(path)")
            #expect(text.contains("<key>CFBundleHelpBookName</key>\n\t<string>$(PRODUCT_BUNDLE_IDENTIFIER).help</string>"), "\(path)")
        }
    }

    @Test("R1, R5, R7, R9: the build script builds the tool and makes each app's book from the brand values")
    func scriptMakesTheBooks() throws {
        let script = try String(contentsOf: RepositoryFiles.url("Scripts/build-app.sh"), encoding: .utf8)
        #expect(script.contains("swift_build --product help-book"))
        #expect(script.contains("BOOK_AUDIENCE=library") && script.contains("BOOK_AUDIENCE=importer"))
        for part in ["\"$BIN/help-book\" \"$ROOT/docs/USER_GUIDE.md\" \"$BOOK_AUDIENCE\"",
                     "--name \"$PRODUCT_DISPLAY_NAME\"",
                     "--identifier \"$PRODUCT_BUNDLE_IDENTIFIER.help\"",
                     "--version \"$MARKETING_VERSION\" --build \"$CURRENT_PROJECT_VERSION\"",
                     "\"$APP/Contents/Resources\""] {
            #expect(script.contains(part), "\(part)")
        }
        // `set -e` is on, so a failed tool stops the build; nothing hides its exit status.
        #expect(script.contains("set -eu"))
        let call = try #require(script.range(of: "\"$BIN/help-book\""))
        let rest = script[call.lowerBound...].prefix(400)
        #expect(!rest.contains("|| true") && !rest.contains("2>/dev/null"))
    }

    @Test("R2, R9: one Help group in both apps: the book, a separator, About; no key on either")
    func helpMenuWiring() throws {
        let commands = try String(contentsOf: RepositoryFiles.url("Sources/PhotoUI/Help/HelpCommands.swift"), encoding: .utf8)
        #expect(commands.contains("CommandGroup(replacing: .help)"))
        #expect(commands.contains("NSApp.showHelp(nil)"))
        #expect(commands.contains(".disabled(!HelpBookDeclaration.isDeclared())"))
        #expect(commands.contains("Button(AboutText.aboutTitle(appName)) { openWindow(id: AboutWindowID.about) }"))
        let body = try #require(commands.range(of: "public var body"))
        let group = commands[body.lowerBound...]
        let book = try #require(group.range(of: "HelpText.helpTitle(appName)"))
        let divider = try #require(group.range(of: "Divider()"))
        let about = try #require(group.range(of: "AboutText.aboutTitle(appName)"))
        #expect(book.lowerBound < divider.lowerBound && divider.lowerBound < about.lowerBound)
        #expect(!commands.contains("keyboardShortcut"), "⌘? stays the system's")

        let about2 = try String(contentsOf: RepositoryFiles.url("Sources/PhotoUI/About/AboutView.swift"), encoding: .utf8)
        #expect(!about2.contains("CommandGroup(replacing: .help)") && !about2.contains("CommandGroup(after: .help)"),
                "the Help group has one owner")
        for (path, name) in [("Sources/PhotoApp/PhotoApplication.swift", "AppBranding.displayName"),
                             ("Sources/PhotoImporter/ImporterApplication.swift", "AppBranding.importerDisplayName")] {
            let source = try String(contentsOf: RepositoryFiles.url(path), encoding: .utf8)
            #expect(source.contains("HelpCommands(appName: \(name))"), "\(path)")
            #expect(!source.contains("CommandGroup(replacing: .help)"), "\(path)")
        }
    }

    @Test("R2, R5: the menu item's title is a catalog string with the app's name as its argument")
    func helpTitleIsInTheCatalog() throws {
        let catalog = try LocalizationTests.catalog()
        #expect(catalog["%@ Help"] != nil, "“%@ Help” is not in the String Catalog")
    }

    @Test("A bundle declares a book only with both keys, and not an empty one")
    func declaration() {
        #expect(HelpBookDeclaration.isDeclared(info: ["CFBundleHelpBookFolder": "Help.help", "CFBundleHelpBookName": "x.help"]))
        #expect(!HelpBookDeclaration.isDeclared(info: ["CFBundleHelpBookFolder": "Help.help"]))
        #expect(!HelpBookDeclaration.isDeclared(info: ["CFBundleHelpBookName": "x.help"]))
        #expect(!HelpBookDeclaration.isDeclared(info: ["CFBundleHelpBookFolder": "", "CFBundleHelpBookName": "x.help"]))
        #expect(!HelpBookDeclaration.isDeclared(info: [:]))
    }
}
