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
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let hubState = IsleHubState(registry: registry, bus: bus)
        hub = hubState
        setupMenuBar()
        setupIslandPanel(hub: hubState)
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled",
            accessibilityDescription: "Isle"
        )
        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(title: "Expand / Collapse Isle", action: #selector(toggleIsland), keyEquivalent: "i")
        )
        menu.addItem(
            NSMenuItem(title: "Toggle Keep Awake", action: #selector(toggleKeepAwake), keyEquivalent: "k")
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
        let screen = NSScreen.main ?? NSScreen.screens.first
        let metrics = DisplayMetrics(
            frame: screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900),
            safeAreaTop: screen?.safeAreaInsets.top ?? 0,
            auxiliaryTopLeftWidth: screen?.auxiliaryTopLeftArea?.width ?? 0,
            auxiliaryTopRightWidth: screen?.auxiliaryTopRightArea?.width ?? 0
        )
        let placement = NotchGeometry.placement(for: metrics)
        let frame = NotchGeometry.expandedRect(
            from: placement,
            screenFrame: metrics.frame,
            width: 500,
            height: 270
        )

        let island = IslandPanel(contentRect: frame)
        let root = IslandRootView(hub: hub)
        island.contentView = NSHostingView(rootView: root)
        island.orderFrontRegardless()
        panel = island
    }

    @objc private func toggleIsland() {
        bus.setExpanded(bus.mode != .expanded)
    }

    @objc private func toggleKeepAwake() {
        hub?.monitor.toggleKeepAwake()
    }

    @objc private func openColorPicker() {
        hub?.monitor.pickColorToClipboard()
    }

    @objc private func quitApp() {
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

@main
struct IsleEntry {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            exit(runSelfTest())
        }
        let app = NSApplication.shared
        let delegate = IsleAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
