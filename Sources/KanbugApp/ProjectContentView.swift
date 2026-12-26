import SwiftUI
import KanbugCore

struct ProjectContentView: View {
    @EnvironmentObject private var model: AppModel
    let projectPath: String

    private var state: ProjectViewState? { model.states[projectPath] }

    var body: some View {
        ZStack {
            BoardBackground()

            if let state {
                if let warning = state.pathWarning {
                    MissingProjectFolderView(
                        warning: warning,
                        projectName: state.snapshot?.meta.name ?? "This project"
                    )
                } else if let snapshot = state.snapshot {
                    loadedView(state: state, snapshot: snapshot)
                } else if let failure = state.failure {
                    ProjectUnavailableView(failure: failure)
                } else {
                    LoadingProjectView()
                }
            } else {
                LoadingProjectView()
            }
        }
    }

    private func loadedView(state: ProjectViewState, snapshot: ProjectSnapshot) -> some View {
        VStack(spacing: 0) {
            ProjectHeader(
                projectPath: snapshot.meta.projectPath ?? "No project folder recorded",
                snapshot: snapshot,
                state: state
            )

            if let failure = state.failure {
                ProjectFailureBanner(failure: failure)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }

            switch model.viewMode {
            case .board:
                BoardView(projectPath: projectPath, snapshot: snapshot)
            case .list:
                TaskListView(
                    projectPath: projectPath,
                    snapshot: snapshot,
                    filter: $model.listFilter,
                    sort: $model.listSort
                )
            case .report:
                EmptyView()
            }
        }
    }
}

private struct ProjectHeader: View {
    let projectPath: String
    let snapshot: ProjectSnapshot
    let state: ProjectViewState

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(snapshot.meta.name)
                    .kanbugFont(size: 26, weight: .bold, design: .rounded)
                    .lineLimit(1)
                Text(projectPath)
                    .kanbugFont(size: 10.5, design: .monospaced)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 7) {
                    LiveIndicator(isLive: state.subscriptionName != nil)
                    if let lastSuccess = state.lastSuccess {
                        Text("Loaded \(DisplayFormat.clockTime(lastSuccess))")
                            .kanbugFont(size: 10.5, design: .monospaced)
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(taskSummary)
                    .kanbugFont(size: 11.5)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 17)
        .padding(.bottom, 13)
    }

    private var taskSummary: String {
        let total = snapshot.tasks.count
        let done = snapshot.tasks.filter { $0.status == .done }.count
        let noun = total == 1 ? "issue" : "issues"
        return "\(total) \(noun) · \(done) done"
    }
}

private struct LiveIndicator: View {
    let isLive: Bool

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(isLive ? Color(nsColor: .systemGreen) : Color(nsColor: .systemOrange))
                .frame(width: 5, height: 5)
            Text(isLive ? "LIVE" : "MANUAL")
                .kanbugFont(size: 9, weight: .bold)
                .tracking(0.6)
                .foregroundStyle(isLive ? Color(nsColor: .systemGreen) : Color(nsColor: .systemOrange))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(
                (isLive ? Color(nsColor: .systemGreen) : Color(nsColor: .systemOrange)).opacity(0.10)
            )
        )
        .help(
            isLive
                ? "Updates automatically after committed changes."
                : "Live notifications are unavailable. Use the refresh button after changes."
        )
    }
}

private struct MissingProjectFolderView: View {
    let warning: ProjectPathWarning
    let projectName: String

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 11) {
                Image(systemName: "folder.badge.questionmark")
                    .kanbugFont(size: 30, weight: .semibold)
                    .foregroundStyle(Color(nsColor: .systemOrange))
                Text(projectName)
                    .kanbugFont(size: 17, weight: .semibold, design: .rounded)
                    .foregroundStyle(.secondary)
                Text(warning.title)
                    .kanbugFont(size: 25, weight: .bold, design: .rounded)
                Text(warning.message)
                    .kanbugFont(size: 12.5)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("The board and list are unavailable for this project. Choose another project in the sidebar, or ask your agent to relink this database.")
                    .kanbugFont(size: 12)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(width: min(560, max(0, proxy.size.width - 48)))
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

private struct ProjectFailureBanner: View {
    let failure: ProjectFailure

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .kanbugFont(size: 12, weight: .semibold)
                .foregroundStyle(Color(nsColor: .systemOrange))
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(failure.title)
                    .kanbugFont(size: 12, weight: .semibold)
                Text(failure.message)
                    .kanbugFont(size: 11.5)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .systemOrange).opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .systemOrange).opacity(0.18), lineWidth: 1)
        )
    }
}

private struct LoadingProjectView: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            Text("Opening project…")
                .kanbugFont(size: 13)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ProjectUnavailableView: View {
    let failure: ProjectFailure

    private var symbolName: String {
        switch failure {
        case .missingDatabase: return "externaldrive.badge.questionmark"
        case .unsupportedSchema: return "exclamationmark.triangle"
        case .read: return "doc.text.magnifyingglass"
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color(nsColor: .systemOrange).opacity(0.10))
                    .frame(width: 72, height: 72)
                Image(systemName: symbolName)
                    .kanbugFont(size: 28, weight: .medium)
                    .foregroundStyle(Color(nsColor: .systemOrange))
            }

            Text(failure.title)
                .kanbugFont(size: 22, weight: .bold, design: .rounded)

            Text(failure.message)
                .kanbugFont(size: 13)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 510)
                .fixedSize(horizontal: false, vertical: true)

            Text("Use the refresh button in the toolbar after the database is available or fixed.")
                .kanbugFont(size: 11.5)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: 620)
    }
}
