import AppKit
import SwiftUI

/// Real-time AppKit backdrop blur used as the macOS 14–15 fallback for Liquid Glass.
public struct VisualEffectBackdrop: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    ) {
        self.material = material
        self.blendingMode = blendingMode
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

/// Renders either crisp solid OLED Dark (`#0A0B0E`) or rich tinted Liquid Glass
/// (native `.glassEffect` on macOS 26+ with high-opacity solid tint so colors stay vivid and legible).
public struct LiquidGlassBackground<S: InsettableShape>: View {
    public let shape: S
    public let liquidGlassEnabled: Bool
    public let isExpanded: Bool
    public let isDropTargeted: Bool
    public let isNotched: Bool
    public let accentColor: Color

    public init(
        shape: S,
        liquidGlassEnabled: Bool,
        isExpanded: Bool,
        isDropTargeted: Bool,
        isNotched: Bool,
        accentColor: Color = IsleTheme.shelfAccent
    ) {
        self.shape = shape
        self.liquidGlassEnabled = liquidGlassEnabled
        self.isExpanded = isExpanded
        self.isDropTargeted = isDropTargeted
        self.isNotched = isNotched
        self.accentColor = accentColor
    }

    public var body: some View {
        let useGlass = liquidGlassEnabled && (isExpanded || !isNotched)

        ZStack {
            if useGlass {
                glassLayer
            } else {
                shape.fill(isNotched && !isExpanded ? Color.black : IsleTheme.islandBase)
            }

            shape
                .strokeBorder(
                    isDropTargeted
                        ? IsleTheme.shelfAccent
                        : (useGlass ? Color.white.opacity(0.18) : IsleTheme.borderSubtle),
                    lineWidth: isDropTargeted ? 1.8 : 1.0
                )
        }
        .shadow(
            color: .black.opacity(isExpanded ? 0.55 : 0.25),
            radius: isExpanded ? 24 : 8,
            y: isExpanded ? 10 : 3
        )
    }

    @ViewBuilder
    private var glassLayer: some View {
        if #available(macOS 26.0, *) {
            shape
                .fill(IsleTheme.islandBase.opacity(0.84))
                .glassEffect(.regular.tint(IsleTheme.islandBase.opacity(0.70)), in: shape)
        } else {
            ZStack {
                VisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                IsleTheme.islandBase.opacity(0.86)
            }
            .clipShape(shape)
        }
    }
}

/// Solid elevated card surface (eliminates muddy semi-transparent overlays).
public struct IsleCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let liquidGlassEnabled: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                liquidGlassEnabled
                    ? IsleTheme.cardSurface.opacity(0.92)
                    : IsleTheme.cardSurface,
                in: shape
            )
            .overlay(
                shape.stroke(IsleTheme.borderSubtle, lineWidth: 1.0)
            )
    }
}

/// Independent floating surface for shortcut satellites placed OUTSIDE the Dynamic Island container.
public struct SatelliteSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let active: Bool
    let accent: Color
    let liquidGlassEnabled: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if active {
                content
                    .background(accent, in: shape)
                    .overlay(shape.stroke(Color.white.opacity(0.28), lineWidth: 0.9))
            } else if liquidGlassEnabled {
                if #available(macOS 26.0, *) {
                    content
                        .background(IsleTheme.satelliteSurface.opacity(0.88), in: shape)
                        .glassEffect(.regular.tint(IsleTheme.satelliteSurface.opacity(0.75)), in: shape)
                        .overlay(shape.stroke(IsleTheme.borderStrong.opacity(0.75), lineWidth: 0.9))
                } else {
                    content
                        .background(IsleTheme.satelliteSurface.opacity(0.94), in: shape)
                        .overlay(shape.stroke(IsleTheme.borderStrong.opacity(0.75), lineWidth: 0.9))
                }
            } else {
                content
                    .background(IsleTheme.satelliteSurface, in: shape)
                    .overlay(shape.stroke(IsleTheme.borderSubtle, lineWidth: 1.0))
            }
        }
        .shadow(color: .black.opacity(0.42), radius: 10, y: 4)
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
