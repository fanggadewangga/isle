import AppKit
import SwiftUI

/// Single persistent AppKit WindowServer backdrop view (hardware-accelerated, zero Metal pipeline rebuilds).
public struct VisualEffectBackdrop: NSViewRepresentable {
    public let isActive: Bool

    public init(isActive: Bool) {
        self.isActive = isActive
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = isActive ? .active : .inactive
        view.isEmphasized = true
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        let desiredState: NSVisualEffectView.State = isActive ? .active : .inactive
        if nsView.state != desiredState {
            nsView.state = desiredState
        }
        let desiredAlpha: CGFloat = isActive ? 1.0 : 0.0
        if nsView.alphaValue != desiredAlpha {
            nsView.alphaValue = desiredAlpha
        }
    }
}

/// Ultra-lightweight Liquid Glass / Solid OLED surface.
/// Never destroys or recreates backing layers on toggle — only smoothly adjusts opacity & specular rim,
/// keeping 120Hz spring morphing completely lag-free.
public struct LiquidGlassBackground<S: InsettableShape>: View {
    public let shape: S
    public let liquidGlassEnabled: Bool
    public let isExpanded: Bool
    public let isCollapsed: Bool
    public let isHoveringPeek: Bool
    public let isDropTargeted: Bool
    public let isNotched: Bool

    public init(
        shape: S,
        liquidGlassEnabled: Bool,
        isExpanded: Bool,
        isCollapsed: Bool = false,
        isHoveringPeek: Bool = false,
        isDropTargeted: Bool,
        isNotched: Bool
    ) {
        self.shape = shape
        self.liquidGlassEnabled = liquidGlassEnabled
        self.isExpanded = isExpanded
        self.isCollapsed = isCollapsed
        self.isHoveringPeek = isHoveringPeek
        self.isDropTargeted = isDropTargeted
        self.isNotched = isNotched
    }

    public var body: some View {
        let showGlass = liquidGlassEnabled && isExpanded && !isCollapsed
        let solidOpacity: Double = showGlass ? 0.72 : 1.0
        let peekSurface = Color(red: 0.068, green: 0.075, blue: 0.094) // #111318 — visibly separates from #000000 menu bars
        let fillColor: Color = {
            if isHoveringPeek { return peekSurface }
            if isNotched && !isExpanded { return Color.black }
            return IsleTheme.islandBase
        }()

        ZStack {
            // Persistent single WindowServer blur pass (toggled via alpha/state, never torn down)
            VisualEffectBackdrop(isActive: showGlass)
                .clipShape(shape)

            // Solid OLED tint layer — blends seamlessly into black hardware notch at rest,
            // and elevates subtly on hover-peek so it stands out even on pure-black menu bars.
            shape.fill(fillColor.opacity(solidOpacity))

            if isDropTargeted {
                shape.strokeBorder(IsleTheme.shelfAccent, lineWidth: 1.8)
            } else if isHoveringPeek {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.22),
                            Color.white.opacity(0.46),
                            Color.white.opacity(0.56),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.25
                )
            } else if showGlass {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.28),
                                Color.white.opacity(0.06),
                                Color.white.opacity(0.14),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            } else if isExpanded {
                shape.strokeBorder(IsleTheme.borderSubtle, lineWidth: 1.0)
            }
        }
    }
}

/// Solid elevated card surface (zero offscreen blur overhead).
public struct IsleCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let liquidGlassEnabled: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                liquidGlassEnabled
                    ? IsleTheme.cardSurface.opacity(0.84)
                    : IsleTheme.cardSurface,
                in: shape
            )
            .overlay(
                shape.stroke(
                    liquidGlassEnabled ? Color.white.opacity(0.12) : IsleTheme.borderSubtle,
                    lineWidth: 1.0
                )
            )
    }
}

/// Lightweight floating surface for shortcut satellites placed OUTSIDE the Dynamic Island container.
/// Deliberately avoids per-button live backdrop glass passes (saves 8 GPU passes per frame).
public struct SatelliteSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let active: Bool
    let accent: Color
    let liquidGlassEnabled: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                active
                    ? accent
                    : (liquidGlassEnabled ? IsleTheme.satelliteSurface.opacity(0.88) : IsleTheme.satelliteSurface),
                in: shape
            )
            .overlay(
                shape.stroke(
                    active
                        ? Color.white.opacity(0.28)
                        : (liquidGlassEnabled ? Color.white.opacity(0.18) : IsleTheme.borderSubtle),
                    lineWidth: 0.9
                )
            )
    }
}

public extension View {
    func isleCard(cornerRadius: CGFloat = 12, liquidGlass: Bool) -> some View {
        modifier(IsleCardModifier(cornerRadius: cornerRadius, liquidGlassEnabled: liquidGlass))
    }

    func satelliteSurface(
        cornerRadius: CGFloat = 14,
        active: Bool,
        accent: Color,
        liquidGlass: Bool
    ) -> some View {
        modifier(
            SatelliteSurfaceModifier(
                cornerRadius: cornerRadius,
                active: active,
                accent: accent,
                liquidGlassEnabled: liquidGlass
            )
        )
    }
}
