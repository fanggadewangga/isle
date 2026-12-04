import CoreGraphics
import XCTest
@testable import IsleIsland

final class NotchGeometryTests: XCTestCase {
    func testDetectsPhysicalNotchOnMacBookPro() {
        let metrics = DisplayMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 37,
            auxiliaryTopLeftWidth: 656,
            auxiliaryTopRightWidth: 656
        )
        let placement = NotchGeometry.placement(for: metrics)
        XCTAssertTrue(placement.hasPhysicalNotch)
        XCTAssertEqual(placement.notchRect.width, 200)
        XCTAssertEqual(placement.notchRect.height, 37)
        XCTAssertEqual(placement.notchRect.maxY, 982)
    }

    func testFallsBackToCenteredFloatingPillOnExternalNonNotchDisplay() {
        let metrics = DisplayMetrics(
            frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            safeAreaTop: 0,
            auxiliaryTopLeftWidth: 0,
            auxiliaryTopRightWidth: 0
        )
        let placement = NotchGeometry.placement(for: metrics)
        XCTAssertFalse(placement.hasPhysicalNotch)
        XCTAssertEqual(placement.notchRect.width, NotchGeometry.fallbackPillWidth)
        XCTAssertEqual(placement.notchRect.midX, 1512 + 1280)
    }

    func testExpandedRectStaysClampedInsideScreen() {
        let screen = CGRect(x: 0, y: 0, width: 400, height: 600)
        let placement = IslandPlacement(
            hasPhysicalNotch: true,
            notchRect: CGRect(x: 150, y: 563, width: 100, height: 37)
        )
        let expanded = NotchGeometry.expandedRect(
            from: placement,
            screenFrame: screen,
            width: 500,
            height: 200
        )
        XCTAssertGreaterThanOrEqual(expanded.minX, screen.minX + 8)
        XCTAssertLessThanOrEqual(expanded.maxX, screen.maxX - 8)
    }

    func testNotchClearanceAndHoverTriggerRect() {
        let metrics = DisplayMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 37,
            auxiliaryTopLeftWidth: 656,
            auxiliaryTopRightWidth: 656
        )
        let placement = NotchGeometry.placement(for: metrics)
        XCTAssertEqual(placement.centerClearWidth, 216)
        XCTAssertEqual(placement.topClearHeight, 37)

        let trigger = NotchGeometry.hoverTriggerRect(from: placement, extraHorizontal: 40, extraBottom: 10)
        XCTAssertEqual(trigger.width, 280)
        XCTAssertTrue(trigger.contains(CGPoint(x: 756, y: 970)))
        XCTAssertTrue(trigger.contains(CGPoint(x: 630, y: 950)))

        let panelFrame = NotchGeometry.expandedRect(
            from: placement,
            screenFrame: metrics.frame,
            width: 604,
            height: 317
        )
        let visible = NotchGeometry.visibleRect(inside: panelFrame, visibleSize: CGSize(width: 580, height: 303))
        XCTAssertEqual(visible.maxY, panelFrame.maxY)
        XCTAssertEqual(visible.midX, panelFrame.midX)
    }
}
