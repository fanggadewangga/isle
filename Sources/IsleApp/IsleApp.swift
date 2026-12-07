import AppKit
import Foundation
import IsleCore
import IsleIsland
import SwiftUI

@MainActor
private final class IsleAppDelegate: NSObject, NSApplicationDelegate {
    private let registry = ModuleRegistry()
    private let bus = IslandEventBus()
    private var hub: IsleHubState?
    private var panel: IslandPanel?
    private var hoverController: IslandHoverController?
    private var settingsController: IsleSettingsWindowController?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let (_, placement) = currentDisplayPlacement()
        let hubState = IsleHubState(registry: registry, bus: bus, placement: placement)
        let settings = IsleSettingsWindowController(hub: hubState)
        hubState.onOpenSettings = { [weak settings] section in
            settings?.open(initialSection: section)
        }
        hub = hubState
        settingsController = settings
        setupMenuBar()
        setupIslandPanel(hub: hubState)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    private func currentDisplayPlacement() -> (DisplayMetrics, IslandPlacement) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let metrics = DisplayMetrics(
            frame: screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900),
            safeAreaTop: screen?.safeAreaInsets.top ?? 0,
            auxiliaryTopLeftWidth: screen?.auxiliaryTopLeftArea?.width ?? 0,
            auxiliaryTopRightWidth: screen?.auxiliaryTopRightArea?.width ?? 0
        )
        return (metrics, NotchGeometry.placement(for: metrics))
    }

    /// Draws a custom Retina vector template icon for the macOS menu bar:
    /// a sleek Dynamic Island notch capsule with a sensor cutout, flanked by two orbital satellite dots
    /// above a subtle island horizon arc. `isTemplate = true` ensures native Dark/Light menu bar adaptation.
    private static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            // 1. Central Dynamic Island capsule (upper-middle) with hollow camera/sensor dot cutout
            let capsuleRect = NSRect(x: 4.0, y: 8.6, width: 12.0, height: 5.4)
            let capsulePath = NSBezierPath(roundedRect: capsuleRect, xRadius: 2.7, yRadius: 2.7)
            let sensorDot = NSBezierPath(ovalIn: NSRect(x: 11.6, y: 10.35, width: 1.9, height: 1.9))
            capsulePath.append(sensorDot)
            capsulePath.windingRule = .evenOdd
            capsulePath.fill()

            // 2. Left & right floating orbital satellite dots (Isle's signature outside shortcuts)
            NSBezierPath(ovalIn: NSRect(x: 0.9, y: 10.1, width: 2.3, height: 2.3)).fill()
            NSBezierPath(ovalIn: NSRect(x: 16.8, y: 10.1, width: 2.3, height: 2.3)).fill()

            // 3. Subtle curved island horizon arc underneath
            let arc = NSBezierPath()
            arc.lineWidth = 1.6
            arc.lineCapStyle = .round
            arc.move(to: NSPoint(x: 3.4, y: 5.2))
            arc.curve(
                to: NSPoint(x: 16.6, y: 5.2),
                controlPoint1: NSPoint(x: 7.4, y: 3.4),
                controlPoint2: NSPoint(x: 12.6, y: 3.4)
            )
            arc.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Isle"
        return image
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = Self.makeMenuBarIcon()
        item.button?.imagePosition = .imageOnly
        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(title: "Isle Settings & Features…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        )
        menu.addItem(
            NSMenuItem(title: "Customize Floating Menu…", action: #selector(openFloatingMenuSettings), keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "Homebrew Manager…", action: #selector(openHomebrew), keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "Environment Variables…", action: #selector(openEnvManager), keyEquivalent: "e")
        )
        menu.addItem(
            NSMenuItem(title: "Port Manager & Kill Process…", action: #selector(openPortManager), keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "Copy Text from Screen (OCR)", action: #selector(runScreenOCR), keyEquivalent: "o")
        )
        menu.addItem(
            NSMenuItem(title: "Timer & Stopwatch…", action: #selector(openTimer), keyEquivalent: "t")
        )
        menu.addItem(
            NSMenuItem(title: "Mute / Unmute Microphone", action: #selector(toggleMicMute), keyEquivalent: "m")
        )
        menu.addItem(
            NSMenuItem(title: "Cycle Audio Output", action: #selector(cycleAudioOutput), keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "Camera Mirror", action: #selector(toggleCameraMirror), keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "Strip Clipboard Formatting (Plain Text)", action: #selector(stripClipboardFormatting), keyEquivalent: "")
        )
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "Expand / Collapse Isle", action: #selector(toggleIsland), keyEquivalent: "i")
        )
        menu.addItem(
            NSMenuItem(title: "Toggle Liquid Glass", action: #selector(toggleLiquidGlass), keyEquivalent: "g")
        )
        menu.addItem(
            NSMenuItem(title: "Toggle Keep Awake", action: #selector(toggleKeepAwake), keyEquivalent: "k")
        )
        menu.addItem(
            NSMenuItem(title: "Keyboard Clean Mode", action: #selector(toggleKeyboardClean), keyEquivalent: "l")
        )
        menu.addItem(
            NSMenuItem(title: "Reset Fans to Auto", action: #selector(resetFansAuto), keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "Color Picker", action: #selector(openColorPicker), keyEquivalent: "c")
        )
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Isle", action: #selector(quitApp), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    private func setupIslandPanel(hub: IsleHubState) {
        let (metrics, placement) = currentDisplayPlacement()
        hub.placement = placement
        let hostSize = hub.maxHostWindowSize
        let frame = NotchGeometry.expandedRect(
            from: placement,
            screenFrame: metrics.frame,
            width: hostSize.width,
            height: hostSize.height
        )

        let island = IslandPanel(contentRect: frame)
        let root = IslandRootView(hub: hub)
        island.contentView = FirstMouseHostingView(rootView: root)
        island.orderFrontRegardless()
        panel = island

        let hover = IslandHoverController(panel: island, hub: hub)
        hover.start()
        hoverController = hover
    }

    @objc private func handleScreenChange() {
        guard let hub, let panel else { return }
        let (metrics, placement) = currentDisplayPlacement()
        hub.placement = placement
        let hostSize = hub.maxHostWindowSize
        let frame = NotchGeometry.expandedRect(
            from: placement,
            screenFrame: metrics.frame,
            width: hostSize.width,
            height: hostSize.height
        )
        panel.setFrame(frame, display: true)
    }

    @objc private func openSettingsWindow() {
        settingsController?.open(initialSection: .catalog)
    }

    @objc private func openFloatingMenuSettings() {
        settingsController?.open(initialSection: .floatingMenu)
    }

    @objc private func openHomebrew() {
        settingsController?.open(initialSection: .feature("homebrew-manager"))
    }

    @objc private func openEnvManager() {
        settingsController?.open(initialSection: .feature("env-manager"))
    }

    @objc private func openPortManager() {
        settingsController?.open(initialSection: .feature("port-manager"))
    }

    @objc private func runScreenOCR() {
        hub?.devTools.captureAndRecognizeText()
    }

    @objc private func openTimer() {
        settingsController?.open(initialSection: .feature("timer-pomodoro"))
    }

    @objc private func toggleMicMute() {
        hub?.audioWindow.toggleMicMute()
    }

    @objc private func cycleAudioOutput() {
        hub?.audioWindow.cycleNextOutputDevice()
    }

    @objc private func toggleCameraMirror() {
        hub?.cameraSensors.toggleCameraMirror()
    }

    @objc private func stripClipboardFormatting() {
        hub?.timerDownloads.stripClipboardFormatting()
    }

    @objc private func toggleIsland() {
        let next = bus.mode != .expanded
        hub?.isPinned = next
        bus.setExpanded(next)
    }

    @objc private func toggleLiquidGlass() {
        hub?.liquidGlassEnabled.toggle()
    }

    @objc private func toggleKeepAwake() {
        hub?.monitor.toggleKeepAwake()
    }

    @objc private func toggleKeyboardClean() {
        hub?.keyboardClean.toggleLock(durationSeconds: 60)
    }

    @objc private func resetFansAuto() {
        hub?.fanController.resetAllFansToAuto(allowAdminPrompt: true)
    }

    @objc private func openColorPicker() {
        hub?.monitor.pickColorToClipboard()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hub?.keyboardClean.unlock()
        hub?.fanController.resetAllFansToAuto(allowAdminPrompt: false)
    }

    @objc private func quitApp() {
        hoverController?.stop()
        hub?.keyboardClean.unlock()
        hub?.fanController.resetAllFansToAuto(allowAdminPrompt: false)
        registry.stopAll()
        NSApp.terminate(nil)
    }
}

/// Headless end-to-end self-test executed by `make test-e2e` against the compiled macOS binary.
@MainActor
private func runSelfTest() -> Int32 {
    let cleaned = RustCoreBridge.cleanURL(
        "https://github.com/fanggadewangga/isle?utm_source=test&ref_src=tw&tab=readme#top"
    )
    guard cleaned == "https://github.com/fanggadewangga/isle?tab=readme#top" else {
        fputs("FAIL: CleanURL mismatch: \(cleaned)\n", stderr)
        return 1
    }

    // End-to-end Rust SQLite clipboard FFI roundtrip
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("isle-e2e-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let id = RustCoreBridge.clipboardUpsert(dataDir: tmpDir.path, text: cleaned, sourceApp: "SelfTest")
    guard id > 0 else {
        fputs("FAIL: clipboardUpsert returned \(id)\n", stderr)
        return 1
    }
    let rows = RustCoreBridge.clipboardList(dataDir: tmpDir.path, query: "fanggadewangga", limit: 10)
    guard rows.count == 1, rows[0].content == cleaned else {
        fputs("FAIL: clipboardList mismatch\n", stderr)
        return 1
    }
    let cleared = RustCoreBridge.clipboardClearAll(dataDir: tmpDir.path)
    guard cleared == 1 else {
        fputs("FAIL: clipboardClearAll mismatch\n", stderr)
        return 1
    }

    let metrics = DisplayMetrics(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        safeAreaTop: 37,
        auxiliaryTopLeftWidth: 656,
        auxiliaryTopRightWidth: 656
    )
    let placement = NotchGeometry.placement(for: metrics)
    guard placement.hasPhysicalNotch, placement.notchRect.width == 200 else {
        fputs("FAIL: NotchGeometry mismatch\n", stderr)
        return 1
    }

    let bus = IslandEventBus()
    bus.setCompactActivity("Self-Test")
    bus.showHUD(title: "Volume", level: 0.8)
    guard bus.mode == .hud(title: "Volume", level: 0.8) else {
        fputs("FAIL: EventBus priority mismatch\n", stderr)
        return 1
    }
    bus.dismissHUDImmediately()
    guard bus.mode == .compact(label: "Self-Test") else {
        fputs("FAIL: EventBus restore mismatch\n", stderr)
        return 1
    }

    print("Isle E2E self-test PASSED (Rust FFI CleanURL + SQLite Clipboard + NotchGeometry + EventBus)")
    return 0
}

/// Elevated one-shot AppleSMC fan write entry point invoked via `--smc-write <spec>`
/// where `<spec>` is e.g. `0:manual:3500,1:manual:4000` or `all:auto:0`.
private func runSMCWriteCLI(arguments: [String]) -> Int32 {
    guard let flagIdx = arguments.firstIndex(of: "--smc-write"),
          arguments.count >= flagIdx + 2
    else {
        fputs("Usage: Isle --smc-write <fan:mode:rpm[,...]>\n", stderr)
        return 2
    }
    let specArg = arguments[flagIdx + 1]
    let commands = AppleSMCClient.parseBatchSpec(specArg)
    guard !commands.isEmpty else {
        fputs("Invalid SMC batch spec: \(specArg)\n", stderr)
        return 2
    }

    let client = AppleSMCClient()
    guard client.open() else {
        fputs("Could not open AppleSMC service\n", stderr)
        return 1
    }
    defer { client.close() }

    let fanCount = Int((client.readNumber("FNum") ?? 0).rounded())
    guard fanCount > 0 else { return 0 }

    var allOK = true
    for cmd in commands {
        let targets: [Int] = cmd.fanIndex.map { [$0] } ?? Array(0..<min(fanCount, 4))
        for idx in targets where idx >= 0 && idx < fanCount {
            let minR = client.readNumber("F\(idx)Mn") ?? 1200
            let maxR = max(minR + 500, client.readNumber("F\(idx)Mx") ?? 6000)
            let clamped = FanSafetyPolicy.clampRPM(cmd.rpm, minRPM: minR, maxRPM: maxR)
            if !client.applyFanSetting(fanIndex: idx, mode: cmd.mode, targetRPM: clamped) {
                fputs("SMC rejected fan \(idx) (mode=\(cmd.mode.rawValue), rpm=\(Int(clamped)))\n", stderr)
                allOK = false
            }
        }
    }
    return allOK ? 0 : 1
}

@main
struct IsleEntry {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(runSelfTest())
        }
        if CommandLine.arguments.contains("--smc-write") {
            exit(runSMCWriteCLI(arguments: CommandLine.arguments))
        }
        let app = NSApplication.shared
        let delegate = IsleAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
