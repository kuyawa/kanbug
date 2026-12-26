import SwiftUI
import KanbugCore

extension Color {
    /// Flat brand red matching the app icon and the white ladybug marks.
    static let kanbugIconRed = Color(
        red: 217.0 / 255.0,
        green: 45.0 / 255.0,
        blue: 32.0 / 255.0
    )
}

extension TaskStatus {
    var accent: Color {
        switch self {
        case .todo:
            return Color(nsColor: .secondaryLabelColor)
        case .working:
            return Color(nsColor: .systemBlue)
        case .needsYou:
            return Color(nsColor: .systemPurple)
        case .error:
            return Color(nsColor: .systemOrange)
        case .done:
            return Color(nsColor: .systemGreen)
        case .deferred:
            return Color(nsColor: .systemBrown)
        }
    }

    var symbolName: String {
        switch self {
        case .todo: return "circle.dashed"
        case .working: return "bolt.fill"
        case .needsYou: return "questionmark.bubble.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .done: return "checkmark.circle.fill"
        case .deferred: return "pause.circle.fill"
        }
    }
}

extension TaskKind {
    var symbolName: String {
        switch self {
        case .bug: return "ladybug.fill"
        case .feature: return "sparkles"
        case .chore: return "wrench.and.screwdriver.fill"
        }
    }
}

extension Priority {
    var accent: Color {
        switch self {
        case .critical: return Color(nsColor: .systemRed)
        case .high: return Color(nsColor: .systemOrange)
        case .normal: return Color(nsColor: .secondaryLabelColor)
        case .low: return Color(nsColor: .tertiaryLabelColor)
        }
    }
}

enum DisplayFormat {
    static func parsedDate(_ value: String) -> Date? {
        KanbugTime.date(from: value)
    }

    static func dateTime(_ value: String) -> String {
        guard let date = parsedDate(value) else { return value }
        return date.formatted(.dateTime.month(.abbreviated).day().year().hour().minute())
    }

    static func clockTime(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().second())
    }

    static func relativeDay(_ value: String) -> String {
        guard let date = parsedDate(value) else { return value }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
