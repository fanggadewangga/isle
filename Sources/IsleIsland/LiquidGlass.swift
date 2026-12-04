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

/// Renders an authentic Liquid Glass surface (native `.glassEffect` on macOS 26+,
/// with a specular dark-frosted `NSVisualEffectView` fallback on macOS 14–15)
/// or pure Obsidian black when `liquidGlassEnabled == false` or in collapsed notch state.
public struct LiquidGlassBackground<S: InsettableShape>: View {
    public let shape: S
    public let liquidGlassEnabled: Bool
    public let isExpanded: Bool
    public let isDropTargeted: Bool
    public let isNotched: Bool

    public init(
        shape: S,
        liquidGlassEnabled: Bool,
        isExpanded: Bool,
        isDropTargeted: Bool,
        isNotched: Bool
    ) {
        self.shape = shape
        self.liquidGlassEnabled = liquidGlassEnabled
        self.isExpanded = isExpanded
        self.isDropTargeted = isDropTargeted
        self.isNotched = isNotched
    }

    public var body: some View {
        let useGlass = liquidGlassEnabled && (isExpanded || !isNotched)

        ZStack {
            if useGlass {
                glassLayer
            } else {
                shape.fill(Color.black.opacity(isNotched ? 1.0 : 0.94))
            }

            // Specular rim highlight for crisp Liquid Glass refraction edge
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: isDropTargeted
                            ? [Color.cyan, Color.blue.opacity(0.8)]
                            : [
                                Color.white.opacity(useGlass ? 0.34 : 0.14),
                                Color.white.opacity(useGlass ? 0.10 : 0.05),
                                Color.white.opacity(useGlass ? 0.20 : 0.08),
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isDropTargeted ? 1.6 : 0.9
                )
        }
        .shadow(
            color: .black.opacity(isExpanded ? 0.48 : 0.24),
            radius: isExpanded ? 24 : 8,
            y: isExpanded ? 10 : 3
        )
    }

    @ViewBuilder
    private var glassLayer: some View {
        if #available(macOS 26.0, *) {
            shape
                .fill(Color.black.opacity(isNotched ? 0.46 : 0.36))
                .glassEffect(.regular.tint(Color.black.opacity(0.32)), in: shape)
        } else {
            ZStack {
                VisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.58),
                        Color.black.opacity(0.42),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipShape(shape)
        }
    }
}

/// Interactive Liquid Glass capsule highlight for segmented tabs & controls.
public struct LiquidGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let liquidGlassEnabled: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if liquidGlassEnabled {
            if #available(macOS 26.0, *) {
                content
                    .background(Color.white.opacity(0.06), in: shape)
                    .glassEffect(.regular.tint(Color.white.opacity(0.04)), in: shape)
                    .overlay(
                        shape.stroke(Color.white.opacity(0.14), lineWidth: 0.7)
                    )
            } else {
                content
                    .background(.ultraThinMaterial.opacity(0.35), in: shape)
                    .overlay(
                        shape.stroke(Color.white.opacity(0.14), lineWidth: 0.7)
                    )
            }
        } else {
            content
                .background(Color.white.opacity(0.06), in: shape)
                .overlay(
                    shape.stroke(Color.white.opacity(0.08), lineWidth: 0.75)
                )
        }
    }
}

public extension View {
    func isleCard(cornerRadius: CGFloat = 14, liquidGlass: Bool) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, liquidGlassEnabled: liquidGlass))
    }
}
