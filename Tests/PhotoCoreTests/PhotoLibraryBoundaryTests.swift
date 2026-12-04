import Foundation
import Testing
@testable import PhotoCore

/// Issue #299: where PhotoKit may be called and what it may be asked (R4,
/// R14, AC13, AC14), and the Apple Photos wording rules (R7, AC6). The test
/// target does not link the app, so these read the sources.
@Suite("Apple Photos boundaries")
struct PhotoLibraryBoundaryTests {
    static let adapter = "Sources/PhotoApp/Model/SystemPhotoLibrary.swift"

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: RepositoryFiles.url(path), encoding: .utf8)
    }

    /// Every Swift file of the package, sources and tests.
    private static var swiftFiles: [String] {
        (RepositoryFiles.files(under: "Sources") + RepositoryFiles.files(under: "Tests")).filter { $0.hasSuffix(".swift") }
    }

    @Test("Only the adapter imports Photos (AC13, R14)")
    func oneFileImportsPhotos() throws {
        let importsPhotos = try Regex(#"(?m)^\s*(@\w+\s+)*import\s+((struct|class|enum|func|var|let|protocol|typealias)\s+)?Photos(\.|\s*$)"#)
        var importers: [String] = []
        for path in Self.swiftFiles where try Self.source(path).contains(importsPhotos) {
            importers.append(path)
        }
        #expect(importers == [Self.adapter])
    }

    @Test("The adapter asks for add-only access and reads, edits or deletes nothing (R4)")
    func addOnly() throws {
        let adapter = try Self.source(Self.adapter)
        #expect(adapter.contains("authorizationStatus(for: .addOnly)"))
        #expect(adapter.contains("requestAuthorization(for: .addOnly)"))
        #expect(adapter.contains("PHAssetCreationRequest"))
        for symbol in [".readWrite", "PHAsset.fetch", "fetchAssets", "PHFetch", "PHAssetCollection", "PHCollectionList",
                       "PHAssetChangeRequest", "PHContentEditing", "requestContentEditingInput", "deleteAssets",
                       "PHImageManager", "PHCachingImageManager", "PHAssetResourceManager", "register(", "PHChange"] {
            #expect(!adapter.contains(symbol), "the adapter uses \(symbol)")
        }
        // Every call checks the launch rule again and fails closed (R14).
        #expect(adapter.components(separatedBy: "guard Self.mayCall").count - 1 == 3)
    }

    @Test("The real Photos library is constructed in one place, behind the launch rule (R14)")
    func constructedOnlyForANormalLaunch() throws {
        var constructions: [String] = []
        for path in RepositoryFiles.files(under: "Sources") where path.hasSuffix(".swift") && path != Self.adapter {
            let source = try Self.source(path)
            if source.contains("SystemPhotoLibrary(") { constructions.append(path) }
        }
        #expect(constructions == ["Sources/PhotoApp/Model/PublishModel.swift"])
        let model = Self.collapsed(try Self.source("Sources/PhotoApp/Model/PublishModel.swift"))
        #expect(model.contains(
            "PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: bundleIdentifier, options: options) ? SystemPhotoLibrary() : nil"))
        // Open System Settings… opens nothing from a scripted launch (R14, design §13.6).
        #expect(model.contains("guard PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: Bundle.main.bundleIdentifier, "
                               + "options: .current) else { return true } return NSWorkspace.shared.open(url)"))
    }

    /// Runs of white space as one space, so a check doesn't depend on line breaks.
    private static func collapsed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    @Test("The standalone importer and photocli have no Apple Photos code (R1, R14)")
    func notOutsideTheLibraryApp() throws {
        for folder in ["Sources/PhotoImporter", "Sources/PhotoCLI", "Sources/PhotoCore/Commands"] {
            for path in RepositoryFiles.files(under: folder) where path.hasSuffix(".swift") {
                let source = try Self.source(path)
                for word in ["PhotoLibrary", "SystemPhotoLibrary", "FakePhotoLibrary", "PHPhotoLibrary"] {
                    #expect(!source.contains(word), "\(path) mentions \(word)")
                }
            }
        }
    }

    @Test("The library app's plist has the add-only usage string, without the product name; nothing else asks (AC14, R15)")
    func usageString() throws {
        let plist = try Self.source("Support/Info.plist")
        #expect(plist.contains("""
            <key>NSPhotoLibraryAddUsageDescription</key>
            \t<string>This app adds the photos you publish to your Photos library. It can't see, change or delete anything already in your library.</string>
            """))
        #expect(!plist.contains("NSPhotoLibraryUsageDescription"))
        #expect(!plist.contains(AppBranding.displayName))
        let importer = try Self.source("Support/Importer-Info.plist")
        #expect(!importer.contains("NSPhotoLibrary"))
    }

    @Test("No Apple Photos string says “in Photos” or “already there”; the question says “published before” (AC6, R7)")
    func wording() throws {
        let data = try Data(contentsOf: RepositoryFiles.url("Sources/PhotoUI/Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        var values: [String] = []
        for (key, entry) in strings where (entry["comment"] as? String)?.contains("issue #299") == true {
            values.append(key)
            values += Self.values(in: entry["localizations"])
        }
        #expect(values.count > 40)
        for value in values {
            #expect(!value.localizedCaseInsensitiveContains("in Photos"), "“\(value)”")
            #expect(!value.localizedCaseInsensitiveContains("already there"), "“\(value)”")
        }
        #expect(values.contains("%lld photos were published before"))
        #expect(values.contains("%lld photo was published before"))
    }

    /// Every string value under a catalog entry's localizations.
    private static func values(in node: Any?) -> [String] {
        switch node {
        case let dictionary as [String: Any]:
            if let value = dictionary["value"] as? String { return [value] }
            return dictionary.values.flatMap { values(in: $0) }
        case let array as [Any]:
            return array.flatMap { values(in: $0) }
        default:
            return []
        }
    }
}
