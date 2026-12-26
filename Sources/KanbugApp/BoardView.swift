import SwiftUI
import KanbugCore

struct BoardView: View {
    @EnvironmentObject private var model: AppModel
    let projectPath: String
    let snapshot: ProjectSnapshot

    private let horizontalPadding: CGFloat = 20
    private let columnSpacing: CGFloat = 12
    private let minimumColumnWidth: CGFloat = 198

    var body: some View {
        GeometryReader { proxy in
            let fitted = (proxy.size.width - (horizontalPadding * 2) - (columnSpacing * 5)) / 6
            let columnWidth = max(minimumColumnWidth, min(380, floor(fitted)))
            let columnHeight = max(proxy.size.height - 24, 360)

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: columnSpacing) {
                    ForEach(TaskStatus.allCases, id: \.self) { status in
                        KanbanColumn(
                            status: status,
                            tasks: sorted(snapshot.tasks(with: status)),
                            onSelect: { task in
                                model.detailSelection = TaskDetailSelection(
                                    projectPath: projectPath,
                                    taskID: task.id
                                )
                            }
                        )
                        .frame(width: columnWidth, height: columnHeight, alignment: .top)
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.top, 5)
                .padding(.bottom, 19)
                .frame(minWidth: proxy.size.width, alignment: .leading)
            }
            .scrollClipDisabled(false)
        }
    }

    private func sorted(_ tasks: [KanbugTask]) -> [KanbugTask] {
        tasks.sorted { lhs, rhs in
            if lhs.priority.sortRank != rhs.priority.sortRank {
                return lhs.priority.sortRank < rhs.priority.sortRank
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id > rhs.id
        }
    }
}

private struct KanbanColumn: View {
    let status: TaskStatus
    let tasks: [KanbugTask]
    let onSelect: (KanbugTask) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: status.symbolName)
                    .kanbugFont(size: 10.5, weight: .bold)
                    .foregroundStyle(status.accent)
                Text(status.columnTitle)
                    .kanbugFont(size: 10.5, weight: .bold)
                    .tracking(0.7)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text("\(tasks.count)")
                    .kanbugFont(size: 10.5, weight: .bold, design: .rounded)
                    .foregroundStyle(status.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(status.accent.opacity(0.11)))
                    .help("\(tasks.count) in \(status.columnTitle)")
            }
            .padding(.horizontal, 13)
            .padding(.top, 13)
            .padding(.bottom, 10)

            Rectangle()
                .fill(Color.primary.opacity(0.055))
                .frame(height: 1)

            if tasks.isEmpty {
                VStack(spacing: 0) {
                    EmptyColumnPlaceholder(status: status)
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                    Spacer(minLength: 0)
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 10) {
                        ForEach(tasks) { task in
                            TaskCardView(task: task) {
                                onSelect(task)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.68))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.035), radius: 10, y: 4)
    }
}

private struct EmptyColumnPlaceholder: View {
    let status: TaskStatus

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray")
                .kanbugFont(size: 13, weight: .regular)
            Text("No issues")
                .kanbugFont(size: 11.5, weight: .medium)
        }
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(0.10),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )
        )
        .accessibilityLabel("\(status.columnTitle) is empty")
    }
}
