import Foundation

/// What a look by file name through a whole card or folder says about photos
/// and videos the import doesn't list there (issue #97, R18, design §16.8).
public struct UnlistedFiles: Hashable, Sendable {
    public var holdsPhotosOrVideos = false
    /// A folder couldn't be opened, or the look was cut short: the rest is unknown.
    public var couldNotReadAll = false

    public init(holdsPhotosOrVideos: Bool = false, couldNotReadAll: Bool = false) {
        self.holdsPhotosOrVideos = holdsPhotosOrVideos
        self.couldNotReadAll = couldNotReadAll
    }

    /// Reads folders only: no file is opened, and symbolic links are not
    /// followed. Hidden files don't count. `isCard`: the import lists what is
    /// in `DCIM`, so the app's own formats count everywhere else.
    ///
    /// Unlike `FileScanner` it goes into packages, because macOS takes the
    /// `AVCHD` and `BDMV` folders for ones, and cameras keep `.MTS` videos
    /// there. Not into a Photos library, which the app never reads.
    public static func look(in root: URL, isCard: Bool) -> UnlistedFiles {
        var found = UnlistedFiles()
        let root = root.resolvingSymlinksInPath()
        guard (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil,
              let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles],
                errorHandler: { _, _ in
                    found.couldNotReadAll = true
                    return true
                })
        else { return UnlistedFiles(couldNotReadAll: true) }

        let listed = isCard ? RealFolder(root.appending(path: "DCIM")) : nil
        var isListed = !isCard
        var visited = 0
        for case let url as URL in enumerator {
            visited += 1
            if visited.isMultiple(of: 512), Task.isCancelled {
                found.couldNotReadAll = true
                break
            }
            // Everything below a folder comes before the next one beside it.
            if isCard, enumerator.level == 1 { isListed = listed != nil && RealFolder(url) == listed }
            let type = url.pathExtension.lowercased()
            if photosLibraryExtensions.contains(type) {
                enumerator.skipDescendants()
                continue
            }
            guard !found.holdsPhotosOrVideos,
                  SupportedFormats.unlistedExtensions.contains(type) || (!isListed && SupportedFormats.allExtensions.contains(type))
            else { continue }
            do {
                if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true { found.holdsPhotosOrVideos = true }
            } catch {
                found.couldNotReadAll = true
            }
        }
        return found
    }

    private static let photosLibraryExtensions: Set<String> = ["photoslibrary", "photolibrary", "migratedphotolibrary"]
}
