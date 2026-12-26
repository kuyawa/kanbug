import Foundation

/// Sort orders for the task list. The default keeps active work at the top
/// while the remaining tasks follow newest-created-first.
public enum TaskListSort: String, CaseIterable, Identifiable, Sendable {
    case workingFirst
    case state
    case created
    case updated
    case type
    case priority
    case unsorted

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .workingFirst: return "Working first"
        case .state: return "State"
        case .created: return "Newest created"
        case .updated: return "Recently updated"
        case .type: return "Type"
        case .priority: return "Priority"
        case .unsorted: return "Unsorted"
        }
    }

    public var detail: String {
        switch self {
        case .workingFirst:
            return "Working tasks first, then newest created."
        case .state:
            return "Working, needs you, error, todo, done, deferred."
        case .created:
            return "Newest created first."
        case .updated:
            return "Most recently updated first."
        case .type:
            return "Bug, feature, chore; newest created within each type."
        case .priority:
            return "Critical, high, normal, low; newest created within each priority."
        case .unsorted:
            return "Original task order (lowest ID first)."
        }
    }

    public func sorted(_ tasks: [KanbugTask]) -> [KanbugTask] {
        switch self {
        case .workingFirst:
            return tasks.sorted { lhs, rhs in
                let lhsIsWorking = lhs.status == .working
                let rhsIsWorking = rhs.status == .working
                if lhsIsWorking != rhsIsWorking {
                    return lhsIsWorking
                }
                return Self.newestCreatedFirst(lhs, rhs)
            }
        case .state:
            let stateOrder: [TaskStatus] = [.working, .needsYou, .error, .todo, .done, .deferred]
            return tasks.sorted { lhs, rhs in
                let lhsRank = stateOrder.firstIndex(of: lhs.status) ?? stateOrder.count
                let rhsRank = stateOrder.firstIndex(of: rhs.status) ?? stateOrder.count
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                return Self.newestCreatedFirst(lhs, rhs)
            }
        case .created:
            return tasks.sorted(by: Self.newestCreatedFirst)
        case .updated:
            return tasks.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.id > rhs.id
            }
        case .type:
            return tasks.sorted { lhs, rhs in
                let lhsRank = TaskKind.allCases.firstIndex(of: lhs.kind) ?? TaskKind.allCases.count
                let rhsRank = TaskKind.allCases.firstIndex(of: rhs.kind) ?? TaskKind.allCases.count
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                return Self.newestCreatedFirst(lhs, rhs)
            }
        case .priority:
            return tasks.sorted { lhs, rhs in
                if lhs.priority.sortRank != rhs.priority.sortRank {
                    return lhs.priority.sortRank < rhs.priority.sortRank
                }
                return Self.newestCreatedFirst(lhs, rhs)
            }
        case .unsorted:
            return tasks.sorted { $0.id < $1.id }
        }
    }

    private static func newestCreatedFirst(_ lhs: KanbugTask, _ rhs: KanbugTask) -> Bool {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }
        return lhs.id > rhs.id
    }
}

public struct TaskListFilter: Equatable, Sendable {
    public var status: TaskStatus?
    public var kind: TaskKind?

    public init(status: TaskStatus? = nil, kind: TaskKind? = nil) {
        self.status = status
        self.kind = kind
    }

    public var isActive: Bool {
        status != nil || kind != nil
    }

    public func matches(_ task: KanbugTask) -> Bool {
        if let status, task.status != status {
            return false
        }
        if let kind, task.kind != kind {
            return false
        }
        return true
    }

    public func filtered(_ tasks: [KanbugTask]) -> [KanbugTask] {
        tasks.filter(matches)
    }

    public mutating func reset() {
        status = nil
        kind = nil
    }
}

public extension Array where Element == KanbugTask {
    func listResults(filter: TaskListFilter, sort: TaskListSort) -> [KanbugTask] {
        sort.sorted(filter.filtered(self))
    }
}
