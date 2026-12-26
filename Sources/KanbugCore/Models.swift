import Foundation

public enum TaskStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case todo
    case working
    case needsYou = "needs_you"
    case error
    case done
    case deferred

    public var columnTitle: String {
        switch self {
        case .todo: return "TODO"
        case .working: return "WORKING"
        case .needsYou: return "NEEDS YOU"
        case .error: return "ERROR"
        case .done: return "DONE"
        case .deferred: return "DEFERRED"
        }
    }

    public var displayName: String {
        switch self {
        case .todo: return "Todo"
        case .working: return "Working"
        case .needsYou: return "Needs you"
        case .error: return "Error"
        case .done: return "Done"
        case .deferred: return "Deferred"
        }
    }
}

public enum TaskKind: String, Codable, CaseIterable, Hashable, Sendable {
    case bug
    case feature
    case chore

    public var displayName: String {
        rawValue.capitalized
    }
}

public enum Release: String, Codable, CaseIterable, Hashable, Sendable {
    case v1
    case v2

    public var displayName: String {
        rawValue.uppercased()
    }
}

public enum Priority: String, Codable, CaseIterable, Hashable, Sendable {
    case critical
    case high
    case normal
    case low

    public var displayName: String {
        rawValue.capitalized
    }

    public var sortRank: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

public enum QuestionState: String, Codable, Hashable, Sendable {
    case open
    case answered
    case withdrawn
}

public enum NoteKind: String, CaseIterable, Sendable {
    case note
    case error
}

public struct KanbugAnswer: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let questionID: Int
    public let body: String
    public let author: String
    public let createdAt: String

    public init(id: Int, questionID: Int, body: String, author: String, createdAt: String) {
        self.id = id
        self.questionID = questionID
        self.body = body
        self.author = author
        self.createdAt = createdAt
    }
}

public struct KanbugQuestion: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let taskID: Int
    public let prompt: String
    public let blocking: Bool
    public let createdAt: String
    public let withdrawnAt: String?
    public let answer: KanbugAnswer?

    public init(
        id: Int,
        taskID: Int,
        prompt: String,
        blocking: Bool,
        createdAt: String,
        withdrawnAt: String?,
        answer: KanbugAnswer?
    ) {
        self.id = id
        self.taskID = taskID
        self.prompt = prompt
        self.blocking = blocking
        self.createdAt = createdAt
        self.withdrawnAt = withdrawnAt
        self.answer = answer
    }

    public var key: String { "Q-\(id)" }

    public var state: QuestionState {
        if answer != nil { return .answered }
        if withdrawnAt != nil { return .withdrawn }
        return .open
    }
}

public struct KanbugEvent: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let taskID: Int
    public let type: String
    public let message: String
    public let dataJSON: String
    public let actor: String
    public let createdAt: String

    public init(
        id: Int,
        taskID: Int,
        type: String,
        message: String,
        dataJSON: String,
        actor: String,
        createdAt: String
    ) {
        self.id = id
        self.taskID = taskID
        self.type = type
        self.message = message
        self.dataJSON = dataJSON
        self.actor = actor
        self.createdAt = createdAt
    }
}

public struct KanbugTask: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let key: String
    public let kind: TaskKind
    public let title: String
    public let status: TaskStatus
    public let release: Release?
    public let priority: Priority
    public let body: String
    public let createdAt: String
    public let updatedAt: String
    public let completedAt: String?
    public let questions: [KanbugQuestion]
    public let events: [KanbugEvent]

    public init(
        id: Int,
        key: String,
        kind: TaskKind,
        title: String,
        status: TaskStatus,
        release: Release?,
        priority: Priority,
        body: String,
        createdAt: String,
        updatedAt: String,
        completedAt: String?,
        questions: [KanbugQuestion],
        events: [KanbugEvent]
    ) {
        self.id = id
        self.key = key
        self.kind = kind
        self.title = title
        self.status = status
        self.release = release
        self.priority = priority
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.questions = questions
        self.events = events
    }

    public var openQuestions: [KanbugQuestion] {
        questions.filter { $0.state == .open }
    }

    public var openBlockingQuestions: [KanbugQuestion] {
        openQuestions.filter(\.blocking)
    }

    public var lastErrorEvent: KanbugEvent? {
        events.last(where: { $0.type == "task.error" })
    }
}

public struct ProjectMeta: Codable, Hashable, Sendable {
    public let uuid: String
    public let name: String
    public let keyPrefix: String
    public let createdAt: String
    public let projectPath: String?

    public init(
        uuid: String,
        name: String,
        keyPrefix: String,
        createdAt: String,
        projectPath: String? = nil
    ) {
        self.uuid = uuid
        self.name = name
        self.keyPrefix = keyPrefix
        self.createdAt = createdAt
        self.projectPath = projectPath
    }
}

public struct ProjectSnapshot: Codable, Hashable, Sendable {
    public let schemaVersion: Int
    public let meta: ProjectMeta
    public let tasks: [KanbugTask]

    public init(schemaVersion: Int, meta: ProjectMeta, tasks: [KanbugTask]) {
        self.schemaVersion = schemaVersion
        self.meta = meta
        self.tasks = tasks
    }

    public func tasks(with status: TaskStatus) -> [KanbugTask] {
        tasks.filter { $0.status == status }
    }
}

public struct NewTask: Sendable {
    public var title: String
    public var kind: TaskKind
    public var status: TaskStatus
    public var release: Release?
    public var priority: Priority
    public var body: String
    public var actor: String

    public init(
        title: String,
        kind: TaskKind = .chore,
        status: TaskStatus = .todo,
        release: Release? = nil,
        priority: Priority = .normal,
        body: String = "",
        actor: String = "agent"
    ) {
        self.title = title
        self.kind = kind
        self.status = status
        self.release = release
        self.priority = priority
        self.body = body
        self.actor = actor
    }
}
