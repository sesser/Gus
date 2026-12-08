import AppKit
import PhotoCore
import PhotoUI

/// A camera matte kind as the Masks heading and the menus show it
/// (portrait-depth-mattes design §1, §5). Not a `MaskDetectionKind`: nothing
/// is detected or updated for it (design §2).
extension CameraMatteKind {
    var title: String {
        switch self {
        case .portrait: String(localized: "Portrait Subject", comment: "Camera data kind")
        case .skin: String(localized: "Skin", comment: "Camera data kind")
        case .hair: String(localized: "Hair", comment: "Camera data kind")
        case .teeth: String(localized: "Teeth", comment: "Camera data kind")
        case .glasses: String(localized: "Glasses", comment: "Camera data kind")
        }
    }

    /// Row icons (design §5); each exists from macOS 11 (SF Symbols' availability list).
    var symbol: String {
        switch self {
        case .portrait: "person.crop.rectangle"
        case .skin: "face.smiling"
        case .hair: "comb"
        case .teeth: "mouth"
        case .glasses: "eyeglasses"
        }
    }
}

/// What a camera matte component's row says (design §5): the file's state
/// for its kind, or Loading while the photo's list is read.
enum CameraMatteRowState: String, CaseIterable, Equatable {
    case found, empty, absent, unreadable, loading

    init(_ state: CameraMatteState) {
        self = switch state {
        case .found: .found
        case .empty: .empty
        case .absent: .absent
        case .unreadable: .unreadable
        }
    }

    /// The photo offers the kind in its menus (design §3): in the file and read.
    var isOffered: Bool { self == .found || self == .empty }

    /// The caption carries a triangle: a problem, not an empty matte (design §5).
    var isProblem: Bool { self == .absent || self == .unreadable }
}

/// The photo's camera mattes as read when it opened (design §3): each
/// kind's state, and why a kind could not be read.
struct CameraMatteSurvey: Equatable {
    var states: [CameraMatteKind: CameraMatteState]
    var failures: [CameraMatteKind: CameraMatteFailure]

    init(_ lookups: [CameraMatteKind: CameraMatteLookup]) {
        states = lookups.mapValues(\.state)
        failures = lookups.compactMapValues { if case .unreadable(let failure) = $0 { failure } else { nil } }
    }
}

/// The words of camera matte masks (design §5, §9, §10).
enum CameraMatteText {
    static let header = String(localized: "From the Camera",
                               comment: "Section header: the group of mask choices the camera recorded in the photo's file")
    static let newMaskHelp = String(localized: "New mask from the photo or from the camera's data",
                                    comment: "Tooltip of the New Mask row's detection pull-down, on a photo with camera data")
    static let addHelp = String(localized: "Add to this mask from the photo or from the camera's data",
                                comment: "Tooltip of the Add to Mask row's detection pull-down, on a photo with camera data")
    static let found = String(localized: "From the camera.", comment: "Camera mask caption: the camera's data is used")
    static let absent = String(localized: "This photo no longer has the camera data this mask uses. It selects nothing.",
                               comment: "Camera mask caption: the file no longer carries the data")
    static let unreadable = String(
        localized: "The camera data in this photo could not be read. It selects nothing. Open the photo again to try once more.",
        comment: "Camera mask caption: the data could not be read")

    static func empty(_ kind: CameraMatteKind) -> String {
        switch kind {
        case .portrait: String(localized: "The camera found no subject in this photo. It selects nothing.",
                               comment: "Camera mask caption: Portrait Subject is empty")
        case .skin: String(localized: "The camera found no skin in this photo. It selects nothing.",
                           comment: "Camera mask caption: Skin is empty")
        case .hair: String(localized: "The camera found no hair in this photo. It selects nothing.",
                           comment: "Camera mask caption: Hair is empty")
        case .teeth: String(localized: "The camera found no teeth in this photo. It selects nothing.",
                            comment: "Camera mask caption: Teeth is empty")
        case .glasses: String(localized: "The camera found no glasses in this photo. It selects nothing.",
                              comment: "Camera mask caption: Glasses is empty")
        }
    }

    /// The caption of a component in `state`; none while loading.
    static func caption(_ state: CameraMatteRowState, kind: CameraMatteKind) -> String {
        switch state {
        case .found: found
        case .empty: empty(kind)
        case .absent: absent
        case .unreadable: unreadable
        case .loading: ""
        }
    }

    static func addMaskAction(_ kind: CameraMatteKind) -> String {
        switch kind {
        case .portrait: String(localized: "Add Portrait Subject Mask", comment: "Undo action name")
        case .skin: String(localized: "Add Skin Mask", comment: "Undo action name")
        case .hair: String(localized: "Add Hair Mask", comment: "Undo action name")
        case .teeth: String(localized: "Add Teeth Mask", comment: "Undo action name")
        case .glasses: String(localized: "Add Glasses Mask", comment: "Undo action name")
        }
    }

    static func addComponentAction(_ kind: CameraMatteKind) -> String {
        switch kind {
        case .portrait: String(localized: "Add Portrait Subject to Mask", comment: "Undo action name")
        case .skin: String(localized: "Add Skin to Mask", comment: "Undo action name")
        case .hair: String(localized: "Add Hair to Mask", comment: "Undo action name")
        case .teeth: String(localized: "Add Teeth to Mask", comment: "Undo action name")
        case .glasses: String(localized: "Add Glasses to Mask", comment: "Undo action name")
        }
    }

    /// VoiceOver on adding (design §9): "Skin mask added.", with the Empty caption after it.
    static func added(_ kind: CameraMatteKind, state: CameraMatteRowState) -> String {
        let added = String(localized: "\(kind.title) mask added.", comment: "VoiceOver; the camera data kind's title")
        return state == .empty ? added + " " + empty(kind) : added
    }

    static func couldNotRead(fileName: String) -> String {
        String(localized: "Couldn't read the camera data in \(fileName).", comment: "Activity warning; the file's name follows")
    }

    /// The Activity warning's second line: why (design §7).
    static func detail(_ failure: CameraMatteFailure) -> String {
        switch failure {
        case .fileUnreadable: String(localized: "The original could not be opened.",
                                     comment: "Activity warning's detail: the camera data's file could not be opened")
        case .unsupportedFormat: String(localized: "The camera data is in a format this version can't read.",
                                        comment: "Activity warning's detail: the camera data's pixel format is unknown")
        case .damaged: String(localized: "The camera data is damaged.",
                              comment: "Activity warning's detail: the camera data's bytes don't hold together")
        }
    }
}

extension AdjustmentEditor {
    // MARK: What the photo offers

    /// The state of `kind` for the open photo: the debug script's override,
    /// else what the file said when it opened, else Loading (design §3, §5).
    func cameraMatteState(_ kind: CameraMatteKind) -> CameraMatteRowState {
        if let forced = cameraMatteOverride[kind] { return forced }
        guard let survey = cameraMatteSurvey else { return .loading }
        return survey.states[kind].map(CameraMatteRowState.init) ?? .absent
    }

    /// The kinds the open photo offers, in the fixed order (design C2, C3):
    /// none while its list is read, for a photo without camera data, or a raw.
    var availableCameraMattes: [CameraMatteKind] {
        guard state == .ready || !cameraMatteOverride.isEmpty else { return [] }
        return CameraMatteKind.allCases.filter { cameraMatteState($0).isOffered }
    }

    // MARK: Adding (design §4)

    /// A new mask from the camera's `kind`, selected, as one undo step.
    func addCameraMask(_ kind: CameraMatteKind) {
        guard canDetectMask, availableCameraMattes.contains(kind) else { return }
        // A new mask takes the photo on screen: the sharpening map ends, as for any new mask.
        endSharpeningMap()
        var values = LocalValues()
        // One visible starting value for all five kinds (design C4).
        values.exposure = 0.3
        let mask = Mask(name: kind.title, components: [MaskComponent(.cameraMatte(kind))], adjustments: values)
        guard changeMasks(CameraMatteText.addMaskAction(kind), phase: .committed, { $0.masks.append(mask) }) else { return }
        selectedMaskID = mask.id
        isBrushing = false
        isSamplingColor = false
        let state = cameraMatteState(kind)
        AccessibilityText.announce(CameraMatteText.added(kind, state: state), priority: .medium)
        if state == .found { flashOverlay(on: mask.id) }
    }

    /// The camera's `kind` added to the selected mask, as one undo step.
    func addCameraComponent(_ kind: CameraMatteKind) {
        guard canDetectComponent, availableCameraMattes.contains(kind), let id = selectedMaskID else { return }
        endSharpeningMap()
        let added = MaskComponent(.cameraMatte(kind))
        guard changeMasks(CameraMatteText.addComponentAction(kind), phase: .committed, { local in
            guard let index = local.masks.firstIndex(where: { $0.id == id }) else { return }
            local.masks[index].components.append(added)
        }) else { return }
        isBrushing = false
        isSamplingColor = false
        let state = cameraMatteState(kind)
        AccessibilityText.announce(CameraMatteText.added(kind, state: state), priority: .medium)
        if state == .found { flashOverlay(on: id) }
    }

    // MARK: Reading the photo's list

    /// Reads the open photo's camera mattes off the main actor (design §3):
    /// every kind's state, from the same store the renderer reads, so the
    /// first render finds them in memory.
    ///
    /// Leaving the photo cancels the read too, not only its result: the
    /// detached read is cancelled with this task, and the store reads and
    /// keeps nothing for it once cancelled (code review C4).
    func surveyCameraMattes(_ url: URL, versionID: Int64) {
        cameraMatteTask?.cancel()
        cameraMatteTask = Task { [weak self] in
            let read = Task.detached(priority: .userInitiated) {
                CameraMatteStore.shared.survey(url, isCancelled: { Task.isCancelled })
            }
            let lookups = await withTaskCancellationHandler { await read.value } onCancel: { read.cancel() }
            guard let self, !Task.isCancelled, item?.versionID == versionID else { return }
            cameraMatteSurvey = CameraMatteSurvey(lookups)
            reportUnreadableCameraMattes()
        }
    }

    /// Volumes came or went while a photo is open (design §6, C8; code
    /// review C1). The editor stays ready when the master's volume goes away
    /// (its decoded image is still in memory), but the renderer reads the
    /// mattes through the store, which checks the file first: the list is
    /// read again so the rows say what renders, Can't be read with its
    /// Activity warning when the file is gone, and as before when it comes
    /// back. The survey on screen stays until the new one lands (no Loading
    /// flash); the warning is still once per visit.
    func volumesChanged() {
        guard state == .ready || state == .loading, let item, let sourceURL else { return }
        surveyCameraMattes(sourceURL, versionID: item.versionID)
    }

    /// Posts one Activity warning per visit when a component uses a kind the
    /// file had but could not be read (design §7). Silent without one (§3).
    func reportUnreadableCameraMattes() {
        guard !cameraMatteWarned, let library, let item else { return }
        let used = adjustments.local.masks.lazy.flatMap(\.components).compactMap(\.shape.cameraMatte)
        guard let kind = used.first(where: { cameraMatteState($0) == .unreadable }) else { return }
        cameraMatteWarned = true
        let failure = cameraMatteSurvey?.failures[kind] ?? .fileUnreadable
        library.postActivity(CameraMatteText.couldNotRead(fileName: item.fileName) + "\n" + CameraMatteText.detail(failure),
                             action: ActivityTitle.cameraData(kind), warning: true)
    }

    /// The caption a camera matte component shows now.
    func cameraCaption(of component: MaskComponent) -> String {
        guard let kind = component.shape.cameraMatte else { return "" }
        return CameraMatteText.caption(cameraMatteState(kind), kind: kind)
    }
}
