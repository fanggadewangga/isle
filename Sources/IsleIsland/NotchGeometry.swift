import CoreGraphics
import Foundation

public struct DisplayMetrics: Equatable, Sendable {
    public let frame: CGRect
    public let safeAreaTop: CGFloat
    public let auxiliaryTopLeftWidth: CGFloat
    public let auxiliaryTopRightWidth: CGFloat

    public init(
        frame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeftWidth: CGFloat,
        auxiliaryTopRightWidth: CGFloat
    ) {
        self.frame = frame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftWidth = auxiliaryTopLeftWidth
        self.auxiliaryTopRightWidth = auxiliaryTopRightWidth
    }
}

public struct IslandPlacement: Equatable, Sendable {
    public let hasPhysicalNotch: Bool
    public let notchRect: CGRect

    public init(hasPhysicalNotch: Bool, notchRect: CGRect) {
        self.hasPhysicalNotch = hasPhysicalNotch
        self.notchRect = notchRect
    }

    /// Safe width to leave completely empty in the center top bar so no UI is occluded by the hardware notch.
    public var centerClearWidth: CGFloat {
        hasPhysicalNotch ? (notchRect.width + 16) : 0
    }

    /// Safe top height occupied by the hardware notch (or 0 on non-notched displays).
    public var topClearHeight: CGFloat {
        hasPhysicalNotch ? notchRect.height : 0
    }
}

/// Computes the exact anchor rect for the Dynamic Island on both notched MacBooks
/// and non-notched / external displays (falling back to a centered top floating pill).
public enum NotchGeometry {
    public static let fallbackPillWidth: CGFloat = 210
    public static let fallbackPillHeight: CGFloat = 32
    public static let fallbackTopMargin: CGFloat = 6

    public static func placement(for metrics: DisplayMetrics) -> IslandPlacement {
        if metrics.safeAreaTop > 0,
           metrics.auxiliaryTopLeftWidth > 0,
           metrics.auxiliaryTopRightWidth > 0
        {
            let notchWidth = max(
                140,
                metrics.frame.width - metrics.auxiliaryTopLeftWidth - metrics.auxiliaryTopRightWidth
            )
            let notchX = metrics.frame.minX + metrics.auxiliaryTopLeftWidth
            let notchY = metrics.frame.maxY - metrics.safeAreaTop
            return IslandPlacement(
                hasPhysicalNotch: true,
                notchRect: CGRect(
                    x: notchX,
                    y: notchY,
                    width: notchWidth,
                    height: metrics.safeAreaTop
                )
            )
        }

        let pillX = metrics.frame.midX - (fallbackPillWidth / 2)
        let pillY = metrics.frame.maxY - fallbackPillHeight - fallbackTopMargin
        return IslandPlacement(
            hasPhysicalNotch: false,
            notchRect: CGRect(
                x: pillX,
                y: pillY,
                width: fallbackPillWidth,
                height: fallbackPillHeight
            )
        )
    }

    /// Computes the invisible screen-space trigger zone around the notch/pill that opens the island on hover.
    public static func hoverTriggerRect(from placement: IslandPlacement, extraHorizontal: CGFloat = 44, extraBottom: CGFloat = 10) -> CGRect {
        CGRect(
            x: placement.notchRect.minX - extraHorizontal,
            y: placement.notchRect.minY - extraBottom,
            width: placement.notchRect.width + (extraHorizontal * 2),
            height: placement.notchRect.height + extraBottom + 4
        )
    }

    /// Computes an expanded panel rect horizontally centered on the notch/pill, clamped inside the screen.
    public static func expandedRect(
        from placement: IslandPlacement,
        screenFrame: CGRect,
        width: CGFloat,
        height: CGFloat
    ) -> CGRect {
        let clampedW = min(width, screenFrame.width - 16)
        let idealX = placement.notchRect.midX - (clampedW / 2)
        let x = min(max(idealX, screenFrame.minX + 8), screenFrame.maxX - clampedW - 8)
        let topY = placement.hasPhysicalNotch ? screenFrame.maxY : placement.notchRect.maxY
        let y = max(screenFrame.minY + 8, topY - height)
        return CGRect(x: x, y: y, width: clampedW, height: height)
    }

    /// Computes the visible screen-space rect for a centered top-anchored SwiftUI shape inside a panel frame.
    public static func visibleRect(
        inside panelFrame: CGRect,
        visibleSize: CGSize
    ) -> CGRect {
        let x = panelFrame.midX - (visibleSize.width / 2)
        let y = panelFrame.maxY - visibleSize.height
        return CGRect(x: x, y: y, width: visibleSize.width, height: visibleSize.height)
    }
}
