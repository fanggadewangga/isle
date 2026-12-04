import AppKit
import IsleCore
import SwiftUI
import UniformTypeIdentifiers

public enum IslandTab: String, CaseIterable, Identifiable {
    case media = "Media"
    case shelf = "Shelf"
    case clipboard = "Clipboard"
    case cleaner = "Cleaner"
    case system = "System"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .media: return "music.note"
        case .shelf: return "tray.and.arrow.down"
        case .clipboard: return "doc.on.clipboard"
        case .cleaner: return "sparkles"
        case .system: return "cpu"
        }
    }
}

/// Authentic macOS notch silhouette with concave top ears that merge seamlessly into the display bezel.
public struct NotchShape: InsettableShape {
    public var topCornerRadius: CGFloat
    public var bottomCornerRadius: CGFloat
    public var insetAmount: CGFloat = 0

    public init(topCornerRadius: CGFloat = 12, bottomCornerRadius: CGFloat = 24, insetAmount: CGFloat = 0) {
        self.topCornerRadius = topCornerRadius
        self.bottomCornerRadius = bottomCornerRadius
        self.insetAmount = insetAmount
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    public func inset(by amount: CGFloat) -> NotchShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rawRect: CGRect) -> Path {
        let rect = CGRect(
            x: rawRect.minX + insetAmount,
            y: rawRect.minY,
            width: max(0, rawRect.width - insetAmount * 2),
            height: max(0, rawRect.height - insetAmount)
        )
        let tr = min(topCornerRadius, rect.height / 2, rect.width / 4)
        let br = min(bottomCornerRadius, rect.height / 2, rect.width / 4)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + tr, y: rect.minY + tr),
            control: CGPoint(x: rect.minX + tr, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + tr, y: rect.maxY - br))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + tr + br, y: rect.maxY),
            control: CGPoint(x: rect.minX + tr, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - tr - br, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - tr, y: rect.maxY - br),
            control: CGPoint(x: rect.maxX - tr, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY + tr))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - tr, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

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

@MainActor
public final class IsleHubState: ObservableObject {
    public static let expandedWidth: CGFloat = 612

    public let registry: ModuleRegistry
    public let bus: IslandEventBus
    public let nowPlaying: NowPlayingModule
    public let fileShelf: FileShelfModule
    public let clipboard: ClipboardModule
    public let cleaner: CleanerModule
    public let monitor: SystemMonitorModule

    @Published public var activeTab: IslandTab = .media
    @Published public var placement: IslandPlacement
    @Published public var isPinned: Bool = false
    @Published public var isDropTargeted: Bool = false
    @Published public var isEditingSearch: Bool = false
    @Published public var liquidGlassEnabled: Bool = true

    public init(
        registry: ModuleRegistry,
        bus: IslandEventBus,
        placement: IslandPlacement = IslandPlacement(
            hasPhysicalNotch: false,
            notchRect: CGRect(x: 0, y: 0, width: 210, height: 32)
        )
    ) {
        self.registry = registry
        self.bus = bus
        self.placement = placement
        self.nowPlaying = NowPlayingModule(bus: bus)
        self.fileShelf = FileShelfModule()
        self.clipboard = ClipboardModule()
        self.cleaner = CleanerModule()
        self.monitor = SystemMonitorModule()

        registry.register(nowPlaying)
        registry.register(fileShelf)
        registry.register(clipboard)
        registry.register(cleaner)
        registry.register(monitor)

        registry.setEnabled(true, for: nowPlaying.id)
        registry.setEnabled(true, for: fileShelf.id)
        registry.setEnabled(true, for: clipboard.id)
        registry.setEnabled(true, for: cleaner.id)
        registry.setEnabled(true, for: monitor.id)
    }

    /// Exact visible SwiftUI size for the current mode, accounting for hardware notch dimensions.
    public var currentPanelSize: CGSize {
        let notchH = max(placement.topClearHeight, 34)
        switch bus.mode {
        case .collapsed:
            if placement.hasPhysicalNotch {
                return CGSize(width: placement.centerClearWidth + 108, height: notchH)
            }
            return CGSize(width: 228, height: 34)

        case .compact:
            if placement.hasPhysicalNotch {
                return CGSize(width: placement.centerClearWidth + 228, height: notchH)
            }
            return CGSize(width: 316, height: 36)

        case .hud:
            if placement.hasPhysicalNotch {
                return CGSize(width: max(336, placement.centerClearWidth + 128), height: notchH + 42)
            }
            return CGSize(width: 310, height: 46)

        case .expanded:
            let height: CGFloat = placement.hasPhysicalNotch ? (notchH + 278) : 296
            return CGSize(width: Self.expandedWidth, height: height)
        }
    }

    /// Maximum panel host window size needed to house all animated states without AppKit frame jitter.
    public var maxHostWindowSize: CGSize {
        let notchH = max(placement.topClearHeight, 34)
        let maxH: CGFloat = placement.hasPhysicalNotch ? (notchH + 292) : 310
        return CGSize(width: Self.expandedWidth + 24, height: maxH)
    }
}

public struct IslandRootView: View {
    @ObservedObject private var hub: IsleHubState
    @ObservedObject private var bus: IslandEventBus
    @ObservedObject private var nowPlaying: NowPlayingModule
    @ObservedObject private var fileShelf: FileShelfModule
    @ObservedObject private var clipboard: ClipboardModule
    @ObservedObject private var cleaner: CleanerModule
    @ObservedObject private var monitor: SystemMonitorModule

    @FocusState private var searchFieldFocused: Bool
    @Namespace private var tabNamespace

    public init(hub: IsleHubState) {
        self.hub = hub
        self.bus = hub.bus
        self.nowPlaying = hub.nowPlaying
        self.fileShelf = hub.fileShelf
        self.clipboard = hub.clipboard
        self.cleaner = hub.cleaner
        self.monitor = hub.monitor
    }

    private var activeAccent: Color {
        IsleTheme.accent(for: hub.activeTab)
    }

    private var modeAnimation: Animation {
        switch bus.mode {
        case .expanded:
            return .spring(duration: 0.44, bounce: 0.22)
        case .hud:
            return .spring(duration: 0.36, bounce: 0.16)
        case .compact:
            return .spring(duration: 0.36, bounce: 0.14)
        case .collapsed:
            return .spring(duration: 0.32, bounce: 0.06)
        }
    }

    public var body: some View {
        let size = hub.currentPanelSize
        let isNotched = hub.placement.hasPhysicalNotch
        let earInset: CGFloat = isNotched ? topEarRadius : 0

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                islandBackground(isNotched: isNotched)

                content
                    .padding(.horizontal, earInset + 14)
                    .padding(.bottom, bus.mode == .expanded ? 16 : 0)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(islandClipShape(isNotched: isNotched))
            .contentShape(Rectangle())
            .onDrop(of: [UTType.fileURL], isTargeted: $hub.isDropTargeted) { providers in
                handleFileDrop(providers)
            }
            .animation(modeAnimation, value: bus.mode)
            .animation(.spring(duration: 0.30, bounce: 0.16), value: hub.activeTab)
            .animation(.easeInOut(duration: 0.24), value: hub.liquidGlassEnabled)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: searchFieldFocused) { _, focused in
            hub.isEditingSearch = focused
        }
    }

    private var topEarRadius: CGFloat {
        bus.mode == .expanded ? 14 : 9
    }

    private var bottomCornerRadius: CGFloat {
        switch bus.mode {
        case .expanded: return 28
        case .hud: return 19
        default: return 15
        }
    }

    private func islandClipShape(isNotched: Bool) -> AnyShape {
        if isNotched {
            return AnyShape(
                NotchShape(
                    topCornerRadius: topEarRadius,
                    bottomCornerRadius: bottomCornerRadius
                )
            )
        }
        return AnyShape(
            RoundedRectangle(cornerRadius: bottomCornerRadius, style: .continuous)
        )
    }

    @ViewBuilder
    private func islandBackground(isNotched: Bool) -> some View {
        let isExpandedLike: Bool = {
            switch bus.mode {
            case .expanded, .hud: return true
            case .collapsed, .compact: return false
            }
        }()
        if isNotched {
            LiquidGlassBackground(
                shape: NotchShape(
                    topCornerRadius: topEarRadius,
                    bottomCornerRadius: bottomCornerRadius
                ),
                liquidGlassEnabled: hub.liquidGlassEnabled,
                isExpanded: isExpandedLike,
                isDropTargeted: hub.isDropTargeted,
                isNotched: true,
                accentColor: activeAccent
            )
        } else {
            LiquidGlassBackground(
                shape: RoundedRectangle(cornerRadius: bottomCornerRadius, style: .continuous),
                liquidGlassEnabled: hub.liquidGlassEnabled,
                isExpanded: isExpandedLike,
                isDropTargeted: hub.isDropTargeted,
                isNotched: false,
                accentColor: activeAccent
            )
        }
    }

    @ViewBuilder
    private var content: some View {
        switch bus.mode {
        case .collapsed:
            collapsedView
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        case let .compact(label):
            compactView(label: label)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        case let .hud(title, level):
            hudView(title: title, level: level)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
        case .expanded:
            expandedView
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
        }
    }

    // MARK: - Collapsed & Compact (Notch-Safe Split-Wing Layout)

    private var collapsedView: some View {
        let barHeight = max(hub.placement.topClearHeight, 34)
        let dotColor = monitor.keepAwakeActive
            ? IsleTheme.systemAccent
            : (nowPlaying.isPlaying ? IsleTheme.mediaAccent : IsleTheme.shelfAccent)
        return HStack(spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: dotColor.opacity(0.85), radius: 3)
                if !hub.placement.hasPhysicalNotch {
                    Text("Isle")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(IsleTheme.textPrimary)
                } else {
                    Image(systemName: nowPlaying.isPlaying ? "music.note" : "sparkles")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IsleTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hub.placement.hasPhysicalNotch {
                Spacer().frame(width: hub.placement.centerClearWidth)
            }

            HStack(spacing: 3) {
                if monitor.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(IsleTheme.clipboardAccent)
                }
                Text("\(monitor.batteryPercent)%")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(IsleTheme.textPrimary.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: barHeight)
        .onTapGesture { bus.setExpanded(true) }
    }

    private func compactView(label: String) -> some View {
        let barHeight = max(hub.placement.topClearHeight, 36)
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(IsleTheme.mediaAccent)
                Text(nowPlaying.sourceApp.isEmpty ? "Playing" : nowPlaying.sourceApp)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hub.placement.hasPhysicalNotch {
                Spacer().frame(width: hub.placement.centerClearWidth)
            }

            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(IsleTheme.textPrimary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: barHeight)
        .onTapGesture { bus.setExpanded(true) }
    }

    private func hudView(title: String, level: Double) -> some View {
        let isCopy = title.lowercased().contains("copied")
        let hudColor = isCopy ? IsleTheme.clipboardAccent : IsleTheme.mediaAccent
        return VStack(spacing: 0) {
            if hub.placement.hasPhysicalNotch {
                Spacer().frame(height: hub.placement.topClearHeight + 4)
            }
            HStack(spacing: 10) {
                Image(systemName: isCopy ? "checkmark.circle.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hudColor)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [hudColor, hudColor.opacity(0.7)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(6, geo.size.width * CGFloat(min(max(level, 0), 1))))
                    }
                }
                .frame(width: 112, height: 6)
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Expanded Drawer (Vorssaint-Style Split Top Bar + Body Below Notch)

    private var expandedView: some View {
        let topBarHeight = max(hub.placement.topClearHeight, 34)
        return VStack(spacing: 12) {
            // Row 1: Notch-Split Header (Left Wing | Hardware Notch Space | Right Wing)
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(IsleTheme.gradient(for: hub.activeTab))
                        .frame(width: 8, height: 8)
                        .shadow(color: activeAccent.opacity(0.75), radius: 4)
                    Text("Isle")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(IsleTheme.textPrimary)
                    if monitor.keepAwakeActive {
                        badgePill(text: "Awake", color: IsleTheme.systemAccent)
                    } else if nowPlaying.isPlaying {
                        badgePill(text: "Playing", color: IsleTheme.mediaAccent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if hub.placement.hasPhysicalNotch {
                    Spacer().frame(width: hub.placement.centerClearWidth)
                }

                HStack(spacing: 7) {
                    HStack(spacing: 4) {
                        Image(systemName: monitor.isCharging ? "battery.100.bolt" : "battery.75")
                            .font(.system(size: 10))
                            .foregroundStyle(monitor.isCharging ? IsleTheme.clipboardAccent : IsleTheme.textSecondary)
                        Text("\(monitor.batteryPercent)%")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IsleTheme.textPrimary.opacity(0.8))
                    }
                    .padding(.trailing, 2)

                    headerIconButton(
                        icon: hub.liquidGlassEnabled ? "drop.halffull" : "circle.fill",
                        active: hub.liquidGlassEnabled,
                        activeColor: IsleTheme.shelfSecondary,
                        help: hub.liquidGlassEnabled ? "Liquid Glass: ON (click for Obsidian)" : "Liquid Glass: OFF"
                    ) {
                        withAnimation(.easeInOut(duration: 0.24)) {
                            hub.liquidGlassEnabled.toggle()
                        }
                    }

                    headerIconButton(
                        icon: hub.isPinned ? "pin.fill" : "pin",
                        active: hub.isPinned,
                        activeColor: IsleTheme.systemAccent,
                        help: hub.isPinned ? "Unpin Isle (auto-hide on mouse leave)" : "Pin Isle open"
                    ) {
                        hub.isPinned.toggle()
                    }

                    headerIconButton(
                        icon: "chevron.up",
                        active: false,
                        activeColor: IsleTheme.textPrimary,
                        help: "Collapse Isle (Esc)"
                    ) {
                        hub.isPinned = false
                        bus.setExpanded(false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: topBarHeight)

            // Row 2: Segmented 5-Tab Bar (100% below the hardware notch!)
            segmentedTabBar

            // Row 3: Rich Tab Content with smooth crossfade
            tabBody
                .id(hub.activeTab)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 4)),
                    removal: .opacity
                ))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func headerIconButton(
        icon: String,
        active: Bool,
        activeColor: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? activeColor : IsleTheme.textSecondary)
                .frame(width: 22, height: 22)
                .background(
                    active ? activeColor.opacity(0.18) : Color.white.opacity(0.07),
                    in: Circle()
                )
                .overlay(
                    Circle().stroke(active ? activeColor.opacity(0.4) : Color.white.opacity(0.08), lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var segmentedTabBar: some View {
        HStack(spacing: 4) {
            ForEach(IslandTab.allCases) { tab in
                let active = hub.activeTab == tab
                let tabColor = IsleTheme.accent(for: tab)
                Button {
                    withAnimation(.spring(duration: 0.30, bounce: 0.18)) {
                        hub.activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(active ? tabColor : IsleTheme.textSecondary)
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? IsleTheme.textPrimary : IsleTheme.textSecondary)
                        if tab == .shelf, !fileShelf.stagedFiles.isEmpty {
                            countBadge(fileShelf.stagedFiles.count, color: tabColor)
                        } else if tab == .clipboard, !clipboard.records.isEmpty {
                            countBadge(min(clipboard.records.count, 99), color: tabColor)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6.5)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(tabColor.opacity(0.20))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(tabColor.opacity(0.48), lineWidth: 0.85)
                                )
                                .shadow(color: tabColor.opacity(0.22), radius: 8, y: 1)
                                .matchedGeometryEffect(id: "isle-active-tab", in: tabNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3.5)
        .isleCard(cornerRadius: 13, liquidGlass: hub.liquidGlassEnabled)
    }

    private func badgePill(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.32), lineWidth: 0.6))
    }

    private func countBadge(_ count: Int, color: Color) -> some View {
        Text("\(count)")
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule())
    }

    @ViewBuilder
    private var tabBody: some View {
        switch hub.activeTab {
        case .media:
            mediaTabView
        case .shelf:
            shelfTabView
        case .clipboard:
            clipboardTabView
        case .cleaner:
            cleanerTabView
        case .system:
            systemTabView
        }
    }

    // MARK: - Media Tab

    private var mediaTabView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                ZStack {
                    if nowPlaying.isPlaying {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(IsleTheme.mediaAccent.opacity(0.38))
                            .frame(width: 64, height: 64)
                            .blur(radius: 12)
                    }
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            nowPlaying.isPlaying
                                ? IsleTheme.gradient(for: .media)
                                : LinearGradient(
                                    colors: [Color.white.opacity(0.12), Color.white.opacity(0.05)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                        )
                        .frame(width: 66, height: 66)
                        .overlay(
                            Image(systemName: nowPlaying.isPlaying ? "waveform" : "music.note")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.22), lineWidth: 0.75)
                        )
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(nowPlaying.trackTitle.isEmpty ? "Nothing Playing" : nowPlaying.trackTitle)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                    Text(nowPlaying.artist.isEmpty ? "Play Spotify or Apple Music to control here" : nowPlaying.artist)
                        .font(.system(size: 11.5))
                        .foregroundStyle(IsleTheme.textSecondary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if !nowPlaying.sourceApp.isEmpty {
                            badgePill(text: nowPlaying.sourceApp, color: IsleTheme.mediaAccent)
                        } else {
                            badgePill(text: "Ready", color: IsleTheme.textSecondary)
                        }
                    }
                }
                Spacer(minLength: 8)

                HStack(spacing: 10) {
                    mediaControlButton(icon: "backward.fill", size: 13, filled: false) {
                        nowPlaying.previousTrack()
                    }
                    mediaControlButton(icon: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 16, filled: true) {
                        nowPlaying.playPause()
                    }
                    mediaControlButton(icon: "forward.fill", size: 13, filled: false) {
                        nowPlaying.nextTrack()
                    }
                }
            }
            .padding(14)
            .isleCard(cornerRadius: 18, liquidGlass: hub.liquidGlassEnabled)

            // Integrated Volume Control Dock
            HStack(spacing: 10) {
                Button { nowPlaying.setSystemVolume(0) } label: {
                    Image(systemName: nowPlaying.volumeLevel <= 0.01 ? "speaker.slash.fill" : "speaker.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                .buttonStyle(.plain)

                Slider(value: Binding(
                    get: { nowPlaying.volumeLevel },
                    set: { nowPlaying.setSystemVolume($0) }
                ), in: 0...1)
                .tint(IsleTheme.mediaAccent)

                Button { nowPlaying.setSystemVolume(1.0) } label: {
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IsleTheme.textPrimary.opacity(0.8))
                }
                .buttonStyle(.plain)

                Text("\(Int(nowPlaying.volumeLevel * 100))%")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(IsleTheme.textSecondary)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .isleCard(cornerRadius: 13, liquidGlass: hub.liquidGlassEnabled)
        }
    }

    private func mediaControlButton(icon: String, size: CGFloat, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(filled ? .white : IsleTheme.textPrimary.opacity(0.9))
                .frame(width: filled ? 40 : 32, height: filled ? 40 : 32)
                .background {
                    if filled {
                        Circle()
                            .fill(IsleTheme.gradient(for: .media))
                            .shadow(color: IsleTheme.mediaAccent.opacity(0.45), radius: 8, y: 2)
                    } else {
                        Circle()
                            .fill(Color.white.opacity(0.09))
                            .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 0.7))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Shelf & AirDrop Tab

    private var shelfTabView: some View {
        Group {
            if fileShelf.stagedFiles.isEmpty {
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(IsleTheme.shelfAccent.opacity(0.18))
                            .frame(width: 44, height: 44)
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(IsleTheme.gradient(for: .shelf))
                    }
                    Text("Drop files anywhere onto the Isle notch")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text("Stage files across Spaces or send immediately via AirDrop")
                        .font(.system(size: 11))
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            hub.isDropTargeted ? IsleTheme.shelfAccent : Color.white.opacity(0.14),
                            style: StrokeStyle(lineWidth: 1.3, dash: [6, 5])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(hub.isDropTargeted ? IsleTheme.shelfAccent.opacity(0.14) : IsleTheme.surfaceSubtle)
                        )
                )
            } else {
                HStack(spacing: 12) {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(fileShelf.stagedFiles, id: \.self) { url in
                                HStack(spacing: 9) {
                                    Image(systemName: IsleTheme.fileIcon(for: url))
                                        .font(.system(size: 14))
                                        .foregroundStyle(IsleTheme.shelfSecondary)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(IsleTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(url.deletingLastPathComponent().lastPathComponent)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(IsleTheme.textTertiary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button { fileShelf.remove(url) } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(IsleTheme.textTertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .isleCard(cornerRadius: 11, liquidGlass: hub.liquidGlassEnabled)
                            }
                        }
                    }

                    VStack(spacing: 8) {
                        Button {
                            fileShelf.sendViaAirDrop()
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "airplayaudio")
                                    .font(.system(size: 18, weight: .semibold))
                                Text("AirDrop (\(fileShelf.stagedFiles.count))")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(IsleTheme.gradient(for: .shelf), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: IsleTheme.shelfAccent.opacity(0.35), radius: 10, y: 3)
                        }
                        .buttonStyle(.plain)

                        Button {
                            fileShelf.clear()
                        } label: {
                            Text("Clear Shelf")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(IsleTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .isleCard(cornerRadius: 11, liquidGlass: hub.liquidGlassEnabled)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(width: 148)
                }
            }
        }
    }

    // MARK: - Clipboard + CleanURL Tab

    private var clipboardTabView: some View {
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IsleTheme.textTertiary)
                    TextField("Search clipboard (Rust FTS5)...", text: $clipboard.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(IsleTheme.textPrimary)
                        .focused($searchFieldFocused)
                    if !clipboard.searchQuery.isEmpty {
                        Button {
                            clipboard.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(IsleTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .isleCard(cornerRadius: 11, liquidGlass: hub.liquidGlassEnabled)

                Button {
                    clipboard.cleanURLEnabled.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: clipboard.cleanURLEnabled ? "link.badge.plus" : "link")
                            .font(.system(size: 10.5))
                        Text("CleanURL")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(clipboard.cleanURLEnabled ? .black : IsleTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        clipboard.cleanURLEnabled ? IsleTheme.clipboardAccent : IsleTheme.surfaceElevated,
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    clipboard.clearAll()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IsleTheme.textSecondary)
                        .padding(7.5)
                        .isleCard(cornerRadius: 11, liquidGlass: hub.liquidGlassEnabled)
                }
                .buttonStyle(.plain)
                .help("Clear clipboard history")
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if clipboard.records.isEmpty {
                        VStack(spacing: 5) {
                            Text("Clipboard history is empty")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(IsleTheme.textPrimary.opacity(0.8))
                            Text("Copy text anywhere — Isle indexes locally in Rust SQLite & auto-strips UTM trackers.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(IsleTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                    } else {
                        ForEach(clipboard.records) { rec in
                            let isURL = rec.content.hasPrefix("http://") || rec.content.hasPrefix("https://")
                            Button {
                                clipboard.copyToClipboard(rec)
                                bus.showHUD(title: "Copied to Clipboard", level: 1.0, durationNanoseconds: 950_000_000)
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: isURL ? "link" : "text.alignleft")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(isURL ? IsleTheme.clipboardAccent : IsleTheme.textTertiary)
                                        .frame(width: 16)
                                    Text(rec.content.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(IsleTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    if let app = rec.sourceApp {
                                        Text(app)
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(IsleTheme.clipboardAccent)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(IsleTheme.clipboardAccent.opacity(0.14), in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7.5)
                                .isleCard(cornerRadius: 10, liquidGlass: hub.liquidGlassEnabled)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Safe Cleaner Tab

    private var cleanerTabView: some View {
        let totalBytes = cleaner.candidates.reduce(UInt64(0)) { $0 + $1.byteSize }
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Picker("App", selection: $cleaner.selectedApp) {
                    Text("Select an app to scan...").tag(Optional<InstalledAppEntry>.none)
                    ForEach(cleaner.installedApps) { app in
                        Text(app.name).tag(Optional(app))
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Button {
                    cleaner.scanSelectedApp()
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            cleaner.selectedApp == nil
                                ? AnyShapeStyle(Color.white.opacity(0.16))
                                : AnyShapeStyle(IsleTheme.gradient(for: .cleaner)),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .disabled(cleaner.selectedApp == nil)

                if !cleaner.candidates.isEmpty {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(IsleTheme.cleanerAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(IsleTheme.cleanerAccent.opacity(0.15), in: Capsule())

                    Button {
                        cleaner.moveAllCandidatesToTrash()
                    } label: {
                        Label("Trash All", systemImage: "trash.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(IsleTheme.mediaAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !cleaner.statusMessage.isEmpty {
                Text(cleaner.statusMessage)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(IsleTheme.cleanerAccent)
            }

            if cleaner.candidates.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 18))
                        .foregroundStyle(IsleTheme.cleanerAccent.opacity(0.85))
                    Text("Safe Rust App Leftover Scanner")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IsleTheme.textPrimary.opacity(0.85))
                    Text("Scans ~/Library caches & leftovers via allowlist — moves items safely to Trash.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(cleaner.candidates) { item in
                            HStack(spacing: 9) {
                                Text(item.category)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(IsleTheme.cleanerAccent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(IsleTheme.cleanerAccent.opacity(0.15), in: Capsule())
                                Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(IsleTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(IsleTheme.textSecondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .isleCard(cornerRadius: 10, liquidGlass: hub.liquidGlassEnabled)
                        }
                    }
                }
            }
        }
    }

    // MARK: - System Monitor Tab

    private var systemTabView: some View {
        let memRatio = monitor.memoryTotalGB > 0 ? min(monitor.memoryUsedGB / monitor.memoryTotalGB, 1.0) : 0
        let cpuRatio = min(monitor.loadAverage1m / Double(max(ProcessInfo.processInfo.processorCount, 1)), 1.0)
        let pickedColor = monitor.lastPickedHex.flatMap { IsleTheme.color(fromHex: $0) }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                statBox(
                    icon: monitor.isCharging ? "battery.100.bolt" : "battery.75",
                    title: "Battery",
                    value: "\(monitor.batteryPercent)%",
                    subtitle: monitor.isCharging ? "Charging" : "On Battery",
                    progress: Double(monitor.batteryPercent) / 100.0,
                    accent: monitor.isCharging ? IsleTheme.clipboardAccent : IsleTheme.shelfSecondary
                )
                statBox(
                    icon: "memorychip",
                    title: "Memory",
                    value: String(format: "%.1f GB", monitor.memoryUsedGB),
                    subtitle: String(format: "of %.0f GB", monitor.memoryTotalGB),
                    progress: memRatio,
                    accent: memRatio > 0.85 ? IsleTheme.systemAccent : IsleTheme.shelfAccent
                )
                statBox(
                    icon: "cpu",
                    title: "CPU Load",
                    value: String(format: "%.2f", monitor.loadAverage1m),
                    subtitle: "\(ProcessInfo.processInfo.processorCount) cores • 1m",
                    progress: cpuRatio,
                    accent: cpuRatio > 0.8 ? IsleTheme.mediaAccent : IsleTheme.cleanerAccent
                )
            }

            HStack(spacing: 10) {
                Button {
                    monitor.toggleKeepAwake()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: monitor.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                            .font(.system(size: 12, weight: .semibold))
                        Text(monitor.keepAwakeActive ? "Keep Awake: ON" : "Keep Awake: OFF")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(monitor.keepAwakeActive ? .black : IsleTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9.5)
                    .background {
                        if monitor.keepAwakeActive {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(IsleTheme.gradient(for: .system))
                                .shadow(color: IsleTheme.systemAccent.opacity(0.38), radius: 10, y: 2)
                        } else {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(IsleTheme.surfaceElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .stroke(IsleTheme.borderSubtle, lineWidth: 0.75)
                                )
                        }
                    }
                }
                .buttonStyle(.plain)

                Button {
                    monitor.pickColorToClipboard()
                } label: {
                    HStack(spacing: 7) {
                        if let pickedColor {
                            Circle()
                                .fill(pickedColor)
                                .frame(width: 13, height: 13)
                                .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 0.8))
                        } else {
                            Image(systemName: "eyedropper")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(IsleTheme.systemAccent)
                        }
                        Text(monitor.lastPickedHex ?? "Color Picker")
                            .font(.system(size: 12, weight: .semibold, design: monitor.lastPickedHex == nil ? .default : .monospaced))
                            .foregroundStyle(IsleTheme.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9.5)
                    .isleCard(cornerRadius: 13, liquidGlass: hub.liquidGlassEnabled)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func statBox(
        icon: String,
        title: String,
        value: String,
        subtitle: String,
        progress: Double,
        accent: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(IsleTheme.textSecondary)
            }
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .foregroundStyle(IsleTheme.textPrimary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(accent)
                        .shadow(color: accent.opacity(0.55), radius: 4)
                        .frame(width: max(5, geo.size.width * CGFloat(min(max(progress, 0), 1))))
                }
            }
            .frame(height: 4.5)
            Text(subtitle)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(IsleTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .isleCard(cornerRadius: 15, liquidGlass: hub.liquidGlassEnabled)
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        hub.activeTab = .shelf
        bus.setExpanded(true)
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    fileShelf.add(urls: [url])
                }
            }
        }
        return true
    }
}
