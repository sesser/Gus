import Foundation

/// A video's look (video-editing-export PRD R7 to R10; issue #369): the color
/// and tone parts of one preset, or one look-up table. A video has at most
/// one; applying a preset or a table replaces it whole (design §10.1).
///
/// Stored in the version's edit stack as one `videoLook` operation (kind
/// version 1: where the look came from and its name), followed by the photo
/// modules it sets, as a photo stores them: white balance (relative only),
/// exposure, tone, presence, tone curve, color mixer, black and white, color
/// grading and the look-up table. So the look renders through the photo
/// pipeline (`AdjustmentRenderer`) and looks on a video as on a photo (R7),
/// and the render hash, History, Duplicate and undo treat it as every other
/// edit. A build before this one refuses the stack (`VideoEdits`), so it
/// never drops or writes over a look.
public struct VideoLook: Hashable, Sendable {
    public static let kind: EditOperationKind = "videoLook"
    static let kindVersion = 1

    /// Where the look came from.
    public enum Source: String, Hashable, Sendable {
        case preset
        case lookTable
    }

    public var source: Source
    /// The preset's name when it was applied, or the table's.
    public var name: String
    /// The look's values: only `groups`, at what renders (no module turned
    /// off). Never at their defaults: such a look is no look.
    public var adjustments: Adjustments

    public init(source: Source, name: String, adjustments: Adjustments) {
        self.source = source
        self.name = name
        self.adjustments = adjustments
    }

    /// The preset groups that reach a video (R8).
    public static let groups: [Adjustments.Group] = [
        .whiteBalance, .light, .presence, .toneCurve, .colorMixer, .blackAndWhite, .colorGrade, .lookTable,
    ]

    /// The operation kinds a look stores besides its own.
    static let moduleKinds: Set<EditOperationKind> = Set(groups.flatMap(\.kinds))

    /// One table at full strength (R7).
    public static func lookTable(_ table: LookTable) -> VideoLook {
        var values = Adjustments()
        values.lookTable = table
        values.lookTable.intensity = 100
        return VideoLook(source: .lookTable, name: table.name, adjustments: values)
    }

    // MARK: From a preset

    /// A part of a preset that does not reach a video (R8, R9), named in
    /// Activity and the Look section by the inspector's own names (design §10.3).
    public enum SkippedPart: String, CaseIterable, Hashable, Sendable {
        case whiteBalanceKelvin, whiteBalanceAuto, sharpening, noiseReduction, lens, vignette, grain
    }

    /// What applying a preset to a video does: the look it gives (nil when
    /// nothing in it reaches a video) and the parts it leaves out, in
    /// `SkippedPart` order.
    public struct PresetResult: Hashable, Sendable {
        public var look: VideoLook?
        public var skipped: [SkippedPart]
        /// The preset's name, for the note.
        public var presetName: String

        /// What the app says after applying the preset to a video (design
        /// §10.3), nil when it reached the video whole: the parts it skipped,
        /// or that nothing in it applies (the video is then unchanged, R9).
        public var note: Note? {
            if look == nil { return .nothingApplies(presetName: presetName) }
            return skipped.isEmpty ? nil : .skipped(skipped)
        }
    }

    /// What applying a preset to a video left out (design §10.3), said in
    /// Activity and as a caption in the Look section.
    public enum Note: Hashable, Sendable {
        /// The look was applied without these parts.
        case skipped([SkippedPart])
        /// Nothing in the preset reaches a video: it is unchanged.
        case nothingApplies(presetName: String)

        /// Whether the note is said after the preset's write (design §10.3;
        /// video looks QA Q1). What videos skipped is said only when the look
        /// reached one of `videos` (`written` holds every version the write
        /// changed); that nothing applies, when one of them could have been
        /// changed, its edits being readable (`unchangeable` holds those this
        /// build can't change). A video whose edits can't be changed is only
        /// counted as left unchanged.
        public func isSaid(videos: some Sequence<Int64>, written: Set<Int64>, unchangeable: Set<Int64>) -> Bool {
            switch self {
            case .skipped: videos.contains { written.contains($0) }
            case .nothingApplies: videos.contains { !unchangeable.contains($0) }
            }
        }
    }

    /// The color and tone parts of `preset` (R8): white balance as on a JPEG
    /// (relative Temperature and Tint; Kelvin values and named lights are
    /// skipped, and Auto, measured on another picture, is skipped whole),
    /// Light, Presence, the tone curve, Color Mixer, Black & White, Color
    /// Grading and the look-up table at the strength the preset saved.
    /// Groups the preset carries turned off render nothing and are neither
    /// applied nor reported.
    public static func from(_ preset: AdjustmentPreset) -> PresetResult {
        let values = preset.applied(onto: Adjustments()).effective
        var look = Adjustments()
        var skipped = Set<SkippedPart>()
        for group in groups where preset.groups.contains(group) {
            for kind in group.kinds { look.copyModule(kind, from: values) }
        }
        if preset.groups.contains(.whiteBalance) {
            let balance = values.whiteBalance
            if balance.preset == .auto {
                look.whiteBalance = WhiteBalance()
                if balance != WhiteBalance() { skipped.insert(.whiteBalanceAuto) }
            } else {
                if balance.temperature != nil || balance.tint != nil || balance.preset.neutral != nil {
                    skipped.insert(.whiteBalanceKelvin)
                }
                let relative = balance.relativeTemperature != 0 || balance.relativeTint != 0
                look.whiteBalance = WhiteBalance(preset: relative ? .custom : .asShot,
                                                 relativeTemperature: balance.relativeTemperature,
                                                 relativeTint: balance.relativeTint)
            }
        }
        for group in preset.groups.subtracting(groups) where values.isModified(group) {
            switch group {
            case .sharpening: skipped.insert(.sharpening)
            case .noiseReduction: skipped.insert(.noiseReduction)
            case .vignette: skipped.insert(.vignette)
            case .grain: skipped.insert(.grain)
            case .distortion, .lensVignetting, .colorFringes, .colorAlignment: skipped.insert(.lens)
            case .whiteBalance, .light, .presence, .toneCurve, .colorMixer, .blackAndWhite, .colorGrade, .lookTable,
                 .spots:
                break
            }
        }
        let ordered = SkippedPart.allCases.filter(skipped.contains)
        guard !look.isDefault else { return PresetResult(look: nil, skipped: ordered, presetName: preset.name) }
        return PresetResult(look: VideoLook(source: .preset, name: preset.name, adjustments: look), skipped: ordered,
                            presetName: preset.name)
    }

    /// `stack` (a video's) with its look replaced by `look` (nil: removed),
    /// its trim kept (R10: a look replaces the whole look, never merges).
    /// Nil when this build can't read the stack for videos: it is left alone.
    public static func replacing(in stack: EditStack, with look: VideoLook?) -> EditStack? {
        guard var edits = VideoEdits.read(stack) else { return nil }
        edits.look = look
        return edits.editStack
    }

    /// `stack` without its look, its trim kept (Remove Look, design §10.2);
    /// nil when it has none, or this build can't read it: left alone, so a
    /// command over several videos writes only those it changes.
    public static func removing(from stack: EditStack) -> EditStack? {
        guard let edits = VideoEdits.read(stack), edits.look != nil else { return nil }
        return replacing(in: stack, with: nil)
    }

    // MARK: Stack

    enum ReadError: Error, Equatable {
        case invalid(String)
    }

    /// The `videoLook` operation's parameters.
    var headerParameters: [String: EditParameter] {
        ["source": .string(source.rawValue), "name": .string(name)]
    }

    static func header(_ parameters: [String: EditParameter]) throws(ReadError) -> (Source, String) {
        guard case .string(let raw) = parameters["source"], let source = Source(rawValue: raw) else {
            throw .invalid("no look source")
        }
        guard case .string(let name) = parameters["name"] else { throw .invalid("no look name") }
        guard Set(parameters.keys).isSubset(of: ["source", "name"]) else { throw .invalid("unknown parameter") }
        return (source, name)
    }

    /// A stored look whose own operation does not read makes the whole stack
    /// unreadable (`EditStack.decode`): it is never written over.
    static func validate(_ operation: EditOperation) throws(ReadError) {
        guard operation.kind == kind, operation.kindVersion == kindVersion else { return }
        _ = try header(operation.parameters)
    }

    /// The operations for this look: its own, then its modules.
    var operations: [EditOperation] {
        [EditOperation(kind: Self.kind, kindVersion: Self.kindVersion, parameters: headerParameters)]
            + adjustments.editStack.operations
    }
}
