import Foundation

/// Whether this build holds `--debug-script` (issue #402). Release bundles
/// (`RELEASE_BUNDLE=1`, see Package.swift) are built without the
/// `DEBUG_SCRIPT` condition: the commands, the fake Immich server and the fake
/// Photos library are not in them, and a launch that asks for a script is
/// refused before it opens a library or shows a window.
///
/// `Scripts/package-release.sh` tells a release executable by `refusalMessage`
/// being in it and the script's own output lines not being in it, so keep the
/// two in step.
public enum DebugScriptAvailability {
    public static var isBuiltIn: Bool {
#if DEBUG_SCRIPT
        true
#else
        false
#endif
    }

    /// The line on standard error. Not localized: it is for whoever started
    /// the process from a shell or script.
    public static let refusalMessage = "This build has no debug script (--debug-script). Nothing was opened; quitting."

    /// The exit status of a refused launch: the one the script gives an
    /// unknown command (`sysexits.h`, 64).
    public static let exitStatus: Int32 = EX_USAGE

    /// The line to refuse the launch with, or nil when it may go on.
    public static func refusal(options: LaunchOptions, isBuiltIn: Bool = isBuiltIn) -> String? {
        options.namesDebugScript && !isBuiltIn ? refusalMessage : nil
    }

    /// Writes the refusal to standard error and ends the process. Call it
    /// first in an app's `main`.
    public static func refuseLaunchIfNeeded(options: LaunchOptions = .current) {
        guard let line = refusal(options: options) else { return }
        FileHandle.standardError.write(Data((line + "\n").utf8))
        exit(exitStatus)
    }
}
