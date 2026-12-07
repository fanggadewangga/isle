import Foundation
import XCTest
@testable import IsleIsland

final class HardwareAndCleanModeTests: XCTestCase {
    func testEscapeUnlockDetectorRequiresFiveRapidPresses() {
        var detector = EscapeUnlockDetector(requiredPresses: 5, windowSeconds: 2.0)

        // Slow presses spread beyond 2s window should never unlock
        XCTAssertFalse(detector.recordEscape(at: 10.0))
        XCTAssertFalse(detector.recordEscape(at: 11.0))
        XCTAssertFalse(detector.recordEscape(at: 12.5))
        XCTAssertFalse(detector.recordEscape(at: 13.6))

        // 5 rapid presses within 1.2s must trigger unlock
        detector.reset()
        XCTAssertFalse(detector.recordEscape(at: 20.0))
        XCTAssertFalse(detector.recordEscape(at: 20.2))
        XCTAssertFalse(detector.recordEscape(at: 20.5))
        XCTAssertFalse(detector.recordEscape(at: 20.8))
        XCTAssertTrue(detector.recordEscape(at: 21.1))

        // Counter resets after triggering
        XCTAssertFalse(detector.recordEscape(at: 21.2))
    }

    func testFanSafetyPolicyClampsRPMAndEnforcesThermalFailSafe() {
        XCTAssertEqual(FanSafetyPolicy.clampRPM(500, minRPM: 1200, maxRPM: 5800), 1200)
        XCTAssertEqual(FanSafetyPolicy.clampRPM(9999, minRPM: 1200, maxRPM: 5800), 5800)
        XCTAssertEqual(FanSafetyPolicy.clampRPM(3200, minRPM: 1200, maxRPM: 5800), 3200)

        let leftAuto = FanChannelState(
            id: 0, name: "Left Fan", actualRPM: 2000, minRPM: 1200, maxRPM: 5800, targetRPM: 2000, mode: .auto
        )
        let rightLowManual = FanChannelState(
            id: 1, name: "Right Fan", actualRPM: 1800, minRPM: 1200, maxRPM: 5800, targetRPM: 1800, mode: .manual
        )
        let rightMaxManual = FanChannelState(
            id: 1, name: "Right Fan", actualRPM: 5600, minRPM: 1200, maxRPM: 5800, targetRPM: 5600, mode: .manual
        )

        // Safe temperature -> no auto revert
        XCTAssertFalse(FanSafetyPolicy.shouldAutoRevertToAuto(temperatureCelsius: 72.0, fans: [leftAuto, rightLowManual]))

        // Overheat (>= 88°C) with manual fan below 90% max -> MUST revert to Auto!
        XCTAssertTrue(FanSafetyPolicy.shouldAutoRevertToAuto(temperatureCelsius: 89.5, fans: [leftAuto, rightLowManual]))

        // Overheat with manual fan already running at Max Blast (>= 90% max) -> keep blasting!
        XCTAssertFalse(FanSafetyPolicy.shouldAutoRevertToAuto(temperatureCelsius: 90.0, fans: [leftAuto, rightMaxManual]))

        // Overheat when all fans are already Auto -> no revert needed
        XCTAssertFalse(FanSafetyPolicy.shouldAutoRevertToAuto(temperatureCelsius: 92.0, fans: [leftAuto]))
    }

    func testAppleSMCFourCCAndStructABISize() {
        XCTAssertEqual(AppleSMCClient.fourCC("FNum"), 0x464E756D)
        XCTAssertEqual(AppleSMCClient.fourCC("F0Ac"), 0x46304163)
        XCTAssertEqual(AppleSMCClient.fourCC("F1Tg"), 0x46315467)
        XCTAssertEqual(MemoryLayout<SMCKeyData>.size, 80)
        XCTAssertEqual(MemoryLayout<SMCKeyData>.offset(of: \.result), 40)
        XCTAssertEqual(MemoryLayout<SMCKeyData>.offset(of: \.data32), 44)
        XCTAssertEqual(MemoryLayout<SMCKeyData>.offset(of: \.bytes), 48)

        // M3/M4 mode decoding (0=Auto, 3=System Auto, 1=Manual)
        XCTAssertEqual(AppleSMCClient.decodeFanMode(0), .auto)
        XCTAssertEqual(AppleSMCClient.decodeFanMode(3), .auto)
        XCTAssertEqual(AppleSMCClient.decodeFanMode(1), .manual)

        // Batch spec parser for single-prompt Left & Right fan writes
        let batch = AppleSMCClient.parseBatchSpec("0:manual:3500,1:auto:0")
        XCTAssertEqual(batch.count, 2)
        XCTAssertEqual(batch[0].fanIndex, 0)
        XCTAssertEqual(batch[0].mode, .manual)
        XCTAssertEqual(batch[0].rpm, 3500)
        XCTAssertEqual(batch[1].fanIndex, 1)
        XCTAssertEqual(batch[1].mode, .auto)
    }
}
