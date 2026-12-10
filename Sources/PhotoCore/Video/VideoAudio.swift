import Foundation

/// A video's sound (video-editing-export PRD R3 to R6; issue #370): whether
/// the original sound plays and how loud, and at most one added file with
/// its own level. Keep, remove, replace and mix are what the two give
/// (design §11):
///
/// | Original sound | Added file | Result  |
/// |----------------|------------|---------|
/// | on             | none       | keep    |
/// | off            | none       | remove  |
/// | off            | yes        | replace |
/// | on             | yes        | mix     |
///
/// "The original sound" is every enabled audio track of the clip, mixed, as
/// QuickTime Player plays it and as a video with no audio edit has always
/// exported (issue #368): a clip with several enabled tracks has them all at
/// the one Original level; disabled tracks (another language, a phone's
/// alternate spatial track) are never heard. The added file is a copy in the
/// library (`AudioFileStore`), named by its content, so moving or ejecting
/// the file it came from changes nothing (R6). It starts at the in point and
/// stops at the out point; a shorter file leaves the rest without it (R5).
///
/// Stored in the version's edit stack as one `videoAudio` operation (kind
/// version 1), only when it differs from the original sound at full level
/// with no file, so a video without an audio edit keeps the stack it had.
/// Levels are whole percents. A build before this one refuses a stack with
/// the operation as a whole (its `VideoEdits` does not know the kind), so it
/// never drops or writes over it.
public struct VideoAudio: Hashable, Sendable {
    public static let kind: EditOperationKind = "videoAudio"
    static let kindVersion = 1

    /// Levels are 0 … 100 %.
    public static let levels: ClosedRange<Int> = 0...100

    /// The added file: the library's copy, the name it had, and its level.
    public struct AddedFile: Hashable, Sendable {
        /// The copy in `AudioFileStore`: its content's SHA-256, then its
        /// file extension ("…e3b0.m4a").
        public var identifier: String
        /// The file's name when it was added, as the inspector shows it.
        public var name: String
        /// 0 … 100 %.
        public var volume: Int

        public init(identifier: String, name: String, volume: Int = 100) {
            self.identifier = identifier
            self.name = name
            self.volume = VideoAudio.clamped(volume)
        }

        /// The level as a gain, 0 … 1.
        public var gain: Float { Float(volume) / 100 }
    }

    /// The original sound plays (R3).
    public var keepsOriginal: Bool
    /// 0 … 100 %; kept while the original is off, so turning it on again
    /// gives back its level.
    public var originalVolume: Int
    /// The added file (R4), or none.
    public var added: AddedFile?

    public init(keepsOriginal: Bool = true, originalVolume: Int = 100, added: AddedFile? = nil) {
        self.keepsOriginal = keepsOriginal
        self.originalVolume = Self.clamped(originalVolume)
        self.added = added
    }

    /// The original sound at full level, nothing added: no edit.
    public static let original = VideoAudio()

    public var isDefault: Bool { self == .original }

    /// The original's level as a gain, 0 … 1.
    public var originalGain: Float { Float(originalVolume) / 100 }

    /// What the two controls give (design §11's table).
    public enum Result: String, Hashable, Sendable {
        case keep, remove, replace, mix
    }

    public var result: Result {
        switch (keepsOriginal, added != nil) {
        case (true, false): .keep
        case (false, false): .remove
        case (false, true): .replace
        case (true, true): .mix
        }
    }

    /// `file` added, or put in place of the one there, at full level.
    /// Original Sound and its level stay as the person left them (design
    /// review R10, replacing §11's "original stays on"): on an untouched
    /// video that is on at 100 %, so a new file mixes; with the original
    /// unchecked, the file replaces it.
    public func adding(_ file: AddedFile) -> VideoAudio {
        var changed = self
        var file = file
        file.volume = 100
        changed.added = file
        return changed
    }

    static func clamped(_ volume: Int) -> Int {
        min(max(volume, levels.lowerBound), levels.upperBound)
    }

    // MARK: Stack

    enum ReadError: Error, Equatable {
        case invalid(String)
    }

    init(parameters: [String: EditParameter]) throws(ReadError) {
        func level(_ key: String) throws(ReadError) -> Int? {
            guard let value = parameters[key] else { return nil }
            guard case .number(let number) = value, number.isFinite, number.rounded() == number,
                  Double(Self.levels.lowerBound) <= number, number <= Double(Self.levels.upperBound) else {
                throw .invalid("\(key) is not a whole percent")
            }
            return Int(number)
        }
        guard case .bool(let keeps) = parameters["original"] else { throw .invalid("no original") }
        keepsOriginal = keeps
        originalVolume = try level("originalVolume") ?? 100
        switch (parameters["file"], parameters["fileName"]) {
        case (nil, nil):
            guard parameters["fileVolume"] == nil else { throw .invalid("a level without a file") }
            added = nil
        case (.string(let identifier)?, .string(let name)?):
            guard AudioFileStore.isValid(identifier) else { throw .invalid("not a library copy") }
            added = AddedFile(identifier: identifier, name: name, volume: try level("fileVolume") ?? 100)
        default:
            throw .invalid("a file without its name")
        }
        let known: Set<String> = ["original", "originalVolume", "file", "fileName", "fileVolume"]
        guard parameters.keys.allSatisfy(known.contains) else { throw .invalid("unknown parameter") }
    }

    var parameters: [String: EditParameter] {
        var values: [String: EditParameter] = [
            "original": .bool(keepsOriginal),
            "originalVolume": .number(Double(originalVolume)),
        ]
        if let added {
            values["file"] = .string(added.identifier)
            values["fileName"] = .string(added.name)
            values["fileVolume"] = .number(Double(added.volume))
        }
        return values
    }

    var operation: EditOperation {
        EditOperation(kind: Self.kind, kindVersion: Self.kindVersion, parameters: parameters)
    }

    /// A stored sound that does not read makes the whole stack unreadable
    /// (`EditStack.decode`): it is never written over.
    static func validate(_ operation: EditOperation) throws(ReadError) {
        guard operation.kind == kind, operation.kindVersion == kindVersion else { return }
        _ = try VideoAudio(parameters: operation.parameters)
    }
}
