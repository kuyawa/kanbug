import XCTest
import SQLite3
import Darwin
@testable import KanbugCore

final class KanbugCoreTests: XCTestCase {
    private let fileManager = FileManager.default
    private var storageRoot: URL!

    override func setUpWithError() throws {
        storageRoot = fileManager.temporaryDirectory
            .appendingPathComponent("KanbugStorageTests-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        setenv(KanbugProject.storageRootEnvironmentKey, storageRoot.path, 1)
    }

    override func tearDownWithError() throws {
        unsetenv(KanbugProject.storageRootEnvironmentKey)
        if let storageRoot {
            try? fileManager.removeItem(at: storageRoot)
        }
    }

    private func makeProject(name: String = "Test Project", prefix: String = "TST") throws -> URL {
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("KanbugTests-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }
        let projectURL = root.appendingPathComponent("SampleProject", isDirectory: true)
        try fileManager.createDirectory(at: projectURL, withIntermediateDirectories: true)
        _ = try KanbugWriter.initialize(projectURL: projectURL, name: name, prefix: prefix)
        return projectURL
    }

    private func snapshot(_ projectURL: URL) throws -> ProjectSnapshot {
        try KanbugReader.read(projectURL: projectURL)
    }

    private func databaseURL(forProject projectURL: URL) throws -> URL {
        let wantedPath = KanbugProject.canonicalURL(for: projectURL).path
        let record = try XCTUnwrap(
            KanbugCatalog.records().first { $0.meta.projectPath == wantedPath }
        )
        return record.databaseURL
    }

    private func task(_ id: Int, in projectURL: URL) throws -> KanbugTask {
        let snapshot = try snapshot(projectURL)
        return try XCTUnwrap(snapshot.tasks.first { $0.id == id })
    }

    private func rawSQL(_ sql: String, projectURL: URL) throws {
        let databaseURL = try databaseURL(forProject: projectURL)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(databaseURL.path, &handle), SQLITE_OK)
        guard let handle else {
            throw KanbugError.database("Could not open test database")
        }
        defer { sqlite3_close(handle) }
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(handle, sql, nil, nil, &errorPointer)
        if result != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? "unknown sqlite error"
            if let errorPointer { sqlite3_free(errorPointer) }
            throw KanbugError.database(message)
        }
    }

    // MARK: - Schema and initialization

    func testInitializeCreatesDatabaseAndIsIdempotent() throws {
        let projectURL = try makeProject(name: "Kanbug", prefix: "KAN")
        let databaseURL = try databaseURL(forProject: projectURL)

        XCTAssertTrue(fileManager.fileExists(atPath: databaseURL.path))
        let first = try snapshot(projectURL)
        XCTAssertEqual(first.schemaVersion, 1)
        XCTAssertEqual(first.meta.name, "Kanbug")
        XCTAssertEqual(first.meta.keyPrefix, "KAN")
        XCTAssertTrue(first.tasks.isEmpty)

        let originalUUID = first.meta.uuid
        let secondInit = try KanbugWriter.initialize(
            projectURL: projectURL,
            name: "Different Name",
            prefix: "OTHER"
        )
        XCTAssertFalse(secondInit.created)
        XCTAssertEqual(secondInit.meta.uuid, originalUUID)
        XCTAssertEqual(secondInit.meta.name, "Kanbug")
        XCTAssertEqual(secondInit.meta.keyPrefix, "KAN")

        let report = try KanbugDoctor.check(projectURL: projectURL)
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.integrity, ["ok"])
        XCTAssertEqual(report.foreignKeyViolationCount, 0)
    }

    func testReaderReportsMissingAndUnsupportedDatabases() throws {
        let emptyProject = fileManager.temporaryDirectory
            .appendingPathComponent("KanbugMissing-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: emptyProject, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: emptyProject) }

        XCTAssertThrowsError(try KanbugReader.read(projectURL: emptyProject)) { error in
            guard case KanbugError.notFound = error else {
                return XCTFail("Expected notFound, got \(error)")
            }
        }

        let projectURL = try makeProject()
        let databaseURL = try databaseURL(forProject: projectURL)
        try rawSQL("PRAGMA user_version = 2", projectURL: projectURL)
        XCTAssertThrowsError(try KanbugReader.read(databaseURL: databaseURL)) { error in
            guard case KanbugError.unsupportedSchema(found: 2, supported: 1) = error else {
                return XCTFail("Expected unsupportedSchema, got \(error)")
            }
        }

        let missingURL = storageRoot.appendingPathComponent("missing.sqlite")
        XCTAssertThrowsError(try KanbugReader.read(databaseURL: missingURL)) { error in
            guard case KanbugError.missingDatabase = error else {
                return XCTFail("Expected missingDatabase, got \(error)")
            }
        }
    }

    func testWALSidecarsPersistForAReadOnlyReader() throws {
        let projectURL = try makeProject()
        let databasePath = try databaseURL(forProject: projectURL).path
        let walPath = databasePath + "-wal"
        let shmPath = databasePath + "-shm"

        XCTAssertTrue(fileManager.fileExists(atPath: walPath))
        XCTAssertTrue(fileManager.fileExists(atPath: shmPath))

        // The app opens its read-only connection without writing to the database. This
        // snapshot remains readable because the writer kept both sidecars in place.
        let snapshot = try snapshot(projectURL)
        XCTAssertTrue(snapshot.tasks.isEmpty)
        XCTAssertTrue(fileManager.fileExists(atPath: walPath))
        XCTAssertTrue(fileManager.fileExists(atPath: shmPath))
    }

    func testDatabaseLivesInApplicationSupportAndIsDiscoverable() throws {
        let projectURL = try makeProject(name: "Central Project", prefix: "CEN")
        let databaseURL = try databaseURL(forProject: projectURL)
        let snapshot = try snapshot(projectURL)

        XCTAssertEqual(
            databaseURL.deletingLastPathComponent().deletingLastPathComponent()
                .standardizedFileURL.path,
            KanbugProject.projectsDirectoryURL.standardizedFileURL.path
        )
        XCTAssertEqual(
            databaseURL.deletingLastPathComponent().lastPathComponent,
            KanbugProject.directoryName(projectName: "Central Project", uuid: snapshot.meta.uuid)
        )
        XCTAssertEqual(snapshot.meta.projectPath, KanbugProject.canonicalURL(for: projectURL).path)
        XCTAssertFalse(
            fileManager.fileExists(atPath: projectURL.appendingPathComponent(".kanbug").path)
        )
        XCTAssertEqual(KanbugProject.discoveredDatabaseURLs(), [databaseURL])
        XCTAssertEqual(KanbugCatalog.records().map(\.databasePath), [databaseURL.path])
    }

    func testDefaultStorageRootIsTheSandboxContainer() {
        XCTAssertEqual(
            KanbugProject.defaultStorageRootURL.path,
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/Kanbug")
                .path
        )
    }

    func testSetPathUpdatesAMovedProjectAndRejectsDuplicates() throws {
        let oldProjectURL = try makeProject(name: "Movable", prefix: "MOV")
        let otherProjectURL = try makeProject(name: "Other", prefix: "OTH")
        let movedURL = oldProjectURL
            .deletingLastPathComponent()
            .appendingPathComponent("MovedProject", isDirectory: true)
        try fileManager.moveItem(at: oldProjectURL, to: movedURL)

        let oldDatabaseURL = try databaseURL(forProject: oldProjectURL)
        let oldMeta = try snapshot(oldProjectURL).meta
        let updated = try KanbugWriter.relocateProject(
            databaseURL: oldDatabaseURL,
            to: movedURL
        )

        XCTAssertEqual(updated.projectPath, KanbugProject.canonicalURL(for: movedURL).path)
        XCTAssertNotNil(KanbugCatalog.record(forProjectURL: movedURL))
        XCTAssertNil(KanbugCatalog.record(forProjectURL: oldProjectURL))
        XCTAssertEqual(KanbugCatalog.records(matching: "Movable").first?.meta.uuid, oldMeta.uuid)
        XCTAssertEqual(KanbugCatalog.records(matching: oldMeta.uuid).first?.meta.uuid, oldMeta.uuid)
        XCTAssertThrowsError(
            try KanbugWriter.relocateProject(databaseURL: oldDatabaseURL, to: otherProjectURL)
        )
        XCTAssertEqual(try snapshot(movedURL).meta.projectPath, updated.projectPath)
    }

    func testDatabaseDirectoryNameUsesLowercaseSlugAndUUIDPrefix() {
        XCTAssertEqual(KanbugProject.directorySlug(for: "Lumen Notes"), "lumennotes")
        XCTAssertEqual(KanbugProject.directorySlug(for: "Beacon API"), "beaconapi")
        XCTAssertEqual(KanbugProject.directorySlug(for: "Café & Notes v2!"), "cafenotesv2")
        XCTAssertEqual(KanbugProject.directorySlug(for: "!!!"), "project")
        XCTAssertEqual(
            KanbugProject.directoryName(
                projectName: "Lumen Notes",
                uuid: "E0D43DFB-712B-4BA8-A9FD-C832BC567E30"
            ),
            "lumennotes-e0d43dfb"
        )
        XCTAssertEqual(
            KanbugProject.directoryName(
                projectName: "Beacon API",
                uuid: "70837CCA-7DDF-4D22-93E2-57E06C4CFABB"
            ),
            "beaconapi-70837cca"
        )
        XCTAssertEqual(
            KanbugProject.directorySlug(for: String(repeating: "a", count: 100)).count,
            KanbugProject.maximumDirectorySlugLength
        )
    }

    func testInitializeUsesReadableDirectoryName() throws {
        let projectURL = try makeProject(name: "Lumen Notes", prefix: "LUM")
        let meta = try snapshot(projectURL).meta
        let databaseURL = try databaseURL(forProject: projectURL)

        XCTAssertEqual(
            databaseURL.deletingLastPathComponent().lastPathComponent,
            "lumennotes-\(meta.uuid.prefix(8))"
        )
        XCTAssertEqual(KanbugProject.discoveredDatabaseURLs(), [databaseURL])
    }

    func testProjectPathExistsReportsDanglingDatabaseAfterSourceRename() throws {
        let oldProjectURL = try makeProject(name: "Lumen Notes", prefix: "LUM")
        let newProjectURL = oldProjectURL
            .deletingLastPathComponent()
            .appendingPathComponent("Sparky", isDirectory: true)
        try fileManager.moveItem(at: oldProjectURL, to: newProjectURL)

        let record = try XCTUnwrap(KanbugCatalog.records().first)
        XCTAssertFalse(record.projectPathExists)
        XCTAssertEqual(record.meta.projectPath, KanbugProject.canonicalURL(for: oldProjectURL).path)
    }

    func testRelocateProjectUpdatesPathNameAndDirectoryAndKeepsTasks() throws {
        let projectURL = try makeProject(name: "Lumen Notes", prefix: "LUM")
        let oldDatabaseURL = try databaseURL(forProject: projectURL)
        let oldMeta = try snapshot(projectURL).meta
        do {
            let writer = try KanbugWriter(databaseURL: oldDatabaseURL)
            _ = try writer.addTask(
                NewTask(
                    title: "Keep this task",
                    kind: .feature,
                    status: .todo,
                    release: .v1,
                    priority: .normal,
                    body: "It must survive the relink.",
                    actor: "agent"
                )
            )
        }

        let newProjectURL = projectURL
            .deletingLastPathComponent()
            .appendingPathComponent("Sparky", isDirectory: true)
        try fileManager.moveItem(at: projectURL, to: newProjectURL)

        let updated = try KanbugWriter.relocateProject(
            databaseURL: oldDatabaseURL,
            to: newProjectURL,
            name: "Sparky"
        )
        let expectedDatabaseURL = KanbugProject.databaseURL(
            projectName: "Sparky",
            uuid: oldMeta.uuid
        )

        XCTAssertEqual(updated.name, "Sparky")
        XCTAssertEqual(updated.uuid, oldMeta.uuid)
        XCTAssertEqual(updated.keyPrefix, oldMeta.keyPrefix)
        XCTAssertEqual(updated.projectPath, KanbugProject.canonicalURL(for: newProjectURL).path)
        XCTAssertTrue(fileManager.fileExists(atPath: expectedDatabaseURL.path))
        XCTAssertFalse(fileManager.fileExists(atPath: oldDatabaseURL.path))
        XCTAssertEqual(try snapshot(newProjectURL).tasks.map(\.title), ["Keep this task"])
        XCTAssertEqual(
            KanbugProject.discoveredDatabaseURLs().map { KanbugProject.comparisonPath(for: $0.path) },
            [KanbugProject.comparisonPath(for: expectedDatabaseURL.path)]
        )
        XCTAssertNotNil(KanbugCatalog.record(forProjectURL: newProjectURL))
        XCTAssertNil(KanbugCatalog.record(forProjectURL: projectURL))
    }

    func testLegacyBareUUIDDirectoryMigratesToReadableName() throws {
        let projectURL = try makeProject(name: "Lumen Notes", prefix: "LUM")
        let oldMeta = try snapshot(projectURL).meta
        let readableDirectory = try databaseURL(forProject: projectURL)
            .deletingLastPathComponent()
        let legacyDirectory = KanbugProject.legacyProjectDirectoryURL(forUUID: oldMeta.uuid)
        try fileManager.moveItem(at: readableDirectory, to: legacyDirectory)

        let migrations = try KanbugProjectStorage.migrateLegacyDirectoryNames()
        XCTAssertEqual(migrations.count, 1)
        XCTAssertEqual(migrations.first?.fromDirectoryName, oldMeta.uuid)
        XCTAssertEqual(
            migrations.first?.toDirectoryName,
            "lumennotes-\(oldMeta.uuid.prefix(8))"
        )

        let migratedDatabaseURL = try databaseURL(forProject: projectURL)
        XCTAssertEqual(
            migratedDatabaseURL.deletingLastPathComponent().lastPathComponent,
            "lumennotes-\(oldMeta.uuid.prefix(8))"
        )
        XCTAssertFalse(fileManager.fileExists(atPath: legacyDirectory.path))
        XCTAssertEqual(try snapshot(projectURL).meta, oldMeta)
        XCTAssertTrue(try KanbugProjectStorage.migrateLegacyDirectoryNames().isEmpty)
    }

    func testDeleteDanglingProjectRefusesAnActiveProject() throws {
        let projectURL = try makeProject(name: "Delete Probe", prefix: "DEL")
        let databaseURL = try databaseURL(forProject: projectURL)

        XCTAssertThrowsError(
            try KanbugProjectStorage.deleteDanglingProject(databaseURL: databaseURL)
        )
        XCTAssertTrue(fileManager.fileExists(atPath: databaseURL.path))
    }

    func testDeleteDanglingProjectRemovesDatabaseDirectory() throws {
        let projectURL = try makeProject(name: "Delete Probe", prefix: "DEL")
        let databaseURL = try databaseURL(forProject: projectURL)
        let movedURL = projectURL
            .deletingLastPathComponent()
            .appendingPathComponent("MovedAway", isDirectory: true)
        try fileManager.moveItem(at: projectURL, to: movedURL)

        let deleted = try KanbugProjectStorage.deleteDanglingProject(databaseURL: databaseURL)

        XCTAssertEqual(deleted.name, "Delete Probe")
        XCTAssertFalse(fileManager.fileExists(atPath: databaseURL.path))
        XCTAssertFalse(fileManager.fileExists(atPath: databaseURL.deletingLastPathComponent().path))
        XCTAssertTrue(KanbugCatalog.records().isEmpty)
    }

    // MARK: - Task lifecycle

    func testTaskLifecycleRecordsHistoryAndCompletion() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(
            NewTask(
                title: "Crash on launch",
                kind: .bug,
                status: .todo,
                release: .v1,
                priority: .high,
                body: "Repro steps",
                actor: "agent"
            )
        )
        let created = try task(id, in: projectURL)
        XCTAssertEqual(created.key, "TST-1")
        XCTAssertEqual(created.status, .todo)
        XCTAssertEqual(created.kind, .bug)
        XCTAssertEqual(created.release, .v1)
        XCTAssertEqual(created.priority, .high)
        XCTAssertNil(created.completedAt)
        XCTAssertEqual(created.events.map(\.type), ["task.created"])

        try writer.moveTask(identifier: "TST-1", to: .working, actor: "agent")
        let working = try task(id, in: projectURL)
        XCTAssertEqual(working.status, .working)
        XCTAssertNil(working.completedAt)

        try writer.moveTask(identifier: "1", to: .done, actor: "agent")
        let done = try task(id, in: projectURL)
        XCTAssertEqual(done.status, .done)
        XCTAssertNotNil(done.completedAt)
        XCTAssertEqual(done.events.filter { $0.type == "task.status_changed" }.count, 2)
        XCTAssertTrue(done.events.contains { $0.message == "WORKING → DONE" })

        try writer.moveTask(identifier: "TST-1", to: .working, actor: "agent")
        let reopened = try task(id, in: projectURL)
        XCTAssertEqual(reopened.status, .working)
        XCTAssertNil(reopened.completedAt)
    }

    func testAddCanCreateAnInitialDoneTask() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(
            NewTask(title: "Imported completed phase", kind: .feature, status: .done, actor: "agent")
        )
        let created = try task(id, in: projectURL)
        XCTAssertEqual(created.status, .done)
        XCTAssertNotNil(created.completedAt)
        XCTAssertEqual(created.events.count, 1)
    }

    func testInvalidTransitionsAndInputsAreRejected() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(NewTask(title: "Needs validation"))

        XCTAssertThrowsError(try writer.moveTask(identifier: "TST-\(id)", to: .done, actor: "agent"))
        XCTAssertThrowsError(try writer.moveTask(identifier: "TST-\(id)", to: .needsYou, actor: "agent"))
        XCTAssertThrowsError(try writer.addTask(NewTask(title: "   ")))
        XCTAssertThrowsError(try writer.addTask(NewTask(title: "No direct wait", status: .needsYou)))
        XCTAssertThrowsError(try writer.noteTask(id: "TST-\(id)", text: "  ", kind: .note, actor: "agent"))

        // Failed operations must not create extra rows or a misleading status change.
        let unchanged = try task(id, in: projectURL)
        XCTAssertEqual(unchanged.status, .todo)
        XCTAssertEqual(unchanged.events.map(\.type), ["task.created"])

        let doneID = try writer.addTask(NewTask(title: "Already done", status: .done))
        XCTAssertThrowsError(
            try writer.askQuestion(task: "TST-\(doneID)", prompt: "Blocking?", blocking: true, actor: "agent")
        )
    }

    // MARK: - Questions, answers, and notes

    func testBlockingQuestionMovesTaskToNeedsYouAndAnswerReturnsItToTodo() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(NewTask(title: "Choose a storage format"))
        try writer.moveTask(identifier: "TST-\(id)", to: .working, actor: "agent")

        let questionID = try writer.askQuestion(
            task: "TST-\(id)",
            prompt: "Should this ship in v1?",
            blocking: true,
            actor: "agent"
        )
        let waiting = try task(id, in: projectURL)
        XCTAssertEqual(waiting.status, .needsYou)
        XCTAssertEqual(waiting.questions.count, 1)
        let question = try XCTUnwrap(waiting.questions.first)
        XCTAssertEqual(question.key, "Q-\(questionID)")
        XCTAssertTrue(question.blocking)
        XCTAssertEqual(question.state, .open)

        XCTAssertThrowsError(
            try writer.moveTask(identifier: "TST-\(id)", to: .working, actor: "agent")
        )

        try writer.answerQuestion(question: "Q-\(questionID)", text: "Yes, but not in-app.", actor: "human")
        let answered = try task(id, in: projectURL)
        XCTAssertEqual(answered.status, .todo)
        let resolved = try XCTUnwrap(answered.questions.first)
        XCTAssertEqual(resolved.state, .answered)
        XCTAssertEqual(resolved.answer?.author, "human")
        XCTAssertEqual(resolved.answer?.body, "Yes, but not in-app.")
        XCTAssertTrue(answered.events.contains { $0.type == "question.answered" })
        XCTAssertTrue(answered.events.contains { $0.message == "NEEDS YOU → TODO" })

        let report = try KanbugDoctor.check(projectURL: projectURL)
        XCTAssertTrue(report.ok, "Doctor report: \(report.issues)")
    }

    func testTaskStaysWaitingUntilTheLastBlockingQuestionIsResolved() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(NewTask(title: "Two open decisions"))
        try writer.moveTask(identifier: "TST-\(id)", to: .working, actor: "agent")

        let q1 = try writer.askQuestion(task: "TST-\(id)", prompt: "First?", blocking: true, actor: "agent")
        let q2 = try writer.askQuestion(task: "TST-\(id)", prompt: "Second?", blocking: true, actor: "agent")
        try writer.answerQuestion(question: "Q-\(q1)", text: "First answer", actor: "human")

        XCTAssertEqual(try task(id, in: projectURL).status, .needsYou)
        XCTAssertEqual(try task(id, in: projectURL).openBlockingQuestions.count, 1)

        try writer.withdrawQuestion(question: "Q-\(q2)", actor: "human")
        let final = try task(id, in: projectURL)
        XCTAssertEqual(final.status, .todo)
        XCTAssertEqual(try XCTUnwrap(final.questions.first { $0.id == q2 }).state, .withdrawn)
        XCTAssertEqual(final.questions.count, 2)
        XCTAssertTrue(try KanbugDoctor.check(projectURL: projectURL).ok)
    }

    func testNonBlockingQuestionDoesNotChangeStatus() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(NewTask(title: "Polish later", status: .done, release: .v2))
        let questionID = try writer.askQuestion(
            task: "TST-\(id)",
            prompt: "Should v2 include a compact mode?",
            blocking: false,
            actor: "agent"
        )
        let withQuestion = try task(id, in: projectURL)
        XCTAssertEqual(withQuestion.status, .done)
        XCTAssertEqual(withQuestion.openQuestions.count, 1)
        XCTAssertTrue(withQuestion.openBlockingQuestions.isEmpty)

        try writer.answerQuestion(question: "Q-\(questionID)", text: "Undecided for now.", actor: "human")
        let answered = try task(id, in: projectURL)
        XCTAssertEqual(answered.status, .done)
        XCTAssertEqual(answered.questions.first?.state, .answered)
        XCTAssertTrue(try KanbugDoctor.check(projectURL: projectURL).ok)
    }

    func testRecoverableErrorIsAnEventAndDoesNotChangeStatus() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(NewTask(title: "Build app", status: .working))
        try writer.noteTask(id: "TST-\(id)", text: "Compiler error in view", kind: .error, actor: "agent")

        let updated = try task(id, in: projectURL)
        XCTAssertEqual(updated.status, .working)
        XCTAssertEqual(updated.lastErrorEvent?.message, "Compiler error in view")
        XCTAssertEqual(updated.events.map(\.type), ["task.created", "task.error"])
        XCTAssertEqual(updated.questions.count, 0)
    }

    func testQuestionRulesRejectDuplicateAnswersAndAnswerAfterWithdrawal() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(NewTask(title: "Question validation"))
        let q = try writer.askQuestion(task: "TST-\(id)", prompt: "Answer me", blocking: false, actor: "agent")
        try writer.answerQuestion(question: "\(q)", text: "First", actor: "human")
        XCTAssertThrowsError(try writer.answerQuestion(question: "Q-\(q)", text: "Second", actor: "human"))
        XCTAssertThrowsError(try writer.withdrawQuestion(question: "Q-\(q)", actor: "human"))

        let q2 = try writer.askQuestion(task: "TST-\(id)", prompt: "Withdraw me", blocking: false, actor: "agent")
        try writer.withdrawQuestion(question: "Q-\(q2)", actor: "agent")
        XCTAssertThrowsError(try writer.answerQuestion(question: "Q-\(q2)", text: "Too late", actor: "human"))
    }

    // MARK: - Doctor and notifications

    func testDoctorFindsBrokenQuestionStatusInvariant() throws {
        let projectURL = try makeProject()
        let writer = try KanbugWriter(projectURL: projectURL)
        let id = try writer.addTask(NewTask(title: "Inconsistent state"))
        try rawSQL("UPDATE tasks SET status = 'needs_you' WHERE id = \(id)", projectURL: projectURL)

        let report = try KanbugDoctor.check(projectURL: projectURL)
        XCTAssertFalse(report.ok)
        XCTAssertTrue(report.issues.contains { $0.contains("TST-\(id)") })
    }

    func testDarwinNotificationNameAndDelivery() {
        let uuid = UUID().uuidString.lowercased()
        let name = KanbugNotification.name(forProjectUUID: uuid)
        XCTAssertEqual(name, "net.kuyawa.kanbug.project.\(uuid).changed")

        let observer = DarwinNotificationObserver()
        let expectation = expectation(description: "Darwin notification delivered")
        let accepted = observer.observe(name) {
            expectation.fulfill()
        }
        XCTAssertTrue(accepted, "notify_register_dispatch should accept a unique test name")
        XCTAssertTrue(KanbugNotification.post(projectUUID: uuid))
        wait(for: [expectation], timeout: 3)
        observer.remove(name)
    }
}
