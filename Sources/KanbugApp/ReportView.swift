import SwiftUI
import KanbugCore

struct ReportView: View {
    @EnvironmentObject private var model: AppModel

    private var snapshots: [ProjectSnapshot] {
        model.projectPaths.compactMap { model.states[$0]?.snapshot }
    }

    private var report: ActivityReport {
        ActivityReportBuilder.build(from: snapshots, period: model.reportPeriod)
    }

    var body: some View {
        ZStack {
            BoardBackground()

            if model.projectPaths.isEmpty {
                reportEmptyState
            } else if snapshots.isEmpty {
                reportLoadingState
            } else {
                reportPage(report, loadedCount: snapshots.count)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reportEmptyState: some View {
        VStack(spacing: 11) {
            Image(systemName: "chart.bar.fill")
                .kanbugFont(size: 30, weight: .medium)
                .foregroundStyle(.tertiary)
            Text("No projects to report on yet")
                .kanbugFont(size: 21, weight: .semibold, design: .rounded)
            Text("Initialize a project database with the CLI and its activity will appear here automatically.")
                .kanbugFont(size: 13)
                .foregroundStyle(.secondary)
        }
        .padding(36)
        .frame(maxWidth: 520)
    }

    private var reportLoadingState: some View {
        VStack(spacing: 11) {
            ProgressView()
                .controlSize(.small)
            Text("Loading all projects…")
                .kanbugFont(size: 13)
                .foregroundStyle(.secondary)
        }
    }

    private func reportPage(_ report: ActivityReport, loadedCount: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                reportHeader(report, loadedCount: loadedCount)
                metricGrid(report)

                if loadedCount < model.projectPaths.count {
                    Text(
                        "\(model.projectPaths.count - loadedCount) project\(model.projectPaths.count - loadedCount == 1 ? "" : "s") could not be loaded and \(model.projectPaths.count - loadedCount == 1 ? "is" : "are") not included."
                    )
                    .kanbugFont(size: 11.5)
                    .foregroundStyle(Color(nsColor: .systemOrange))
                }

                statusSection(report)
                projectSection(report)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func reportHeader(_ report: ActivityReport, loadedCount: Int) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Activity report")
                    .kanbugFont(size: 28, weight: .bold, design: .rounded)
                Text("\(projectScope(loadedCount: loadedCount)) · \(report.period.rangeTitle) · \(dateRange(report))")
                    .kanbugFont(size: 12.5)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 10)

            Picker("Report range", selection: $model.reportPeriod) {
                ForEach(ReportPeriod.allCases) { period in
                    Text(period.title).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)
            .help("Show today, the last 7 days, or the last 30 days")
            .accessibilityLabel("Report range")
        }
    }

    private func projectScope(loadedCount: Int) -> String {
        if loadedCount < model.projectPaths.count {
            return "\(loadedCount) of \(model.projectPaths.count) projects loaded"
        }
        return report.projectCount == 1 ? "1 project" : "All \(report.projectCount) projects"
    }

    private func dateRange(_ report: ActivityReport) -> String {
        let end = report.endDate.addingTimeInterval(-1)
        let endText = end.formatted(.dateTime.month(.abbreviated).day().year())
        guard report.period != .day else { return endText }
        let start = report.startDate.formatted(.dateTime.month(.abbreviated).day().year())
        return "\(start) – \(endText)"
    }

    private func metricGrid(_ report: ActivityReport) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(minimum: 170), spacing: 12),
            count: 4
        )
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ReportMetricCard(
                title: "Issues created",
                value: "\(report.createdInPeriod)",
                caption: "New issues in this range",
                symbol: "plus.circle.fill",
                tint: Color(nsColor: .systemBlue)
            )
            ReportMetricCard(
                title: "Issues fixed",
                value: "\(report.fixedInPeriod)",
                caption: "Resolutions in this range",
                symbol: "checkmark.circle.fill",
                tint: Color(nsColor: .systemGreen)
            )
            ReportMetricCard(
                title: "Bug fixes",
                value: "\(report.bugsFixedInPeriod)",
                caption: "\(report.bugsDone) of \(report.bugIssues) bugs done",
                symbol: "ladybug.fill",
                tint: Color(nsColor: .systemOrange)
            )
            ReportMetricCard(
                title: "Overall progress",
                value: "\(percentText(report.completionFraction))",
                caption: "\(report.doneIssues) of \(report.totalIssues) issues done",
                symbol: "chart.bar.fill",
                tint: Color(nsColor: .systemPurple)
            )
        }
    }

    private func statusSection(_ report: ActivityReport) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("Status totals")
                    .kanbugFont(size: 20, weight: .bold, design: .rounded)
                Spacer()
                Text("Current state of all \(report.totalIssues) issues")
                    .kanbugFont(size: 11.5)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                ReportStatusBar(counts: report.statusCounts, total: report.totalIssues)

                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(minimum: 100), spacing: 8),
                        count: TaskStatus.allCases.count
                    ),
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(TaskStatus.allCases, id: \.self) { status in
                        ReportStatusCard(
                            status: status,
                            count: report.statusCounts[status, default: 0]
                        )
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private func projectSection(_ report: ActivityReport) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("Projects by work done")
                    .kanbugFont(size: 20, weight: .bold, design: .rounded)
                Spacer()
                Text("Most fixed in this range first")
                    .kanbugFont(size: 11.5)
                    .foregroundStyle(.secondary)
            }
            Text("The bar shows each project's overall completion; counts show work in the selected range.")
                .kanbugFont(size: 11.5)
                .foregroundStyle(.tertiary)

            VStack(spacing: 10) {
                ForEach(report.projects) { summary in
                    ReportProjectCard(summary: summary)
                }
            }
        }
    }

    private func percentText(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }
}

private struct ReportMetricCard: View {
    let title: String
    let value: String
    let caption: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title.uppercased())
                    .kanbugFont(size: 10, weight: .bold)
                    .tracking(0.7)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Text(value)
                .kanbugFont(size: 28, weight: .bold, design: .rounded)
            Text(caption)
                .kanbugFont(size: 11.5)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct ReportProjectCard: View {
    let summary: ProjectReportSummary

    private var percent: String {
        "\(Int((min(max(summary.completionFraction, 0), 1) * 100).rounded()))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(summary.name)
                    .kanbugFont(size: 16.5, weight: .semibold, design: .rounded)
                    .lineLimit(1)
                Spacer(minLength: 6)
                HStack(spacing: 14) {
                    Text("\(summary.createdInPeriod) created")
                        .foregroundStyle(Color(nsColor: .systemBlue))
                    Text("\(summary.fixedInPeriod) fixed")
                        .foregroundStyle(Color(nsColor: .systemGreen))
                }
                .kanbugFont(size: 11.5, weight: .semibold)
                .fixedSize()
            }

            Text(
                "\(summary.totalIssues) issues · \(summary.workingIssues) working · \(summary.bugIssues) bugs (\(summary.bugsFixedInPeriod) fixed in range) · \(summary.openQuestions) open questions"
            )
            .kanbugFont(size: 11.5)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            ReportProgressBar(fraction: summary.completionFraction)
            HStack {
                Text("\(summary.doneIssues) of \(summary.totalIssues) done")
                Spacer()
                Text(percent)
            }
            .kanbugFont(size: 11, weight: .medium)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct ReportProgressBar: View {
    let fraction: Double

    private var clampedFraction: Double {
        min(max(fraction, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.075))
                Capsule()
                    .fill(Color(nsColor: .systemGreen))
                    .frame(width: proxy.size.width * clampedFraction)
            }
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Overall completion")
        .accessibilityValue("\(Int((clampedFraction * 100).rounded()))%")
    }
}

private struct ReportStatusBar: View {
    let counts: [TaskStatus: Int]
    let total: Int

    var body: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 2
            let statuses = TaskStatus.allCases.filter { counts[$0, default: 0] > 0 }
            let availableWidth = max(
                0,
                proxy.size.width - spacing * CGFloat(max(0, statuses.count - 1))
            )
            HStack(spacing: spacing) {
                ForEach(statuses, id: \.self) { status in
                    Rectangle()
                        .fill(status.accent)
                        .frame(
                            width: availableWidth
                                * CGFloat(counts[status, default: 0])
                                / CGFloat(max(total, 1))
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 14)
        .background(Capsule().fill(Color.primary.opacity(0.075)))
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Status distribution")
        .accessibilityValue(
            TaskStatus.allCases
                .map { "\($0.displayName) \(counts[$0, default: 0])" }
                .joined(separator: ", ")
        )
    }
}

private struct ReportStatusCard: View {
    let status: TaskStatus
    let count: Int

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(status.accent)
                .frame(width: 8, height: 8)
            Text(status.displayName)
                .kanbugFont(size: 12, weight: .semibold)
                .foregroundStyle(count == 0 ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(count)")
                .kanbugFont(size: 20, weight: .bold, design: .rounded)
                .foregroundStyle(count == 0 ? .secondary : .primary)
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(status.displayName): \(count) \(count == 1 ? "issue" : "issues")")
    }
}
