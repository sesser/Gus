import Foundation

/// A server that answers a download by asking for less, or that failed in a
/// way that may pass: the import waits and asks for that photo again, and
/// stops if it still fails, instead of sending every remaining request to a
/// server that is struggling. A 500 stops it only when two photos in a row end
/// in one (issue #401; the owner's rulings of 2026-12-22).
enum RemoteBusy {
    /// 408 Request Timeout, 429 Too Many Requests, 500 Internal Server Error.
    static let statuses: Set<Int> = [408, 429, internalError]
    /// Can be about the photo (its file is missing on the server) as well as the server.
    static let internalError = 500

    /// How long a `Retry-After` header asks to wait: whole seconds, or an
    /// HTTP date (RFC 9110, §10.2.3; its obsolete date forms are not read).
    /// Nil when there is none, it can't be read or it asks for no wait. The
    /// value is the server's, so the caller bounds it (`RemoteRetryPolicy.busyWait`).
    static func retryAfter(_ header: String?, now: Date) -> Duration? {
        guard let text = header?.trimmingCharacters(in: .whitespaces), !text.isEmpty, text.utf8.count <= 64 else { return nil }
        if text.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) {
            // Too long for a number of seconds: as long as the caller allows.
            let seconds = Int64(text) ?? .max
            return seconds > 0 ? .seconds(seconds) : nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        guard let date = formatter.date(from: text) else { return nil }
        let seconds = date.timeIntervalSince(now).rounded(.up)
        return seconds > 0 ? .seconds(seconds) : nil
    }
}

extension RemoteRetryPolicy {
    /// The wait before the try after `attempt` (0 for the first), for a busy
    /// server: the policy's own, or the server's `Retry-After` when that is
    /// longer, never more than `longestBusyWait`. Nil when there are no more tries.
    func busyWait(attempt: Int, retryAfter: Duration?) -> Duration? {
        guard busyDelays.indices.contains(attempt) else { return nil }
        return max(busyDelays[attempt], min(retryAfter ?? .zero, longestBusyWait))
    }
}
