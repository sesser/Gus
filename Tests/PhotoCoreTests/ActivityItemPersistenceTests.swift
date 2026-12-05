import Foundation
import Testing
@testable import PhotoCore

/// Issue #327 (R10, AC10, R12): the Activity messages stay in memory and the
/// item's tooltip and accessibility value never carry a message's text. The
/// app target has no tests, so these read the sources, as `AboutWordingTests`
/// does; the behavior itself is `ActivityLogTests`' and the debug script's.
@Suite("Activity item: memory only")
struct ActivityItemPersistenceTests {
    private static func source(_ path: String) throws -> String {
        try String(contentsOf: RepositoryFiles.url(path), encoding: .utf8)
    }

    /// The log is a plain value: nothing in its file encodes, stores or prints
    /// a message, so no share link's address can leave the process through it.
    @Test func theLogNeverLeavesMemory() throws {
        let code = try Self.source("Sources/PhotoCore/Browser/ActivityLog.swift")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        for word in ["Codable", "Encodable", "Decodable", "UserDefaults", "FileManager", "write(", "JSONEncoder", "Keychain",
                     "Logger", "os_log", "print(", "NSLog", "dump("] {
            #expect(!code.contains(word), "ActivityLog.swift mentions \(word)")
        }
    }

    /// The item's label, tooltip and accessibility value are a function of the
    /// badge (a count), never of `messages` (design §9).
    @Test func theItemNeverReadsAMessageForItsHelpOrItsValue() throws {
        let file = try Self.source("Sources/PhotoApp/Views/ActivityToolbarItem.swift")
        let start = try #require(file.range(of: "struct ActivityToolbarItem: View"))
        let end = try #require(file.range(of: "/// Running jobs, the most important first."))
        let item = String(file[start.lowerBound..<end.lowerBound])
        #expect(!item.contains("messages"), "the item's body reads the messages")
        #expect(item.contains("ActivityText.unread(badge)"))
        let text = try #require(file.range(of: "enum ActivityText"))
        let rest = String(file[text.lowerBound...])
        let textEnd = try #require(rest.range(of: "struct ActivityPopover"))
        #expect(!rest[..<textEnd.lowerBound].contains("message.text"))
    }

    @Test func theNewStringsHavePluralVariantsAndComments() throws {
        let catalog = try LocalizationTests.catalog()
        for key in ["%lld unread messages", "%lld unread messages, including a warning"] {
            let entry = try #require(catalog[key] as? [String: Any], "\(key) is not in the String Catalog")
            #expect(entry["comment"] is String)
            let localizations = try #require(entry["localizations"] as? [String: Any])
            let english = try #require(localizations["en"] as? [String: Any])
            let variations = try #require(english["variations"] as? [String: Any])
            let plural = try #require(variations["plural"] as? [String: Any])
            #expect(Set(plural.keys) == ["one", "other"], Comment(rawValue: key))
            func value(_ form: String) -> String? {
                ((plural[form] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
            }
            #expect(value("one")?.contains("message") == true && value("one")?.contains("messages") == false, Comment(rawValue: "\(key) one"))
            #expect(value("other")?.contains("messages") == true, Comment(rawValue: "\(key) other"))
        }
        for key in ["Remove all messages", "Clear", "Activity", "Nothing is running."] {
            #expect(catalog[key] != nil, "\(key) is not in the String Catalog")
        }
    }
}
