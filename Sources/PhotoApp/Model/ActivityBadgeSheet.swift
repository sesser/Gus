#if DEBUG_SCRIPT
import AppKit
import PhotoCore
import SwiftUI

/// The debug script's drawing of the Activity item's resting label in every
/// state (`activity badge <path>`): a snapshot of the window leaves the
/// toolbar's glass blank (CLAUDE.md), so the badge is drawn from its own view.
/// A sheet per appearance: `<path>` with `-light` and `-dark` before its extension.
@MainActor
enum ActivityBadgeSheet {
    static func write(to url: URL) {
        let states: [(String, ActivityLog.Badge)] = [
            ("rest", .none), ("1", .count(1)), ("12", .count(12)), ("20", .count(20)), ("warning", .warning(unread: 3)),
        ]
        for (name, scheme) in [("light", ColorScheme.light), ("dark", .dark)] {
            let sheet = HStack(spacing: 24) {
                ForEach(states, id: \.0) { _, badge in
                    ActivityRestLabel(badge: badge)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
            }
            .padding(16)
            .background(scheme == .dark ? Color.black : Color.white)
            .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 4
            guard let image = renderer.cgImage else {
                print("debug-script: activity badge could not draw")
                return
            }
            let target = url.deletingPathExtension().path + "-\(name).png"
            let rep = NSBitmapImageRep(cgImage: image)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: target))
                print("debug-script: activity badge wrote \(target)")
            }
        }
    }
}
#endif
