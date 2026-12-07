import CoreGraphics
import Foundation
import XCTest
@testable import IsleIsland

final class VorssaintFeaturesTests: XCTestCase {
    func testTimerFormatterFormatsMinutesAndHours() {
        XCTAssertEqual(TimerFormatter.format(seconds: 0), "00:00")
        XCTAssertEqual(TimerFormatter.format(seconds: 65), "01:05")
        XCTAssertEqual(TimerFormatter.format(seconds: 25 * 60), "25:00")
        XCTAssertEqual(TimerFormatter.format(seconds: 3661), "1:01:01")
        XCTAssertEqual(TimerFormatter.format(seconds: -5), "00:00")
    }

    func testNetworkSpeedFormatterScalesUnitsCleanly() {
        XCTAssertEqual(NetworkSpeedFormatter.format(bytesPerSecond: 512), "512 B/s")
        XCTAssertEqual(NetworkSpeedFormatter.format(bytesPerSecond: 4096), "4 KB/s")
        XCTAssertEqual(NetworkSpeedFormatter.format(bytesPerSecond: 2_621_440), "2.5 MB/s")
    }

    func testWindowSnapPresetComputesAccurateQuartzFrames() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        // Menu bar top = 37, Dock bottom = 65 -> visible height = 880
        let visible = CGRect(x: 0, y: 65, width: 1512, height: 880)

        let left = WindowSnapPreset.leftHalf.targetQuartzRect(screenFrame: screen, visibleFrame: visible)
        XCTAssertEqual(left.origin.x, 0)
        XCTAssertEqual(left.origin.y, 37)
        XCTAssertEqual(left.width, 756)
        XCTAssertEqual(left.height, 880)

        let right = WindowSnapPreset.rightHalf.targetQuartzRect(screenFrame: screen, visibleFrame: visible)
        XCTAssertEqual(right.origin.x, 756)
        XCTAssertEqual(right.width, 756)

        let maxRect = WindowSnapPreset.maximize.targetQuartzRect(screenFrame: screen, visibleFrame: visible)
        XCTAssertEqual(maxRect.width, 1512)
        XCTAssertEqual(maxRect.height, 880)
    }
}
