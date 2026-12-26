import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var appearance: AppearanceStore

    private var projectViewIsUnavailable: Bool {
        guard model.viewMode != .report, let path = model.selectedPath else { return false }
        return model.states[path]?.pathWarning != nil
    }

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 232, ideal: 256, max: 310)
        } detail: {
            Group {
                if model.viewMode == .report {
                    ReportView()
                } else if let path = model.selectedPath {
                    ProjectContentView(projectPath: path)
                } else {
                    WelcomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .tint(Color(nsColor: .systemBlue))
        .toolbar {
            toolbarControls
        }
        .sheet(item: $model.detailSelection) { selection in
            TaskDetailView(selection: selection)
                .environmentObject(model)
        }
        .background(WindowSizeMemory())
    }

    @ToolbarContentBuilder
    private var toolbarControls: some ToolbarContent {
        // Two deliberate groups: view mode, then actions. macOS 26 can split
        // automatic glass backgrounds into several pills, so each custom
        // capsule suppresses the shared background and stays visually unified.
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .primaryAction) {
                ViewModeToolbarGroup()
                    .disabled(projectViewIsUnavailable)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                ToolbarControlsGroup()
                    .disabled(projectViewIsUnavailable)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .primaryAction) {
                ViewModeToolbarGroup()
                    .disabled(projectViewIsUnavailable)
            }
            ToolbarItem(placement: .primaryAction) {
                ToolbarControlsGroup()
                    .disabled(projectViewIsUnavailable)
            }
        }
    }
}

private struct ViewModeToolbarGroup: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProjectViewMode.allCases) { mode in
                Button {
                    model.viewMode = mode
                } label: {
                    Image(systemName: mode.symbolName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(
                            model.viewMode == mode
                                ? Color(nsColor: .systemBlue)
                                : Color.primary.opacity(0.78)
                        )
                }
                .buttonStyle(ToolbarClusterButtonStyle(isSelected: model.viewMode == mode))
                .help("\(mode.title) view")
                .accessibilityLabel("\(mode.title) view")
                .accessibilityAddTraits(model.viewMode == mode ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }
}

private struct ToolbarControlsGroup: View {
    var body: some View {
        HStack(spacing: 0) {
            RefreshToolbarButton()
            TextSizeToolbarButton()
            ThemeToolbarButton()
            HelpToolbarButton()
        }
        .buttonStyle(ToolbarClusterButtonStyle())
        .padding(.horizontal, 3)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }
}

private struct ToolbarClusterButtonStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        ToolbarClusterButton(configuration: configuration, isSelected: isSelected)
    }
}

private struct ToolbarClusterButton: View {
    let configuration: ButtonStyleConfiguration
    var isSelected = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .frame(width: 31, height: 30)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? Color(nsColor: .systemBlue).opacity(0.20)
                            : Color.primary.opacity(
                                configuration.isPressed ? 0.16 : (isHovering && isEnabled ? 0.08 : 0)
                            )
                    )
            )
            .opacity(isEnabled ? 1 : 0.38)
            .onHover { isHovering = $0 }
    }
}

private struct ThemeToolbarButton: View {
    @EnvironmentObject private var appearance: AppearanceStore

    var body: some View {
        Button {
            appearance.cycleTheme()
        } label: {
            Image(systemName: appearance.theme.symbolName)
                .font(.system(size: 15, weight: .medium))
        }
        .help("Appearance: \(appearance.theme.title) (click for \(appearance.theme.next.title))")
        .accessibilityLabel("Appearance: \(appearance.theme.title)")
        .accessibilityHint("Cycles System, Light, and Dark")
    }
}

private struct TextSizeToolbarButton: View {
    @EnvironmentObject private var appearance: AppearanceStore

    var body: some View {
        Button {
            appearance.cycleTextSize()
        } label: {
            HStack(alignment: .lastTextBaseline, spacing: 1) {
                Text("A")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                Text("A")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
            }
            .frame(minWidth: 26)
        }
        .help("Text size: \(appearance.textSize.title) (click for \(appearance.textSize.next.title))")
        .accessibilityLabel("Text size: \(appearance.textSize.title)")
        .accessibilityHint("Cycles Small, Medium, and Large")
    }
}

private struct HelpToolbarButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: "help")
        } label: {
            Image(systemName: "questionmark")
                .font(.system(size: 15, weight: .medium))
        }
        .help("Kanbug Help")
        .accessibilityLabel("Open Kanbug Help")
    }
}

private struct RefreshToolbarButton: View {
    @EnvironmentObject private var model: AppModel

    private var isLoading: Bool {
        guard let path = model.selectedPath else { return false }
        return model.states[path]?.isLoading ?? false
    }

    var body: some View {
        Button {
            model.refreshSelectedNow()
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 15, weight: .medium))
                .opacity(isLoading ? 0.5 : 1)
        }
        .help("Reload selected project (⌘R)")
        .accessibilityLabel("Reload selected project")
        .disabled(model.selectedPath == nil)
    }
}

struct BoardBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color(nsColor: .underPageBackgroundColor).opacity(0.72)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    private var hasProjects: Bool { !model.projectPaths.isEmpty }
    private var initCommand: String {
        "\(HelpContent.quotedCLIPath) --project \"/path/to/project\" init"
    }

    var body: some View {
        ZStack {
            BoardBackground()

            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.kanbugIconRed)
                        .frame(width: 84, height: 84)
                    Image(systemName: "ladybug.fill")
                        .kanbugFont(size: 36, weight: .semibold)
                        .foregroundStyle(.white)
                }
                .padding(.bottom, 24)

                Text(hasProjects ? "Choose a project" : "No projects yet")
                    .kanbugFont(size: 32, weight: .bold, design: .rounded)

                Text(
                    hasProjects
                        ? "Select a project in the sidebar to see its live board."
                        : "Ask an agent to initialize a project with the bundled CLI. Every database in Kanbug's Application Support folder appears here automatically."
                )
                .kanbugFont(size: 15)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 470)
                .padding(.top, 8)

                if !hasProjects {
                    Button {
                        openWindow(id: "help")
                    } label: {
                        Label("View Agent Guide", systemImage: "book.closed")
                            .kanbugFont(size: 14, weight: .semibold)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 24)

                    Text(initCommand)
                        .kanbugFont(size: 11.5, design: .monospaced)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor).opacity(0.72))
                        )
                        .padding(.top, 14)

                    Text("No Add Project is needed. Databases live in \(HelpContent.abbreviatedProjectsPath).")
                        .kanbugFont(size: 11.5)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 560)
                        .padding(.top, 12)
                }
            }
            .padding(40)
        }
    }
}
