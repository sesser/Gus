import Foundation

/// In and out points as the inspector shows them (video-editing-export
/// design §5): `m:ss.ff`, `ff` hundredths of a second, and `h:mm:ss.ff` past
/// an hour. Digits only, so no localization is needed beyond the separators
/// the design fixes.
public enum VideoTimeText {
    public static func text(_ seconds: Double) -> String {
        let hundredths = Int((max(0, seconds.isFinite ? seconds : 0) * 100).rounded())
        let (hours, minutes, secs, fraction) = (hundredths / 360_000, hundredths / 6_000 % 60, hundredths / 100 % 60,
                                                hundredths % 100)
        return hours > 0 ? String(format: "%d:%02d:%02d.%02d", hours, minutes, secs, fraction)
            : String(format: "%d:%02d.%02d", minutes, secs, fraction)
    }
}
