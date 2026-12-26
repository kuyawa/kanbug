import SwiftUI
import AppKit
import KanbugCore

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    private var selection: Binding<String?> {
        Binding(
            get: { model.selectedPath },
            set: { model.select($0) }
        )
    }

    private var sortedProjectPaths: [String] {
        model.projectPaths.sorted { left, right in
            let comparison = model.displayName(for: left)
                .localizedCaseInsensitiveCompare(model.displayName(for: right))
            return comparison == .orderedSame ? left < right : comparison == .orderedAscending
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SidebarBrandHeader()

            List(selection: selection) {
                Section {
                    ForEach(sortedProjectPaths, id: \.self) { path in
                        SidebarProjectRow(path: path)
                            .tag(path)
                    }
                } header: {
                    Text("PROJECTS")
                        .kanbugFont(size: 10, weight: .bold)
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)
                }
            }
            .listStyle(.sidebar)

            SidebarFooter()
        }
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.25))
    }
}

private struct SidebarBrandHeader: View {
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.kanbugIconRed)
                    .frame(width: 34, height: 34)
                Image(systemName: "ladybug.fill")
                    .kanbugFont(size: 16, weight: .semibold)
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Kanbug")
                    .kanbugFont(size: 17, weight: .bold, design: .rounded)
                Text("Agent workboards")
                    .kanbugFont(size: 10.5)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 15)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }
}

private struct SidebarProjectRow: View {
    @EnvironmentObject private var model: AppModel
    let path: String

    private var state: ProjectViewState? { model.states[path] }
    private var name: String { model.displayName(for: path) }
    private var counts: [TaskStatus: Int] { model.counts(for: path) }

    private var attentionStatuses: [TaskStatus] {
        [.working, .needsYou, .error].filter { (counts[$0] ?? 0) > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "square.stack.3d.up.fill")
                    .kanbugFont(size: 11, weight: .semibold)
                    .foregroundStyle(Color(nsColor: .systemBlue).opacity(0.85))
                Text(name)
                    .kanbugFont(size: 13, weight: .semibold)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if state?.pathWarning != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .kanbugFont(size: 10, weight: .semibold)
                        .foregroundStyle(Color(nsColor: .systemOrange))
                        .help("Project folder missing")
                        .accessibilityLabel("Project folder missing")
                }
                if state?.isLoading == true {
                    ProgressView()
                        .controlSize(.mini)
                }
            }

            if let snapshot = state?.snapshot {
                if state?.pathWarning != nil {
                    Label("Project folder missing", systemImage: "exclamationmark.triangle.fill")
                        .kanbugFont(size: 10.5, weight: .medium)
                        .foregroundStyle(Color(nsColor: .systemOrange))
                } else if attentionStatuses.isEmpty {
                    Text(snapshot.tasks.isEmpty ? "No tasks yet" : "No attention needed")
                        .kanbugFont(size: 10.5)
                        .foregroundStyle(.tertiary)
                } else {
                    HStack(spacing: 5) {
                        ForEach(attentionStatuses, id: \.self) { status in
                            SidebarStatusBadge(status: status, count: counts[status] ?? 0)
                        }
                    }
                }
            } else if state?.failure != nil {
                Label("Unavailable", systemImage: "exclamationmark.triangle.fill")
                    .kanbugFont(size: 10.5, weight: .medium)
                    .foregroundStyle(Color(nsColor: .systemOrange))
            } else {
                Text("Opening project…")
                    .kanbugFont(size: 10.5)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 5)
        .help(state?.pathWarning?.message ?? state?.snapshot?.meta.projectPath ?? path)
    }
}

private struct SidebarStatusBadge: View {
    let status: TaskStatus
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: status.symbolName)
                .kanbugFont(size: 8, weight: .bold)
            Text("\(count)")
                .kanbugFont(size: 10, weight: .semibold, design: .rounded)
        }
        .foregroundStyle(status.accent)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(status.accent.opacity(0.11)))
        .help("\(count) \(status.displayName.lowercased())")
    }
}

private struct SidebarFooter: View {
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                NSWorkspace.shared.open(KanbugProject.projectsDirectoryURL)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "folder")
                        .kanbugFont(size: 11, weight: .medium)
                        .frame(width: 12, height: 15)
                        .foregroundStyle(isHovering ? Color.accentColor : Color.secondary)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Read only - automatic updates")
                        Text("Databases in App folder")
                    }
                    .kanbugFont(size: 10.5)
                    .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 11)
                .padding(.bottom, 11)
                .contentShape(Rectangle())
                .background(isHovering ? Color.primary.opacity(0.045) : Color.clear)
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help("Show the database folder in Finder")
            .accessibilityLabel("Open database folder")
            .accessibilityValue("Read only - automatic updates. Databases in App folder.")
            .accessibilityHint("Opens the Application Support Projects folder in Finder")
        }
    }
}
