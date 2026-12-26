import SwiftUI
import AppKit
import Combine

@main
struct KanbugApp: App {
    @NSApplicationDelegateAdaptor(KanbugAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var appearance = AppearanceStore()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Kanbug") {
            RootView()
                .environmentObject(model)
                .environmentObject(appearance)
                .environment(\.kanbugFontScale, appearance.textSize.scale)
                .preferredColorScheme(appearance.theme.colorScheme)
                .frame(minWidth: 1120, minHeight: 700)
                .task { model.start() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    model.refreshAll()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                    model.refreshAll()
                }
        }
        .defaultSize(width: WindowPreferences.initialSize.width, height: WindowPreferences.initialSize.height)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .help) {
                Button("Using Kanbug with AI Agents") {
                    openWindow(id: "help")
                }
            }
            CommandMenu("Project") {
                Button("Refresh Selected Project") {
                    model.refreshSelectedNow()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(model.selectedPath == nil)
            }
        }

        Window("Kanbug Help", id: "help") {
            HelpView()
                .environmentObject(appearance)
                .environment(\.kanbugFontScale, appearance.textSize.scale)
                .preferredColorScheme(appearance.theme.colorScheme)
        }
        .defaultSize(width: 880, height: 900)
        .windowResizability(.contentMinSize)
    }
}
