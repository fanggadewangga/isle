import Foundation
import XCTest
@testable import IsleCore

@MainActor
private final class DummyModule: IsleModule {
    let id: String
    let title: String
    let summary = "Test module"
    let requiredPermissions: [RequiredPermission] = []
    private(set) var isRunning = false
    private(set) var startCount = 0
    private(set) var stopCount = 0

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    func start() {
        isRunning = true
        startCount += 1
    }

    func stop() {
        isRunning = false
        stopCount += 1
    }
}

final class IsleCoreTests: XCTestCase {
    @MainActor
    func testModuleRegistryOptInZeroLoadLifecycle() {
        let registry = ModuleRegistry()
        let cleaner = DummyModule(id: "cleaner", title: "Cleaner")
        registry.register(cleaner)

        XCTAssertFalse(cleaner.isRunning)
        XCTAssertEqual(cleaner.startCount, 0)

        registry.setEnabled(true, for: "cleaner")
        XCTAssertTrue(cleaner.isRunning)
        XCTAssertEqual(cleaner.startCount, 1)

        // Enabling twice is idempotent
        registry.setEnabled(true, for: "cleaner")
        XCTAssertEqual(cleaner.startCount, 1)

        registry.setEnabled(false, for: "cleaner")
        XCTAssertFalse(cleaner.isRunning)
        XCTAssertEqual(cleaner.stopCount, 1)
    }

    @MainActor
    func testEventBusPrioritizesHUDOverCompactAndRestores() {
        let bus = IslandEventBus()
        XCTAssertEqual(bus.mode, .collapsed)

        bus.setCompactActivity("Lofi Beats")
        XCTAssertEqual(bus.mode, .compact(label: "Lofi Beats"))

        bus.showHUD(title: "Volume", level: 0.75)
        XCTAssertEqual(bus.mode, .hud(title: "Volume", level: 0.75))

        bus.dismissHUDImmediately()
        XCTAssertEqual(bus.mode, .compact(label: "Lofi Beats"))
    }

    func testRustFFIBridgeCleanURLAndSafeCleaner() throws {
        let cleaned = RustCoreBridge.cleanURL(
            "https://example.com/watch?v=123&utm_source=x&fbclid=abc#top"
        )
        XCTAssertEqual(cleaned, "https://example.com/watch?v=123#top")

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("isle-ffi-test-\(UUID().uuidString)")
        let cacheDir = tmp.appendingPathComponent("Library/Caches/com.test.sample")
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        try Data(repeating: 7, count: 1024).write(to: cacheDir.appendingPathComponent("blob.dat"))

        let results = RustCoreBridge.scanAppLeftovers(
            homeDirectory: tmp.path,
            bundleID: "com.test.sample",
            appName: "SampleApp"
        )
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].byteSize, 1024)
        XCTAssertEqual(results[0].category, "Caches")
    }
}
