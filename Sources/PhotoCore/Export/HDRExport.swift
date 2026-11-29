import Foundation

/// When an export may write HDR (issue #286, R1, R7): the Include HDR
/// setting (`ExportSettings.hdr`) is offered on macOS 26 or later, where HDR
/// editing is; it applies to JPEG in sRGB or Display P3. Elsewhere the stored
/// value is kept and counts as off: the export writes SDR files (RI-2, RI-3).
///
/// A photo is written in HDR when the export writes HDR and the photo's own
/// HDR choice is on (`EditStack.hdrChoice`, issue #282).
public enum HDRExportRule {
    /// What rules HDR out for these settings (design §4): the caption under
    /// the check box says what to choose.
    public enum Unavailable: String, Sendable, Hashable, CaseIterable {
        /// TIFF with sRGB or Display P3: choose JPEG.
        case format
        /// JPEG with Adobe RGB or ProPhoto RGB: choose sRGB or Display P3.
        case colorSpace
        /// TIFF with Adobe RGB or ProPhoto RGB: choose JPEG and sRGB or Display P3.
        case formatAndColorSpace
    }

    public enum Availability: Sendable, Hashable {
        /// HDR can be written with these settings.
        case available
        /// The format or color space rules it out; the setting keeps its value.
        case unavailable(Unavailable)
        /// Before macOS 26: no setting is offered, and a stored "on" counts as off.
        case notOffered
    }

    /// Whether this Mac offers Include HDR: the gain map is written with calls
    /// of macOS 26 (`ExportRenderer.gainMapSource`), the same limit as HDR
    /// editing.
    public static var isOffered: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    /// Whether `settings` allow HDR, whatever their `hdr` value. `offered`:
    /// this Mac's answer (`isOffered`), passed in by tests.
    public static func availability(_ settings: ExportSettings, offered: Bool = isOffered) -> Availability {
        guard offered else { return .notOffered }
        let formatOK = settings.format == .jpeg
        let spaceOK = settings.colorSpace == .sRGB || settings.colorSpace == .displayP3
        switch (formatOK, spaceOK) {
        case (true, true): return .available
        case (false, true): return .unavailable(.format)
        case (true, false): return .unavailable(.colorSpace)
        case (false, false): return .unavailable(.formatAndColorSpace)
        }
    }

    /// Whether an export with `settings` writes photos with HDR on in HDR:
    /// the setting on and available.
    public static func writesHDR(_ settings: ExportSettings, offered: Bool = isOffered) -> Bool {
        settings.hdr && availability(settings, offered: offered) == .available
    }

    /// Why an export with the setting on writes SDR files, or nil when it
    /// writes HDR or the setting is off (`photocli export`'s `hdr` object, AC7).
    public static func sdrReason(_ settings: ExportSettings, offered: Bool = isOffered) -> String? {
        guard settings.hdr else { return nil }
        switch availability(settings, offered: offered) {
        case .available: return nil
        case .unavailable(let reason): return reason.rawValue
        case .notOffered: return "system"
        }
    }
}

/// The Export sheet's line about HDR (issue #286, R10, design §5.1): what
/// the export will do with the photos whose HDR choice is on. The counts are
/// the plan, from the frozen photos and the settings (RI-4). The words are
/// the app's (`HDRText`).
public enum HDRExportNotice: Sendable, Hashable {
    /// No line.
    case none
    /// "‹n› photos have HDR on. This export is SDR." (information).
    case exportIsSDR(hdrPhotos: Int)
    /// "‹n› photos will be written in HDR, ‹m› in SDR.", or with m = 0
    /// "‹n› photos will be written in HDR." (information).
    case willWrite(hdr: Int, sdr: Int)
    /// "‹m› photos will be written in SDR. None has HDR on." (information).
    case noneHasHDR(sdr: Int)
    /// "‹n› photos have HDR on. This export is SDR." and what to choose
    /// (a warning: HDR was asked for and won't be written).
    case unavailable(hdrPhotos: Int, HDRExportRule.Unavailable)

    /// `photos`: the photos exported (videos left out); `hdrPhotos`: those of
    /// them whose HDR choice is on (`ExportTargets.hdrCount`).
    public init(settings: ExportSettings, photos: Int, hdrPhotos: Int, offered: Bool = HDRExportRule.isOffered) {
        let hdrPhotos = min(max(hdrPhotos, 0), max(photos, 0))
        let sdrPhotos = max(photos, 0) - hdrPhotos
        let availability = HDRExportRule.availability(settings, offered: offered)
        guard settings.hdr, availability != .notOffered else {
            self = hdrPhotos > 0 ? .exportIsSDR(hdrPhotos: hdrPhotos) : .none
            return
        }
        switch availability {
        case .available:
            if hdrPhotos > 0 {
                self = .willWrite(hdr: hdrPhotos, sdr: sdrPhotos)
            } else {
                self = sdrPhotos > 0 ? .noneHasHDR(sdr: sdrPhotos) : .none
            }
        case .unavailable(let reason):
            self = hdrPhotos > 0 ? .unavailable(hdrPhotos: hdrPhotos, reason) : .none
        case .notOffered:
            self = .none
        }
    }

    /// The triangle, not the information mark (design §5.1).
    public var isWarning: Bool {
        if case .unavailable = self { return true }
        return false
    }
}
