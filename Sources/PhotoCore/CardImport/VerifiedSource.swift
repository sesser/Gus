import Foundation

/// A source file whose copy was verified, with what tells it from another file
/// at its path. Only these may be deleted from the source, and only while the
/// path still leads to the same file: a card can be swapped for another one of
/// the same name, with the same file names, while the person is asked (#398).
public struct VerifiedSource: Hashable, Sendable {
    public var url: URL
    /// As it was just before its content was read. Nil when that could not be
    /// told, so the file is never deleted.
    var facts: SourceFacts?
}

/// Size, date and volume of a file: two photos of one camera can share a path,
/// and raws of one size too, but not all of these.
///
/// Not the content: hashing again would read the whole card a second time. Not
/// the file's identifier either: on a card it changes with every mount, and two
/// cards give their files the same numbers.
struct SourceFacts: Hashable, Sendable {
    var size: Int64
    var modifiedAt: Date
    var volume: SourceVolume

    /// Nil when there is no file, or it can't be reached. Read from the path,
    /// since a `URL` can answer with values it read earlier.
    static func of(_ url: URL) -> SourceFacts? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? Int64, let modifiedAt = attributes[.modificationDate] as? Date,
              let volume = SourceVolume.of(url) else { return nil }
        return SourceFacts(size: size, modifiedAt: modifiedAt, volume: volume)
    }
}

/// Which volume is mounted where a source lies: another one with the same name
/// at the same place is not equal.
public struct SourceVolume: Hashable, Sendable {
    /// The volume's UUID, which a card keeps when it is put back. Without one,
    /// the identifier of this mount, so a card put back counts as another.
    private var identity: String

    public static func of(_ url: URL) -> SourceVolume? {
        guard let values = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.volumeUUIDStringKey, .volumeIdentifierKey])
        else { return nil }
        if let uuid = values.volumeUUIDString { return SourceVolume(identity: "uuid:\(uuid)") }
        return values.volumeIdentifier.map { SourceVolume(identity: "mount:\($0)") }
    }
}
