import Foundation

/// A stamp the PC sends, said the way he reads a clock: "Dec 23, 4:21 AM", Pacific, never 24-hour and never UTC.
/// A bare date reads "Jan 5, 2027". Anything else is shown as it came, so a changed format is seen and not hidden.
public enum HouseClock {
    public static func said(_ stamp: String?) -> String {
        guard let s = stamp, !s.isEmpty else { return "at a time that was not sent" }
        let plain = ISO8601DateFormatter(), exact = ISO8601DateFormatter()
        exact.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = plain.date(from: s) ?? exact.date(from: s) { return pacific("MMM d, h:mm a").string(from: d) }
        if let d = pacific("yyyy-MM-dd").date(from: String(s.prefix(10))) { return pacific("MMM d, yyyy").string(from: d) }
        return s
    }

    private static func pacific(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "America/Los_Angeles"); f.dateFormat = format
        return f
    }
}
