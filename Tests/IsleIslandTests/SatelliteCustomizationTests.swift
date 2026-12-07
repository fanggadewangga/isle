import Foundation
import XCTest
@testable import IsleIsland

final class SatelliteCustomizationTests: XCTestCase {
    @MainActor
    func testAddReorderSwapResetAndPersistFloatingMenu() {
        let suiteName = "dev.isle.satellites.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SatelliteLayoutStore(defaults: defaults, storageKey: "test.satellites")
        XCTAssertEqual(store.leftActions, SatelliteLayoutStore.defaultLeft)
        XCTAssertEqual(store.rightActions, SatelliteLayoutStore.defaultRight)
        XCTAssertTrue(store.showFloatingMenu)

        // Add new action to left side (up to max 5)
        store.add(.micMute, to: .left)
        XCTAssertEqual(store.leftActions.count, 5)
        XCTAssertEqual(store.leftActions.last, .micMute)

        // Move up & down
        store.moveUp(.micMute, in: .left)
        XCTAssertEqual(store.leftActions[3], .micMute)
        store.moveDown(.micMute, in: .left)
        XCTAssertEqual(store.leftActions[4], .micMute)

        // Remove & swap side
        store.remove(.screenOCR)
        XCTAssertFalse(store.rightActions.contains(.screenOCR))
        store.swapSide(.micMute)
        XCTAssertFalse(store.leftActions.contains(.micMute))
        XCTAssertTrue(store.rightActions.contains(.micMute))

        // Persistence across reloads
        let reloaded = SatelliteLayoutStore(defaults: defaults, storageKey: "test.satellites")
        XCTAssertTrue(reloaded.rightActions.contains(.micMute))
        XCTAssertFalse(reloaded.rightActions.contains(.screenOCR))

        // Reset restores defaults
        reloaded.resetToDefaults()
        XCTAssertEqual(reloaded.leftActions, SatelliteLayoutStore.defaultLeft)
        XCTAssertEqual(reloaded.rightActions, SatelliteLayoutStore.defaultRight)
    }
}
