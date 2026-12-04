import AppKit
import Foundation
import IsleCore

@MainActor
public final class FileShelfModule: ObservableObject, IsleModule {
    public let id = "file-shelf"
    public let title = "File Shelf & AirDrop"
    public let summary = "Drop files onto the notch to stage them or send via AirDrop"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var stagedFiles: [URL] = []

    public init() {}

    public func start() {
        isRunning = true
    }

    public func stop() {
        isRunning = false
    }

    public func add(urls: [URL]) {
        for url in urls where !stagedFiles.contains(url) {
            stagedFiles.append(url)
        }
    }

    public func remove(_ url: URL) {
        stagedFiles.removeAll { $0 == url }
    }

    public func clear() {
        stagedFiles.removeAll()
    }

    public func sendViaAirDrop() {
        guard !stagedFiles.isEmpty else { return }
        if let service = NSSharingService(named: .sendViaAirDrop) {
            service.perform(withItems: stagedFiles)
        }
    }
}
