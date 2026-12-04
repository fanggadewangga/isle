import Foundation

public enum RequiredPermission: String, Sendable, Hashable {
    case accessibility
    case screenRecording
    case calendar
    case automation
}

/// Contract implemented by every opt-in Isle utility module.
/// Disabled modules never call `start()`, ensuring zero background CPU/RAM overhead.
@MainActor
public protocol IsleModule: AnyObject {
    var id: String { get }
    var title: String { get }
    var summary: String { get }
    var requiredPermissions: [RequiredPermission] { get }
    var isRunning: Bool { get }

    func start()
    func stop()
}
