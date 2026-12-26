import SwiftUI
import KanbugCore

enum ProjectViewMode: String, CaseIterable, Identifiable {
    case board
    case list
    case report

    var id: String { rawValue }

    var title: String {
        switch self {
        case .board: return "Board"
        case .list: return "List"
        case .report: return "Report"
        }
    }

    var symbolName: String {
        switch self {
        case .board: return "rectangle.split.3x1"
        case .list: return "list.bullet"
        case .report: return "chart.bar.fill"
        }
    }
}

private enum TaskListMetrics {
    static let accentWidth: CGFloat = 3
    static let columnSpacing: CGFloat = 12
    static let statusWidth: CGFloat = 104
    static let dateWidth: CGFloat = 62
    static let horizontalPadding: CGFloat = 20
    static let rowInnerPadding: CGFloat = 12
}

// Widths for the selected-value part of the native pull-down pickers, fitted
// to the widest state, type, or sort label. The static "State:" / "Type:" /
// "Sort:" prefix stays outside the pop-up so the picker itself is stable.
private enum TaskListPickerWidth {
    static let state: CGFloat = 113
    static let type: CGFloat = 107
    static let sort: CGFloat = 160
}

struct TaskListView: View {
    @EnvironmentObject private var model: AppModel
    let projectPath: String
    let snapshot: ProjectSnapshot
    @Binding var filter: TaskListFilter
    @Binding var sort: TaskListSort

    private var visibleTasks: [KanbugTask] {
        snapshot.tasks.listResults(filter: filter, sort: sort)
    }

    private var canReset: Bool {
        filter.isActive || sort != .workingFirst
    }

    var body: some View {
        VStack(spacing: 0) {
            listControls

            if snapshot.tasks.isEmpty {
                emptyState(
                    symbol: "tray",
                    title: "No tasks yet",
                    message: "This project's database has no tasks to list."
                )
            } else if visibleTasks.isEmpty {
                filteredEmptyState
            } else {
                columnHeader
                Rectangle()
                    .fill(Color.primary.opacity(0.06))
                    .frame(height: 1)
                    .padding(.horizontal, TaskListMetrics.horizontalPadding)
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(visibleTasks) { task in
                            TaskListRow(projectPath: projectPath, task: task)
                        }
                    }
                    .padding(.horizontal, TaskListMetrics.horizontalPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var listControls: some View {
        HStack(spacing: 10) {
            stateFilter
            typeFilter
            sortControl
            Spacer(minLength: 12)
            Text(resultSummary)
                .kanbugFont(size: 11.5, weight: .medium)
                .foregroundStyle(.secondary)
                .fixedSize()
            Button("Reset") {
                filter.reset()
                sort = .workingFirst
            }
            .buttonStyle(.borderless)
            .kanbugFont(size: 11.5, weight: .medium)
            .disabled(!canReset)
            .help("Reset filters and sort to the default list view.")
        }
        .padding(.horizontal, TaskListMetrics.horizontalPadding)
        .padding(.top, 2)
        .padding(.bottom, 10)
    }

    private var resultSummary: String {
        let total = snapshot.tasks.count
        let visible = visibleTasks.count
        if filter.isActive {
            return "\(visible) of \(total) tasks"
        }
        return total == 1 ? "1 task" : "\(total) tasks"
    }

    private var stateFilter: some View {
        HStack(spacing: 5) {
            Image(systemName: "flag.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("State:")
                .foregroundStyle(.secondary)
            Picker("State", selection: $filter.status) {
                Text("All states").tag(TaskStatus?.none)
                Divider()
                ForEach(TaskStatus.allCases, id: \.self) { status in
                    Text(status.displayName).tag(Optional(status))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: TaskListPickerWidth.state, alignment: .leading)
        }
        .help("Filter the list by state")
        .accessibilityLabel("State filter: \(filter.status?.displayName ?? "All states")")
    }

    private var typeFilter: some View {
        HStack(spacing: 5) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("Type:")
                .foregroundStyle(.secondary)
            Picker("Type", selection: $filter.kind) {
                Text("All types").tag(TaskKind?.none)
                Divider()
                ForEach(TaskKind.allCases, id: \.self) { kind in
                    Text(kind.displayName).tag(Optional(kind))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: TaskListPickerWidth.type, alignment: .leading)
        }
        .help("Filter the list by type")
        .accessibilityLabel("Type filter: \(filter.kind?.displayName ?? "All types")")
    }

    private var sortControl: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("Sort:")
                .foregroundStyle(.secondary)
            Picker("Sort", selection: $sort) {
                ForEach(TaskListSort.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: TaskListPickerWidth.sort, alignment: .leading)
        }
        .help("Sort: \(sort.title) — \(sort.detail)")
        .accessibilityLabel("Sort: \(sort.title)")
    }

    private var columnHeader: some View {
        HStack(spacing: TaskListMetrics.columnSpacing) {
            Color.clear
                .frame(width: TaskListMetrics.accentWidth, height: 1)
            Text("TASK")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("STATE")
                .frame(width: TaskListMetrics.statusWidth, alignment: .leading)
            Text("CREATED")
                .frame(width: TaskListMetrics.dateWidth, alignment: .trailing)
            Text("UPDATED")
                .frame(width: TaskListMetrics.dateWidth, alignment: .trailing)
        }
        .kanbugFont(size: 9.5, weight: .bold)
        .tracking(0.7)
        .foregroundStyle(.tertiary)
        .padding(.horizontal, TaskListMetrics.horizontalPadding + TaskListMetrics.rowInnerPadding)
        .padding(.top, 2)
        .padding(.bottom, 7)
    }

    private var filteredEmptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .kanbugFont(size: 26, weight: .medium)
                .foregroundStyle(.tertiary)
            Text("No tasks match these filters")
                .kanbugFont(size: 15, weight: .semibold, design: .rounded)
            Text("Try another state or type, or reset the list controls.")
                .kanbugFont(size: 12)
                .foregroundStyle(.secondary)
            Button("Clear filters") {
                filter.reset()
            }
            .buttonStyle(.bordered)
            .padding(.top, 2)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func emptyState(symbol: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .kanbugFont(size: 28, weight: .medium)
                .foregroundStyle(.tertiary)
            Text(title)
                .kanbugFont(size: 17, weight: .semibold, design: .rounded)
            Text(message)
                .kanbugFont(size: 12.5)
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TaskListRow: View {
    @EnvironmentObject private var model: AppModel
    let projectPath: String
    let task: KanbugTask

    @State private var isHovering = false

    var body: some View {
        Button {
            model.detailSelection = TaskDetailSelection(projectPath: projectPath, taskID: task.id)
        } label: {
            HStack(spacing: TaskListMetrics.columnSpacing) {
                Capsule()
                    .fill(task.status.accent.opacity(0.9))
                    .frame(width: TaskListMetrics.accentWidth, height: 42)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(task.key)
                            .kanbugFont(size: 10.5, weight: .bold, design: .monospaced)
                            .foregroundStyle(task.status.accent)
                        HStack(spacing: 4) {
                            Image(systemName: task.kind.symbolName)
                                .font(.system(size: 8.5, weight: .semibold))
                            Text(task.kind.displayName)
                        }
                        .kanbugFont(size: 9.5, weight: .medium)
                        .foregroundStyle(.secondary)
                        if let release = task.release {
                            MetaChip(text: release.displayName, color: Color(nsColor: .systemBlue))
                        }
                        if task.priority != .normal {
                            MetaChip(text: task.priority.displayName.uppercased(), color: task.priority.accent)
                        }
                        if !task.openQuestions.isEmpty {
                            HStack(spacing: 3) {
                                Image(systemName: "questionmark.bubble.fill")
                                    .font(.system(size: 9))
                                Text("\(task.openQuestions.count)")
                                    .kanbugFont(size: 10, weight: .semibold, design: .rounded)
                            }
                            .foregroundStyle(Color(nsColor: .systemPurple))
                            .help("\(task.openQuestions.count) open question\(task.openQuestions.count == 1 ? "" : "s")")
                        }
                        if task.lastErrorEvent != nil {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Color(nsColor: .systemOrange))
                                .help("This task has a recent error.")
                        }
                    }
                    Text(task.title)
                        .kanbugFont(size: 13, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 8)

                ListStatusChip(status: task.status)
                    .frame(width: TaskListMetrics.statusWidth, alignment: .leading)
                Text(DisplayFormat.relativeDay(task.createdAt))
                    .kanbugFont(size: 10.5, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .frame(width: TaskListMetrics.dateWidth, alignment: .trailing)
                Text(DisplayFormat.relativeDay(task.updatedAt))
                    .kanbugFont(size: 10.5, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .frame(width: TaskListMetrics.dateWidth, alignment: .trailing)
            }
            .padding(.horizontal, TaskListMetrics.rowInnerPadding)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        Color(nsColor: .controlBackgroundColor)
                            .opacity(isHovering ? 0.84 : 0.58)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isHovering ? task.status.accent.opacity(0.36) : Color.primary.opacity(0.055),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Open details for \(task.key)")
        .accessibilityLabel("\(task.key), \(task.title), \(task.status.displayName)")
    }
}

private struct ListStatusChip: View {
    let status: TaskStatus

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: status.symbolName)
                .font(.system(size: 9, weight: .bold))
            Text(status.displayName)
                .kanbugFont(size: 10, weight: .semibold)
                .lineLimit(1)
        }
        .foregroundStyle(status.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(status.accent.opacity(0.11)))
    }
}
