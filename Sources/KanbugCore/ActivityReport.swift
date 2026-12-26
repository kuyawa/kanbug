import Foundation

public enum ReportPeriod: String, CaseIterable, Identifiable, Sendable {
    case day
    case week
    case month

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: return "Day"
        case .week: return "Week"
        case .month: return "Month"
        }
    }

    public var rangeTitle: String {
        switch self {
        case .day: return "Today"
        case .week: return "Last 7 days"
        case .month: return "Last 30 days"
        }
    }

    public var dayCount: Int {
        switch self {
        case .day: return 1
        case .week: return 7
        case .month: return 30
        }
    }

    /// A rolling local-calendar window that includes today. The end is the
    /// start of tomorrow, and counts use `start <= event < end`.
    public func interval(endingAt now: Date, calendar: Calendar = .current) -> DateInterval {
        let startOfToday = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(dayCount - 1), to: startOfToday) ?? startOfToday
        let end = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
        return DateInterval(start: start, end: end)
    }
}

public struct ProjectReportSummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let totalIssues: Int
    public let statusCounts: [TaskStatus: Int]
    public let createdInPeriod: Int
    public let fixedInPeriod: Int
    public let bugIssues: Int
    public let bugsDone: Int
    public let bugsFixedInPeriod: Int
    public let openQuestions: Int

    public var doneIssues: Int { statusCounts[.done, default: 0] }
    public var workingIssues: Int { statusCounts[.working, default: 0] }

    public var completionFraction: Double {
        guard totalIssues > 0 else { return 0 }
        return Double(doneIssues) / Double(totalIssues)
    }

    public var unfinishedIssues: Int {
        max(0, totalIssues - doneIssues)
    }
}

public struct ActivityReport: Sendable {
    public let period: ReportPeriod
    public let startDate: Date
    public let endDate: Date
    public let projects: [ProjectReportSummary]

    public var projectCount: Int { projects.count }
    public var createdInPeriod: Int { projects.reduce(0) { $0 + $1.createdInPeriod } }
    public var fixedInPeriod: Int { projects.reduce(0) { $0 + $1.fixedInPeriod } }
    public var totalIssues: Int { projects.reduce(0) { $0 + $1.totalIssues } }
    public var doneIssues: Int { projects.reduce(0) { $0 + $1.doneIssues } }
    public var unfinishedIssues: Int { projects.reduce(0) { $0 + $1.unfinishedIssues } }
    public var workingIssues: Int { projects.reduce(0) { $0 + $1.workingIssues } }
    public var bugIssues: Int { projects.reduce(0) { $0 + $1.bugIssues } }
    public var bugsDone: Int { projects.reduce(0) { $0 + $1.bugsDone } }
    public var bugsFixedInPeriod: Int { projects.reduce(0) { $0 + $1.bugsFixedInPeriod } }
    public var openQuestions: Int { projects.reduce(0) { $0 + $1.openQuestions } }

    public var statusCounts: [TaskStatus: Int] {
        projects.reduce(into: [TaskStatus: Int]()) { counts, project in
            for status in TaskStatus.allCases {
                counts[status, default: 0] += project.statusCounts[status, default: 0]
            }
        }
    }

    public var completionFraction: Double {
        guard totalIssues > 0 else { return 0 }
        return Double(doneIssues) / Double(totalIssues)
    }
}

public enum ActivityReportBuilder {
    public static func build(
        from snapshots: [ProjectSnapshot],
        period: ReportPeriod,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ActivityReport {
        let interval = period.interval(endingAt: now, calendar: calendar)
        var projectSummaries: [ProjectReportSummary] = []

        for snapshot in snapshots {
            let projectID = snapshot.meta.uuid
            let projectName = snapshot.meta.name
            var createdInPeriod = 0
            var fixedInPeriod = 0
            var bugIssues = 0
            var bugsDone = 0
            var bugsFixedInPeriod = 0
            var openQuestions = 0
            var statusCounts = Dictionary(
                uniqueKeysWithValues: TaskStatus.allCases.map { ($0, 0) }
            )

            for task in snapshot.tasks {
                let createdAt = KanbugTime.date(from: task.createdAt)
                let completedAt = task.completedAt.flatMap(KanbugTime.date)
                let isBug = task.kind == .bug

                statusCounts[task.status, default: 0] += 1
                if isBug {
                    bugIssues += 1
                }
                openQuestions += task.openQuestions.count

                if let createdAt, isInRange(createdAt, interval) {
                    createdInPeriod += 1
                }

                if isBug, task.status == .done {
                    bugsDone += 1
                }

                if let completedAt, isInRange(completedAt, interval) {
                    fixedInPeriod += 1
                    if isBug {
                        bugsFixedInPeriod += 1
                    }
                }
            }

            projectSummaries.append(
                ProjectReportSummary(
                    id: projectID,
                    name: projectName,
                    totalIssues: snapshot.tasks.count,
                    statusCounts: statusCounts,
                    createdInPeriod: createdInPeriod,
                    fixedInPeriod: fixedInPeriod,
                    bugIssues: bugIssues,
                    bugsDone: bugsDone,
                    bugsFixedInPeriod: bugsFixedInPeriod,
                    openQuestions: openQuestions
                )
            )
        }

        projectSummaries.sort(by: compareProjects)

        return ActivityReport(
            period: period,
            startDate: interval.start,
            endDate: interval.end,
            projects: projectSummaries
        )
    }

    private static func isInRange(_ date: Date, _ interval: DateInterval) -> Bool {
        date >= interval.start && date < interval.end
    }

    private static func compareProjects(_ lhs: ProjectReportSummary, _ rhs: ProjectReportSummary) -> Bool {
        if lhs.fixedInPeriod != rhs.fixedInPeriod {
            return lhs.fixedInPeriod > rhs.fixedInPeriod
        }
        if lhs.doneIssues != rhs.doneIssues {
            return lhs.doneIssues > rhs.doneIssues
        }
        if lhs.totalIssues != rhs.totalIssues {
            return lhs.totalIssues > rhs.totalIssues
        }
        let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if nameOrder != .orderedSame {
            return nameOrder == .orderedAscending
        }
        return lhs.id < rhs.id
    }

}
