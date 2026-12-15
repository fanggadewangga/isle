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
    public static let islandCoreWidth: CGFloat = 596
    public static let satelliteWidth: CGFloat = 52
    public static let satelliteGap: CGFloat = 10
    public static let expandedTotalWidth: CGFloat = islandCoreWidth + (satelliteWidth * 2) + (satelliteGap * 2)

    public let registry: ModuleRegistry
    public let bus: IslandEventBus
    public let features: FeatureManager
    public let satellites: SatelliteLayoutStore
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
        self.satellites = SatelliteLayoutStore()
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
                    return CGSize(width: placement.notchRect.width + 72, height: placement.notchRect.height + 22)
                }
                return CGSize(width: placement.notchRect.width, height: placement.notchRect.height)
            }
            return isHoveringNotch ? CGSize(width: 220, height: 26) : CGSize(width: 140, height: 6)
        case .compact:
            let extraW: CGFloat = isHoveringNotch ? 24 : 0
            let extraH: CGFloat = isHoveringNotch ? 8 : 0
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
            let height: CGFloat = (placement.hasPhysicalNotch ? (notchH + 270) : 284) + extraBanner
            return CGSize(width: Self.islandCoreWidth, height: height)
        }
    }

    public var currentPanelSize: CGSize {
        let core = islandCoreSize
        if bus.mode == .expanded {
            let maxCount = max(satellites.leftActions.count, satellites.rightActions.count)
            if satellites.showFloatingMenu && maxCount > 0 {
                let topOffset = max(placement.topClearHeight, 34) + 12
                let stackHeight = topOffset + CGFloat(maxCount) * 50 + CGFloat(max(0, maxCount - 1)) * 8 + 8
                return CGSize(width: Self.expandedTotalWidth, height: max(core.height, stackHeight))
            }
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
    @ObservedObject private var satellites: SatelliteLayoutStore

    public init(hub: IsleHubState) {
        self.hub = hub
        self.bus = hub.bus
        self.keyboardClean = hub.keyboardClean
        self.satellites = hub.satellites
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
        case .compact: return isHoveringNotch ? 10 : 8
        case .collapsed: return isHoveringNotch ? 11 : 6
        }
    }

    private var bottomCornerRadius: CGFloat {
        switch bus.mode {
        case .expanded: return 24
        case .hud: return 18
        case .compact: return isHoveringNotch ? 15 : 12
        case .collapsed: return isHoveringNotch ? 17 : 10
        }
    }

    private var isHoveringNotch: Bool { hub.isHoveringNotch }

    public var body: some View {
        let coreSize = hub.islandCoreSize
        let isNotched = hub.placement.hasPhysicalNotch
        let earInset: CGFloat = isNotched ? topEarRadius : 0
        let satelliteTopOffset: CGFloat = max(hub.placement.topClearHeight, 34) + 12

        let showSatellites = bus.mode == .expanded
            && satellites.showFloatingMenu
            && (!satellites.leftActions.isEmpty || !satellites.rightActions.isEmpty)

        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: IsleHubState.satelliteGap) {
                if showSatellites {
                    ExternalSatelliteColumnView(
                        hub: hub,
                        side: .left,
                        satellites: satellites,
                        shortcuts: hub.shortcuts,
                        keyboardClean: hub.keyboardClean,
                        monitor: hub.monitor,
                        fanController: hub.fanController,
                        audioWindow: hub.audioWindow,
                        cameraSensors: hub.cameraSensors,
                        timerDownloads: hub.timerDownloads,
                        liquidGlass: hub.liquidGlassEnabled
                    )
                    .padding(.top, satelliteTopOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.90)))
                }

                islandCoreContainer(size: coreSize, isNotched: isNotched, earInset: earInset)

                if showSatellites {
                    ExternalSatelliteColumnView(
                        hub: hub,
                        side: .right,
                        satellites: satellites,
                        shortcuts: hub.shortcuts,
                        keyboardClean: hub.keyboardClean,
                        monitor: hub.monitor,
                        fanController: hub.fanController,
                        audioWindow: hub.audioWindow,
                        cameraSensors: hub.cameraSensors,
                        timerDownloads: hub.timerDownloads,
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
        let isHoveringPeek = hub.isHoveringNotch && !isExpandedLike

        if isNotched {
            let shape = NotchShape(topCornerRadius: topEarRadius, bottomCornerRadius: bottomCornerRadius)
            ZStack(alignment: .top) {
                LiquidGlassBackground(
                    shape: shape,
                    liquidGlassEnabled: hub.liquidGlassEnabled,
                    isExpanded: isExpandedLike,
                    isCollapsed: isCollapsed,
                    isHoveringPeek: isHoveringPeek,
                    isDropTargeted: hub.isDropTargeted,
                    isNotched: true
                )

                modeContent
                    .padding(.horizontal, earInset + (isCollapsed ? 6 : 14))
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
                    isHoveringPeek: isHoveringPeek,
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
            // Hidden behind notch at rest; peeks cleanly on hover with high-contrast cue even on pure-black menu bars.
            ZStack {
                if hub.isHoveringNotch {
                    VStack(spacing: 0) {
                        if hub.placement.hasPhysicalNotch {
                            // Subtle side wing accents outside the physical notch bezel
                            HStack(spacing: 0) {
                                Circle()
                                    .fill(IsleTheme.systemAccent)
                                    .frame(width: 6, height: 6)
                                    .shadow(color: IsleTheme.systemAccent.opacity(0.7), radius: 3)
                                Spacer(minLength: hub.placement.centerClearWidth)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(Color.white.opacity(0.82))
                            }
                            .padding(.horizontal, 4)
                            .frame(height: max(hub.placement.topClearHeight, 32))
                        }

                        Spacer(minLength: 0)

                        // Bottom peek lip grabber bar — immediately signals clickable Dynamic Island
                        Capsule()
                            .fill(Color.white.opacity(0.75))
                            .frame(width: 46, height: 3.5)
                            .padding(.bottom, 7)
                    }
                    .transition(.opacity)
                }
            }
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

// MARK: - Dynamic User-Customizable External Floating Satellites

private struct ExternalSatelliteColumnView: View {
    let hub: IsleHubState
    let side: SatelliteSide
    @ObservedObject var satellites: SatelliteLayoutStore
    @ObservedObject var shortcuts: QuickShortcutsModule
    @ObservedObject var keyboardClean: KeyboardCleanModule
    @ObservedObject var monitor: SystemMonitorModule
    @ObservedObject var fanController: FanControllerModule
    @ObservedObject var audioWindow: AudioAndWindowModule
    @ObservedObject var cameraSensors: CameraAndSensorsModule
    @ObservedObject var timerDownloads: TimerAndDownloadsModule
    let liquidGlass: Bool

    var body: some View {
        let items = satellites.actions(for: side)
        VStack(spacing: 8) {
            ForEach(items) { action in
                let spec = presentation(for: action)
                ExternalSatelliteButton(
                    icon: spec.icon,
                    label: spec.label,
                    active: spec.active,
                    accent: spec.accent,
                    darkTextOnActive: spec.darkText,
                    liquidGlass: liquidGlass,
                    help: action.title
                ) {
                    trigger(action)
                }
            }
        }
        // Always reserve symmetric column width so the Dynamic Island stays dead-center on the physical notch.
        .frame(width: IsleHubState.satelliteWidth)
    }

    private func presentation(for action: SatelliteAction) -> (icon: String, label: String, active: Bool, accent: Color, darkText: Bool) {
        switch action {
        case .dnd:
            return (shortcuts.dndActive ? "moon.fill" : "moon", "DND", shortcuts.dndActive, IsleTheme.cleanerAccent, false)
        case .cleanKeyboard:
            return (keyboardClean.isLocked ? "lock.fill" : "keyboard", "Clean", keyboardClean.isLocked, IsleTheme.mediaAccent, false)
        case .colorPicker:
            let picked = monitor.lastPickedHex.flatMap { IsleTheme.color(fromHex: $0) }
            return ("eyedropper", "Color", picked != nil, picked ?? IsleTheme.shelfSecondary, false)
        case .darkMode:
            return (shortcuts.isDarkMode ? "moon.stars.fill" : "sun.max.fill", shortcuts.isDarkMode ? "Dark" : "Light", false, IsleTheme.shelfAccent, false)
        case .fanControl:
            let active = !fanController.isAllAuto && !fanController.isFanlessMac
            return ("fan.fill", fanController.isFanlessMac ? "Temp" : "Fan", active, IsleTheme.shelfAccent, false)
        case .keepAwake:
            return (monitor.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer", "Awake", monitor.keepAwakeActive, IsleTheme.systemAccent, true)
        case .lockScreen:
            return ("lock.desktopcomputer", "Lock", false, IsleTheme.textPrimary, true)
        case .screenOCR:
            return ("text.viewfinder", "OCR", false, IsleTheme.clipboardAccent, true)
        case .screenshot:
            return ("camera.viewfinder", "Shot", false, IsleTheme.clipboardAccent, true)
        case .micMute:
            return (audioWindow.isMicMuted ? "mic.slash.fill" : "mic.fill", audioWindow.isMicMuted ? "Muted" : "Mic", audioWindow.isMicMuted, IsleTheme.mediaAccent, false)
        case .audioOutput:
            return ("airplayaudio", "Audio", false, IsleTheme.shelfAccent, false)
        case .cameraMirror:
            return ("camera.fill", "Mirror", cameraSensors.isMirrorOpen, IsleTheme.shelfAccent, false)
        case .timer:
            return ("timer", timerDownloads.timerActive ? "Stop" : "Timer", timerDownloads.timerActive, IsleTheme.systemAccent, true)
        case .plainText:
            return ("doc.plaintext", "Plain", false, IsleTheme.clipboardAccent, true)
        case .homebrew:
            return ("mug.fill", "Brew", false, IsleTheme.systemAccent, true)
        case .envManager:
            return ("key.horizontal.fill", "Env", false, IsleTheme.cleanerAccent, false)
        case .portManager:
            return ("network", "Ports", false, IsleTheme.shelfSecondary, false)
        case .scratchpad:
            return ("note.text", "Notes", false, IsleTheme.systemAccent, true)
        case .settings:
            return ("gearshape.fill", "Prefs", false, IsleTheme.shelfAccent, false)
        }
    }

    private func trigger(_ action: SatelliteAction) {
        switch action {
        case .dnd:
            shortcuts.toggleDoNotDisturb()
        case .cleanKeyboard:
            keyboardClean.toggleLock(durationSeconds: 60)
        case .colorPicker:
            monitor.pickColorToClipboard()
        case .darkMode:
            shortcuts.toggleDarkMode()
        case .fanControl:
            withAnimation(.spring(duration: 0.24, bounce: 0.12)) {
                hub.activeTab = .system
            }
        case .keepAwake:
            monitor.toggleKeepAwake()
        case .lockScreen:
            shortcuts.lockScreen()
        case .screenOCR:
            hub.devTools.captureAndRecognizeText()
        case .screenshot:
            shortcuts.captureScreenshotToClipboard()
        case .micMute:
            audioWindow.toggleMicMute()
        case .audioOutput:
            audioWindow.cycleNextOutputDevice()
        case .cameraMirror:
            cameraSensors.toggleCameraMirror()
        case .timer:
            if timerDownloads.timerActive {
                timerDownloads.pauseTimer()
            } else {
                timerDownloads.startTimer(minutes: 25, label: "Focus")
            }
        case .plainText:
            timerDownloads.stripClipboardFormatting()
        case .homebrew:
            hub.openSettings(.feature("homebrew-manager"))
        case .envManager:
            hub.openSettings(.feature("env-manager"))
        case .portManager:
            hub.openSettings(.feature("port-manager"))
        case .scratchpad:
            hub.openSettings(.feature("scratchpad"))
        case .settings:
            hub.openSettings(.catalog)
        }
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
            // Pure hardware notch clearance — zero header clutter
            Spacer()
                .frame(height: hub.placement.hasPhysicalNotch ? (hub.placement.topClearHeight + 4) : 10)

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
                hub: hub,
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
        HStack(spacing: 5) {
            ForEach(hub.visibleTabs) { tab in
                let active = hub.activeTab == tab
                let tabColor = IsleTheme.accent(for: tab)
                let darkText = (tab == .system || tab == .clipboard)
                Button {
                    withAnimation(.spring(duration: 0.24, bounce: 0.12)) {
                        hub.activeTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 11, weight: .semibold))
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
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(tabColor)
                                .matchedGeometryEffect(id: "isle-active-tab", in: tabNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .isleCard(cornerRadius: 12, liquidGlass: hub.liquidGlassEnabled)
    }

    private func countBadge(_ count: Int, active: Bool, color: Color) -> some View {
        Text("\(count)")
            .font(IsleFont.micro)
            .foregroundStyle(active ? color : IsleTheme.textPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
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

/// Pure-SwiftUI Control Center pill slider with a crisp circular drag thumb —
/// eliminates AppKit `NSSlider` layout stalls during collapse and supports
/// instant 1-tap trackpad jumps + smooth dragging.
private struct IsleSlimSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let tint: Color
    var disabled: Bool = false
    let onChange: (Double) -> Void

    @State private var trackWidth: CGFloat = 100
    @State private var isDragging: Bool = false

    private let thumbSize: CGFloat = 13
    private let trackHeight: CGFloat = 6

    private var normalized: Double {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        let usableWidth = max(1, trackWidth - thumbSize)
        let thumbOffset = CGFloat(normalized) * usableWidth
        let fillWidth = max(trackHeight, thumbOffset + thumbSize * 0.5)

        ZStack(alignment: .leading) {
            Capsule()
                .fill(IsleTheme.controlSurface)
                .frame(height: trackHeight)

            Capsule()
                .fill(disabled ? IsleTheme.textTertiary : tint)
                .frame(width: min(trackWidth, fillWidth), height: trackHeight)

            Circle()
                .fill(disabled ? IsleTheme.textSecondary : Color.white)
                .overlay(
                    Circle()
                        .stroke(Color.black.opacity(0.24), lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.45), radius: 2, x: 0, y: 1)
                .frame(width: thumbSize, height: thumbSize)
                .scaleEffect(isDragging ? 1.15 : 1.0)
                .offset(x: thumbOffset)
                .animation(.spring(duration: 0.16, bounce: 0.2), value: isDragging)
        }
        .frame(height: thumbSize + 2)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { trackWidth = max(1, geo.size.width) }
                    .onChange(of: geo.size.width) { _, w in
                        if w > 1 { trackWidth = w }
                    }
            }
        )
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    guard !disabled, trackWidth > thumbSize else { return }
                    if !isDragging { isDragging = true }
                    let frac = min(max(Double((gesture.location.x - thumbSize * 0.5) / usableWidth), 0.0), 1.0)
                    let mapped = range.lowerBound + frac * (range.upperBound - range.lowerBound)
                    onChange(mapped)
                }
                .onEnded { _ in
                    isDragging = false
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
    @ObservedObject var hub: IsleHubState
    @ObservedObject var cleaner: CleanerModule
    let liquidGlass: Bool

    @State private var isShowingAppPicker: Bool = false
    @State private var appFilter: String = ""
    @FocusState private var filterFocused: Bool

    private var filteredApps: [InstalledAppEntry] {
        let trimmed = appFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return cleaner.installedApps }
        return cleaner.installedApps.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            topModeHeaderRow

            if cleaner.mode == .nonCriticalCaches {
                nonCriticalCachesContent
            } else {
                appLeftoversContent
            }
        }
        .onAppear {
            cleaner.refreshDiskSpace()
            cleaner.scanCachesIfNeeded()
        }
        .onChange(of: filterFocused) { _, focused in
            hub.isEditingSearch = focused
        }
        .onDisappear {
            hub.isEditingSearch = false
        }
    }

    private var topModeHeaderRow: some View {
        let freeText = ByteCountFormatter.string(fromByteCount: Int64(cleaner.diskFreeBytes), countStyle: .file)
        let lowDisk = cleaner.diskFreePercent < 0.15

        return HStack(spacing: 6) {
            HStack(spacing: 3) {
                ForEach(CleanerMode.allCases) { mode in
                    let active = cleaner.mode == mode
                    Button {
                        withAnimation(.spring(duration: 0.20, bounce: 0.08)) {
                            cleaner.mode = mode
                            isShowingAppPicker = false
                            filterFocused = false
                        }
                        if mode == .nonCriticalCaches {
                            cleaner.scanCachesIfNeeded()
                        }
                    } label: {
                        Text(mode.rawValue)
                            .font(active ? IsleFont.labelSemibold : IsleFont.label)
                            .foregroundStyle(active ? .white : IsleTheme.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(active ? IsleTheme.cleanerAccent : Color.clear, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2.5)
            .isleCard(cornerRadius: 99, liquidGlass: liquidGlass)

            Spacer(minLength: 4)

            if cleaner.diskFreeBytes > 0 {
                HStack(spacing: 4) {
                    Circle()
                        .fill(lowDisk ? IsleTheme.systemAccent : IsleTheme.clipboardAccent)
                        .frame(width: 6, height: 6)
                    Text("\(freeText) free")
                        .font(IsleFont.valueMono)
                        .foregroundStyle(lowDisk ? IsleTheme.systemAccent : IsleTheme.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .isleCard(cornerRadius: 99, liquidGlass: liquidGlass)
            }

            if cleaner.mode == .nonCriticalCaches {
                Button { cleaner.scanNonCriticalCaches() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                        Text(cleaner.isScanningCaches ? "Scanning" : "Scan")
                            .font(IsleFont.labelSemibold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(cleaner.isScanningCaches ? IsleTheme.controlSurface : IsleTheme.cleanerAccent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(cleaner.isScanningCaches)

                if cleaner.selectedCacheCount > 0 && cleaner.selectedCacheBytes > 0 {
                    let selText = ByteCountFormatter.string(fromByteCount: Int64(cleaner.selectedCacheBytes), countStyle: .file)
                    Button { cleaner.moveSelectedCachesToTrash() } label: {
                        Text("Trash \(selText)")
                            .font(IsleFont.labelSemibold)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(IsleTheme.mediaAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(cleaner.isScanningCaches)
                }
            }
        }
    }

    @ViewBuilder
    private var nonCriticalCachesContent: some View {
        HStack(spacing: 6) {
            if cleaner.isScanningCaches {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.75)
            }
            Text(cleaner.cacheStatusMessage.isEmpty ? "Non-critical dev & macOS caches (Trash-only)" : cleaner.cacheStatusMessage)
                .font(IsleFont.caption)
                .foregroundStyle(IsleTheme.cleanerAccent)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            if !cleaner.cacheItems.isEmpty {
                Button { cleaner.applySafeDefaults() } label: {
                    Text("Safe")
                        .font(IsleFont.micro)
                        .foregroundStyle(IsleTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(IsleTheme.controlSurface, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    let allSelected = cleaner.selectedCacheCount == cleaner.cacheItems.count
                    cleaner.setAllCachesSelected(!allSelected)
                } label: {
                    Text(cleaner.selectedCacheCount == cleaner.cacheItems.count ? "None" : "All")
                        .font(IsleFont.micro)
                        .foregroundStyle(IsleTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(IsleTheme.controlSurface, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }

        if cleaner.isScanningCaches && cleaner.cacheItems.isEmpty {
            VStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Scanning non-critical caches...")
                    .font(IsleFont.bodyMedium)
                    .foregroundStyle(IsleTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if cleaner.cacheItems.isEmpty {
            VStack(spacing: 4) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(IsleTheme.clipboardAccent)
                Text("Non-Critical Caches Look Clean")
                    .font(IsleFont.bodyMedium)
                    .foregroundStyle(IsleTheme.textPrimary)
                    .lineLimit(1)
                Text("Covers uv, Gradle, Android Studio, Xcode, npm/Yarn, CocoaPods, Dart, Go & logs.")
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(cleaner.cacheItems) { item in
                        Button {
                            cleaner.toggleCacheSelection(id: item.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.isSelected ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(item.isSelected ? IsleTheme.cleanerAccent : IsleTheme.textTertiary)

                                Text(item.category)
                                    .font(IsleFont.micro)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(item.isSelected ? IsleTheme.cleanerAccent : IsleTheme.controlSurface, in: Capsule())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(IsleFont.labelSemibold)
                                        .foregroundStyle(IsleTheme.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Text(item.detail)
                                        .font(IsleFont.micro)
                                        .foregroundStyle(IsleTheme.textTertiary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }

                                Spacer(minLength: 6)

                                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                    .font(IsleFont.valueMono)
                                    .foregroundStyle(item.isSelected ? IsleTheme.textPrimary : IsleTheme.textSecondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .isleCard(cornerRadius: 9, liquidGlass: liquidGlass)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var appLeftoversContent: some View {
        let totalBytes = cleaner.candidates.reduce(UInt64(0)) { $0 + $1.byteSize }
        HStack(spacing: 7) {
            Button {
                withAnimation(.spring(duration: 0.22, bounce: 0.08)) {
                    isShowingAppPicker.toggle()
                    if !isShowingAppPicker {
                        appFilter = ""
                        filterFocused = false
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "app.badge.checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(cleaner.selectedApp == nil ? IsleTheme.textTertiary : IsleTheme.cleanerAccent)
                    Text(cleaner.selectedApp?.name ?? "Select an app to scan...")
                        .font(IsleFont.label)
                        .foregroundStyle(cleaner.selectedApp == nil ? IsleTheme.textSecondary : IsleTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Image(systemName: isShowingAppPicker ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .isleCard(cornerRadius: 9, liquidGlass: liquidGlass)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                isShowingAppPicker = false
                filterFocused = false
                cleaner.scanSelectedApp()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold))
                    Text("Scan")
                        .font(IsleFont.labelSemibold)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(cleaner.selectedApp == nil ? IsleTheme.controlSurface : IsleTheme.cleanerAccent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(cleaner.selectedApp == nil)

            if !cleaner.candidates.isEmpty && !isShowingAppPicker {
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
                        .padding(.vertical, 6)
                        .background(IsleTheme.mediaAccent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }

        if isShowingAppPicker {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundStyle(IsleTheme.textTertiary)
                    TextField("Filter \(cleaner.installedApps.count) installed apps...", text: $appFilter)
                        .textFieldStyle(.plain)
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .focused($filterFocused)
                    if !appFilter.isEmpty {
                        Button { appFilter = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(IsleTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(IsleTheme.controlSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                        spacing: 5
                    ) {
                        ForEach(filteredApps) { app in
                            let isSelected = cleaner.selectedApp == app
                            Button {
                                cleaner.selectedApp = app
                                appFilter = ""
                                filterFocused = false
                                withAnimation(.spring(duration: 0.20, bounce: 0.06)) {
                                    isShowingAppPicker = false
                                }
                                cleaner.scanSelectedApp()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "app.fill")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(isSelected ? .white : IsleTheme.cleanerAccent)
                                    Text(app.name)
                                        .font(IsleFont.label)
                                        .foregroundStyle(isSelected ? .white : IsleTheme.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? IsleTheme.cleanerAccent : IsleTheme.cardSurface,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(isSelected ? Color.white.opacity(0.24) : IsleTheme.borderSubtle, lineWidth: 0.8)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .isleCard(cornerRadius: 11, liquidGlass: liquidGlass)
        } else {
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
