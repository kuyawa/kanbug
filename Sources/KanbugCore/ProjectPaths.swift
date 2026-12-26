import Foundation
import Darwin

public enum KanbugProject {
    public static let databaseFileName = "kanbug.sqlite"
    public static let bundleIdentifier = "net.kuyawa.kanbug"
    public static let storageDirectoryName = "Kanbug"
    public static let projectsDirectoryName = "Projects"
    public static let storageRootEnvironmentKey = "KANBUG_STORAGE_ROOT"
    public static let directoryNameUUIDLength = 8
    public static let maximumDirectorySlugLength = 48

    public static func standardizedURL(for path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
    }

    public static func canonicalURL(for url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    /// `homeDirectoryForCurrentUser` is the sandbox container's Data directory
    /// inside the app. The application container path starts at the account's
    /// real home, so the app and CLI both need this value.
    public static let userHomeDirectoryURL: URL = {
        if let passwd = getpwuid(getuid()), let directory = passwd.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }()

    /// `/private/tmp` and `/tmp` (and `/private/var` and `/var`) name the
    /// same folder, but Foundation does not always collapse them once a path
    /// has disappeared. Compare project paths using this stable form.
    public static func comparisonPath(for path: String) -> String {
        let standardized = standardizedURL(for: path).path
        for root in ["/private/tmp", "/private/var"]
        where standardized == root || standardized.hasPrefix(root + "/") {
            return String(standardized.dropFirst("/private".count))
        }
        return standardized
    }

    /// The sandbox container's Application Support directory for Kanbug.
    /// The non-sandboxed CLI computes the same path from the bundle identifier.
    public static var defaultStorageRootURL: URL {
        userHomeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(storageDirectoryName, isDirectory: true)
    }

    /// `KANBUG_STORAGE_ROOT` is a test seam. In normal use this is the app's
    /// Application Support directory inside its sandbox container.
    public static var storageRootURL: URL {
        if let override = ProcessInfo.processInfo.environment[storageRootEnvironmentKey],
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return standardizedURL(for: override)
        }
        return defaultStorageRootURL
    }

    public static var projectsDirectoryURL: URL {
        storageRootURL.appendingPathComponent(projectsDirectoryName, isDirectory: true)
    }

    /// A Finder-friendly directory name: lowercase alphanumeric project slug,
    /// then a hyphen and the first eight characters of the stable project UUID.
    public static func directoryName(projectName: String, uuid: String) -> String {
        let slug = directorySlug(for: projectName)
        let compactUUID = uuid.lowercased().replacingOccurrences(of: "-", with: "")
        let suffix = String(compactUUID.prefix(directoryNameUUIDLength))
        return "\(slug)-\(suffix)"
    }

    public static func directorySlug(for projectName: String) -> String {
        let folded = projectName.folding(
            options: [.diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let scalars = folded.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }
        let slug = String(
            String.UnicodeScalarView(scalars.prefix(maximumDirectorySlugLength))
        )
        return slug.isEmpty ? "project" : slug
    }

    public static func projectDirectoryURL(projectName: String, uuid: String) -> URL {
        projectsDirectoryURL
            .appendingPathComponent(
                directoryName(projectName: projectName, uuid: uuid),
                isDirectory: true
            )
    }

    public static func databaseURL(projectName: String, uuid: String) -> URL {
        projectDirectoryURL(projectName: projectName, uuid: uuid)
            .appendingPathComponent(databaseFileName, isDirectory: false)
    }

    /// The pre-readable-name layout, still used only to find databases that
    /// need migrating.
    public static func legacyProjectDirectoryURL(forUUID uuid: String) -> URL {
        projectsDirectoryURL.appendingPathComponent(uuid.lowercased(), isDirectory: true)
    }

    public static func legacyDatabaseURL(forUUID uuid: String) -> URL {
        legacyProjectDirectoryURL(forUUID: uuid)
            .appendingPathComponent(databaseFileName, isDirectory: false)
    }

    public static func databaseURL(inProjectDirectory directory: URL) -> URL {
        directory.appendingPathComponent(databaseFileName, isDirectory: false)
    }

    public static func discoveredDatabaseURLs() -> [URL] {
        let fileManager = FileManager.default
        guard let children = try? fileManager.contentsOfDirectory(
            at: projectsDirectoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return children
            .compactMap { directory -> URL? in
                var isDirectory: ObjCBool = false
                guard
                    fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
                    isDirectory.boolValue
                else {
                    return nil
                }
                let databaseURL = self.databaseURL(inProjectDirectory: directory)
                return fileManager.fileExists(atPath: databaseURL.path) ? databaseURL : nil
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public static func ensureStorageDirectories() throws {
        do {
            try FileManager.default.createDirectory(
                at: projectsDirectoryURL,
                withIntermediateDirectories: true
            )
        } catch {
            throw KanbugError.database(
                "Could not create Kanbug's Application Support folder: \(error.localizedDescription)"
            )
        }
    }
}
