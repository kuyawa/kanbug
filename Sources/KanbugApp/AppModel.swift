import Foundation
import SwiftUI
import KanbugCore

struct TaskDetailSelection: Identifiable, Hashable {
    let projectPath: String
    let taskID: Int

    var id: String { "\(projectPath)#\(taskID)" }
}

enum ProjectFailure: Equatable {
    case missingDatabase(path: String)
    case unsupportedSchema(found: Int, supported: Int)
    case read(message: String)

    init(_ error: Error) {
        if let kanbugError = error as? KanbugError {
            switch kanbugError {
            case .missingDatabase(let path):
                self = .missingDatabase(path: path)
            case .unsupportedSchema(let found, let supported):
                self = .unsupportedSchema(found: found, supported: supported)
            default:
                self = .read(message: kanbugError.localizedDescription)
            }
        } else {
            self = .read(message: error.localizedDescription)
        }
    }

    var title: String {
        switch self {
        case .missingDatabase:
            return "The project database is no longer available"
        case .unsupportedSchema:
            return "This database needs a newer Kanbug"
        case .read:
            return "The latest update could not be read"
        }
    }

    var message: String {
        switch self {
        case .missingDatabase(let path):
            return "The database file at \(path) disappeared. Refresh to scan Kanbug's Application Support folder again. Kanbug does not recreate or modify databases."
        case .unsupportedSchema(let found, let supported):
            return "The database is schema version \(found); this app understands version \(supported)."
        case .read(let message):
            return message
        }
    }
}

struct ProjectPathWarning: Equatable {
    let projectUUID: String
    let storedPath: String?

    var title: String {
        storedPath == nil ? "No project folder recorded" : "Project folder not found"
    }

    var message: String {
        if let storedPath {
            return "\(storedPath) no longer exists or is not a folder. The task database is intact; Kanbug will not change this reference."
        }
        return "The database does not record a project folder. Kanbug will not guess or repair it."
    }

    var command: String {
        "kanbug --project \(projectUUID) set-path <new-folder>"
    }

    static func evaluate(meta: ProjectMeta) -> ProjectPathWarning? {
        let path = meta.projectPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let path, !path.isEmpty else {
            return ProjectPathWarning(projectUUID: meta.uuid, storedPath: nil)
        }
        guard KanbugCatalog.projectPathExists(path) else {
            return ProjectPathWarning(projectUUID: meta.uuid, storedPath: path)
        }
        return nil
    }
}

struct ProjectViewState {
    var snapshot: ProjectSnapshot?
    var failure: ProjectFailure?
    var pathWarning: ProjectPathWarning?
    var isLoading = false
    var lastAttempt: Date?
    var lastSuccess: Date?
    var subscriptionName: String?
}

final class AppModel: ObservableObject {
    @Published private(set) var projectPaths: [String]
    @Published var selectedPath: String?
    @Published var viewMode: ProjectViewMode = .board
    @Published var listFilter = TaskListFilter()
    @Published var listSort: TaskListSort = .workingFirst
    @Published var reportPeriod: ReportPeriod = .week
    @Published private(set) var states: [String: ProjectViewState] = [:]
    @Published var detailSelection: TaskDetailSelection?

    private let observer = DarwinNotificationObserver()
    private let refreshQueue = DispatchQueue(label: "net.kuyawa.kanbug.reader", qos: .userInitiated)
    private var subscriptionPaths: [String: Set<String>] = [:]
    private var pendingPaths: Set<String> = []
    private var inFlightPaths: Set<String> = []
    private var debounceItems: [String: DispatchWorkItem] = [:]
    private var recheckAfterRegistration: Set<String> = []
    private var didStart = false

    init() {
        let discovered = KanbugProject.discoveredDatabaseURLs()
            .map { $0.deletingLastPathComponent().path }
        projectPaths = discovered
        selectedPath = discovered.first

        // The old project-folder bookmark registry is no longer task storage.
        UserDefaults.standard.removeObject(forKey: "KanbugProjectBookmarks")
        UserDefaults.standard.removeObject(forKey: "KanbugProjectPaths")
    }

    deinit {
        for item in debounceItems.values {
            item.cancel()
        }
    }

    // MARK: - Lifecycle

    func start() {
        guard !didStart else { return }
        didStart = true

        _ = observer.observe(KanbugNotification.projectListName) { [weak self] in
            DispatchQueue.main.async {
                self?.rediscoverProjects()
            }
        }

        rediscoverProjects()
        if selectedPath == nil {
            selectedPath = projectPaths.first
        }
        refreshAll()
    }

    func select(_ path: String?) {
        guard selectedPath != path else { return }
        selectedPath = path
        detailSelection = nil
        if let path {
            refreshNow(path)
        }
    }

    /// App activation, wake-from-sleep, and manual refresh checkpoints.
    func refreshAll() {
        rediscoverProjects()
        for path in projectPaths {
            pendingPaths.insert(path)
            scheduleDebounced(path)
        }
    }

    func refreshSelectedNow() {
        rediscoverProjects()
        recheckPathWarnings()
        if let path = selectedPath {
            refreshNow(path)
        }
    }

    /// A folder can disappear without any database notification. The toolbar
    /// refresh checks every loaded project's recorded path (metadata only);
    /// the database is reread only for the selected project.
    private func recheckPathWarnings() {
        for (path, var state) in states {
            guard let snapshot = state.snapshot else { continue }
            let warning = ProjectPathWarning.evaluate(meta: snapshot.meta)
            guard warning != state.pathWarning else { continue }
            state.pathWarning = warning
            states[path] = state
        }
    }

    // MARK: - Project discovery

    private func rediscoverProjects() {
        let discovered = KanbugProject.discoveredDatabaseURLs()
            .map { $0.deletingLastPathComponent().path }
            .sorted()
        let oldPaths = Set(projectPaths)
        let newPaths = Set(discovered)

        for removed in oldPaths.subtracting(newPaths) {
            removeProjectState(removed)
        }

        if discovered != projectPaths {
            projectPaths = discovered
        }

        if let selectedPath, !newPaths.contains(selectedPath) {
            self.selectedPath = discovered.first
            detailSelection = nil
        } else if selectedPath == nil {
            selectedPath = discovered.first
        }

        for added in newPaths.subtracting(oldPaths) {
            pendingPaths.insert(added)
            scheduleDebounced(added)
        }
    }

    private func removeProjectState(_ path: String) {
        if let name = states[path]?.subscriptionName {
            detachSubscription(path: path, from: name)
        }
        states.removeValue(forKey: path)
        pendingPaths.remove(path)
        debounceItems[path]?.cancel()
        debounceItems.removeValue(forKey: path)
        recheckAfterRegistration.remove(path)
        if detailSelection?.projectPath == path {
            detailSelection = nil
        }
    }

    // MARK: - Reading and notifications

    private func refreshNow(_ path: String) {
        pendingPaths.insert(path)
        debounceItems[path]?.cancel()
        debounceItems.removeValue(forKey: path)
        drain(path)
    }

    private func scheduleDebounced(_ path: String) {
        debounceItems[path]?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.drain(path)
        }
        debounceItems[path] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: item)
    }

    private func drain(_ path: String) {
        guard projectPaths.contains(path), !inFlightPaths.contains(path) else { return }
        pendingPaths.remove(path)
        inFlightPaths.insert(path)

        var state = states[path] ?? ProjectViewState()
        state.isLoading = true
        state.lastAttempt = Date()
        states[path] = state

        let projectDirectory = URL(fileURLWithPath: path, isDirectory: true)
        let databaseURL = KanbugProject.databaseURL(inProjectDirectory: projectDirectory)
        refreshQueue.async { [weak self] in
            let result: Result<ProjectSnapshot, Error>
            do {
                result = .success(try KanbugReader.read(databaseURL: databaseURL))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                self?.finishRefresh(path: path, result: result)
            }
        }
    }

    private func finishRefresh(path: String, result: Result<ProjectSnapshot, Error>) {
        inFlightPaths.remove(path)
        guard projectPaths.contains(path) else { return }

        var state = states[path] ?? ProjectViewState()
        state.isLoading = false

        switch result {
        case .success(let snapshot):
            state.snapshot = snapshot
            state.failure = nil
            state.pathWarning = ProjectPathWarning.evaluate(meta: snapshot.meta)
            state.lastSuccess = Date()
            updateSubscription(path: path, snapshot: snapshot, state: &state)
        case .failure(let error):
            // Keep the last good snapshot visible when a later read fails.
            state.failure = ProjectFailure(error)
        }

        states[path] = state

        if recheckAfterRegistration.remove(path) != nil {
            // Close the gap between the UUID lookup and the notification registration.
            pendingPaths.insert(path)
        }

        if pendingPaths.contains(path) {
            drain(path)
        }
    }

    private func updateSubscription(
        path: String,
        snapshot: ProjectSnapshot,
        state: inout ProjectViewState
    ) {
        let name = KanbugNotification.name(forProjectUUID: snapshot.meta.uuid)
        if state.subscriptionName == name {
            subscriptionPaths[name, default: []].insert(path)
            return
        }

        if let oldName = state.subscriptionName {
            detachSubscription(path: path, from: oldName)
        }

        let accepted = observer.observe(name) { [weak self] in
            DispatchQueue.main.async {
                self?.receiveNotification(name: name)
            }
        }
        if accepted {
            state.subscriptionName = name
            subscriptionPaths[name, default: []].insert(path)
            recheckAfterRegistration.insert(path)
        } else {
            state.subscriptionName = nil
            state.failure = .read(
                message: "Live updates are unavailable because the notification service rejected registration. Use the refresh button after changes."
            )
        }
    }

    private func detachSubscription(path: String, from name: String) {
        guard var paths = subscriptionPaths[name] else { return }
        paths.remove(path)
        if paths.isEmpty {
            subscriptionPaths.removeValue(forKey: name)
            observer.remove(name)
        } else {
            subscriptionPaths[name] = paths
        }
    }

    private func receiveNotification(name: String) {
        guard let paths = subscriptionPaths[name] else { return }
        for path in paths where projectPaths.contains(path) {
            pendingPaths.insert(path)
            scheduleDebounced(path)
        }
    }

    // MARK: - View helpers

    func counts(for path: String) -> [TaskStatus: Int] {
        guard let tasks = states[path]?.snapshot?.tasks else { return [:] }
        var result: [TaskStatus: Int] = [:]
        for task in tasks {
            result[task.status, default: 0] += 1
        }
        return result
    }

    func displayName(for path: String) -> String {
        states[path]?.snapshot?.meta.name ?? "Project"
    }

    func task(for selection: TaskDetailSelection) -> KanbugTask? {
        states[selection.projectPath]?.snapshot?.tasks.first { $0.id == selection.taskID }
    }
}
