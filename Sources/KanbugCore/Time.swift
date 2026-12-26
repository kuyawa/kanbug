import Foundation

public enum KanbugTime {
    public static func now() -> String {
        formatter().string(from: Date())
    }

    public static func date(from string: String) -> Date? {
        formatter().date(from: string)
    }

    private static func formatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }
}
