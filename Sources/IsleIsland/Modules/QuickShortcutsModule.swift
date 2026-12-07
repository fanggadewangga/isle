import AppKit
import Darwin
import Foundation
import IsleCore

/// Provides 1-click macOS Control Center actions: Do Not Disturb (Focus), Dark Mode,
/// Lock Screen, and Interactive Screenshot to Clipboard.
@MainActor
public final class QuickShortcutsModule: ObservableObject, IsleModule {
    public let id = "quick-shortcuts"
    public let title = "Quick Shortcuts"
    public let summary = "1-click Do Not Disturb, Dark Mode, Lock Screen, and Screenshot to Clipboard"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var dndActive: Bool = false
    @Published public private(set) var isDarkMode: Bool = true
    @Published public private(set) var statusHint: String = ""

    public static let dndShortcutName = "Isle Toggle DND"

    private weak var bus: IslandEventBus?
    private var appearanceObserver: NSObjectProtocol?

    public init(bus: IslandEventBus? = nil) {
        self.bus = bus
        refreshStates()
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        refreshStates()
        appearanceObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStates()
            }
        }
    }

    public func stop() {
        isRunning = false
        if let obs = appearanceObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
            appearanceObserver = nil
        }
    }

    public func refreshStates() {
        isDarkMode = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        if let parsedDND = Self.readDoNotDisturbAssertionState() {
            dndActive = parsedDND
        }
    }

    /// Toggles Do Not Disturb via Apple Shortcut `"Isle Toggle DND"`.
    /// Falls back to opening Focus Settings if the user hasn't created the shortcut yet.
    public func toggleDoNotDisturb() {
        let shortcutName = Self.dndShortcutName
        Task { @MainActor [weak self] in
            let exitCode = await Task.detached(priority: .userInitiated) {
                Self.runProcess("/usr/bin/shortcuts", arguments: ["run", shortcutName])
            }.value

            guard let self else { return }
            if exitCode == 0 {
                self.dndActive.toggle()
                if let parsed = Self.readDoNotDisturbAssertionState() {
                    self.dndActive = parsed
                }
                self.statusHint = ""
                self.bus?.showHUD(
                    title: self.dndActive ? "Do Not Disturb: ON" : "Do Not Disturb: OFF",
                    level: self.dndActive ? 1.0 : 0.0,
                    durationNanoseconds: 1_200_000_000
                )
            } else {
                self.statusHint = "Add Shortcut \"\(shortcutName)\" (Set Focus → Toggle) for 1-click DND"
                if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    public func toggleDarkMode() {
        Task { @MainActor [weak self] in
            _ = await Task.detached(priority: .userInitiated) {
                Self.runProcess(
                    "/usr/bin/osascript",
                    arguments: ["-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"]
                )
            }.value
            try? await Task.sleep(nanoseconds: 150_000_000)
            self?.refreshStates()
        }
    }

    public func lockScreen() {
        bus?.setExpanded(false)
        let loginPath = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        if let handle = dlopen(loginPath, RTLD_LAZY) {
            defer { dlclose(handle) }
            if let sym = dlsym(handle, "SACLockScreenImmediate") {
                typealias LockFn = @convention(c) () -> Void
                let lockFn = unsafeBitCast(sym, to: LockFn.self)
                lockFn()
                return
            }
        }
        Task.detached(priority: .userInitiated) {
            _ = Self.runProcess("/usr/bin/pmset", arguments: ["displaysleepnow"])
        }
    }

    public func captureScreenshotToClipboard() {
        bus?.setExpanded(false)
        Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            _ = Self.runProcess("/usr/sbin/screencapture", arguments: ["-ic"])
        }
    }

    // MARK: - Helpers

    private nonisolated static func runProcess(_ path: String, arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    /// Best-effort read of macOS Focus Assertions JSON (returns nil if TCC blocks access).
    private nonisolated static func readDoNotDisturbAssertionState() -> Bool? {
        let path = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let records = json["data"] as? [[String: Any]]
        else {
            return nil
        }
        for record in records {
            if let store = record["storeAssertionRecords"] as? [[String: Any]], !store.isEmpty {
                return true
            }
        }
        return false
    }
}
