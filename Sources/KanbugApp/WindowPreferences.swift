import SwiftUI
import AppKit

enum WindowPreferences {
    static let widthDefaultsKey = "KanbugMainWindowWidth"
    static let heightDefaultsKey = "KanbugMainWindowHeight"
    static let defaultSize = CGSize(width: 1580, height: 920)
    static let minimumSize = CGSize(width: 1120, height: 700)

    static var savedSize: CGSize? {
        let defaults = UserDefaults.standard
        let width = defaults.double(forKey: widthDefaultsKey)
        let height = defaults.double(forKey: heightDefaultsKey)
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    static var initialSize: CGSize {
        let size = savedSize ?? defaultSize
        return CGSize(
            width: max(size.width, minimumSize.width),
            height: max(size.height, minimumSize.height)
        )
    }

    static func save(_ size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        let defaults = UserDefaults.standard
        defaults.set(Double(size.width), forKey: widthDefaultsKey)
        defaults.set(Double(size.height), forKey: heightDefaultsKey)
    }
}

final class KanbugAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}

/// Attached to the main window's content. The help window is deliberately not
/// wired to this view, so resizing Help never overwrites the main window size.
struct WindowSizeMemory: NSViewRepresentable {
    final class Coordinator {
        private weak var window: NSWindow?
        private var observerTokens: [NSObjectProtocol] = []
        private var didRestore = false

        func attach(to window: NSWindow?) {
            guard let window else {
                detach()
                return
            }
            guard self.window !== window else { return }

            detach()
            self.window = window
            restoreIfNeeded(window)
            observe(window)
        }

        func detach() {
            for token in observerTokens {
                NotificationCenter.default.removeObserver(token)
            }
            observerTokens.removeAll()
            window = nil
            didRestore = false
        }

        private func restoreIfNeeded(_ window: NSWindow) {
            guard !didRestore, let saved = WindowPreferences.savedSize else {
                didRestore = true
                return
            }
            didRestore = true

            let minimum = CGSize(
                width: max(window.minSize.width, WindowPreferences.minimumSize.width),
                height: max(window.minSize.height, WindowPreferences.minimumSize.height)
            )
            let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame
            let maximumWidth = max(minimum.width, visibleFrame?.width ?? saved.width)
            let maximumHeight = max(minimum.height, visibleFrame?.height ?? saved.height)
            let target = CGSize(
                width: min(max(saved.width, minimum.width), maximumWidth),
                height: min(max(saved.height, minimum.height), maximumHeight)
            )

            var frame = window.frame
            frame.size = target
            if let visibleFrame {
                frame.origin.x = min(max(frame.origin.x, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - target.width))
                frame.origin.y = min(max(frame.origin.y, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - target.height))
            }
            window.setFrame(frame, display: true)
        }

        private func observe(_ window: NSWindow) {
            let center = NotificationCenter.default
            let save: (Notification) -> Void = { [weak self, weak window] _ in
                guard let self, let window, self.window === window else { return }
                WindowPreferences.save(window.frame.size)
            }
            observerTokens.append(
                center.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: nil, using: save)
            )
            observerTokens.append(
                center.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: window, queue: nil, using: save)
            )
            observerTokens.append(
                center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil, using: save)
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WindowTrackingView {
        let view = WindowTrackingView()
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: WindowTrackingView, context: Context) {}

    static func dismantleNSView(_ nsView: WindowTrackingView, coordinator: Coordinator) {
        coordinator.detach()
    }
}

final class WindowTrackingView: NSView {
    var onWindowChange: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?(window)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
