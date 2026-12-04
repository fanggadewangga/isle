import Foundation
import IsleCore

public struct InstalledAppEntry: Identifiable, Hashable, Sendable {
    public var id: String { appURL.path }
    public let name: String
    public let bundleID: String
    public let appURL: URL
}

@MainActor
public final class CleanerModule: ObservableObject, IsleModule {
    public let id = "cleaner"
    public let title = "Safe App Cleaner"
    public let summary = "Scans user Library leftovers via Rust and safely moves selected files to Trash"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var installedApps: [InstalledAppEntry] = []
    @Published public var selectedApp: InstalledAppEntry?
    @Published public private(set) var candidates: [CleanCandidateDTO] = []
    @Published public private(set) var statusMessage: String = ""

    public init() {}

    public func start() {
        isRunning = true
        refreshInstalledApps()
    }

    public func stop() {
        isRunning = false
    }

    public func refreshInstalledApps() {
        let appsURL = URL(fileURLWithPath: "/Applications")
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: appsURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        installedApps = items
            .filter { $0.pathExtension == "app" }
            .map { url in
                let bundle = Bundle(url: url)
                let name = url.deletingPathExtension().lastPathComponent
                let bid = bundle?.bundleIdentifier ?? ""
                return InstalledAppEntry(name: name, bundleID: bid, appURL: url)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func scanSelectedApp() {
        guard let app = selectedApp else { return }
        candidates = RustCoreBridge.scanAppLeftovers(
            bundleID: app.bundleID,
            appName: app.name
        )
        if candidates.isEmpty {
            statusMessage = "No leftover files found for \(app.name)."
        } else {
            let total = candidates.reduce(UInt64(0)) { $0 + $1.byteSize }
            statusMessage = "\(candidates.count) items (\(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)))"
        }
    }

    public func moveAllCandidatesToTrash() {
        var moved = 0
        for item in candidates {
            let url = URL(fileURLWithPath: item.path)
            if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil {
                moved += 1
            }
        }
        statusMessage = "Moved \(moved) item(s) to Trash."
        scanSelectedApp()
    }
}
