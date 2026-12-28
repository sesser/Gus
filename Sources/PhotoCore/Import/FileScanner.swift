import Foundation

/// File types the importer picks up, by extension.
public enum SupportedFormats {
    public static let rawExtensions: Set<String> = ["cr3", "cr2", "nef", "arw", "dng", "raf", "orf", "rw2"]
    public static let bitmapExtensions: Set<String> = ["jpg", "jpeg", "heic", "heif", "tif", "tiff", "png"]
    public static let photoExtensions = rawExtensions.union(bitmapExtensions)
    /// Containers AVFoundation plays; videos are catalogued and played, not edited.
    public static let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]
    public static let allExtensions = photoExtensions.union(videoExtensions)
    /// Photo and video formats of cameras that no import lists. An import with
    /// a backup folder says when its source holds some (`UnlistedFiles`); the
    /// list is never complete, so finding none proves nothing.
    static let unlistedExtensions: Set<String> = [
        "pef", "srw", "x3f", "3fr", "fff", "iiq", "rwl", "nrw", "srf", "sr2", "kdc", "dcr", "mrw", "erf", "mef", "mos", "gpr",
        "insp", "hif", "mts", "m2ts", "avi", "mxf", "braw", "crm", "r3d", "insv",
    ]

    public static func isSupported(_ url: URL, includingVideos: Bool = true) -> Bool {
        (includingVideos ? allExtensions : photoExtensions).contains(url.pathExtension.lowercased())
    }

    public static func isRaw(pathExtension: String) -> Bool {
        rawExtensions.contains(pathExtension.lowercased())
    }
}

/// The broad file type of a master, as shown on grid badges.
public enum FileKind: String, Hashable, Sendable, CaseIterable {
    case raw
    case jpeg
    case heic
    case tiff
    case png
    case video

    public init?(pathExtension: String) {
        let ext = pathExtension.lowercased()
        if SupportedFormats.rawExtensions.contains(ext) {
            self = .raw
            return
        }
        if SupportedFormats.videoExtensions.contains(ext) {
            self = .video
            return
        }
        switch ext {
        case "jpg", "jpeg": self = .jpeg
        case "heic", "heif": self = .heic
        case "tif", "tiff": self = .tiff
        case "png": self = .png
        default: return nil
        }
    }
}

/// A candidate master found on disk.
public struct ScannedFile: Hashable, Sendable {
    public var url: URL
    public var fileSize: Int64
    public var modifiedAt: Date
    /// Mount point of the volume holding the file.
    public var volumeURL: URL
}

/// What a folder holds, and what of it could not be read.
public struct FileScan: Sendable {
    /// Sorted by path.
    public var files: [ScannedFile] = []
    /// Folders that can't be listed and supported files that can't be looked
    /// at, with the system's reason: whatever they hold is not in `files`.
    public var unreadable: [ImportFailure] = []
}

/// Recursively lists supported image files under a folder. Hidden files and the
/// contents of packages (bundles, libraries of other apps) are skipped.
public enum FileScanner {
    static let resourceKeys: [URLResourceKey] = [
        .isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .volumeURLKey,
    ]

    /// Checks for cancellation as it goes. Goes on past folders it can't read
    /// and says which; throws when `root` itself is one.
    public static func scan(_ root: URL, includingVideos: Bool = true) throws -> FileScan {
        let root = root.resolvingSymlinksInPath()
        _ = try FileManager.default.contentsOfDirectory(atPath: root.path)
        var scan = FileScan()
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, error in
                scan.unreadable.append(failure(url, error))
                return true
            }
        ) else { throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: root]) }

        var visited = 0
        for case let url as URL in enumerator {
            visited += 1
            if visited.isMultiple(of: 512) { try Task.checkCancellation() }
            guard SupportedFormats.isSupported(url, includingVideos: includingVideos) else { continue }
            let values: URLResourceValues
            do {
                values = try url.resourceValues(forKeys: Set(resourceKeys))
            } catch {
                scan.unreadable.append(failure(url, error))
                continue
            }
            guard values.isRegularFile == true, let volumeURL = values.volume else { continue }
            scan.files.append(ScannedFile(url: url, fileSize: Int64(values.fileSize ?? 0),
                                          modifiedAt: values.contentModificationDate ?? .distantPast,
                                          volumeURL: volumeURL))
        }
        try Task.checkCancellation()
        scan.files.sort { $0.url.path < $1.url.path }
        scan.unreadable.sort { $0.path < $1.path }
        return scan
    }

    /// The path spelled as the resolved root's is: the enumerator adds the
    /// `/private` that `resolvingSymlinksInPath` leaves off (`/var`, `/tmp`).
    private static func failure(_ url: URL, _ error: any Error) -> ImportFailure {
        ImportFailure(path: url.resolvingSymlinksInPath().path, reason: error.localizedDescription)
    }
}
