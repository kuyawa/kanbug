import Foundation
import Dispatch
import CNotify

public enum KanbugNotification {
    public static let namespacePrefix = "net.kuyawa.kanbug.project."
    public static let projectListName = "net.kuyawa.kanbug.projects.changed"

    public static func name(forProjectUUID uuid: String) -> String {
        "\(namespacePrefix)\(uuid).changed"
    }

    @discardableResult
    public static func post(projectUUID: String) -> Bool {
        let name = name(forProjectUUID: projectUUID)
        let status = name.withCString { notify_post($0) }
        return status == 0
    }

    @discardableResult
    public static func postProjectListChanged() -> Bool {
        let status = projectListName.withCString { notify_post($0) }
        return status == 0
    }
}

public final class DarwinNotificationObserver {
    public typealias Handler = () -> Void

    private let queue: DispatchQueue
    private var tokens: [String: Int32] = [:]

    public init(queue: DispatchQueue = DispatchQueue(label: "net.kuyawa.kanbug.notification-observer")) {
        self.queue = queue
    }

    deinit {
        removeAll()
    }

    /// Registers a content-free notification name. The handler is invoked on the observer's
    /// private serial queue. Returns false when notifyd rejects the registration.
    @discardableResult
    public func observe(_ name: String, handler: @escaping Handler) -> Bool {
        remove(name)
        var token: Int32 = 0
        let status = name.withCString { pointer in
            notify_register_dispatch(pointer, &token, queue) { _ in
                handler()
            }
        }
        guard status == 0 else { return false }
        tokens[name] = token
        return true
    }

    public func remove(_ name: String) {
        if let token = tokens.removeValue(forKey: name) {
            _ = notify_cancel(token)
        }
    }

    public func removeAll() {
        for token in tokens.values {
            _ = notify_cancel(token)
        }
        tokens.removeAll()
    }
}
