import Foundation

public enum KanbugError: Error, LocalizedError, Equatable, Sendable {
    case missingDatabase(String)
    case unsupportedSchema(found: Int, supported: Int)
    case invalidInput(String)
    case notFound(String)
    case invalidTransition(String)
    case database(String)

    public var errorDescription: String? {
        switch self {
        case .missingDatabase(let path):
            return "No Kanbug database found at \(path). Run `kanbug init` in that project first."
        case .unsupportedSchema(let found, let supported):
            return "Database schema version \(found) is not supported by this build (expected \(supported))."
        case .invalidInput(let message):
            return message
        case .notFound(let message):
            return message
        case .invalidTransition(let message):
            return message
        case .database(let message):
            return message
        }
    }
}
