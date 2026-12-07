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
    public static let expandedWidth: CGFloat = 672

    public let registry: ModuleRegistry
    public let bus: IslandEventBus
    public let nowPlaying: NowPlayingModule
    public let hardware: HardwareControlModule
    public let shortcuts: QuickShortcutsModule
    public let keyboardClean: KeyboardCleanModule
    public let fanController: FanControllerModule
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
        self.hardware = HardwareControlModule(bus: bus)
        self.shortcuts = QuickShortcutsModule(bus: bus)
        self.keyboardClean = KeyboardCleanModule(bus: bus)
        self.fanController = FanControllerModule(bus: bus)
        self.fileShelf = FileShelfModule()
        self.clipboard = ClipboardModule()
        self.cleaner = CleanerModule()
        self.monitor = SystemMonitorModule()

        registry.register(nowPlaying)
        registry.register(hardware)
        registry.register(shortcuts)
        registry.register(keyboardClean)
        registry.register(fanController)
        registry.register(fileShelf)
        registry.register(clipboard)
        registry.register(cleaner)
        registry.register(monitor)

        registry.setEnabled(true, for: nowPlaying.id)
        registry.setEnabled(true, for: hardware.id)
        registry.setEnabled(true, for: shortcuts.id)
        registry.setEnabled(true, for: keyboardClean.id)
        registry.setEnabled(true, for: fanController.id)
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
                return CGSize(width: max(340, placement.centerClearWidth + 132), height: notchH + 44)
            }
            return CGSize(width: 316, height: 46)

        case .expanded:
            let extraBanner: CGFloat = keyboardClean.isLocked ? 44 : 0
            let height: CGFloat = (placement.hasPhysicalNotch ? (notchH + 322) : 338) + extraBanner
            return CGSize(width: Self.expandedWidth, height: height)
        }
    }

    /// Maximum panel host window size needed to house all animated states without AppKit frame jitter.
    public var maxHostWindowSize: CGSize {
        let notchH = max(placement.topClearHeight, 34)
        let maxH: CGFloat = placement.hasPhysicalNotch ? (notchH + 382) : 398
        return CGSize(width: Self.expandedWidth + 24, height: maxH)
    }
}

public struct IslandRootView: View {
    @ObservedObject private var hub: IsleHubState
    @ObservedObject private var bus: IslandEventBus
    @ObservedObject private var nowPlaying: NowPlayingModule
    @ObservedObject private var hardware: HardwareControlModule
    @ObservedObject private var shortcuts: QuickShortcutsModule
    @ObservedObject private var keyboardClean: KeyboardCleanModule
    @ObservedObject private var fanController: FanControllerModule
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
        self.hardware = hub.hardware
        self.shortcuts = hub.shortcuts
        self.keyboardClean = hub.keyboardClean
        self.fanController = hub.fanController
        self.fileShelf = hub.fileShelf
        self.clipboard = hub.clipboard
        self.cleaner = hub.cleaner
        self.monitor = hub.monitor
    }

    private var activeAccent: Color {
        if keyboardClean.isLocked {
            return IsleTheme.systemAccent
        }
        return IsleTheme.accent(for: hub.activeTab)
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
            .animation(.spring(duration: 0.32, bounce: 0.14), value: keyboardClean.isLocked)
            .animation(.easeInOut(duration: 0.24), value: hub.liquidGlassEnabled)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: searchFieldFocused) { _, focused in
            hub.isEditingSearch = focused
        }
        .onChange(of: keyboardClean.isLocked) { _, locked in
            if locked {
                hub.bus.setExpanded(true)
            }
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

    // MARK: - Collapsed, Compact & Reactive Notch HUD

    private var collapsedView: some View {
        let barHeight = max(hub.placement.topClearHeight, 34)
        let dotColor = keyboardClean.isLocked
            ? IsleTheme.mediaAccent
            : (monitor.keepAwakeActive ? IsleTheme.systemAccent : (nowPlaying.isPlaying ? IsleTheme.mediaAccent : IsleTheme.shelfAccent))
        return HStack(spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: dotColor.opacity(0.85), radius: 3)
                if !hub.placement.hasPhysicalNotch {
                    Text("Isle")
                        .font(IsleFont.labelSemibold)
                        .foregroundStyle(IsleTheme.textPrimary)
                } else {
                    Image(systemName: keyboardClean.isLocked ? "keyboard.badge.ellipsis" : (nowPlaying.isPlaying ? "music.note" : "sparkles"))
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
                    .font(IsleFont.valueMono)
                    .foregroundStyle(IsleTheme.textPrimary.opacity(0.84))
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
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IsleTheme.mediaAccent)
                Text(nowPlaying.sourceApp.isEmpty ? "Playing" : nowPlaying.sourceApp)
                    .font(IsleFont.captionBold)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hub.placement.hasPhysicalNotch {
                Spacer().frame(width: hub.placement.centerClearWidth)
            }

            Text(label)
                .font(IsleFont.caption)
                .foregroundStyle(IsleTheme.textPrimary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: barHeight)
        .onTapGesture { bus.setExpanded(true) }
    }

    private func hudView(title: String, level: Double) -> some View {
        let lower = title.lowercased()
        let icon: String
        let hudColor: Color
        if lower.contains("brightness") {
            icon = "sun.max.fill"
            hudColor = IsleTheme.systemAccent
        } else if lower.contains("muted") {
            icon = "speaker.slash.fill"
            hudColor = IsleTheme.textSecondary
        } else if lower.contains("copied") || lower.contains("unlocked") {
            icon = "checkmark.circle.fill"
            hudColor = IsleTheme.clipboardAccent
        } else if lower.contains("disturb") {
            icon = "moon.fill"
            hudColor = IsleTheme.cleanerAccent
        } else if lower.contains("thermal") {
            icon = "thermometer.high"
            hudColor = IsleTheme.mediaAccent
        } else {
            icon = "speaker.wave.2.fill"
            hudColor = IsleTheme.mediaAccent
        }

        return VStack(spacing: 0) {
            if hub.placement.hasPhysicalNotch {
                Spacer().frame(height: hub.placement.topClearHeight + 4)
            }
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hudColor)
                Text(title)
                    .font(IsleFont.labelSemibold)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule()
                            .fill(hudColor)
                            .frame(width: max(4, geo.size.width * CGFloat(min(max(level, 0), 1))))
                    }
                }
                .frame(width: 112, height: 6)
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Expanded Vorssaint-Style Orbital Control Center

    private var expandedView: some View {
        let topBarHeight = max(hub.placement.topClearHeight, 34)
        return VStack(spacing: 10) {
            // Row 1: Notch-Split Header (Left Wing | Hardware Notch Space | Right Wing)
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(IsleTheme.gradient(for: hub.activeTab))
                        .frame(width: 8, height: 8)
                        .shadow(color: activeAccent.opacity(0.75), radius: 4)
                    Text("Isle")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    if keyboardClean.isLocked {
                        badgePill(text: "Clean Mode", color: IsleTheme.mediaAccent)
                    } else if shortcuts.dndActive {
                        badgePill(text: "DND", color: IsleTheme.cleanerAccent)
                    } else if monitor.keepAwakeActive {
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
                            .font(IsleFont.valueMono)
                            .foregroundStyle(IsleTheme.textPrimary.opacity(0.84))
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
                        help: hub.isPinned ? "Unpin Isle" : "Pin Isle open"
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

            // Optional Prominent Keyboard Clean Mode Banner
            if keyboardClean.isLocked {
                cleanModeActiveBanner
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Row 2: Vorssaint Orbital Layout — [Left Rail] [Center Container + Dual Sliders] [Right Rail]
            HStack(alignment: .top, spacing: 10) {
                leftOrbitalRail

                VStack(spacing: 9) {
                    segmentedTabBar

                    tabBody
                        .id(hub.activeTab)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 4)),
                            removal: .opacity
                        ))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                    // Persistent Reactive Dual Sliders (Volume & Brightness) across ALL tabs
                    hardwareSlidersDock
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                rightOrbitalRail
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Vorssaint Orbital Quick-Action Rails

    private var leftOrbitalRail: some View {
        let pickedColor = monitor.lastPickedHex.flatMap { IsleTheme.color(fromHex: $0) }
        return VStack(spacing: 8) {
            orbitalButton(
                icon: shortcuts.dndActive ? "moon.fill" : "moon",
                label: "DND",
                active: shortcuts.dndActive,
                accent: IsleTheme.cleanerAccent,
                help: "Toggle Do Not Disturb (Focus)"
            ) {
                shortcuts.toggleDoNotDisturb()
            }

            orbitalButton(
                icon: keyboardClean.isLocked ? "lock.fill" : "keyboard",
                label: "Clean",
                active: keyboardClean.isLocked,
                accent: IsleTheme.mediaAccent,
                help: "Keyboard Clean Mode — lock all keys to wipe laptop"
            ) {
                keyboardClean.toggleLock(durationSeconds: 60)
            }

            orbitalButton(
                icon: "eyedropper",
                label: "Color",
                active: pickedColor != nil,
                accent: pickedColor ?? IsleTheme.shelfSecondary,
                help: "Pick screen color HEX to clipboard"
            ) {
                monitor.pickColorToClipboard()
            }

            orbitalButton(
                icon: shortcuts.isDarkMode ? "moon.stars.fill" : "sun.max.fill",
                label: shortcuts.isDarkMode ? "Dark" : "Light",
                active: shortcuts.isDarkMode,
                accent: IsleTheme.shelfAccent,
                help: "Toggle macOS Dark / Light Appearance"
            ) {
                shortcuts.toggleDarkMode()
            }
        }
        .frame(width: 60)
    }

    private var rightOrbitalRail: some View {
        let fanActive = !fanController.isAllAuto && !fanController.isFanlessMac
        return VStack(spacing: 8) {
            orbitalButton(
                icon: "fan.fill",
                label: fanController.isFanlessMac ? "Temp" : fanController.primaryRPMText,
                active: fanActive,
                accent: IsleTheme.shelfSecondary,
                help: "Open Fan Controller (Left / Right / Auto)"
            ) {
                withAnimation(.spring(duration: 0.30, bounce: 0.16)) {
                    hub.activeTab = .system
                }
            }

            orbitalButton(
                icon: monitor.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                label: "Awake",
                active: monitor.keepAwakeActive,
                accent: IsleTheme.systemAccent,
                help: "Toggle Keep Awake (prevent Mac sleep)"
            ) {
                monitor.toggleKeepAwake()
            }

            orbitalButton(
                icon: "lock.desktopcomputer",
                label: "Lock",
                active: false,
                accent: IsleTheme.textPrimary,
                help: "Lock Screen immediately"
            ) {
                shortcuts.lockScreen()
            }

            orbitalButton(
                icon: "camera.viewfinder",
                label: "Shot",
                active: false,
                accent: IsleTheme.clipboardAccent,
                help: "Interactive screenshot to Clipboard"
            ) {
                shortcuts.captureScreenshotToClipboard()
            }
        }
        .frame(width: 60)
    }

    private func orbitalButton(
        icon: String,
        label: String,
        active: Bool,
        accent: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(active ? accent : IsleTheme.textPrimary.opacity(0.86))
                Text(label)
                    .font(IsleFont.micro)
                    .foregroundStyle(active ? IsleTheme.textPrimary : IsleTheme.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                if active {
                    shape
                        .fill(accent.opacity(0.20))
                        .overlay(shape.stroke(accent.opacity(0.50), lineWidth: 0.9))
                } else {
                    shape
                        .fill(IsleTheme.surfaceSubtle)
                        .overlay(shape.stroke(IsleTheme.borderSubtle, lineWidth: 0.75))
                }
            }
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Keyboard Clean Mode Active Banner

    private var cleanModeActiveBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(IsleTheme.mediaAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Keyboard Locked — Cleaning Mode (\(keyboardClean.remainingSeconds)s)")
                    .font(IsleFont.labelSemibold)
                    .foregroundStyle(IsleTheme.textPrimary)
                Text("Wipe keys safely • Click Unlock or press Esc 5× rapidly")
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
            }
            Spacer()
            Button {
                keyboardClean.extendTimer(by: 30)
            } label: {
                Text("+30s")
                    .font(IsleFont.captionBold)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                keyboardClean.unlock()
            } label: {
                Label("Unlock", systemImage: "lock.open.fill")
                    .font(IsleFont.labelSemibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(IsleTheme.mediaAccent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(IsleTheme.mediaAccent.opacity(0.16))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(IsleTheme.mediaAccent.opacity(0.45), lineWidth: 0.9)
                )
        )
    }

    // MARK: - Persistent Reactive Dual Sliders (Volume + Brightness)

    private var hardwareSlidersDock: some View {
        HStack(spacing: 10) {
            // Reactive CoreAudio Volume Slider
            HStack(spacing: 7) {
                Button { hardware.toggleMute() } label: {
                    Image(systemName: volumeIconName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(hardware.isMuted ? IsleTheme.textTertiary : IsleTheme.mediaAccent)
                        .frame(width: 16)
                }
                .buttonStyle(.plain)
                .help("Mute / Unmute")

                Slider(
                    value: Binding(
                        get: { hardware.isMuted ? 0 : hardware.volume },
                        set: { hardware.setVolume($0) }
                    ),
                    in: 0...1
                )
                .tint(IsleTheme.mediaAccent)
                .controlSize(.small)

                Text(hardware.isMuted ? "Mute" : "\(Int((hardware.volume * 100).rounded()))%")
                    .font(IsleFont.valueMono)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .isleCard(cornerRadius: 12, liquidGlass: hub.liquidGlassEnabled)

            // Reactive DisplayServices Brightness Slider
            HStack(spacing: 7) {
                Button {
                    hardware.setBrightness(hardware.brightness < 0.15 ? 0.65 : 0.1)
                } label: {
                    Image(systemName: hardware.brightness < 0.35 ? "sun.min.fill" : "sun.max.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(IsleTheme.systemAccent)
                        .frame(width: 16)
                }
                .buttonStyle(.plain)
                .help("Quick dim / brighten")

                Slider(
                    value: Binding(
                        get: { hardware.brightness },
                        set: { hardware.setBrightness($0) }
                    ),
                    in: 0...1
                )
                .tint(IsleTheme.systemAccent)
                .controlSize(.small)
                .disabled(!hardware.brightnessSupported)

                Text(hardware.brightnessSupported ? "\(Int((hardware.brightness * 100).rounded()))%" : "N/A")
                    .font(IsleFont.valueMono)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .isleCard(cornerRadius: 12, liquidGlass: hub.liquidGlassEnabled)
        }
    }

    private var volumeIconName: String {
        if hardware.isMuted || hardware.volume <= 0.01 {
            return "speaker.slash.fill"
        } else if hardware.volume < 0.35 {
            return "speaker.wave.1.fill"
        } else if hardware.volume < 0.7 {
            return "speaker.wave.2.fill"
        }
        return "speaker.wave.3.fill"
    }

    // MARK: - Header Controls & Segmented Tab Bar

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
                            .font(active ? IsleFont.labelSemibold : IsleFont.label)
                            .foregroundStyle(active ? IsleTheme.textPrimary : IsleTheme.textSecondary)
                        if tab == .shelf, !fileShelf.stagedFiles.isEmpty {
                            countBadge(fileShelf.stagedFiles.count, color: tabColor)
                        } else if tab == .clipboard, !clipboard.records.isEmpty {
                            countBadge(min(clipboard.records.count, 99), color: tabColor)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(tabColor.opacity(0.20))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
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
        .padding(3)
        .isleCard(cornerRadius: 12, liquidGlass: hub.liquidGlassEnabled)
    }

    private func badgePill(text: String, color: Color) -> some View {
        Text(text)
            .font(IsleFont.micro)
            .foregroundStyle(color)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.32), lineWidth: 0.6))
    }

    private func countBadge(_ count: Int, color: Color) -> some View {
        Text("\(count)")
            .font(IsleFont.micro)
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                ZStack {
                    if nowPlaying.isPlaying {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(IsleTheme.mediaAccent.opacity(0.36))
                            .frame(width: 62, height: 62)
                            .blur(radius: 12)
                    }
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(
                            nowPlaying.isPlaying
                                ? IsleTheme.gradient(for: .media)
                                : LinearGradient(
                                    colors: [Color.white.opacity(0.12), Color.white.opacity(0.05)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                        )
                        .frame(width: 64, height: 64)
                        .overlay(
                            Image(systemName: nowPlaying.isPlaying ? "waveform" : "music.note")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .stroke(Color.white.opacity(0.20), lineWidth: 0.75)
                        )
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(nowPlaying.trackTitle.isEmpty ? "Nothing Playing" : nowPlaying.trackTitle)
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                    Text(nowPlaying.artist.isEmpty ? "Play Spotify or Apple Music" : nowPlaying.artist)
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                        .lineLimit(1)
                    badgePill(
                        text: nowPlaying.sourceApp.isEmpty ? "Ready" : nowPlaying.sourceApp,
                        color: nowPlaying.sourceApp.isEmpty ? IsleTheme.textSecondary : IsleTheme.mediaAccent
                    )
                }
                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    mediaControlButton(icon: "backward.fill", size: 12.5, filled: false) {
                        nowPlaying.previousTrack()
                    }
                    mediaControlButton(icon: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 15, filled: true) {
                        nowPlaying.playPause()
                    }
                    mediaControlButton(icon: "forward.fill", size: 12.5, filled: false) {
                        nowPlaying.nextTrack()
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .isleCard(cornerRadius: 16, liquidGlass: hub.liquidGlassEnabled)

            if !shortcuts.statusHint.isEmpty || !keyboardClean.statusMessage.isEmpty {
                Text(!keyboardClean.statusMessage.isEmpty ? keyboardClean.statusMessage : shortcuts.statusHint)
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.systemAccent)
                    .lineLimit(1)
            }
        }
    }

    private func mediaControlButton(icon: String, size: CGFloat, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(filled ? .white : IsleTheme.textPrimary.opacity(0.9))
                .frame(width: filled ? 38 : 30, height: filled ? 38 : 30)
                .background {
                    if filled {
                        Circle()
                            .fill(IsleTheme.gradient(for: .media))
                            .shadow(color: IsleTheme.mediaAccent.opacity(0.42), radius: 8, y: 2)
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
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .fill(IsleTheme.shelfAccent.opacity(0.18))
                            .frame(width: 40, height: 40)
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(IsleTheme.gradient(for: .shelf))
                    }
                    Text("Drop files anywhere onto the Isle notch")
                        .font(IsleFont.bodyMedium)
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text("Stage files across Spaces or send immediately via AirDrop")
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            hub.isDropTargeted ? IsleTheme.shelfAccent : Color.white.opacity(0.14),
                            style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(hub.isDropTargeted ? IsleTheme.shelfAccent.opacity(0.14) : IsleTheme.surfaceSubtle)
                        )
                )
            } else {
                HStack(spacing: 10) {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(fileShelf.stagedFiles, id: \.self) { url in
                                HStack(spacing: 8) {
                                    Image(systemName: IsleTheme.fileIcon(for: url))
                                        .font(.system(size: 13))
                                        .foregroundStyle(IsleTheme.shelfSecondary)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(url.lastPathComponent)
                                            .font(IsleFont.label)
                                            .foregroundStyle(IsleTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(url.deletingLastPathComponent().lastPathComponent)
                                            .font(IsleFont.caption)
                                            .foregroundStyle(IsleTheme.textTertiary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button { fileShelf.remove(url) } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(IsleTheme.textTertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .isleCard(cornerRadius: 10, liquidGlass: hub.liquidGlassEnabled)
                            }
                        }
                    }

                    VStack(spacing: 8) {
                        Button {
                            fileShelf.sendViaAirDrop()
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: "airplayaudio")
                                    .font(.system(size: 17, weight: .semibold))
                                Text("AirDrop (\(fileShelf.stagedFiles.count))")
                                    .font(IsleFont.labelSemibold)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(IsleTheme.gradient(for: .shelf), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            fileShelf.clear()
                        } label: {
                            Text("Clear")
                                .font(IsleFont.label)
                                .foregroundStyle(IsleTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .isleCard(cornerRadius: 10, liquidGlass: hub.liquidGlassEnabled)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(width: 118)
                }
            }
        }
    }

    // MARK: - Clipboard + CleanURL Tab

    private var clipboardTabView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(IsleTheme.textTertiary)
                    TextField("Search clipboard (Rust FTS5)...", text: $clipboard.searchQuery)
                        .textFieldStyle(.plain)
                        .font(IsleFont.body)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .focused($searchFieldFocused)
                    if !clipboard.searchQuery.isEmpty {
                        Button {
                            clipboard.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(IsleTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .isleCard(cornerRadius: 10, liquidGlass: hub.liquidGlassEnabled)

                Button {
                    clipboard.cleanURLEnabled.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: clipboard.cleanURLEnabled ? "link.badge.plus" : "link")
                            .font(.system(size: 10))
                        Text("CleanURL")
                            .font(IsleFont.captionBold)
                    }
                    .foregroundStyle(clipboard.cleanURLEnabled ? .black : IsleTheme.textSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        clipboard.cleanURLEnabled ? IsleTheme.clipboardAccent : IsleTheme.surfaceElevated,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    clipboard.clearAll()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(IsleTheme.textSecondary)
                        .padding(6.5)
                        .isleCard(cornerRadius: 10, liquidGlass: hub.liquidGlassEnabled)
                }
                .buttonStyle(.plain)
                .help("Clear clipboard history")
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if clipboard.records.isEmpty {
                        VStack(spacing: 4) {
                            Text("Clipboard history is empty")
                                .font(IsleFont.bodyMedium)
                                .foregroundStyle(IsleTheme.textPrimary.opacity(0.8))
                            Text("Copy text anywhere — indexed locally in Rust SQLite & strips UTM trackers.")
                                .font(IsleFont.caption)
                                .foregroundStyle(IsleTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 22)
                    } else {
                        ForEach(clipboard.records) { rec in
                            let isURL = rec.content.hasPrefix("http://") || rec.content.hasPrefix("https://")
                            Button {
                                clipboard.copyToClipboard(rec)
                                bus.showHUD(title: "Copied to Clipboard", level: 1.0, durationNanoseconds: 950_000_000)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: isURL ? "link" : "text.alignleft")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(isURL ? IsleTheme.clipboardAccent : IsleTheme.textTertiary)
                                        .frame(width: 14)
                                    Text(rec.content.replacingOccurrences(of: "\n", with: " "))
                                        .font(IsleFont.label)
                                        .foregroundStyle(IsleTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    if let app = rec.sourceApp {
                                        Text(app)
                                            .font(IsleFont.micro)
                                            .foregroundStyle(IsleTheme.clipboardAccent)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(IsleTheme.clipboardAccent.opacity(0.14), in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6.5)
                                .isleCard(cornerRadius: 9, liquidGlass: hub.liquidGlassEnabled)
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
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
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
                        .font(IsleFont.labelSemibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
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
                        .font(IsleFont.valueMono)
                        .foregroundStyle(IsleTheme.cleanerAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(IsleTheme.cleanerAccent.opacity(0.15), in: Capsule())

                    Button {
                        cleaner.moveAllCandidatesToTrash()
                    } label: {
                        Label("Trash", systemImage: "trash.fill")
                            .font(IsleFont.labelSemibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(IsleTheme.mediaAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !cleaner.statusMessage.isEmpty {
                Text(cleaner.statusMessage)
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.cleanerAccent)
            }

            if cleaner.candidates.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16))
                        .foregroundStyle(IsleTheme.cleanerAccent.opacity(0.85))
                    Text("Safe Rust App Leftover Scanner")
                        .font(IsleFont.bodyMedium)
                        .foregroundStyle(IsleTheme.textPrimary.opacity(0.85))
                    Text("Scans ~/Library caches via allowlist and moves items safely to Trash.")
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(cleaner.candidates) { item in
                            HStack(spacing: 8) {
                                Text(item.category)
                                    .font(IsleFont.micro)
                                    .foregroundStyle(IsleTheme.cleanerAccent)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(IsleTheme.cleanerAccent.opacity(0.15), in: Capsule())
                                Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                    .font(IsleFont.label)
                                    .foregroundStyle(IsleTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                    .font(IsleFont.valueMono)
                                    .foregroundStyle(IsleTheme.textSecondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .isleCard(cornerRadius: 9, liquidGlass: hub.liquidGlassEnabled)
                        }
                    }
                }
            }
        }
    }

    // MARK: - System Monitor & Independent Left/Right/Auto Fan Controller Tab

    private var systemTabView: some View {
        let memRatio = monitor.memoryTotalGB > 0 ? min(monitor.memoryUsedGB / monitor.memoryTotalGB, 1.0) : 0
        let cpuRatio = min(monitor.loadAverage1m / Double(max(ProcessInfo.processInfo.processorCount, 1)), 1.0)

        return VStack(alignment: .leading, spacing: 8) {
            // Compact Telemetry Row
            HStack(spacing: 8) {
                compactStatBox(
                    icon: monitor.isCharging ? "battery.100.bolt" : "battery.75",
                    title: "Battery",
                    value: "\(monitor.batteryPercent)%",
                    progress: Double(monitor.batteryPercent) / 100.0,
                    accent: monitor.isCharging ? IsleTheme.clipboardAccent : IsleTheme.shelfSecondary
                )
                compactStatBox(
                    icon: "memorychip",
                    title: "RAM",
                    value: String(format: "%.1f / %.0fG", monitor.memoryUsedGB, monitor.memoryTotalGB),
                    progress: memRatio,
                    accent: memRatio > 0.85 ? IsleTheme.systemAccent : IsleTheme.shelfAccent
                )
                compactStatBox(
                    icon: "cpu",
                    title: fanController.cpuTempCelsius.map { String(format: "CPU • %.0f°C", $0) } ?? "CPU Load",
                    value: String(format: "%.2f", monitor.loadAverage1m),
                    progress: cpuRatio,
                    accent: cpuRatio > 0.8 ? IsleTheme.mediaAccent : IsleTheme.cleanerAccent
                )
            }

            // Independent Left / Right / Auto SMC Fan Controller Card
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "fan.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IsleTheme.shelfSecondary)
                    Text("Fan Controller (Left / Right / Auto)")
                        .font(IsleFont.labelSemibold)
                        .foregroundStyle(IsleTheme.textPrimary)
                    Spacer()
                    if !fanController.fans.isEmpty {
                        Button {
                            fanController.resetAllFansToAuto(allowAdminPrompt: true)
                        } label: {
                            Text("All Auto")
                                .font(IsleFont.micro)
                                .foregroundStyle(fanController.isAllAuto ? .black : IsleTheme.textPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    fanController.isAllAuto ? IsleTheme.clipboardAccent : Color.white.opacity(0.12),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if fanController.isFanlessMac || fanController.fans.isEmpty {
                    Text(
                        fanController.isFanlessMac
                            ? "Fanless Mac detected — passive thermal monitoring active."
                            : "Reading AppleSMC fan sensors..."
                    )
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .padding(.vertical, 4)
                } else {
                    ForEach(fanController.fans) { fan in
                        fanChannelRow(fan)
                    }
                }

                if !fanController.statusMessage.isEmpty {
                    Text(fanController.statusMessage)
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.systemAccent)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .isleCard(cornerRadius: 13, liquidGlass: hub.liquidGlassEnabled)
        }
    }

    private func fanChannelRow(_ fan: FanChannelState) -> some View {
        HStack(spacing: 8) {
            Text(fan.name)
                .font(IsleFont.captionBold)
                .foregroundStyle(IsleTheme.textPrimary)
                .frame(width: 62, alignment: .leading)

            Text("\(Int(fan.actualRPM.rounded())) RPM")
                .font(IsleFont.valueMono)
                .foregroundStyle(IsleTheme.shelfSecondary)
                .frame(width: 64, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { fan.mode == .manual ? fan.targetRPM : fan.actualRPM },
                    set: { fanController.setManualSpeed(fanID: fan.id, rpm: $0) }
                ),
                in: fan.minRPM...fan.maxRPM,
                step: 100
            )
            .tint(fan.mode == .manual ? IsleTheme.systemAccent : IsleTheme.shelfSecondary)
            .controlSize(.mini)

            Button {
                if fan.mode == .manual {
                    fanController.setFanAuto(fanID: fan.id)
                } else {
                    let mid = (fan.minRPM + fan.maxRPM) * 0.55
                    fanController.setManualSpeed(fanID: fan.id, rpm: mid)
                }
            } label: {
                Text(fan.mode == .auto ? "Auto" : "Manual")
                    .font(IsleFont.micro)
                    .foregroundStyle(fan.mode == .manual ? .black : IsleTheme.textSecondary)
                    .frame(width: 48)
                    .padding(.vertical, 3)
                    .background(
                        fan.mode == .manual ? IsleTheme.systemAccent : Color.white.opacity(0.10),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private func compactStatBox(
        icon: String,
        title: String,
        value: String,
        progress: Double,
        accent: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(IsleFont.metric)
                .foregroundStyle(IsleTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(accent)
                        .frame(width: max(4, geo.size.width * CGFloat(min(max(progress, 0), 1))))
                }
            }
            .frame(height: 3.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .isleCard(cornerRadius: 12, liquidGlass: hub.liquidGlassEnabled)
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
