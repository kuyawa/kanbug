import Foundation
import KanbugCore

private enum CLIError: Error {
    case usage(String)
    case message(String)

    var exitCode: Int32 {
        switch self {
        case .usage: return 2
        case .message: return 1
        }
    }

    var text: String {
        switch self {
        case .usage(let text), .message(let text):
            return text
        }
    }
}

private let helpText = """
KANBUG — a read-only Kanban presentation for agent-maintained SQLite task databases

USAGE
  kanbug [--project <project-folder>] [--actor <name>] <command> ...

GLOBAL OPTIONS
  --project <selector> A project folder, project name, or project UUID.
                       Without it, find a project by the current folder's path.
  --actor <name>       Actor label stored on events and answers (default: agent)

COMMANDS
  init [--name NAME] [--prefix PREFIX]
      Create this project's database in Kanbug's Application Support folder,
      or validate the existing database for this project folder.

  projects [--json]
      List all project databases, including each project's folder and UUID.

  migrate-directory-names
      One-time upgrade: rename legacy bare-UUID database folders to the
      readable name-UUID form.

  set-path NEW_PROJECT_FOLDER [--name NEW_PROJECT_NAME]
      Update the project-folder reference and optionally the display name
      after the human confirms a rename or move. Also renames the database
      folder to lowercase-alphanumeric-name-UUID8. Use --project UUID if the
      old folder no longer exists.

  delete-project --confirm
      Permanently delete the database directory of a project whose recorded
      source folder no longer exists. Only run after the user explicitly
      agrees to delete the database and its sidebar item.

  add TITLE [--kind bug|feature|chore] [--status todo|working|error|done|deferred]
            [--release v1|v2] [--priority critical|high|normal|low] [--body TEXT]
      Create a task. Status defaults to todo; kind to chore; priority to normal.

  move TASK STATUS
      Apply a validated status transition. Use `ask --blocking` for needs_you.

  note TASK TEXT [--kind note|error]
      Append a note or a recoverable error event. Status is unchanged.

  ask TASK PROMPT [--blocking]
      Ask a question. A blocking question moves the task to needs_you.

  answer QUESTION TEXT
      Record an answer. When the last blocking question is resolved, a needs_you
      task returns to todo.

  withdraw QUESTION
      Withdraw an unanswered question, with the same waiting-task rule as answer.

  list [--status STATUS] [--release v1|v2] [--json]
      List task summaries.

  show TASK [--json]
      Show a task with its questions, answers, and event history.

  doctor [--json]
      Validate schema, SQLite integrity, foreign keys, and status invariants.

  help
      Show this text.

TASK is a numeric ID or a key such as KAN-3. QUESTION is Q-3 or 3.
Databases live under <app-container>/Application Support/Kanbug/Projects/.
Exit status: 0 success, 1 domain/I/O error, 2 invalid usage.
"""

private struct ParsedArguments {
    var values: [String: String] = [:]
    var switches: Set<String> = []
    var positionals: [String] = []

    init(_ arguments: [String], valueFlags: Set<String>, switchFlags: Set<String> = []) throws {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if argument.hasPrefix("--") {
                let name = String(argument.dropFirst(2))
                if switchFlags.contains(name) {
                    switches.insert(name)
                    index += 1
                } else if valueFlags.contains(name) {
                    guard index + 1 < arguments.count else {
                        throw CLIError.usage("Option --\(name) needs a value.")
                    }
                    values[name] = arguments[index + 1]
                    index += 2
                } else {
                    throw CLIError.usage("Unknown option --\(name).")
                }
            } else {
                positionals.append(argument)
                index += 1
            }
        }
    }

    func value(_ name: String) -> String? {
        values[name]
    }
}

private func main() -> Never {
    do {
        try run(Array(CommandLine.arguments.dropFirst()))
        exit(0)
    } catch let error as CLIError {
        writeError("error: \(error.text)\n")
        exit(error.exitCode)
    } catch let error as KanbugError {
        writeError("error: \(error.localizedDescription)\n")
        exit(1)
    } catch {
        writeError("error: \(error.localizedDescription)\n")
        exit(1)
    }
}

private func writeError(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
}

private func run(_ arguments: [String]) throws {
    var remaining = arguments
    var explicitProject: String?
    var actor = "agent"

    while let first = remaining.first, first.hasPrefix("--") {
        switch first {
        case "--project":
            guard remaining.count >= 2 else {
                throw CLIError.usage("Option --project needs a folder, project name, or UUID.")
            }
            explicitProject = remaining[1]
            remaining.removeFirst(2)
        case "--actor":
            guard remaining.count >= 2, !remaining[1].isEmpty else {
                throw CLIError.usage("Option --actor needs a name.")
            }
            actor = remaining[1]
            remaining.removeFirst(2)
        case "--help", "-h":
            print(helpText)
            return
        default:
            throw CLIError.usage("Unknown global option \(first). Try `kanbug help`.")
        }
    }

    guard let command = remaining.first else {
        print(helpText)
        return
    }
    let commandArguments = Array(remaining.dropFirst())

    if command == "help" || command == "--help" || command == "-h" {
        print(helpText)
        return
    }

    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)

    switch command {
    case "init":
        let parsed = try ParsedArguments(commandArguments, valueFlags: ["name", "prefix"])
        guard parsed.positionals.isEmpty else {
            throw CLIError.usage("init takes options only.")
        }
        let projectURL: URL
        if let explicitProject {
            projectURL = KanbugProject.standardizedURL(for: explicitProject)
        } else {
            projectURL = cwd.standardizedFileURL
        }
        let result = try KanbugWriter.initialize(
            projectURL: projectURL,
            name: parsed.value("name"),
            prefix: parsed.value("prefix")
        )
        if result.created {
            print("Initialized \(result.meta.name) (\(result.meta.keyPrefix)) at \(result.databasePath)")
        } else {
            print("Already initialized: \(result.meta.name) (\(result.meta.keyPrefix)) at \(result.databasePath)")
        }

    case "projects":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [], switchFlags: ["json"])
        guard parsed.positionals.isEmpty else {
            throw CLIError.usage("projects takes no arguments.")
        }
        guard explicitProject == nil else {
            throw CLIError.usage("projects lists all projects; omit --project.")
        }
        let projects = KanbugCatalog.records().sorted {
            $0.meta.name.localizedCaseInsensitiveCompare($1.meta.name) == .orderedAscending
        }
        if parsed.switches.contains("json") {
            printJSON(projects)
        } else if projects.isEmpty {
            print("No project databases found in \(KanbugProject.projectsDirectoryURL.path)")
        } else {
            print("Projects in \(KanbugProject.projectsDirectoryURL.path)")
            for record in projects {
                let location = record.meta.projectPath ?? "(not recorded)"
                let missing = record.projectPathExists ? "" : "  [MISSING]"
                print("\(record.meta.name)  [\(record.meta.uuid)]")
                print("  folder:   \(location)\(missing)")
                print("  database: \(record.databasePath)")
            }
        }

    case "set-path":
        let parsed = try ParsedArguments(commandArguments, valueFlags: ["name"])
        guard parsed.positionals.count == 1 else {
            throw CLIError.usage(
                "Usage: kanbug --project <name-or-uuid> set-path NEW_PROJECT_FOLDER [--name NEW_PROJECT_NAME]"
            )
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let newFolder = KanbugProject.standardizedURL(for: parsed.positionals[0])
        let oldLocation = project.meta.projectPath ?? "(not recorded)"
        let oldDirectoryName = project.databaseURL.deletingLastPathComponent().lastPathComponent
        let updated = try KanbugWriter.relocateProject(
            databaseURL: project.databaseURL,
            to: newFolder,
            name: parsed.value("name")
        )
        let newDirectoryName = KanbugProject.projectDirectoryURL(
            projectName: updated.name,
            uuid: updated.uuid
        ).lastPathComponent
        print("Updated project \(updated.name) (\(updated.uuid)):")
        print("  \(oldLocation)")
        print("  → \(updated.projectPath ?? newFolder.path)")
        if oldDirectoryName != newDirectoryName {
            print("  database folder: \(oldDirectoryName) → \(newDirectoryName)")
        }

    case "migrate-directory-names":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [])
        guard parsed.positionals.isEmpty else {
            throw CLIError.usage("migrate-directory-names takes no arguments.")
        }
        guard explicitProject == nil else {
            throw CLIError.usage("migrate-directory-names works on all projects; omit --project.")
        }
        let migrations = try KanbugProjectStorage.migrateLegacyDirectoryNames()
        if migrations.isEmpty {
            print("No legacy UUID-only database directories found.")
        } else {
            for migration in migrations {
                print(
                    "Renamed \(migration.projectName): \(migration.fromDirectoryName) → \(migration.toDirectoryName)"
                )
            }
            print("Migrated \(migrations.count) database director\(migrations.count == 1 ? "y" : "ies").")
        }

    case "delete-project":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [], switchFlags: ["confirm"])
        guard parsed.positionals.isEmpty else {
            throw CLIError.usage("delete-project takes only --confirm.")
        }
        guard parsed.switches.contains("confirm") else {
            throw CLIError.usage(
                "delete-project requires --confirm after the user explicitly agrees to delete the database."
            )
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let databasePath = project.databaseURL.path
        let deleted = try KanbugProjectStorage.deleteDanglingProject(databaseURL: project.databaseURL)
        print("Deleted project \(deleted.name) (\(deleted.uuid)):")
        print("  removed \(databasePath)")
        print("The sidebar will refresh automatically.")

    case "add":
        let parsed = try ParsedArguments(
            commandArguments,
            valueFlags: ["kind", "status", "release", "priority", "body"]
        )
        let title = parsed.positionals.joined(separator: " ")
        guard !title.isEmpty else {
            throw CLIError.usage("add needs a task title.")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let writer = try KanbugWriter(databaseURL: project.databaseURL)
        let task = NewTask(
            title: title,
            kind: try parseEnum(parsed.value("kind") ?? "chore", as: TaskKind.self, label: "kind"),
            status: try parseEnum(parsed.value("status") ?? "todo", as: TaskStatus.self, label: "status"),
            release: try parseOptionalEnum(parsed.value("release"), as: Release.self, label: "release"),
            priority: try parseEnum(parsed.value("priority") ?? "normal", as: Priority.self, label: "priority"),
            body: parsed.value("body") ?? "",
            actor: actor
        )
        let id = try writer.addTask(task)
        print("Created \(writer.meta.keyPrefix)-\(id) — \(title)")

    case "move":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [])
        guard parsed.positionals.count == 2 else {
            throw CLIError.usage("Usage: kanbug move TASK STATUS")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let writer = try KanbugWriter(databaseURL: project.databaseURL)
        let before = try task(in: project, identifier: parsed.positionals[0])
        let target = try parseEnum(parsed.positionals[1], as: TaskStatus.self, label: "status")
        try writer.moveTask(identifier: parsed.positionals[0], to: target, actor: actor)
        print("\(before.key): \(before.status.columnTitle) → \(target.columnTitle)")

    case "note":
        let parsed = try ParsedArguments(commandArguments, valueFlags: ["kind"])
        guard parsed.positionals.count >= 2 else {
            throw CLIError.usage("Usage: kanbug note TASK TEXT [--kind note|error]")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let writer = try KanbugWriter(databaseURL: project.databaseURL)
        let taskIdentifier = parsed.positionals[0]
        let text = parsed.positionals.dropFirst().joined(separator: " ")
        let kind = try parseEnum(parsed.value("kind") ?? "note", as: NoteKind.self, label: "kind")
        try writer.noteTask(id: taskIdentifier, text: text, kind: kind, actor: actor)
        let resolved = try task(in: project, identifier: taskIdentifier)
        print("Added \(kind.rawValue) to \(resolved.key).")

    case "ask":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [], switchFlags: ["blocking"])
        guard parsed.positionals.count >= 2 else {
            throw CLIError.usage("Usage: kanbug ask TASK PROMPT [--blocking]")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let writer = try KanbugWriter(databaseURL: project.databaseURL)
        let prompt = parsed.positionals.dropFirst().joined(separator: " ")
        let questionID = try writer.askQuestion(
            task: parsed.positionals[0],
            prompt: prompt,
            blocking: parsed.switches.contains("blocking"),
            actor: actor
        )
        print("Asked Q-\(questionID) on \(writer.meta.keyPrefix)-\(try taskID(parsed.positionals[0], prefix: writer.meta.keyPrefix))\(parsed.switches.contains("blocking") ? " (blocking)" : "").")

    case "answer":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [])
        guard parsed.positionals.count >= 2 else {
            throw CLIError.usage("Usage: kanbug answer QUESTION TEXT")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let writer = try KanbugWriter(databaseURL: project.databaseURL)
        let questionIdentifier = parsed.positionals[0]
        let text = parsed.positionals.dropFirst().joined(separator: " ")
        let affectedTaskID = try writer.answerQuestion(question: questionIdentifier, text: text, actor: actor)
        let resolved = try task(in: project, identifier: String(affectedTaskID))
        print("Answered \(questionIdentifier). \(resolved.key) is now \(resolved.status.rawValue).")

    case "withdraw":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [])
        guard parsed.positionals.count == 1 else {
            throw CLIError.usage("Usage: kanbug withdraw QUESTION")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let writer = try KanbugWriter(databaseURL: project.databaseURL)
        let snapshotBefore = try KanbugReader.read(databaseURL: project.databaseURL)
        let question = try findQuestion(parsed.positionals[0], in: snapshotBefore)
        try writer.withdrawQuestion(question: parsed.positionals[0], actor: actor)
        if let afterTask = try? task(in: project, identifier: String(question.taskID)) {
            print("Withdrew Q-\(question.id). \(afterTask.key) is now \(afterTask.status.rawValue).")
        } else {
            print("Withdrew Q-\(question.id).")
        }

    case "list":
        let parsed = try ParsedArguments(
            commandArguments,
            valueFlags: ["status", "release"],
            switchFlags: ["json"]
        )
        guard parsed.positionals.isEmpty else {
            throw CLIError.usage("list takes options only.")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let snapshot = try KanbugReader.read(databaseURL: project.databaseURL)
        let statusFilter = try parseOptionalEnum(parsed.value("status"), as: TaskStatus.self, label: "status")
        let releaseFilter = try parseOptionalEnum(parsed.value("release"), as: Release.self, label: "release")
        let tasks = snapshot.tasks.filter { task in
            (statusFilter == nil || task.status == statusFilter) &&
            (releaseFilter == nil || task.release == releaseFilter)
        }
        if parsed.switches.contains("json") {
            printJSON(ProjectSnapshot(schemaVersion: snapshot.schemaVersion, meta: snapshot.meta, tasks: tasks))
        } else {
            printTaskList(tasks)
        }

    case "show":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [], switchFlags: ["json"])
        guard parsed.positionals.count == 1 else {
            throw CLIError.usage("Usage: kanbug show TASK [--json]")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let found = try task(in: project, identifier: parsed.positionals[0])
        if parsed.switches.contains("json") {
            printJSON(found)
        } else {
            printTask(found)
        }

    case "doctor":
        let parsed = try ParsedArguments(commandArguments, valueFlags: [], switchFlags: ["json"])
        guard parsed.positionals.isEmpty else {
            throw CLIError.usage("doctor takes options only.")
        }
        let project = try resolveProject(explicitProject, cwd: cwd)
        let report = try KanbugDoctor.check(databaseURL: project.databaseURL)
        if parsed.switches.contains("json") {
            printJSON(report)
        } else {
            print("Project: \(report.project.name) (\(report.project.keyPrefix))")
            print("Tasks: \(report.taskCount) · Questions: \(report.questionCount) · Events: \(report.eventCount)")
            print("Integrity: \(report.integrity.joined(separator: ", "))")
            print("Foreign-key violations: \(report.foreignKeyViolationCount)")
            if report.issues.isEmpty {
                print("Invariants: OK")
            } else {
                print("Invariant issues:")
                for issue in report.issues {
                    print("  - \(issue)")
                }
            }
            print(report.ok ? "OK" : "NOT OK")
        }
        if !report.ok {
            throw CLIError.message("Doctor found problems.")
        }

    default:
        throw CLIError.usage("Unknown command `\(command)`. Try `kanbug help`.")
    }
}

private func resolveProject(
    _ explicit: String?,
    cwd: URL
) throws -> KanbugProjectRecord {
    if let explicit {
        let matches = KanbugCatalog.records(matching: explicit)
        if matches.count == 1 {
            return matches[0]
        }
        if matches.count > 1 {
            let labels = matches
                .map { "\($0.meta.name) [\($0.meta.uuid)]" }
                .joined(separator: ", ")
            throw KanbugError.invalidInput(
                "`\(explicit)` matches more than one project (\(labels)). Use a project UUID."
            )
        }
        throw KanbugError.invalidInput(
            "No project matches `\(explicit)`. Use `kanbug projects` to list projects, or `kanbug init --project <folder>` to create one."
        )
    }
    if let found = KanbugCatalog.record(startingAt: cwd) {
        return found
    }
    throw KanbugError.invalidInput(
        "No Kanbug project is registered for \(cwd.path) or its ancestors. Use `kanbug projects`, or pass --project <folder|name|uuid>."
    )
}

private func task(in project: KanbugProjectRecord, identifier: String) throws -> KanbugTask {
    let snapshot = try KanbugReader.read(databaseURL: project.databaseURL)
    guard let found = findTask(identifier, in: snapshot) else {
        throw KanbugError.notFound("Task `\(identifier)` was not found.")
    }
    return found
}

private func findTask(_ identifier: String, in snapshot: ProjectSnapshot) -> KanbugTask? {
    let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
    if let numeric = Int(trimmed) {
        return snapshot.tasks.first { $0.id == numeric }
    }
    let uppercased = trimmed.uppercased()
    return snapshot.tasks.first { $0.key == uppercased }
}

private func findQuestion(_ identifier: String, in snapshot: ProjectSnapshot) throws -> KanbugQuestion {
    let numeric = try taskID(identifier, prefix: "")
    for task in snapshot.tasks {
        if let question = task.questions.first(where: { $0.id == numeric }) {
            return question
        }
    }
    throw KanbugError.notFound("Question `\(identifier)` was not found.")
}

private func taskID(_ identifier: String, prefix: String) throws -> Int {
    let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if let numeric = Int(trimmed) {
        return numeric
    }
    if trimmed.hasPrefix("Q-"), let numeric = Int(trimmed.dropFirst(2)) {
        return numeric
    }
    let parts = trimmed.split(separator: "-", maxSplits: 1)
    if parts.count == 2, let numeric = Int(parts[1]) {
        return numeric
    }
    throw KanbugError.invalidInput("Invalid identifier `\(identifier)`.")
}

private func parseEnum<T: RawRepresentable & CaseIterable>(
    _ raw: String,
    as type: T.Type,
    label: String
) throws -> T where T.RawValue == String {
    let normalized = raw.lowercased()
        .replacingOccurrences(of: " ", with: "_")
        .replacingOccurrences(of: "-", with: "_")
    guard let value = T(rawValue: normalized) else {
        let choices = T.allCases.map { "\($0.rawValue)" }.joined(separator: ", ")
        throw CLIError.usage("Invalid \(label) `\(raw)`. Choose: \(choices).")
    }
    return value
}

private func parseOptionalEnum<T: RawRepresentable & CaseIterable>(
    _ raw: String?,
    as type: T.Type,
    label: String
) throws -> T? where T.RawValue == String {
    guard let raw else { return nil }
    return try parseEnum(raw, as: type.self, label: label)
}

private func printJSON<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
        let data = try encoder.encode(value)
        if let string = String(data: data, encoding: .utf8) {
            print(string)
        }
    } catch {
        writeError("error: Could not encode JSON: \(error.localizedDescription)\n")
    }
}

private func printTaskList(_ tasks: [KanbugTask]) {
    if tasks.isEmpty {
        print("No tasks.")
        return
    }
    for status in TaskStatus.allCases {
        let matching = tasks.filter { $0.status == status }
        guard !matching.isEmpty else { continue }
        print(status.columnTitle)
        for task in matching.sorted(by: taskSort) {
            var chips = [task.kind.rawValue]
            if let release = task.release { chips.append(release.rawValue) }
            if task.priority != .normal { chips.append(task.priority.rawValue) }
            print("  \(task.key)  [\(chips.joined(separator: " · "))]  \(task.title)")
        }
    }
}

private func taskSort(_ lhs: KanbugTask, _ rhs: KanbugTask) -> Bool {
    if lhs.priority.sortRank != rhs.priority.sortRank {
        return lhs.priority.sortRank < rhs.priority.sortRank
    }
    if lhs.updatedAt != rhs.updatedAt {
        return lhs.updatedAt > rhs.updatedAt
    }
    return lhs.id > rhs.id
}

private func printTask(_ task: KanbugTask) {
    print("\(task.key) — \(task.title)")
    var metadata = [
        "Status: \(task.status.columnTitle)",
        "Kind: \(task.kind.rawValue)",
        "Priority: \(task.priority.rawValue)"
    ]
    if let release = task.release {
        metadata.append("Release: \(release.rawValue)")
    }
    print(metadata.joined(separator: " · "))
    print("Created: \(task.createdAt) · Updated: \(task.updatedAt)")
    if let completedAt = task.completedAt {
        print("Completed: \(completedAt)")
    }
    if !task.body.isEmpty {
        print("\n\(task.body)")
    }
    if !task.questions.isEmpty {
        print("\nQUESTIONS")
        for question in task.questions {
            let flags = [
                question.blocking ? "blocking" : "non-blocking",
                question.state.rawValue
            ].joined(separator: ", ")
            print("  \(question.key) [\(flags)] \(question.prompt)")
            if let answer = question.answer {
                print("    Answer (\(answer.author), \(answer.createdAt)): \(answer.body)")
            }
        }
    }
    if !task.events.isEmpty {
        print("\nHISTORY")
        for event in task.events {
            print("  [\(event.createdAt)] \(event.actor) · \(event.type): \(event.message)")
        }
    }
}

main()
