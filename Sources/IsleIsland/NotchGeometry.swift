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
}
