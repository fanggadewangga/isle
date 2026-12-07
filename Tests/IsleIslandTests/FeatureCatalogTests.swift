import Foundation
import XCTest
@testable import IsleCore
@testable import IsleIsland

@MainActor
private final class StubTrackedModule: IsleModule {
    let id: String
    let title: String
    let summary = "Stub"
    let requiredPermissions: [RequiredPermission] = []
    private(set) var isRunning = false

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    func start() { isRunning = true }
    func stop() { isRunning = false }
}

final class FeatureCatalogTests: XCTestCase {
    @MainActor
    func testInstallUninstallAndBundleSynchronizesZeroLoadRegistry() {
        let suiteName = "dev.isle.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let registry = ModuleRegistry()
        let clipboardMod = StubTrackedModule(id: "clipboard", title: "Clipboard")
        let cleanerMod = StubTrackedModule(id: "cleaner", title: "Cleaner")
        let fanMod = StubTrackedModule(id: "fan-controller", title: "Fan")
        let shelfMod = StubTrackedModule(id: "file-shelf", title: "Shelf")

        registry.register(clipboardMod)
        registry.register(cleanerMod)
        registry.register(fanMod)
        registry.register(shelfMod)

        let manager = FeatureManager(registry: registry, defaults: defaults, storageKey: "test.features")
        manager.syncRegistry()
        XCTAssertTrue(clipboardMod.isRunning)
        XCTAssertTrue(fanMod.isRunning)

        // Uninstalling stops the module immediately (zero-load)
        manager.uninstall("fan-controller")
        XCTAssertFalse(manager.isInstalled("fan-controller"))
        XCTAssertFalse(fanMod.isRunning)

        // Applying Battery & Quiet bundle keeps File Shelf on, stops Clipboard/Cleaner/Fan
        let quietBundle = FeatureCatalog.starterBundles.first { $0.id == "battery-quiet" }!
        manager.applyBundle(quietBundle)
        XCTAssertTrue(shelfMod.isRunning)
        XCTAssertFalse(clipboardMod.isRunning)
        XCTAssertFalse(cleanerMod.isRunning)
        XCTAssertFalse(fanMod.isRunning)

        // Persistence across reloads
        let reloaded = FeatureManager(registry: registry, defaults: defaults, storageKey: "test.features")
        XCTAssertTrue(reloaded.isInstalled("file-shelf"))
        XCTAssertFalse(reloaded.isInstalled("fan-controller"))
    }
}
