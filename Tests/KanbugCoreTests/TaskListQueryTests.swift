import XCTest
@testable import KanbugCore

final class TaskListQueryTests: XCTestCase {
    private func task(
        id: Int,
        status: TaskStatus = .todo,
        kind: TaskKind = .feature,
        priority: Priority = .normal,
        createdDay: Int? = nil,
        updatedDay: Int? = nil
    ) -> KanbugTask {
        let created = String(format: "2026-01-%02dT00:00:00.000Z", createdDay ?? id)
        let updated = String(format: "2026-01-%02dT00:00:00.000Z", updatedDay ?? createdDay ?? id)
        return KanbugTask(
            id: id,
            key: "TST-\(id)",
            kind: kind,
            title: "Task \(id)",
            status: status,
            release: .v1,
            priority: priority,
            body: "",
            createdAt: created,
            updatedAt: updated,
            completedAt: nil,
            questions: [],
            events: []
        )
    }

    func testWorkingFirstPutsWorkingTasksAtTopThenNewestCreated() {
        let tasks = [
            task(id: 1, status: .todo, createdDay: 1),
            task(id: 2, status: .working, createdDay: 2),
            task(id: 3, status: .done, createdDay: 5),
            task(id: 4, status: .working, createdDay: 4),
            task(id: 5, status: .todo, createdDay: 6),
            task(id: 6, status: .deferred, createdDay: 3),
        ]

        XCTAssertEqual(
            TaskListSort.workingFirst.sorted(tasks).map(\.id),
            [4, 2, 5, 3, 6, 1]
        )
        XCTAssertEqual(TaskListSort.allCases.first, .workingFirst)
    }

    func testStateSortUsesWorkflowOrderAndCreationDateWithinEachState() {
        let tasks = [
            task(id: 1, status: .done, createdDay: 8),
            task(id: 2, status: .todo, createdDay: 7),
            task(id: 3, status: .error, createdDay: 2),
            task(id: 4, status: .needsYou, createdDay: 3),
            task(id: 5, status: .working, createdDay: 4),
            task(id: 6, status: .working, createdDay: 6),
            task(id: 7, status: .todo, createdDay: 1),
            task(id: 8, status: .deferred, createdDay: 5),
        ]

        XCTAssertEqual(
            TaskListSort.state.sorted(tasks).map(\.id),
            [6, 5, 4, 3, 2, 7, 1, 8]
        )
    }

    func testCreatedUpdatedTypePriorityAndUnsortedSorts() {
        let tasks = [
            task(id: 1, kind: .bug, priority: .low, createdDay: 1, updatedDay: 9),
            task(id: 2, kind: .feature, priority: .critical, createdDay: 6, updatedDay: 2),
            task(id: 3, kind: .chore, priority: .high, createdDay: 2, updatedDay: 8),
            task(id: 4, kind: .bug, priority: .normal, createdDay: 7, updatedDay: 3),
            task(id: 5, kind: .feature, priority: .high, createdDay: 4, updatedDay: 7),
            task(id: 6, kind: .bug, priority: .normal, createdDay: 3, updatedDay: 1),
        ]

        XCTAssertEqual(TaskListSort.created.sorted(tasks).map(\.id), [4, 2, 5, 6, 3, 1])
        XCTAssertEqual(TaskListSort.updated.sorted(tasks).map(\.id), [1, 3, 5, 4, 2, 6])
        // Kind order is bug, feature, chore; creation is newest-first inside each kind.
        XCTAssertEqual(TaskListSort.type.sorted(tasks).map(\.id), [4, 6, 1, 2, 5, 3])
        // Priority order is critical, high, normal, low; newest created breaks ties.
        XCTAssertEqual(TaskListSort.priority.sorted(tasks).map(\.id), [2, 5, 3, 4, 6, 1])
        XCTAssertEqual(TaskListSort.unsorted.sorted(tasks).map(\.id), [1, 2, 3, 4, 5, 6])
    }

    func testFiltersByStateAndKindAndResetClearsBoth() {
        let tasks = [
            task(id: 1, status: .working, kind: .bug),
            task(id: 2, status: .working, kind: .feature),
            task(id: 3, status: .todo, kind: .bug),
            task(id: 4, status: .done, kind: .chore),
        ]

        XCTAssertEqual(
            TaskListFilter(status: .working).filtered(tasks).map(\.id),
            [1, 2]
        )
        XCTAssertEqual(
            TaskListFilter(kind: .bug).filtered(tasks).map(\.id),
            [1, 3]
        )
        XCTAssertEqual(
            TaskListFilter(status: .working, kind: .bug).filtered(tasks).map(\.id),
            [1]
        )
        XCTAssertEqual(TaskListFilter().filtered(tasks).map(\.id), [1, 2, 3, 4])
        XCTAssertFalse(TaskListFilter().isActive)

        var filter = TaskListFilter(status: .done, kind: .chore)
        XCTAssertTrue(filter.isActive)
        filter.reset()
        XCTAssertFalse(filter.isActive)
        XCTAssertEqual(filter.filtered(tasks).map(\.id), [1, 2, 3, 4])
    }

    func testListResultsFilterBeforeSorting() {
        let tasks = [
            task(id: 1, status: .working, kind: .bug, createdDay: 2),
            task(id: 2, status: .todo, kind: .bug, createdDay: 6),
            task(id: 3, status: .working, kind: .feature, createdDay: 4),
            task(id: 4, status: .working, kind: .bug, createdDay: 5),
        ]
        let filter = TaskListFilter(status: .working, kind: .bug)
        let results = tasks.listResults(filter: filter, sort: .workingFirst)
        XCTAssertEqual(results.map(\.id), [4, 1])
    }
}
