import AppKit
import IsleCore
import SwiftUI

/// Borderless, non-activating NSPanel anchored at the MacBook notch (or top floating pill).
@MainActor
public final class IslandPanel: NSPanel {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 3)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}

public struct IslandRootView: View {
    @ObservedObject private var bus: IslandEventBus
    private let onToggleExpand: () -> Void

    public init(bus: IslandEventBus, onToggleExpand: @escaping () -> Void) {
        self.bus = bus
        self.onToggleExpand = onToggleExpand
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.black.opacity(0.94))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
                )

            content
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
        .frame(width: panelSize.width, height: panelSize.height)
        .contentShape(Rectangle())
        .onTapGesture { onToggleExpand() }
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: bus.mode)
    }

    private var cornerRadius: CGFloat {
        switch bus.mode {
        case .expanded: return 22
        default: return 16
        }
    }

    private var panelSize: CGSize {
        switch bus.mode {
        case .collapsed: return CGSize(width: 196, height: 32)
        case .compact: return CGSize(width: 264, height: 34)
        case .hud: return CGSize(width: 270, height: 42)
        case .expanded: return CGSize(width: 440, height: 180)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch bus.mode {
        case .collapsed:
            HStack(spacing: 6) {
                Circle().fill(Color.blue).frame(width: 6, height: 6)
                Text("Isle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        case let .compact(label):
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.cyan)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
        case let .hud(title, level):
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                ProgressView(value: level)
                    .tint(.white)
            }
        case .expanded:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Isle Hub")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("SwiftUI + Rust")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                HStack(spacing: 8) {
                    pillBadge(icon: "music.note", title: "Media")
                    pillBadge(icon: "tray.and.arrow.down", title: "Shelf")
                    pillBadge(icon: "doc.on.clipboard", title: "Clipboard")
                    pillBadge(icon: "sparkles", title: "Cleaner")
                }
                Spacer()
                Text("Click anywhere on the island to collapse")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private func pillBadge(icon: String, title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(title).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.1), in: Capsule())
    }
}
