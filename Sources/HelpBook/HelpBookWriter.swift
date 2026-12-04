import Foundation

/// The identity a book is registered under: values the build takes from the brand and
/// version settings, never typed here.
public struct HelpBookIdentity: Sendable {
    /// The book's bundle identifier; the app's `CFBundleHelpBookName` is the same string.
    public let identifier: String
    public let version: String
    public let build: String

    public init(identifier: String, version: String, build: String) {
        self.identifier = identifier
        self.version = version
        self.build = build
    }
}

/// Writes a `HelpBook` as a Help Book folder inside an app's `Resources` and indexes it.
///
///     Help.help/Contents/Info.plist
///     Help.help/Contents/Resources/en.lproj/index.html, <topic>.html, help.css, search.cshelpindex
///
/// The folder's name is fixed: the app's `Info.plist` names it (`CFBundleHelpBookFolder`).
public enum HelpBookWriter {
    public static let folderName = "Help.help"
    static let language = "en"
    static let indexName = "search.cshelpindex"

    /// Writes the book into `resources`, replacing one that is there, and returns its folder.
    @discardableResult
    public static func write(_ book: HelpBook, identity: HelpBookIdentity, into resources: URL) throws -> URL {
        let fileManager = FileManager.default
        let folder = resources.appending(path: folderName, directoryHint: .isDirectory)
        try? fileManager.removeItem(at: folder)
        let pages = folder.appending(path: "Contents/Resources/\(language).lproj", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: pages, withIntermediateDirectories: true)
        for page in book.pages {
            try page.html.write(to: pages.appending(path: page.path), atomically: true, encoding: .utf8)
        }
        try infoPlist(book, identity: identity)
            .write(to: folder.appending(path: "Contents/Info.plist"), options: .atomic)
        try HelpIndexer.index(pages: pages, into: pages.appending(path: indexName))
        return folder
    }

    /// The book's own `Info.plist`, with the keys Apple's own books carry. The index is a
    /// Spotlight help index (`HPDBookCSIndexPath`), the format macOS 10.14 and later read.
    static func infoPlist(_ book: HelpBook, identity: HelpBookIdentity) throws -> Data {
        let plist: [String: Any] = [
            "CFBundleDevelopmentRegion": language,
            "CFBundleIdentifier": identity.identifier,
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": book.title,
            "CFBundlePackageType": "BNDL",
            "CFBundleShortVersionString": identity.version,
            "CFBundleSignature": "hbwr",
            "CFBundleVersion": identity.build,
            "HPDBookAccessPath": HelpBook.contentsPath,
            "HPDBookCSIndexPath": indexName,
            "HPDBookTitle": book.title,
            "HPDBookType": "3",
            "HPDBookUsesExternalViewer": false,
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }
}

/// Apple's `hiutil`, which builds the search index Help Viewer and the Help menu read.
public enum HelpIndexer {
    static let tool = URL(fileURLWithPath: "/usr/bin/hiutil")

    /// Indexes the HTML in `pages` into `index`. Throws when the tool is missing, fails, or
    /// leaves no index: a book without one is not shipped.
    public static func index(pages: URL, into index: URL) throws {
        guard FileManager.default.isExecutableFile(atPath: tool.path) else {
            throw HelpBookError("\(tool.path) is not here; macOS provides it, and the book's search index cannot be built without it")
        }
        let process = Process()
        process.executableURL = tool
        process.arguments = ["-I", "corespotlight", "-C", "-a", "-f", index.path, pages.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        // Read before waiting: a full pipe would block the tool.
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw HelpBookError("hiutil failed (exit \(process.terminationStatus)): \(text.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        guard let size = (try? FileManager.default.attributesOfItem(atPath: index.path)[.size]) as? Int, size > 0 else {
            throw HelpBookError("hiutil made no index at \(index.path)")
        }
    }

    /// The pages `index` lists, by path, each with its title and description (`hiutil -F -v`).
    public static func listing(of index: URL) throws -> [(path: String, title: String, description: String)] {
        let process = Process()
        process.executableURL = tool
        process.arguments = ["-I", "corespotlight", "-F", "-v", "-f", index.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw HelpBookError("hiutil could not read \(index.path)") }
        var entries: [(path: String, title: String, description: String)] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("/") {
                entries.append((String(line), "", ""))
            } else if line.hasPrefix("    Title: "), !entries.isEmpty {
                entries[entries.count - 1].title = String(line.dropFirst(11))
            } else if line.hasPrefix("    Descr: "), !entries.isEmpty {
                entries[entries.count - 1].description = String(line.dropFirst(11))
            }
        }
        return entries
    }
}
