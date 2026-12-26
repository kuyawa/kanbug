import XCTest
@testable import KanbugCore

final class ActivityReportTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private let now = KanbugTime.date(from: "2026-12-26T12:00:00.000Z")!

    private func task(
        id: Int,
        key: String,
        kind: TaskKind = .feature,
        status: TaskStatus = .todo,
        created: String,
        completed: String? = nil
    ) -> KanbugTask {
        KanbugTask(
            id: id,
            key: key,
            kind: kind,
            title: "Issue \(id)",
            status: status,
            release: .v1,
            priority: .normal,
            body: "",
            createdAt: created,
            updatedAt: completed ?? created,
            completedAt: completed,
            questions: [],
            events: []
        )
    }

    private func snapshot(name: String, uuid: String, tasks: [KanbugTask]) -> ProjectSnapshot {
        ProjectSnapshot(
            schemaVersion: 1,
            meta: ProjectMeta(
                uuid: uuid,
                name: name,
                keyPrefix: "TST",
                createdAt: "2026-11-01T00:00:00.000Z"
            ),
            tasks: tasks
        )
    }

    private var snapshots: [ProjectSnapshot] {
        let alpha = snapshot(
            name: "Alpha",
            uuid: "alpha",
            tasks: [
                task(id: 1, key: "ALP-1", kind: .bug, status: .done,
                     created: "2026-12-26T01:00:00.000Z", completed: "2026-12-26T05:00:00.000Z"),
                task(id: 2, key: "ALP-2", created: "2026-12-26T09:00:00.000Z"),
                task(id: 3, key: "ALP-3", kind: .chore, status: .done,
                     created: "2026-12-21T08:00:00.000Z", completed: "2026-12-22T09:00:00.000Z"),
                task(id: 4, key: "ALP-4", kind: .bug, created: "2026-11-28T08:00:00.000Z"),
                task(id: 5, key: "ALP-5", status: .done,
                     created: "2026-12-25T10:00:00.000Z", completed: "2026-12-26T03:00:00.000Z"),
                task(id: 6, key: "ALP-6", status: .done,
                     created: "2026-12-19T10:00:00.000Z", completed: "2026-12-20T02:00:00.000Z"),
                task(id: 7, key: "ALP-7", kind: .chore, status: .deferred,
                     created: "2026-12-26T04:00:00.000Z"),
            ]
        )
        let beta = snapshot(
            name: "Beta",
            uuid: "beta",
            tasks: [
                task(id: 1, key: "BET-1", status: .done,
                     created: "2026-12-26T02:00:00.000Z", completed: "2026-12-26T04:00:00.000Z"),
                task(id: 2, key: "BET-2", kind: .bug, status: .done,
                     created: "2026-12-15T02:00:00.000Z", completed: "2026-12-24T04:00:00.000Z"),
                task(id: 3, key: "BET-3", kind: .chore, status: .working,
                     created: "2026-12-23T02:00:00.000Z"),
                task(id: 4, key: "BET-4", kind: .bug, created: "2026-11-30T02:00:00.000Z"),
            ]
        )
        return [alpha, beta]
    }

    func testPeriodWindowsAreRollingLocalCalendarDaysIncludingToday() {
        XCTAssertEqual(ReportPeriod.allCases, [.day, .week, .month])

        let day = ReportPeriod.day.interval(endingAt: now, calendar: calendar)
        XCTAssertEqual(day.start, KanbugTime.date(from: "2026-12-26T00:00:00.000Z"))
        XCTAssertEqual(day.end, KanbugTime.date(from: "2026-12-27T00:00:00.000Z"))

        let week = ReportPeriod.week.interval(endingAt: now, calendar: calendar)
        XCTAssertEqual(week.start, KanbugTime.date(from: "2026-12-20T00:00:00.000Z"))
        XCTAssertEqual(week.end, day.end)

        let month = ReportPeriod.month.interval(endingAt: now, calendar: calendar)
        XCTAssertEqual(month.start, KanbugTime.date(from: "2026-11-27T00:00:00.000Z"))
        XCTAssertEqual(month.end, day.end)
    }

    func testDayReportCountsCreatedFixedBugsAndOverallProgress() {
        let report = ActivityReportBuilder.build(
            from: snapshots,
            period: .day,
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(report.projectCount, 2)
        XCTAssertEqual(report.createdInPeriod, 4)
        XCTAssertEqual(report.fixedInPeriod, 3)
        XCTAssertEqual(report.totalIssues, 11)
        XCTAssertEqual(report.doneIssues, 6)
        XCTAssertEqual(report.bugIssues, 4)
        XCTAssertEqual(report.bugsDone, 2)
        XCTAssertEqual(report.bugsFixedInPeriod, 1)
        XCTAssertEqual(report.completionFraction, 6.0 / 11.0, accuracy: 0.0001)
        XCTAssertEqual(
            report.statusCounts,
            [.todo: 3, .working: 1, .needsYou: 0, .error: 0, .done: 6, .deferred: 1]
        )
        XCTAssertEqual(report.statusCounts.values.reduce(0, +), report.totalIssues)
    }

    func testWeekAndMonthCountsUseTheirOwnWindows() {
        let week = ActivityReportBuilder.build(
            from: snapshots,
            period: .week,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(week.createdInPeriod, 7)
        XCTAssertEqual(week.fixedInPeriod, 6)
        XCTAssertEqual(week.bugsFixedInPeriod, 2)

        let month = ActivityReportBuilder.build(
            from: snapshots,
            period: .month,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(month.createdInPeriod, 11)
        XCTAssertEqual(month.fixedInPeriod, 6)
        XCTAssertEqual(month.bugsFixedInPeriod, 2)

        // ALP-6 was created just before the week but completed inside it, so it
        // contributes to fixedInPeriod (6) but not createdInPeriod (7).
        XCTAssertEqual(week.statusCounts[.done], 6)
    }

    func testProjectProgressAndWorkOrdering() {
        let report = ActivityReportBuilder.build(
            from: snapshots,
            period: .week,
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(report.projects.map(\.name), ["Alpha", "Beta"])
        let alpha = report.projects[0]
        XCTAssertEqual(alpha.totalIssues, 7)
        XCTAssertEqual(alpha.doneIssues, 4)
        XCTAssertEqual(alpha.fixedInPeriod, 4)
        XCTAssertEqual(alpha.createdInPeriod, 5)
        XCTAssertEqual(alpha.bugIssues, 2)
        XCTAssertEqual(alpha.bugsDone, 1)
        XCTAssertEqual(alpha.unfinishedIssues, 3)
        XCTAssertEqual(alpha.completionFraction, 4.0 / 7.0, accuracy: 0.0001)
        XCTAssertEqual(
            alpha.statusCounts,
            [.todo: 2, .working: 0, .needsYou: 0, .error: 0, .done: 4, .deferred: 1]
        )

        let beta = report.projects[1]
        XCTAssertEqual(beta.totalIssues, 4)
        XCTAssertEqual(beta.doneIssues, 2)
        XCTAssertEqual(beta.fixedInPeriod, 2)
        XCTAssertEqual(beta.createdInPeriod, 2)
        XCTAssertEqual(beta.completionFraction, 0.5, accuracy: 0.0001)
        XCTAssertEqual(
            beta.statusCounts,
            [.todo: 1, .working: 1, .needsYou: 0, .error: 0, .done: 2, .deferred: 0]
        )
        XCTAssertEqual(
            report.statusCounts,
            [.todo: 3, .working: 1, .needsYou: 0, .error: 0, .done: 6, .deferred: 1]
        )
    }

    func testNoProjectsAndEmptyProjectsStillProduceAReport() {
        let empty = ActivityReportBuilder.build(
            from: [],
            period: .day,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(empty.projectCount, 0)
        XCTAssertEqual(empty.createdInPeriod, 0)
        XCTAssertEqual(empty.fixedInPeriod, 0)
        XCTAssertEqual(empty.completionFraction, 0)

        let project = snapshot(name: "Empty", uuid: "empty", tasks: [])
        let report = ActivityReportBuilder.build(
            from: [project],
            period: .day,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(report.projectCount, 1)
        XCTAssertEqual(report.projects[0].completionFraction, 0)
    }
}
