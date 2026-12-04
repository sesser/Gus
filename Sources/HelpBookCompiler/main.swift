import Foundation
import HelpBook

// Builds a Help Book from the user guide and writes it into an app's Resources folder.
// Scripts/build-app.sh runs this, passing the brand values it read from Branding.xcconfig.
//
// usage: help-book <USER_GUIDE.md> <library|importer> --name <display name> --identifier <book id>
//                  --version <marketing version> --build <build number> <Resources directory>

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: help-book: \(message)\n".utf8))
    exit(1)
}

func usage() -> Never {
    FileHandle.standardError.write(Data("""
        usage: help-book <USER_GUIDE.md> <library|importer> --name <display name> --identifier <book id> \
        --version <version> --build <build> <Resources directory>

        """.utf8))
    exit(2)
}

var positional: [String] = []
var options: [String: String] = [:]
var arguments = Array(CommandLine.arguments.dropFirst())[...]
while let argument = arguments.popFirst() {
    if argument.hasPrefix("--") {
        guard let value = arguments.popFirst() else { usage() }
        options[argument] = value
    } else {
        positional.append(argument)
    }
}
guard positional.count == 3, let audience = BookAudience(rawValue: positional[1]),
      let name = options["--name"], let identifier = options["--identifier"],
      let version = options["--version"], let build = options["--build"] else { usage() }

do {
    guard let data = FileManager.default.contents(atPath: positional[0]),
          let guide = String(data: data, encoding: .utf8) else {
        fail("cannot read \(positional[0])")
    }
    let book = try HelpBook.build(guide: guide, audience: audience, name: name)
    let folder = try HelpBookWriter.write(book, identity: HelpBookIdentity(identifier: identifier, version: version, build: build),
                                          into: URL(fileURLWithPath: positional[2]))
    print("help-book: \(book.topics.count) topics for the \(audience.rawValue) book in \(folder.path)")
} catch {
    fail("\(error)")
}
