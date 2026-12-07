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

/// Hosting view that accepts first-mouse events so lightweight trackpad Tap-to-Click
/// immediately triggers SwiftUI buttons on a non-activating panel without requiring a deep/second press.
@MainActor
public final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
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
        acceptsMouseMovedEvents = true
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
    public static let islandCoreWidth: CGFloat = 536
    public static let satelliteWidth: CGFloat = 52
    public static let satelliteGap: CGFloat = 10
    public static let expandedTotalWidth: CGFloat = islandCoreWidth + (satelliteWidth * 2) + (satelliteGap * 2)

    public let registry: ModuleRegistry
    public let bus: IslandEventBus
    public let features: FeatureManager
    public let nowPlaying: NowPlayingModule
    public let hardware: HardwareControlModule
    public let shortcuts: QuickShortcutsModule
    public let keyboardClean: KeyboardCleanModule
    public let fanController: FanControllerModule
    public let fileShelf: FileShelfModule
    public let clipboard: ClipboardModule
    public let cleaner: CleanerModule
    public let monitor: SystemMonitorModule
    public let homebrew: HomebrewModule
    public let envManager: EnvManagerModule
    public let portProcess: PortProcessModule
    public let devTools: DevToolsModule
    public let timerDownloads: TimerAndDownloadsModule
    public let audioWindow: AudioAndWindowModule
    public let cameraSensors: CameraAndSensorsModule

    @Published public var activeTab: IslandTab = .media
    @Published public var placement: IslandPlacement
    @Published public var isPinned: Bool = false
    @Published public var isHoveringNotch: Bool = false
    @Published public var isDropTargeted: Bool = false
    @Published public var isEditingSearch: Bool = false
    @Published public var liquidGlassEnabled: Bool = true
    @Published public var selectedSettingsSection: SettingsSection = .catalog

    public var onOpenSettings: ((SettingsSection) -> Void)?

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
        self.features = FeatureManager(registry: registry)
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
        self.homebrew = HomebrewModule()
        self.envManager = EnvManagerModule()
        self.portProcess = PortProcessModule()
        self.devTools = DevToolsModule(bus: bus)
        self.timerDownloads = TimerAndDownloadsModule(bus: bus)
        self.audioWindow = AudioAndWindowModule(bus: bus)
        self.cameraSensors = CameraAndSensorsModule()

        registry.register(nowPlaying)
        registry.register(hardware)
        registry.register(shortcuts)
        registry.register(keyboardClean)
        registry.register(fanController)
        registry.register(fileShelf)
        registry.register(clipboard)
        registry.register(cleaner)
        registry.register(monitor)
        registry.register(homebrew)
        registry.register(envManager)
        registry.register(portProcess)
        registry.register(devTools)
        registry.register(timerDownloads)
        registry.register(audioWindow)
        registry.register(cameraSensors)

        // True zero-load: start ONLY installed features persisted by the user
        features.syncRegistry()
        liquidGlassEnabled = features.isInstalled("liquid-glass")
        if let first = visibleTabs.first {
            activeTab = first
        }
    }

    /// Tabs currently visible inside the Dynamic Island based on installed dynamic features.
    public var visibleTabs: [IslandTab] {
        var result: [IslandTab] = []
        if features.isInstalled("now-playing") { result.append(.media) }
        if features.isInstalled("file-shelf") { result.append(.shelf) }
        if features.isInstalled("clipboard") { result.append(.clipboard) }
        if features.isInstalled("cleaner") { result.append(.cleaner) }
        if features.isInstalled("system-monitor") || features.isInstalled("fan-controller") {
            result.append(.system)
        }
        return result
    }

    public func syncAfterFeatureChange() {
        liquidGlassEnabled = features.isInstalled("liquid-glass")
        let tabs = visibleTabs
        if !tabs.contains(activeTab), let first = tabs.first {
            activeTab = first
        }
        objectWillChange.send()
    }

    public func openSettings(_ section: SettingsSection = .catalog) {
        bus.setExpanded(false)
        onOpenSettings?(section)
    }

    public var islandCoreSize: CGSize {
        let notchH = max(placement.topClearHeight, 32)
        switch bus.mode {
        case .collapsed:
            if placement.hasPhysicalNotch {
                if isHoveringNotch {
                    return CGSize(width: placement.notchRect.width + 28, height: placement.notchRect.height + 7)
                }
                return CGSize(width: placement.notchRect.width, height: placement.notchRect.height)
            }
            return isHoveringNotch ? CGSize(width: 170, height: 14) : CGSize(width: 140, height: 6)
        case .compact:
            let extraW: CGFloat = isHoveringNotch ? 16 : 0
            let extraH: CGFloat = isHoveringNotch ? 4 : 0
            if placement.hasPhysicalNotch {
                return CGSize(width: placement.centerClearWidth + 220 + extraW, height: notchH + extraH)
            }
            return CGSize(width: 300 + extraW, height: 34 + extraH)
        case .hud:
            if placement.hasPhysicalNotch {
                return CGSize(width: max(340, placement.centerClearWidth + 132), height: notchH + 44)
            }
            return CGSize(width: 316, height: 46)
        case .expanded:
            let extraBanner: CGFloat = keyboardClean.isLocked ? 44 : 0
            let height: CGFloat = (placement.hasPhysicalNotch ? (notchH + 292) : 308) + extraBanner
            return CGSize(width: Self.islandCoreWidth, height: height)
        }
    }

    public var currentPanelSize: CGSize {
        let core = islandCoreSize
        if bus.mode == .expanded {
            return CGSize(width: Self.expandedTotalWidth, height: core.height)
        }
        return core
    }

    public var maxHostWindowSize: CGSize {
        let notchH = max(placement.topClearHeight, 34)
        let maxH: CGFloat = placement.hasPhysicalNotch ? (notchH + 356) : 372
        return CGSize(width: Self.expandedTotalWidth + 28, height: maxH)
    }
}

/// Root shell — deliberately observes ONLY `hub`, `bus`, and `keyboardClean` so background ticks
/// from telemetry/media/fans/clipboard NEVER re-evaluate the NotchShape or animation tree.
public struct IslandRootView: View {
    @ObservedObject private var hub: IsleHubState
    @ObservedObject private var bus: IslandEventBus
    @ObservedObject private var keyboardClean: KeyboardCleanModule

    public init(hub: IsleHubState) {
        self.hub = hub
        self.bus = hub.bus
        self.keyboardClean = hub.keyboardClean
    }

    private var modeAnimation: Animation {
        switch bus.mode {
        case .expanded:
            return .spring(duration: 0.38, bounce: 0.16)
        case .hud, .compact:
            return .spring(duration: 0.30, bounce: 0.10)
        case .collapsed:
            return .spring(duration: 0.26, bounce: 0.04)
        }
    }

    private var topEarRadius: CGFloat {
        switch bus.mode {
        case .expanded: return 12
        case .hud: return 10
        case .compact: return isHoveringNotch ? 9 : 8
        case .collapsed: return isHoveringNotch ? 8 : 6
        }
    }

    private var bottomCornerRadius: CGFloat {
        switch bus.mode {
        case .expanded: return 24
        case .hud: return 18
        case .compact: return isHoveringNotch ? 14 : 12
        case .collapsed: return isHoveringNotch ? 13 : 10
        }
    }

    private var isHoveringNotch: Bool { hub.isHoveringNotch }

    public var body: some View {
        let coreSize = hub.islandCoreSize
        let isNotched = hub.placement.hasPhysicalNotch
        let earInset: CGFloat = isNotched ? topEarRadius : 0
        let satelliteTopOffset: CGFloat = max(hub.placement.topClearHeight, 34) + 12

        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: IsleHubState.satelliteGap) {
                if bus.mode == .expanded {
                    LeftExternalSatellitesView(
                        features: hub.features,
                        shortcuts: hub.shortcuts,
                        keyboardClean: hub.keyboardClean,
                        monitor: hub.monitor,
                        liquidGlass: hub.liquidGlassEnabled
                    )
                    .padding(.top, satelliteTopOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.90)))
                }

                islandCoreContainer(size: coreSize, isNotched: isNotched, earInset: earInset)

                if bus.mode == .expanded {
                    RightExternalSatellitesView(
                        hub: hub,
                        features: hub.features,
                        fanController: hub.fanController,
                        monitor: hub.monitor,
                        shortcuts: hub.shortcuts,
                        liquidGlass: hub.liquidGlassEnabled
                    )
                    .padding(.top, satelliteTopOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.90)))
                }
            }
            .animation(modeAnimation, value: bus.mode)
            .animation(.spring(duration: 0.24, bounce: 0.18), value: hub.isHoveringNotch)
            .animation(.spring(duration: 0.26, bounce: 0.10), value: keyboardClean.isLocked)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: keyboardClean.isLocked) { _, locked in
            if locked {
                hub.bus.setExpanded(true)
            }
        }
    }

    @ViewBuilder
    private func islandCoreContainer(size: CGSize, isNotched: Bool, earInset: CGFloat) -> some View {
        let isExpandedLike: Bool = {
            switch bus.mode {
            case .expanded, .hud: return true
            case .collapsed, .compact: return false
            }
        }()

        let isCollapsed = (bus.mode == .collapsed)
        let shouldHide = isCollapsed && !hub.isHoveringNotch

        if isNotched {
            let shape = NotchShape(topCornerRadius: topEarRadius, bottomCornerRadius: bottomCornerRadius)
            ZStack(alignment: .top) {
                LiquidGlassBackground(
                    shape: shape,
                    liquidGlassEnabled: hub.liquidGlassEnabled,
                    isExpanded: isExpandedLike,
                    isCollapsed: isCollapsed,
                    isDropTargeted: hub.isDropTargeted,
                    isNotched: true
                )

                modeContent
                    .padding(.horizontal, earInset + 14)
                    .padding(.bottom, bus.mode == .expanded ? 14 : 0)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .opacity(shouldHide ? 0 : 1)
            .contentShape(Rectangle())
            .onDrop(of: [UTType.fileURL], isTargeted: $hub.isDropTargeted) { handleFileDrop($0) }
        } else {
            let shape = RoundedRectangle(cornerRadius: bottomCornerRadius, style: .continuous)
            ZStack(alignment: .top) {
                LiquidGlassBackground(
                    shape: shape,
                    liquidGlassEnabled: hub.liquidGlassEnabled,
                    isExpanded: isExpandedLike,
                    isCollapsed: isCollapsed,
                    isDropTargeted: hub.isDropTargeted,
                    isNotched: false
                )

                modeContent
                    .padding(.horizontal, 14)
                    .padding(.bottom, bus.mode == .expanded ? 14 : 0)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .opacity(shouldHide ? 0 : 1)
            .contentShape(Rectangle())
            .onDrop(of: [UTType.fileURL], isTargeted: $hub.isDropTargeted) { handleFileDrop($0) }
        }
    }

    @ViewBuilder
    private var modeContent: some View {
        switch bus.mode {
        case .collapsed:
            // Hidden behind notch at rest; subtly peeks on hover and expands fully when tapped/clicked.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    hub.isHoveringNotch = false
                    bus.setExpanded(true)
                }
        case let .compact(label):
            CompactPillView(
                hub: hub,
                bus: bus,
                nowPlaying: hub.nowPlaying,
                label: label
            )
            .transition(.opacity)
        case let .hud(title, level):
            NotchHUDView(placement: hub.placement, title: title, level: level)
                .transition(.opacity)
        case .expanded:
            ExpandedIslandBodyView(hub: hub, keyboardClean: hub.keyboardClean)
                .frame(width: IsleHubState.islandCoreWidth - ((hub.placement.hasPhysicalNotch ? 14 : 0) + 14) * 2, alignment: .top)
                .transition(.opacity)
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        hub.activeTab = .shelf
        bus.setExpanded(true)
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    hub.fileShelf.add(urls: [url])
                }
            }
        }
        return true
    }
}

// MARK: - Isolated External Floating Satellites

private struct LeftExternalSatellitesView: View {
    @ObservedObject var features: FeatureManager
    @ObservedObject var shortcuts: QuickShortcutsModule
    @ObservedObject var keyboardClean: KeyboardCleanModule
    @ObservedObject var monitor: SystemMonitorModule
    let liquidGlass: Bool

    var body: some View {
        let pickedColor = monitor.lastPickedHex.flatMap { IsleTheme.color(fromHex: $0) }
        VStack(spacing: 8) {
            if features.isInstalled("quick-shortcuts") {
                ExternalSatelliteButton(
                    icon: shortcuts.dndActive ? "moon.fill" : "moon",
                    label: "DND",
                    active: shortcuts.dndActive,
                    accent: IsleTheme.cleanerAccent,
                    darkTextOnActive: false,
                    liquidGlass: liquidGlass,
                    help: "Toggle Do Not Disturb (Focus)"
                ) { shortcuts.toggleDoNotDisturb() }
            }

            if features.isInstalled("keyboard-clean") {
                ExternalSatelliteButton(
                    icon: keyboardClean.isLocked ? "lock.fill" : "keyboard",
                    label: "Clean",
                    active: keyboardClean.isLocked,
                    accent: IsleTheme.mediaAccent,
                    darkTextOnActive: false,
                    liquidGlass: liquidGlass,
                    help: "Keyboard Clean Mode — lock keys to wipe MacBook"
                ) { keyboardClean.toggleLock(durationSeconds: 60) }
            }

            if features.isInstalled("color-picker") {
                ExternalSatelliteButton(
                    icon: "eyedropper",
                    label: "Color",
                    active: pickedColor != nil,
                    accent: pickedColor ?? IsleTheme.shelfSecondary,
                    darkTextOnActive: false,
                    liquidGlass: liquidGlass,
                    help: "Color Picker — copy screen HEX to clipboard"
                ) { monitor.pickColorToClipboard() }
            }

            if features.isInstalled("quick-shortcuts") {
                ExternalSatelliteButton(
                    icon: shortcuts.isDarkMode ? "moon.stars.fill" : "sun.max.fill",
                    label: shortcuts.isDarkMode ? "Dark" : "Light",
                    active: false,
                    accent: IsleTheme.shelfAccent,
                    darkTextOnActive: false,
                    liquidGlass: liquidGlass,
                    help: "Toggle macOS Dark / Light Mode"
                ) { shortcuts.toggleDarkMode() }
            }
        }
        .frame(width: IsleHubState.satelliteWidth)
    }
}

private struct RightExternalSatellitesView: View {
    let hub: IsleHubState
    @ObservedObject var features: FeatureManager
    @ObservedObject var fanController: FanControllerModule
    @ObservedObject var monitor: SystemMonitorModule
    @ObservedObject var shortcuts: QuickShortcutsModule
    let liquidGlass: Bool

    var body: some View {
        let fanActive = !fanController.isAllAuto && !fanController.isFanlessMac
        VStack(spacing: 8) {
            if features.isInstalled("fan-controller") {
                ExternalSatelliteButton(
                    icon: "fan.fill",
                    label: fanController.isFanlessMac ? "Temp" : "Fan",
                    active: fanActive,
                    accent: IsleTheme.shelfAccent,
                    darkTextOnActive: false,
                    liquidGlass: liquidGlass,
                    help: "Fan Controller (Left / Right / Auto)"
                ) {
                    withAnimation(.spring(duration: 0.24, bounce: 0.12)) {
                        hub.activeTab = .system
                    }
                }
            }

            if features.isInstalled("keep-awake") {
                ExternalSatelliteButton(
                    icon: monitor.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                    label: "Awake",
                    active: monitor.keepAwakeActive,
                    accent: IsleTheme.systemAccent,
                    darkTextOnActive: true,
                    liquidGlass: liquidGlass,
                    help: "Keep Awake (prevent Mac sleep)"
                ) { monitor.toggleKeepAwake() }
            }

            if features.isInstalled("quick-shortcuts") {
                ExternalSatelliteButton(
                    icon: "lock.desktopcomputer",
                    label: "Lock",
                    active: false,
                    accent: IsleTheme.textPrimary,
                    darkTextOnActive: true,
                    liquidGlass: liquidGlass,
                    help: "Lock Screen immediately"
                ) { shortcuts.lockScreen() }

                if features.isInstalled("screen-ocr") {
                    ExternalSatelliteButton(
                        icon: "text.viewfinder",
                        label: "OCR",
                        active: false,
                        accent: IsleTheme.clipboardAccent,
                        darkTextOnActive: true,
                        liquidGlass: liquidGlass,
                        help: "Copy text or QR code from screen (Vision OCR)"
                    ) { hub.devTools.captureAndRecognizeText() }
                } else {
                    ExternalSatelliteButton(
                        icon: "camera.viewfinder",
                        label: "Shot",
                        active: false,
                        accent: IsleTheme.clipboardAccent,
                        darkTextOnActive: true,
                        liquidGlass: liquidGlass,
                        help: "Interactive screenshot to clipboard"
                    ) { shortcuts.captureScreenshotToClipboard() }
                }
            }
        }
        .frame(width: IsleHubState.satelliteWidth)
    }
}

private struct ExternalSatelliteButton: View {
    let icon: String
    let label: String
    let active: Bool
    let accent: Color
    let darkTextOnActive: Bool
    let liquidGlass: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        let fgPrimary: Color = active ? (darkTextOnActive ? IsleTheme.islandBase : .white) : IsleTheme.textPrimary
        let fgSecondary: Color = active ? (darkTextOnActive ? IsleTheme.islandBase.opacity(0.85) : .white.opacity(0.92)) : IsleTheme.textSecondary

        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(fgPrimary)
                Text(label)
                    .font(IsleFont.micro)
                    .foregroundStyle(fgSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(width: IsleHubState.satelliteWidth, height: 50)
            .satelliteSurface(
                cornerRadius: 14,
                active: active,
                accent: accent,
                liquidGlass: liquidGlass
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Isolated Compact & HUD Views

private struct CompactPillView: View {
    let hub: IsleHubState
    let bus: IslandEventBus
    @ObservedObject var nowPlaying: NowPlayingModule
    let label: String

    var body: some View {
        let barHeight = max(hub.placement.topClearHeight, 36)
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IsleTheme.mediaAccent)
                Text(nowPlaying.sourceApp.isEmpty ? "Playing" : nowPlaying.sourceApp)
                    .font(IsleFont.captionBold)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hub.placement.hasPhysicalNotch {
                Spacer().frame(width: hub.placement.centerClearWidth)
            }

            Text(label)
                .font(IsleFont.caption)
                .foregroundStyle(IsleTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: barHeight)
        .onTapGesture { bus.setExpanded(true) }
    }
}

private struct NotchHUDView: View {
    let placement: IslandPlacement
    let title: String
    let level: Double

    var body: some View {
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
            if placement.hasPhysicalNotch {
                Spacer().frame(height: placement.topClearHeight + 4)
            }
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hudColor)
                Text(title)
                    .font(IsleFont.labelSemibold)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                IsleProgressBar(progress: level, tint: hudColor, height: 6)
                    .frame(width: 112)
            }
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Isolated Expanded Body & Header

private struct ExpandedIslandBodyView: View {
    @ObservedObject var hub: IsleHubState
    @ObservedObject var keyboardClean: KeyboardCleanModule
    @Namespace private var tabNamespace

    var body: some View {
        VStack(spacing: 10) {
            ExpandedHeaderView(
                hub: hub,
                monitor: hub.monitor,
                nowPlaying: hub.nowPlaying,
                shortcuts: hub.shortcuts,
                keyboardClean: keyboardClean
            )

            if keyboardClean.isLocked {
                CleanModeBannerView(keyboardClean: keyboardClean)
            }

            if !hub.visibleTabs.isEmpty {
                SegmentedTabBarView(
                    hub: hub,
                    features: hub.features,
                    fileShelf: hub.fileShelf,
                    clipboard: hub.clipboard,
                    tabNamespace: tabNamespace
                )

                activeTabView
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(spacing: 8) {
                    Text("No Dynamic Island tabs installed")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                    Button {
                        hub.openSettings(.catalog)
                    } label: {
                        Text("Open Features Store")
                            .font(IsleFont.labelSemibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(IsleTheme.shelfAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if hub.features.isInstalled("hardware-control") {
                HardwareSlidersDockView(
                    hardware: hub.hardware,
                    liquidGlass: hub.liquidGlassEnabled
                )
            }
        }
    }

    @ViewBuilder
    private var activeTabView: some View {
        switch hub.activeTab {
        case .media:
            MediaTabView(
                nowPlaying: hub.nowPlaying,
                shortcuts: hub.shortcuts,
                keyboardClean: hub.keyboardClean,
                liquidGlass: hub.liquidGlassEnabled
            )
        case .shelf:
            ShelfTabView(
                fileShelf: hub.fileShelf,
                isDropTargeted: hub.isDropTargeted,
                liquidGlass: hub.liquidGlassEnabled
            )
        case .clipboard:
            ClipboardTabView(
                hub: hub,
                clipboard: hub.clipboard,
                bus: hub.bus,
                liquidGlass: hub.liquidGlassEnabled
            )
        case .cleaner:
            CleanerTabView(
                cleaner: hub.cleaner,
                liquidGlass: hub.liquidGlassEnabled
            )
        case .system:
            SystemTabView(
                monitor: hub.monitor,
                fanController: hub.fanController,
                liquidGlass: hub.liquidGlassEnabled
            )
        }
    }
}

private struct ExpandedHeaderView: View {
    @ObservedObject var hub: IsleHubState
    @ObservedObject var monitor: SystemMonitorModule
    @ObservedObject var nowPlaying: NowPlayingModule
    @ObservedObject var shortcuts: QuickShortcutsModule
    @ObservedObject var keyboardClean: KeyboardCleanModule

    var body: some View {
        let topBarHeight = max(hub.placement.topClearHeight, 34)
        let accent = keyboardClean.isLocked ? IsleTheme.mediaAccent : IsleTheme.accent(for: hub.activeTab)

        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Circle()
                    .fill(accent)
                    .frame(width: 8, height: 8)
                Text("Isle")
                    .font(IsleFont.title)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if keyboardClean.isLocked {
                    IsleBadgePill(text: "Clean", color: IsleTheme.mediaAccent)
                } else if shortcuts.dndActive {
                    IsleBadgePill(text: "DND", color: IsleTheme.cleanerAccent)
                } else if monitor.keepAwakeActive {
                    IsleBadgePill(text: "Awake", color: IsleTheme.systemAccent, darkText: true)
                } else if nowPlaying.isPlaying {
                    IsleBadgePill(text: "Playing", color: IsleTheme.mediaAccent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hub.placement.hasPhysicalNotch {
                Spacer().frame(width: hub.placement.centerClearWidth)
            }

            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    Image(systemName: monitor.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.system(size: 10))
                        .foregroundStyle(monitor.isCharging ? IsleTheme.clipboardAccent : IsleTheme.textSecondary)
                    Text("\(monitor.batteryPercent)%")
                        .font(IsleFont.valueMono)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.trailing, 2)

                headerButton(
                    icon: "gearshape.fill",
                    active: false,
                    activeColor: IsleTheme.shelfAccent,
                    help: "Open Isle Settings & Dynamic Feature Store (⌘,)"
                ) {
                    hub.openSettings(.catalog)
                }

                headerButton(
                    icon: hub.liquidGlassEnabled ? "drop.halffull" : "circle.fill",
                    active: hub.liquidGlassEnabled,
                    activeColor: IsleTheme.shelfAccent,
                    help: hub.liquidGlassEnabled ? "Liquid Glass: ON (click for Solid OLED)" : "Solid OLED Mode"
                ) {
                    hub.liquidGlassEnabled.toggle()
                }

                headerButton(
                    icon: hub.isPinned ? "pin.fill" : "pin",
                    active: hub.isPinned,
                    activeColor: IsleTheme.systemAccent,
                    help: hub.isPinned ? "Unpin Isle" : "Pin Isle open"
                ) {
                    hub.isPinned.toggle()
                }

                headerButton(
                    icon: "chevron.up",
                    active: false,
                    activeColor: IsleTheme.textPrimary,
                    help: "Collapse Isle (Esc)"
                ) {
                    hub.isPinned = false
                    hub.bus.setExpanded(false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: topBarHeight)
    }

    private func headerButton(
        icon: String,
        active: Bool,
        activeColor: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? .white : IsleTheme.textSecondary)
                .frame(width: 22, height: 22)
                .background(active ? activeColor : IsleTheme.controlSurface, in: Circle())
                .overlay(Circle().stroke(active ? Color.white.opacity(0.2) : IsleTheme.borderSubtle, lineWidth: 0.7))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct CleanModeBannerView: View {
    @ObservedObject var keyboardClean: KeyboardCleanModule

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(IsleTheme.mediaAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Keyboard Locked (\(keyboardClean.remainingSeconds)s)")
                    .font(IsleFont.labelSemibold)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                Text("Click Unlock or press Esc 5× rapidly")
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button { keyboardClean.extendTimer(by: 30) } label: {
                Text("+30s")
                    .font(IsleFont.captionBold)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(IsleTheme.controlSurface, in: Capsule())
            }
            .buttonStyle(.plain)

            Button { keyboardClean.unlock() } label: {
                Text("Unlock")
                    .font(IsleFont.labelSemibold)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(IsleTheme.mediaAccent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(IsleTheme.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(IsleTheme.mediaAccent, lineWidth: 1.0)
                )
        )
    }
}

private struct SegmentedTabBarView: View {
    @ObservedObject var hub: IsleHubState
    @ObservedObject var features: FeatureManager
    @ObservedObject var fileShelf: FileShelfModule
    @ObservedObject var clipboard: ClipboardModule
    let tabNamespace: Namespace.ID

    var body: some View {
        HStack(spacing: 4) {
            ForEach(hub.visibleTabs) { tab in
                let active = hub.activeTab == tab
                let tabColor = IsleTheme.accent(for: tab)
                let darkText = (tab == .system || tab == .clipboard)
                Button {
                    withAnimation(.spring(duration: 0.24, bounce: 0.12)) {
                        hub.activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(active ? (darkText ? IsleTheme.islandBase : .white) : IsleTheme.textSecondary)
                        Text(tab.rawValue)
                            .font(active ? IsleFont.labelSemibold : IsleFont.label)
                            .foregroundStyle(active ? (darkText ? IsleTheme.islandBase : .white) : IsleTheme.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if tab == .shelf, !fileShelf.stagedFiles.isEmpty {
                            countBadge(fileShelf.stagedFiles.count, active: active, color: tabColor)
                        } else if tab == .clipboard, !clipboard.records.isEmpty {
                            countBadge(min(clipboard.records.count, 99), active: active, color: tabColor)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(tabColor)
                                .matchedGeometryEffect(id: "isle-active-tab", in: tabNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .isleCard(cornerRadius: 11, liquidGlass: hub.liquidGlassEnabled)
    }

    private func countBadge(_ count: Int, active: Bool, color: Color) -> some View {
        Text("\(count)")
            .font(IsleFont.micro)
            .foregroundStyle(active ? color : IsleTheme.textPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(active ? IsleTheme.islandBase.opacity(0.85) : IsleTheme.controlSurface, in: Capsule())
    }
}

/// Zero-GeometryReader GPU-scaled progress bar (0 layout churn during 120Hz collapse animations).
private struct IsleProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 4

    var body: some View {
        let clamped = CGFloat(min(max(progress, 0.0), 1.0))
        ZStack(alignment: .leading) {
            Capsule().fill(IsleTheme.controlSurface)
            Capsule()
                .fill(tint)
                .scaleEffect(x: max(0.03, clamped), y: 1.0, anchor: .leading)
        }
        .frame(height: height)
        .clipShape(Capsule())
    }
}

/// Pure-SwiftUI Control Center pill slider — eliminates AppKit `NSSlider` layout stalls during collapse
/// and supports instant 1-tap trackpad jumps + smooth dragging.
private struct IsleSlimSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let tint: Color
    var disabled: Bool = false
    let onChange: (Double) -> Void

    @State private var trackWidth: CGFloat = 100

    private var normalized: Double {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(IsleTheme.controlSurface)
            Capsule()
                .fill(disabled ? IsleTheme.textTertiary : tint)
                .scaleEffect(x: max(0.04, CGFloat(normalized)), y: 1.0, anchor: .leading)
        }
        .frame(height: 8)
        .clipShape(Capsule())
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { trackWidth = max(1, geo.size.width) }
                    .onChange(of: geo.size.width) { _, w in
                        if w > 1 { trackWidth = w }
                    }
            }
        )
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    guard !disabled, trackWidth > 1 else { return }
                    let frac = min(max(Double(gesture.location.x / trackWidth), 0.0), 1.0)
                    let mapped = range.lowerBound + frac * (range.upperBound - range.lowerBound)
                    onChange(mapped)
                }
        )
        .opacity(disabled ? 0.5 : 1.0)
    }
}

private struct HardwareSlidersDockView: View {
    @ObservedObject var hardware: HardwareControlModule
    let liquidGlass: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Button { hardware.toggleMute() } label: {
                    Image(systemName: volumeIconName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(hardware.isMuted ? IsleTheme.textTertiary : IsleTheme.mediaAccent)
                        .frame(width: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Mute / Unmute")

                IsleSlimSlider(
                    value: hardware.isMuted ? 0 : hardware.volume,
                    range: 0...1,
                    tint: IsleTheme.mediaAccent
                ) { hardware.setVolume($0) }

                Text(hardware.isMuted ? "Mute" : "\(Int((hardware.volume * 100).rounded()))%")
                    .font(IsleFont.valueMono)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .isleCard(cornerRadius: 11, liquidGlass: liquidGlass)

            HStack(spacing: 7) {
                Button {
                    hardware.setBrightness(hardware.brightness < 0.15 ? 0.65 : 0.1)
                } label: {
                    Image(systemName: hardware.brightness < 0.35 ? "sun.min.fill" : "sun.max.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(IsleTheme.systemAccent)
                        .frame(width: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Quick dim / brighten")

                IsleSlimSlider(
                    value: hardware.brightness,
                    range: 0...1,
                    tint: IsleTheme.systemAccent,
                    disabled: !hardware.brightnessSupported
                ) { hardware.setBrightness($0) }

                Text(hardware.brightnessSupported ? "\(Int((hardware.brightness * 100).rounded()))%" : "N/A")
                    .font(IsleFont.valueMono)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .isleCard(cornerRadius: 11, liquidGlass: liquidGlass)
        }
    }

    private var volumeIconName: String {
        if hardware.isMuted || hardware.volume <= 0.01 { return "speaker.slash.fill" }
        if hardware.volume < 0.35 { return "speaker.wave.1.fill" }
        if hardware.volume < 0.7 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

private struct IsleBadgePill: View {
    let text: String
    let color: Color
    var darkText: Bool = false

    var body: some View {
        Text(text)
            .font(IsleFont.micro)
            .foregroundStyle(darkText ? IsleTheme.islandBase : .white)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(color, in: Capsule())
    }
}

// MARK: - Isolated 5 Tab Subviews

private struct MediaTabView: View {
    @ObservedObject var nowPlaying: NowPlayingModule
    @ObservedObject var shortcuts: QuickShortcutsModule
    @ObservedObject var keyboardClean: KeyboardCleanModule
    let liquidGlass: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(nowPlaying.isPlaying ? IsleTheme.mediaAccent : IsleTheme.controlSurface)
                    .frame(width: 60, height: 60)
                    .overlay(
                        Image(systemName: nowPlaying.isPlaying ? "waveform" : "music.note")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(IsleTheme.borderStrong, lineWidth: 0.75)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(nowPlaying.trackTitle.isEmpty ? "Nothing Playing" : nowPlaying.trackTitle)
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(nowPlaying.artist.isEmpty ? "Play Spotify or Apple Music" : nowPlaying.artist)
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    IsleBadgePill(
                        text: nowPlaying.sourceApp.isEmpty ? "Standby" : nowPlaying.sourceApp,
                        color: nowPlaying.sourceApp.isEmpty ? IsleTheme.controlSurface : IsleTheme.mediaAccent
                    )
                }
                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    transportButton(icon: "backward.fill", size: 12, filled: false) { nowPlaying.previousTrack() }
                    transportButton(icon: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 15, filled: true) { nowPlaying.playPause() }
                    transportButton(icon: "forward.fill", size: 12, filled: false) { nowPlaying.nextTrack() }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .isleCard(cornerRadius: 14, liquidGlass: liquidGlass)

            if !shortcuts.statusHint.isEmpty || !keyboardClean.statusMessage.isEmpty {
                Text(!keyboardClean.statusMessage.isEmpty ? keyboardClean.statusMessage : shortcuts.statusHint)
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.systemAccent)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func transportButton(icon: String, size: CGFloat, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: filled ? 38 : 30, height: filled ? 38 : 30)
                .background(filled ? IsleTheme.mediaAccent : IsleTheme.controlSurface, in: Circle())
                .overlay(Circle().stroke(filled ? Color.white.opacity(0.2) : IsleTheme.borderSubtle, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }
}

private struct ShelfTabView: View {
    @ObservedObject var fileShelf: FileShelfModule
    let isDropTargeted: Bool
    let liquidGlass: Bool

    var body: some View {
        if fileShelf.stagedFiles.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(IsleTheme.shelfAccent)
                Text("Drop files anywhere onto the Isle notch")
                    .font(IsleFont.bodyMedium)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                Text("Stage files across Spaces or send immediately via AirDrop")
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? IsleTheme.shelfAccent : IsleTheme.borderStrong,
                        style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])
                    )
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(IsleTheme.cardSurface))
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
                                    .frame(width: 18)
                                Text(url.lastPathComponent)
                                    .font(IsleFont.label)
                                    .foregroundStyle(IsleTheme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Button { fileShelf.remove(url) } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(IsleTheme.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .isleCard(cornerRadius: 10, liquidGlass: liquidGlass)
                        }
                    }
                }

                VStack(spacing: 8) {
                    Button { fileShelf.sendViaAirDrop() } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "airplayaudio").font(.system(size: 16, weight: .semibold))
                            Text("AirDrop (\(fileShelf.stagedFiles.count))")
                                .font(IsleFont.labelSemibold)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(IsleTheme.shelfAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button { fileShelf.clear() } label: {
                        Text("Clear")
                            .font(IsleFont.label)
                            .foregroundStyle(IsleTheme.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .isleCard(cornerRadius: 10, liquidGlass: liquidGlass)
                    }
                    .buttonStyle(.plain)
                }
                .frame(width: 112)
            }
        }
    }
}

private struct ClipboardTabView: View {
    let hub: IsleHubState
    @ObservedObject var clipboard: ClipboardModule
    let bus: IslandEventBus
    let liquidGlass: Bool
    @FocusState private var searchFocused: Bool

    var body: some View {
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
                        .focused($searchFocused)
                    if !clipboard.searchQuery.isEmpty {
                        Button { clipboard.searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(IsleTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .isleCard(cornerRadius: 10, liquidGlass: liquidGlass)

                Button { clipboard.cleanURLEnabled.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: clipboard.cleanURLEnabled ? "link.badge.plus" : "link")
                            .font(.system(size: 10))
                        Text("CleanURL")
                            .font(IsleFont.captionBold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(clipboard.cleanURLEnabled ? IsleTheme.islandBase : IsleTheme.textSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        clipboard.cleanURLEnabled ? IsleTheme.clipboardAccent : IsleTheme.controlSurface,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button { clipboard.clearAll() } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(IsleTheme.textSecondary)
                        .padding(6.5)
                        .isleCard(cornerRadius: 10, liquidGlass: liquidGlass)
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
                                .foregroundStyle(IsleTheme.textPrimary)
                                .lineLimit(1)
                            Text("Copy text anywhere — stored locally in Rust SQLite with CleanURL.")
                                .font(IsleFont.caption)
                                .foregroundStyle(IsleTheme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 20)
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
                                        .truncationMode(.tail)
                                    Spacer(minLength: 6)
                                    if let app = rec.sourceApp {
                                        Text(app)
                                            .font(IsleFont.micro)
                                            .foregroundStyle(IsleTheme.textPrimary)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 6.5)
                                            .padding(.vertical, 2)
                                            .background(IsleTheme.controlSurface, in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6.5)
                                .isleCard(cornerRadius: 9, liquidGlass: liquidGlass)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .onChange(of: searchFocused) { _, focused in
            hub.isEditingSearch = focused
        }
    }
}

private struct CleanerTabView: View {
    @ObservedObject var cleaner: CleanerModule
    let liquidGlass: Bool

    var body: some View {
        let totalBytes = cleaner.candidates.reduce(UInt64(0)) { $0 + $1.byteSize }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Picker("App", selection: $cleaner.selectedApp) {
                    Text("Select an app to scan...").tag(Optional<InstalledAppEntry>.none)
                    ForEach(cleaner.installedApps) { app in
                        Text(app.name).tag(Optional(app))
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Button { cleaner.scanSelectedApp() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold))
                        Text("Scan")
                            .font(IsleFont.labelSemibold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5.5)
                    .background(cleaner.selectedApp == nil ? IsleTheme.controlSurface : IsleTheme.cleanerAccent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(cleaner.selectedApp == nil)

                if !cleaner.candidates.isEmpty {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file))
                        .font(IsleFont.valueMono)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(IsleTheme.controlSurface, in: Capsule())

                    Button { cleaner.moveAllCandidatesToTrash() } label: {
                        Text("Trash")
                            .font(IsleFont.labelSemibold)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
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
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if cleaner.candidates.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "sparkles").font(.system(size: 16)).foregroundStyle(IsleTheme.cleanerAccent)
                    Text("Safe Rust App Leftover Scanner")
                        .font(IsleFont.bodyMedium)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                    Text("Scans ~/Library caches via allowlist and moves items safely to Trash.")
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(cleaner.candidates) { item in
                            HStack(spacing: 8) {
                                Text(item.category)
                                    .font(IsleFont.micro)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(IsleTheme.cleanerAccent, in: Capsule())
                                Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                    .font(IsleFont.label)
                                    .foregroundStyle(IsleTheme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 6)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                    .font(IsleFont.valueMono)
                                    .foregroundStyle(IsleTheme.textSecondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .isleCard(cornerRadius: 9, liquidGlass: liquidGlass)
                        }
                    }
                }
            }
        }
    }
}

private struct SystemTabView: View {
    @ObservedObject var monitor: SystemMonitorModule
    @ObservedObject var fanController: FanControllerModule
    let liquidGlass: Bool

    var body: some View {
        let memRatio = monitor.memoryTotalGB > 0 ? min(monitor.memoryUsedGB / monitor.memoryTotalGB, 1.0) : 0
        let cpuRatio = min(monitor.loadAverage1m / Double(max(ProcessInfo.processInfo.processorCount, 1)), 1.0)

        VStack(alignment: .leading, spacing: 8) {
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
                    title: fanController.cpuTempCelsius.map { String(format: "CPU %.0f°C", $0) } ?? "CPU Load",
                    value: String(format: "%.2f", monitor.loadAverage1m),
                    progress: cpuRatio,
                    accent: cpuRatio > 0.8 ? IsleTheme.mediaAccent : IsleTheme.cleanerAccent
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "fan.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IsleTheme.shelfSecondary)
                    Text("Fan Control")
                        .font(IsleFont.labelSemibold)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    if fanController.hasPendingChanges {
                        Button { fanController.applyStagedChanges() } label: {
                            Text(fanController.isApplyingSMC ? "Applying..." : "Apply")
                                .font(IsleFont.micro)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(IsleTheme.shelfAccent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(fanController.isApplyingSMC)
                    }
                    if !fanController.fans.isEmpty {
                        Button { fanController.resetAllFansToAuto(allowAdminPrompt: true) } label: {
                            Text("All Auto")
                                .font(IsleFont.micro)
                                .foregroundStyle(fanController.isAllAuto ? IsleTheme.islandBase : IsleTheme.textPrimary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(fanController.isAllAuto ? IsleTheme.clipboardAccent : IsleTheme.controlSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(fanController.isApplyingSMC)
                    }
                }

                if fanController.isFanlessMac || fanController.fans.isEmpty {
                    Text(
                        fanController.isFanlessMac
                            ? "Fanless Mac — passive thermal monitoring active."
                            : "Reading AppleSMC fan sensors..."
                    )
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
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
                        .truncationMode(.tail)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .isleCard(cornerRadius: 12, liquidGlass: liquidGlass)
        }
    }

    private func fanChannelRow(_ fan: FanChannelState) -> some View {
        HStack(spacing: 8) {
            Text(fan.name)
                .font(IsleFont.captionBold)
                .foregroundStyle(IsleTheme.textPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: 60, alignment: .leading)

            Text("\(Int((fan.mode == .manual ? fan.targetRPM : fan.actualRPM).rounded())) RPM")
                .font(IsleFont.valueMono)
                .foregroundStyle(fan.mode == .manual ? IsleTheme.systemAccent : IsleTheme.shelfSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: 66, alignment: .trailing)

            IsleSlimSlider(
                value: fan.mode == .manual ? fan.targetRPM : fan.actualRPM,
                range: fan.minRPM...fan.maxRPM,
                tint: fan.mode == .manual ? IsleTheme.systemAccent : IsleTheme.shelfSecondary
            ) { rpm in
                let snapped = (rpm / 100.0).rounded() * 100.0
                fanController.stageManualSpeed(fanID: fan.id, rpm: snapped)
            }

            Button {
                if fan.mode == .manual {
                    fanController.stageFanAuto(fanID: fan.id)
                } else {
                    fanController.stageManualSpeed(fanID: fan.id, rpm: (fan.minRPM + fan.maxRPM) * 0.55)
                }
            } label: {
                Text(fan.mode == .auto ? "Auto" : "Manual")
                    .font(IsleFont.micro)
                    .foregroundStyle(fan.mode == .manual ? IsleTheme.islandBase : IsleTheme.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: 48)
                    .padding(.vertical, 3)
                    .background(fan.mode == .manual ? IsleTheme.systemAccent : IsleTheme.controlSurface, in: Capsule())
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
                    .truncationMode(.tail)
            }
            Text(value)
                .font(IsleFont.metric)
                .foregroundStyle(IsleTheme.textPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            IsleProgressBar(progress: progress, tint: accent, height: 3.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .isleCard(cornerRadius: 11, liquidGlass: liquidGlass)
    }
}
