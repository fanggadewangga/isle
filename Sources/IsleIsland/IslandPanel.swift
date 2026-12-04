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
    public static let expandedWidth: CGFloat = 580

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
                return CGSize(width: placement.centerClearWidth + 104, height: notchH)
            }
            return CGSize(width: 224, height: 34)

        case .compact:
            if placement.hasPhysicalNotch {
                return CGSize(width: placement.centerClearWidth + 216, height: notchH)
            }
            return CGSize(width: 310, height: 36)

        case .hud:
            if placement.hasPhysicalNotch {
                return CGSize(width: max(320, placement.centerClearWidth + 120), height: notchH + 40)
            }
            return CGSize(width: 300, height: 44)

        case .expanded:
            let height: CGFloat = placement.hasPhysicalNotch ? (notchH + 266) : 284
            return CGSize(width: Self.expandedWidth, height: height)
        }
    }

    /// Maximum panel host window size needed to house all animated states without AppKit frame jitter.
    public var maxHostWindowSize: CGSize {
        let notchH = max(placement.topClearHeight, 34)
        let maxH: CGFloat = placement.hasPhysicalNotch ? (notchH + 280) : 298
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
                    .padding(.horizontal, earInset + 12)
                    .padding(.bottom, bus.mode == .expanded ? 14 : 0)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(islandClipShape(isNotched: isNotched))
            .contentShape(Rectangle())
            .onDrop(of: [UTType.fileURL], isTargeted: $hub.isDropTargeted) { providers in
                handleFileDrop(providers)
            }
            .animation(modeAnimation, value: bus.mode)
            .animation(.spring(duration: 0.30, bounce: 0.16), value: hub.activeTab)
            .animation(.easeInOut(duration: 0.22), value: hub.liquidGlassEnabled)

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
        case .expanded: return 26
        case .hud: return 18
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
                isNotched: true
            )
        } else {
            LiquidGlassBackground(
                shape: RoundedRectangle(cornerRadius: bottomCornerRadius, style: .continuous),
                liquidGlassEnabled: hub.liquidGlassEnabled,
                isExpanded: isExpandedLike,
                isDropTargeted: hub.isDropTargeted,
                isNotched: false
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
        return HStack(spacing: 0) {
            // Left Wing
            HStack(spacing: 5) {
                Circle()
                    .fill(monitor.keepAwakeActive ? Color.orange : Color.cyan)
                    .frame(width: 6, height: 6)
                    .shadow(color: (monitor.keepAwakeActive ? Color.orange : Color.cyan).opacity(0.8), radius: 3)
                if !hub.placement.hasPhysicalNotch {
                    Text("Isle")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                } else {
                    Image(systemName: nowPlaying.isPlaying ? "music.note" : "sparkles")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Center Dead-Zone (Hardware Notch Clearance)
            if hub.placement.hasPhysicalNotch {
                Spacer().frame(width: hub.placement.centerClearWidth)
            }

            // Right Wing
            HStack(spacing: 3) {
                if monitor.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.green)
                }
                Text("\(monitor.batteryPercent)%")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.78))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: barHeight)
        .onTapGesture { bus.setExpanded(true) }
    }

    private func compactView(label: String) -> some View {
        let barHeight = max(hub.placement.topClearHeight, 36)
        return HStack(spacing: 0) {
            // Left Wing: Active Indicator + Source
            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.cyan)
                Text(nowPlaying.sourceApp.isEmpty ? "Playing" : nowPlaying.sourceApp)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Center Dead-Zone (Hardware Notch Clearance)
            if hub.placement.hasPhysicalNotch {
                Spacer().frame(width: hub.placement.centerClearWidth)
            }

            // Right Wing: Track Title
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: barHeight)
        .onTapGesture { bus.setExpanded(true) }
    }

    private func hudView(title: String, level: Double) -> some View {
        VStack(spacing: 0) {
            if hub.placement.hasPhysicalNotch {
                Spacer().frame(height: hub.placement.topClearHeight + 4)
            }
            HStack(spacing: 10) {
                Image(systemName: title.lowercased().contains("copied") ? "checkmark.circle.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.cyan)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 6)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16))
                        Capsule()
                            .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, geo.size.width * CGFloat(min(max(level, 0), 1))))
                    }
                }
                .frame(width: 110, height: 6)
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Expanded Drawer (Vorssaint-Style Split Top Bar + Body Below Notch)

    private var expandedView: some View {
        let topBarHeight = max(hub.placement.topClearHeight, 34)
        return VStack(spacing: 10) {
            // Row 1: Notch-Split Header (Left Wing | Hardware Notch Space | Right Wing)
            HStack(spacing: 0) {
                // Left Wing: Brand & Active Badges
                HStack(spacing: 7) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: monitor.keepAwakeActive ? [.orange, .yellow] : [.cyan, .blue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 8, height: 8)
                    Text("Isle")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    if monitor.keepAwakeActive {
                        badgePill(text: "Awake", color: .orange)
                    } else if nowPlaying.isPlaying {
                        badgePill(text: "Live", color: .cyan)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Center Hardware Notch Clearance (100% Empty)
                if hub.placement.hasPhysicalNotch {
                    Spacer().frame(width: hub.placement.centerClearWidth)
                }

                // Right Wing: Live Telemetry + Pin + Collapse
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Image(systemName: monitor.isCharging ? "battery.100.bolt" : "battery.75")
                            .font(.system(size: 10))
                            .foregroundStyle(monitor.isCharging ? .green : .white.opacity(0.7))
                        Text("\(monitor.batteryPercent)%")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.78))
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            hub.liquidGlassEnabled.toggle()
                        }
                    } label: {
                        Image(systemName: hub.liquidGlassEnabled ? "drop.halffull" : "circle.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(hub.liquidGlassEnabled ? .cyan : .white.opacity(0.55))
                            .frame(width: 22, height: 22)
                            .background(
                                hub.liquidGlassEnabled ? Color.cyan.opacity(0.18) : Color.white.opacity(0.08),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .help(hub.liquidGlassEnabled ? "Liquid Glass: ON (click for Obsidian)" : "Liquid Glass: OFF")

                    Button {
                        hub.isPinned.toggle()
                    } label: {
                        Image(systemName: hub.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(hub.isPinned ? .orange : .white.opacity(0.55))
                            .frame(width: 22, height: 22)
                            .background(
                                hub.isPinned ? Color.orange.opacity(0.18) : Color.white.opacity(0.08),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .help(hub.isPinned ? "Unpin Isle (auto-hide on mouse leave)" : "Pin Isle open")

                    Button {
                        hub.isPinned = false
                        bus.setExpanded(false)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.65))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Collapse Isle (Esc)")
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

    private var segmentedTabBar: some View {
        HStack(spacing: 4) {
            ForEach(IslandTab.allCases) { tab in
                let active = hub.activeTab == tab
                Button {
                    withAnimation(.spring(duration: 0.30, bounce: 0.18)) {
                        hub.activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                        if tab == .shelf, !fileShelf.stagedFiles.isEmpty {
                            countBadge(fileShelf.stagedFiles.count, active: active)
                        } else if tab == .clipboard, !clipboard.records.isEmpty {
                            countBadge(min(clipboard.records.count, 99), active: active)
                        }
                    }
                    .foregroundStyle(active ? .black : .white.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.white.opacity(0.95))
                                .shadow(color: .white.opacity(0.25), radius: 6, y: 1)
                                .matchedGeometryEffect(id: "isle-active-tab", in: tabNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .isleCard(cornerRadius: 12, liquidGlass: hub.liquidGlassEnabled)
    }

    private func badgePill(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
    }

    private func countBadge(_ count: Int, active: Bool) -> some View {
        Text("\(count)")
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(active ? .white : .cyan)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(active ? Color.black.opacity(0.75) : Color.cyan.opacity(0.2), in: Capsule())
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
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: nowPlaying.isPlaying
                                ? [Color.cyan, Color.blue, Color.indigo]
                                : [Color.white.opacity(0.14), Color.white.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 58, height: 58)
                    .overlay(
                        Image(systemName: nowPlaying.isPlaying ? "waveform" : "music.note")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 0.75)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(nowPlaying.trackTitle.isEmpty ? "Nothing Playing" : nowPlaying.trackTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(nowPlaying.artist.isEmpty ? "Play Spotify or Apple Music to control here" : nowPlaying.artist)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                    if !nowPlaying.sourceApp.isEmpty {
                        badgePill(text: nowPlaying.sourceApp, color: .cyan)
                    }
                }
                Spacer()

                HStack(spacing: 10) {
                    mediaControlButton(icon: "backward.fill", size: 13, filled: false) {
                        nowPlaying.previousTrack()
                    }
                    mediaControlButton(icon: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 15, filled: true) {
                        nowPlaying.playPause()
                    }
                    mediaControlButton(icon: "forward.fill", size: 13, filled: false) {
                        nowPlaying.nextTrack()
                    }
                }
            }
            .padding(12)
            .isleCard(cornerRadius: 16, liquidGlass: hub.liquidGlassEnabled)

            // Volume Control Bar
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                Slider(value: Binding(
                    get: { nowPlaying.volumeLevel },
                    set: { nowPlaying.setSystemVolume($0) }
                ), in: 0...1)
                .tint(.cyan)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
                Text("\(Int(nowPlaying.volumeLevel * 100))%")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func mediaControlButton(icon: String, size: CGFloat, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(filled ? .black : .white.opacity(0.88))
                .frame(width: filled ? 36 : 30, height: filled ? 36 : 30)
                .background(filled ? Color.white : Color.white.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Shelf & AirDrop Tab

    private var shelfTabView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if fileShelf.stagedFiles.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(
                            LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom)
                        )
                    Text("Drop files anywhere onto the Isle notch")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Stage files temporarily across Spaces or send in 1 click via AirDrop")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            hub.isDropTargeted ? Color.cyan : Color.white.opacity(0.14),
                            style: StrokeStyle(lineWidth: 1.2, dash: [6, 4])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(hub.isDropTargeted ? Color.cyan.opacity(0.12) : Color.white.opacity(0.03))
                        )
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(fileShelf.stagedFiles, id: \.self) { url in
                            HStack(spacing: 7) {
                                Image(systemName: "doc.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.cyan)
                                Text(url.lastPathComponent)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Button { fileShelf.remove(url) } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.white.opacity(0.1), lineWidth: 0.75)
                            )
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button {
                        fileShelf.sendViaAirDrop()
                    } label: {
                        Label("Send via AirDrop (\(fileShelf.stagedFiles.count))", systemImage: "airplayaudio")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.cyan, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        fileShelf.clear()
                    } label: {
                        Text("Clear Shelf")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Clipboard + CleanURL Tab

    private var clipboardTabView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                    TextField("Search clipboard (Rust FTS5)...", text: $clipboard.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white)
                        .focused($searchFieldFocused)
                    if !clipboard.searchQuery.isEmpty {
                        Button {
                            clipboard.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Button {
                    clipboard.cleanURLEnabled.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: clipboard.cleanURLEnabled ? "link.badge.plus" : "link")
                            .font(.system(size: 10))
                        Text("CleanURL")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(clipboard.cleanURLEnabled ? .black : .white.opacity(0.7))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        clipboard.cleanURLEnabled ? Color.cyan : Color.white.opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    clipboard.clearAll()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(6.5)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Clear clipboard history")
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if clipboard.records.isEmpty {
                        VStack(spacing: 4) {
                            Text("No clipboard items yet")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.7))
                            Text("Copy text anywhere — Isle indexes locally in Rust SQLite & strips UTM trackers.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 26)
                    } else {
                        ForEach(clipboard.records) { rec in
                            Button {
                                clipboard.copyToClipboard(rec)
                                bus.showHUD(title: "Copied to Clipboard", level: 1.0, durationNanoseconds: 950_000_000)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(rec.content.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(1)
                                    Spacer()
                                    if let app = rec.sourceApp {
                                        Text(app)
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(.cyan.opacity(0.85))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.cyan.opacity(0.12), in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
                                )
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
        VStack(alignment: .leading, spacing: 8) {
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
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(
                            cleaner.selectedApp == nil ? Color.white.opacity(0.25) : Color.cyan,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .disabled(cleaner.selectedApp == nil)

                if !cleaner.candidates.isEmpty {
                    Button {
                        cleaner.moveAllCandidatesToTrash()
                    } label: {
                        Label("Trash All", systemImage: "trash.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(Color.red.opacity(0.88), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !cleaner.statusMessage.isEmpty {
                Text(cleaner.statusMessage)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.cyan)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(cleaner.candidates) { item in
                        HStack(spacing: 8) {
                            Text(item.category)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.cyan)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.cyan.opacity(0.14), in: Capsule())
                            Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - System Monitor Tab

    private var systemTabView: some View {
        let memRatio = monitor.memoryTotalGB > 0 ? min(monitor.memoryUsedGB / monitor.memoryTotalGB, 1.0) : 0
        let cpuRatio = min(monitor.loadAverage1m / Double(max(ProcessInfo.processInfo.processorCount, 1)), 1.0)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                statBox(
                    title: "Battery",
                    value: "\(monitor.batteryPercent)%",
                    subtitle: monitor.isCharging ? "Charging" : "On Battery",
                    progress: Double(monitor.batteryPercent) / 100.0,
                    accent: monitor.isCharging ? .green : .cyan
                )
                statBox(
                    title: "Memory",
                    value: String(format: "%.1f GB", monitor.memoryUsedGB),
                    subtitle: String(format: "of %.0f GB", monitor.memoryTotalGB),
                    progress: memRatio,
                    accent: memRatio > 0.85 ? .orange : .blue
                )
                statBox(
                    title: "CPU Load",
                    value: String(format: "%.2f", monitor.loadAverage1m),
                    subtitle: "\(ProcessInfo.processInfo.processorCount) cores • 1m",
                    progress: cpuRatio,
                    accent: cpuRatio > 0.8 ? .red : .purple
                )
            }

            HStack(spacing: 10) {
                Button {
                    monitor.toggleKeepAwake()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: monitor.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                        Text(monitor.keepAwakeActive ? "Keep Awake: ON" : "Keep Awake: OFF")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(monitor.keepAwakeActive ? .black : .white.opacity(0.88))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        monitor.keepAwakeActive ? Color.orange : Color.white.opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    monitor.pickColorToClipboard()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eyedropper")
                        Text(monitor.lastPickedHex ?? "Color Picker")
                            .font(.system(size: 11.5, weight: .semibold, design: monitor.lastPickedHex == nil ? .default : .monospaced))
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.1), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func statBox(
        title: String,
        value: String,
        subtitle: String,
        progress: Double,
        accent: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(accent)
                        .frame(width: max(4, geo.size.width * CGFloat(min(max(progress, 0), 1))))
                }
            }
            .frame(height: 4)
            Text(subtitle)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(accent.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .isleCard(cornerRadius: 13, liquidGlass: hub.liquidGlassEnabled)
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
