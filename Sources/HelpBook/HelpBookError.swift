import Foundation

/// Why the guide could not be turned into a Help Book. The message names the guide line
/// (`docs/USER_GUIDE.md`, one-based) so a broken guide fails the build with a place to look.
public struct HelpBookError: Error, CustomStringConvertible, Equatable {
    public let description: String

    public init(_ message: String, line: Int? = nil) {
        description = line.map { "USER_GUIDE.md:\($0): \(message)" } ?? message
    }
}
