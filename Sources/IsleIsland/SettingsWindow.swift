import AppKit
import IsleCore
import SwiftUI

public enum SettingsSection: Hashable, Identifiable {
    case catalog
    case floatingMenu
    case feature(String)

    public var id: String {
        switch self {
        case .catalog: return "catalog"
        case .floatingMenu: return "floating-menu"
        case let .feature(id): return "feature-\(id)"
        }
    }
}

/// Manages the full macOS Settings window for Isle (Feature Store + per-feature detail pages).
@MainActor
public final class IsleSettingsWindowController {
    private var window: NSWindow?
    private let hub: IsleHubState

    public init(hub: IsleHubState) {
        self.hub = hub
    }

    public func open(initialSection: SettingsSection = .catalog) {
        hub.selectedSettingsSection = initialSection

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 650),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Isle Settings"
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(IsleTheme.islandBase)
        win.minSize = NSSize(width: 760, height: 520)
        win.center()
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: IsleSettingsRootView(hub: hub))

        window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

public struct IsleSettingsRootView: View {
    @ObservedObject var hub: IsleHubState
    @ObservedObject var features: FeatureManager

    public init(hub: IsleHubState) {
        self.hub = hub
        self.features = hub.features
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: $hub.selectedSettingsSection) {
                Section("Explore") {
                    Label("Features", systemImage: "square.grid.2x2")
                        .font(IsleFont.bodyMedium)
                        .tag(SettingsSection.catalog)
                    Label("Floating Menu", systemImage: "rectangle.3.group")
                        .font(IsleFont.bodyMedium)
                        .tag(SettingsSection.floatingMenu)
                }

                let installedDetails = FeatureCatalog.allFeatures.filter {
                    features.isInstalled($0.id) && $0.hasDetailPage
                }
                if !installedDetails.isEmpty {
                    Section("Installed Features") {
                        ForEach(installedDetails) { item in
                            Label(item.title, systemImage: iconForFeature(item.id))
                                .font(IsleFont.body)
                                .lineLimit(1)
                                .tag(SettingsSection.feature(item.id))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 250)
        } detail: {
            ZStack {
                IsleTheme.islandBase.ignoresSafeArea()
                detailContent
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch hub.selectedSettingsSection {
        case .catalog:
            FeaturesCatalogView(hub: hub, features: features)
        case .floatingMenu:
            FloatingMenuSettingsView(satellites: hub.satellites)
        case let .feature(id):
            FeatureDetailRouterView(hub: hub, featureID: id)
        }
    }

    private func iconForFeature(_ id: String) -> String {
        switch id {
        case "now-playing": return "music.note"
        case "hardware-control": return "slider.horizontal.3"
        case "liquid-glass": return "drop.halffull"
        case "timer-pomodoro": return "timer"
        case "downloads-watcher": return "arrow.down.circle.fill"
        case "audio-output-switcher": return "airplayaudio"
        case "mute-microphone": return "mic.slash.fill"
        case "homebrew-manager": return "mug.fill"
        case "env-manager": return "key.horizontal.fill"
        case "port-manager": return "network"
        case "system-monitor": return "cpu"
        case "disks-monitor": return "internaldrive.fill"
        case "network-usb": return "wifi"
        case "window-layout": return "macwindow.on.rectangle"
        case "fan-controller": return "fan.fill"
        case "clipboard": return "doc.on.clipboard"
        case "file-shelf": return "tray.and.arrow.down"
        case "quick-shortcuts": return "bolt.fill"
        case "keyboard-clean": return "keyboard"
        case "cleaner": return "sparkles"
        case "quit-apps": return "xmark.app"
        case "screen-ocr": return "text.viewfinder"
        case "scratchpad": return "note.text"
        case "camera-preview": return "camera.fill"
        default: return "gearshape"
        }
    }
}

// MARK: - Vorssaint-Style Dynamic Feature Store (Bundles + Collapsible Categories)

private struct FeaturesCatalogView: View {
    let hub: IsleHubState
    @ObservedObject var features: FeatureManager
    @State private var expandedCategories: Set<FeatureCategory> = Set(FeatureCategory.allCases)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Header
                VStack(alignment: .leading, spacing: 4) {
                    Text("Features")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text("Install only what you need. Uninstalled features stop loading immediately and use zero CPU or RAM.")
                        .font(IsleFont.body)
                        .foregroundStyle(IsleTheme.textSecondary)
                }

                // Starter Bundles Section
                VStack(alignment: .leading, spacing: 10) {
                    Text("Start with a bundle")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(FeatureCatalog.starterBundles) { bundle in
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(IsleTheme.shelfAccent.opacity(0.18))
                                        .frame(width: 28, height: 28)
                                    Image(systemName: bundle.icon)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(IsleTheme.shelfAccent)
                                }
                                Text(bundle.title)
                                    .font(IsleFont.title)
                                    .foregroundStyle(IsleTheme.textPrimary)
                                    .lineLimit(1)
                                Text(bundle.subtitle)
                                    .font(IsleFont.label)
                                    .foregroundStyle(IsleTheme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Button {
                                    features.applyBundle(bundle)
                                    hub.syncAfterFeatureChange()
                                } label: {
                                    Text("Apply")
                                        .font(IsleFont.labelSemibold)
                                        .foregroundStyle(IsleTheme.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(IsleTheme.controlSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .stroke(IsleTheme.borderStrong, lineWidth: 0.7)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
                            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(IsleTheme.borderSubtle, lineWidth: 1.0)
                            )
                        }
                    }

                    Text("One click sets Isle up for how you use your Mac. Everything else stays one click away.")
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                // Collapsible Feature Category Cards
                ForEach(FeatureCategory.allCases) { category in
                    categoryCard(category)
                }

                // Honest Zero-Load Footnote
                Text("Uninstalling deletes nothing: the feature leaves the Dynamic Island and stops loading. Re-install it anytime and everything returns as it was. Uninstalled features load nothing at all.")
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textTertiary)
                    .padding(.top, 4)
            }
            .padding(24)
        }
    }

    private func categoryCard(_ category: FeatureCategory) -> some View {
        let items = FeatureCatalog.features(in: category)
        let installed = features.installedCount(in: category)
        let isExpanded = expandedCategories.contains(category)

        return VStack(spacing: 0) {
            // Category Header
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if isExpanded {
                        expandedCategories.remove(category)
                    } else {
                        expandedCategories.insert(category)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IsleTheme.textSecondary)
                        .frame(width: 14)

                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(IsleTheme.shelfAccent.opacity(0.18))
                            .frame(width: 24, height: 24)
                        Image(systemName: category.icon)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(IsleTheme.shelfAccent)
                    }

                    Text(category.rawValue)
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)

                    Spacer()

                    Text("\(installed)/\(items.count)")
                        .font(IsleFont.valueMono)
                        .foregroundStyle(IsleTheme.textSecondary)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(IsleTheme.controlSurface)
                            Capsule()
                                .fill(IsleTheme.shelfAccent)
                                .frame(
                                    width: items.isEmpty
                                        ? 0
                                        : geo.size.width * CGFloat(installed) / CGFloat(items.count)
                                )
                        }
                    }
                    .frame(width: 56, height: 5)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Divider().background(IsleTheme.borderSubtle)
                    featureRow(item)
                    if index == items.count - 1 {
                        Spacer().frame(height: 2)
                    }
                }
            }
        }
        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(IsleTheme.borderSubtle, lineWidth: 1.0)
        )
    }

    private func featureRow(_ item: IsleFeatureDescriptor) -> some View {
        let installed = features.isInstalled(item.id)

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(IsleFont.bodyMedium)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .lineLimit(1)
                    if item.isBeta {
                        Text("BETA")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(IsleTheme.shelfAccent, in: Capsule())
                    }
                }
                Text(item.subtitle)
                    .font(IsleFont.label)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            if installed && item.hasDetailPage {
                Button {
                    hub.selectedSettingsSection = .feature(item.id)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IsleTheme.textSecondary)
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(item.title) settings")
            }

            Text(item.runtimeCost.rawValue)
                .font(IsleFont.caption)
                .foregroundStyle(IsleTheme.textTertiary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Button {
                if installed {
                    features.uninstall(item.id)
                } else {
                    features.install(item.id)
                }
                hub.syncAfterFeatureChange()
            } label: {
                Text(installed ? "Uninstall" : "Install")
                    .font(IsleFont.labelSemibold)
                    .foregroundStyle(installed ? IsleTheme.textPrimary : .white)
                    .lineLimit(1)
                    .frame(width: 74, height: 26)
                    .background(
                        installed ? IsleTheme.controlSurface : IsleTheme.shelfAccent,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(installed ? IsleTheme.borderStrong : Color.clear, lineWidth: 0.7)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}

// MARK: - Per-Feature Full Detail Pages

private struct FeatureDetailRouterView: View {
    @ObservedObject var hub: IsleHubState
    let featureID: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let desc = FeatureCatalog.descriptor(for: featureID) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(desc.title)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(IsleTheme.textPrimary)
                            Text(desc.subtitle)
                                .font(IsleFont.body)
                                .foregroundStyle(IsleTheme.textSecondary)
                        }
                        Spacer()
                        Button {
                            hub.features.uninstall(featureID)
                            hub.syncAfterFeatureChange()
                            hub.selectedSettingsSection = .catalog
                        } label: {
                            Text("Uninstall")
                                .font(IsleFont.labelSemibold)
                                .foregroundStyle(IsleTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(IsleTheme.controlSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Divider().background(IsleTheme.borderSubtle)
                }

                switch featureID {
                case "timer-pomodoro":
                    TimerDetailSettingsView(timerDownloads: hub.timerDownloads)
                case "downloads-watcher":
                    DownloadsDetailSettingsView(timerDownloads: hub.timerDownloads)
                case "audio-output-switcher":
                    AudioOutputDetailSettingsView(audioWindow: hub.audioWindow)
                case "mute-microphone":
                    MicMuteDetailSettingsView(audioWindow: hub.audioWindow)
                case "network-usb":
                    NetworkUSBDetailSettingsView(cameraSensors: hub.cameraSensors)
                case "window-layout":
                    WindowLayoutDetailSettingsView(audioWindow: hub.audioWindow)
                case "camera-preview":
                    CameraMirrorDetailSettingsView(cameraSensors: hub.cameraSensors)
                case "homebrew-manager":
                    HomebrewDetailSettingsView(homebrew: hub.homebrew)
                case "env-manager":
                    EnvManagerDetailSettingsView(envManager: hub.envManager)
                case "port-manager":
                    PortProcessDetailSettingsView(portProcess: hub.portProcess)
                case "disks-monitor":
                    DisksDetailSettingsView(devTools: hub.devTools)
                case "quit-apps":
                    QuitAppsDetailSettingsView(devTools: hub.devTools)
                case "screen-ocr":
                    ScreenOCRDetailSettingsView(devTools: hub.devTools)
                case "scratchpad":
                    ScratchpadDetailSettingsView(devTools: hub.devTools)
                case "fan-controller":
                    FanDetailSettingsView(fanController: hub.fanController)
                case "cleaner":
                    CleanerDetailSettingsView(cleaner: hub.cleaner)
                case "clipboard":
                    ClipboardDetailSettingsView(clipboard: hub.clipboard)
                case "keyboard-clean":
                    CleanModeDetailSettingsView(keyboardClean: hub.keyboardClean)
                case "quick-shortcuts":
                    QuickShortcutsDetailSettingsView(shortcuts: hub.shortcuts)
                case "hardware-control":
                    HardwareDetailSettingsView(hardware: hub.hardware)
                case "liquid-glass":
                    LiquidGlassDetailSettingsView(hub: hub)
                case "file-shelf":
                    FileShelfDetailSettingsView(fileShelf: hub.fileShelf)
                default:
                    GenericFeatureDetailView(hub: hub, featureID: featureID)
                }
            }
            .padding(24)
        }
    }
}

private struct FanDetailSettingsView: View {
    @ObservedObject var fanController: FanControllerModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Thermal Safety Guardrail")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text("Automatically reverts manual fans to Auto if SoC/CPU hits ≥ 88°C, on Sleep, or on Quit.")
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                Spacer()
                if let temp = fanController.cpuTempCelsius {
                    Text(String(format: "%.1f°C", temp))
                        .font(.system(size: 16, weight: .bold).monospacedDigit())
                        .foregroundStyle(temp >= 80 ? IsleTheme.mediaAccent : IsleTheme.clipboardAccent)
                }
                if fanController.hasPendingChanges {
                    Button(fanController.isApplyingSMC ? "Applying..." : "Apply Changes") {
                        fanController.applyStagedChanges()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.shelfAccent)
                    .controlSize(.small)
                    .disabled(fanController.isApplyingSMC)
                }
                Button("All Auto") {
                    fanController.resetAllFansToAuto(allowAdminPrompt: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(IsleTheme.clipboardAccent)
                .controlSize(.small)
                .disabled(fanController.isApplyingSMC)
            }
            .padding(14)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if fanController.isFanlessMac || fanController.fans.isEmpty {
                Text("Fanless Mac detected — passive thermal monitoring is active.")
                    .font(IsleFont.body)
                    .foregroundStyle(IsleTheme.textSecondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                ForEach(fanController.fans) { fan in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(fan.name)
                                .font(IsleFont.title)
                                .foregroundStyle(IsleTheme.textPrimary)
                            Spacer()
                            Text("Now: \(Int(fan.actualRPM.rounded())) RPM • Target: \(Int(fan.targetRPM.rounded())) RPM")
                                .font(IsleFont.valueMono)
                                .foregroundStyle(fan.mode == .manual ? IsleTheme.systemAccent : IsleTheme.shelfSecondary)
                            Button(fan.mode == .auto ? "Auto" : "Manual") {
                                if fan.mode == .manual {
                                    fanController.stageFanAuto(fanID: fan.id)
                                } else {
                                    fanController.stageManualSpeed(fanID: fan.id, rpm: (fan.minRPM + fan.maxRPM) * 0.55)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Slider(
                            value: Binding(
                                get: { fan.mode == .manual ? fan.targetRPM : fan.actualRPM },
                                set: { fanController.stageManualSpeed(fanID: fan.id, rpm: $0) }
                            ),
                            in: fan.minRPM...fan.maxRPM,
                            step: 100
                        )
                        .tint(fan.mode == .manual ? IsleTheme.systemAccent : IsleTheme.shelfAccent)
                    }
                    .padding(14)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if !fanController.statusMessage.isEmpty {
                Text(fanController.statusMessage)
                    .font(IsleFont.label)
                    .foregroundStyle(IsleTheme.systemAccent)
            }
        }
    }
}

private struct CleanerDetailSettingsView: View {
    @ObservedObject var cleaner: CleanerModule

    var body: some View {
        let totalBytes = cleaner.candidates.reduce(UInt64(0)) { $0 + $1.byteSize }
        let freeText = ByteCountFormatter.string(fromByteCount: Int64(cleaner.diskFreeBytes), countStyle: .file)
        let totalCacheText = ByteCountFormatter.string(fromByteCount: Int64(cleaner.totalCacheBytes), countStyle: .file)
        let selectedCacheText = ByteCountFormatter.string(fromByteCount: Int64(cleaner.selectedCacheBytes), countStyle: .file)

        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Non-Critical Dev & macOS Caches")
                            .font(IsleFont.title)
                            .foregroundStyle(IsleTheme.textPrimary)
                        Text("Rebuildable caches only (Trash-only recovery). Free space: \(freeText)")
                            .font(IsleFont.caption)
                            .foregroundStyle(IsleTheme.textSecondary)
                    }
                    Spacer()
                    Button(cleaner.isScanningCaches ? "Scanning..." : "Scan Non-Critical") {
                        cleaner.scanNonCriticalCaches()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.cleanerAccent)
                    .disabled(cleaner.isScanningCaches)

                    if cleaner.selectedCacheCount > 0 && cleaner.selectedCacheBytes > 0 {
                        Button("Move Selected to Trash (\(selectedCacheText))") {
                            cleaner.moveSelectedCachesToTrash()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(IsleTheme.mediaAccent)
                        .disabled(cleaner.isScanningCaches)
                    }
                }

                HStack(spacing: 8) {
                    Text(cleaner.cacheStatusMessage.isEmpty ? "Found \(totalCacheText)" : cleaner.cacheStatusMessage)
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.cleanerAccent)
                    Spacer()
                    Button("Safe Defaults") { cleaner.applySafeDefaults() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(cleaner.selectedCacheCount == cleaner.cacheItems.count ? "Deselect All" : "Select All") {
                        let allSelected = cleaner.selectedCacheCount == cleaner.cacheItems.count
                        cleaner.setAllCachesSelected(!allSelected)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                VStack(spacing: 6) {
                    ForEach(cleaner.cacheItems) { item in
                        Button {
                            cleaner.toggleCacheSelection(id: item.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.isSelected ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(item.isSelected ? IsleTheme.cleanerAccent : IsleTheme.textTertiary)
                                Text(item.category)
                                    .font(IsleFont.micro)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(item.isSelected ? IsleTheme.cleanerAccent : IsleTheme.controlSurface, in: Capsule())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(IsleFont.labelSemibold)
                                        .foregroundStyle(IsleTheme.textPrimary)
                                    Text("\(item.detail) • \(item.resolvedPaths.joined(separator: ", "))")
                                        .font(IsleFont.caption)
                                        .foregroundStyle(IsleTheme.textTertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                    .font(IsleFont.valueMono)
                                    .foregroundStyle(IsleTheme.textPrimary)
                            }
                            .padding(10)
                            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Text("Per-App Leftover Scanner (Rust)")
                    .font(IsleFont.title)
                    .foregroundStyle(IsleTheme.textPrimary)

                HStack(spacing: 10) {
                    Picker("Application", selection: $cleaner.selectedApp) {
                        Text("Select an installed app...").tag(Optional<InstalledAppEntry>.none)
                        ForEach(cleaner.installedApps) { app in
                            Text(app.name).tag(Optional(app))
                        }
                    }
                    .frame(maxWidth: 300)

                    Button("Scan Leftovers") { cleaner.scanSelectedApp() }
                        .buttonStyle(.borderedProminent)
                        .tint(IsleTheme.cleanerAccent)
                        .disabled(cleaner.selectedApp == nil)

                    if !cleaner.candidates.isEmpty {
                        Button("Move All to Trash (\(ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)))") {
                            cleaner.moveAllCandidatesToTrash()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(IsleTheme.mediaAccent)
                    }
                }

                if !cleaner.statusMessage.isEmpty {
                    Text(cleaner.statusMessage)
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.cleanerAccent)
                }

                VStack(spacing: 6) {
                    ForEach(cleaner.candidates) { item in
                        HStack {
                            Text(item.category)
                                .font(IsleFont.micro)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(IsleTheme.cleanerAccent, in: Capsule())
                            Text(item.path)
                                .font(IsleFont.label)
                                .foregroundStyle(IsleTheme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                .font(IsleFont.valueMono)
                                .foregroundStyle(IsleTheme.textSecondary)
                        }
                        .padding(10)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
        }
        .onAppear {
            cleaner.refreshDiskSpace()
            cleaner.scanCachesIfNeeded()
        }
    }
}

private struct ClipboardDetailSettingsView: View {
    @ObservedObject var clipboard: ClipboardModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Search clipboard history (Rust FTS5)...", text: $clipboard.searchQuery)
                    .textFieldStyle(.roundedBorder)
                Toggle("Auto CleanURL (Strip UTM)", isOn: $clipboard.cleanURLEnabled)
                    .toggleStyle(.switch)
                Button("Clear All") { clipboard.clearAll() }
                    .buttonStyle(.bordered)
            }

            VStack(spacing: 6) {
                ForEach(clipboard.records) { rec in
                    HStack {
                        Text(rec.content.replacingOccurrences(of: "\n", with: " "))
                            .font(IsleFont.body)
                            .foregroundStyle(IsleTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if let app = rec.sourceApp {
                            Text(app)
                                .font(IsleFont.caption)
                                .foregroundStyle(IsleTheme.textSecondary)
                        }
                        Button("Copy") { clipboard.copyToClipboard(rec) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
    }
}

private struct CleanModeDetailSettingsView: View {
    @ObservedObject var keyboardClean: KeyboardCleanModule
    @State private var duration: Int = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Default Lock Duration:")
                    .font(IsleFont.bodyMedium)
                    .foregroundStyle(IsleTheme.textPrimary)
                Picker("", selection: $duration) {
                    Text("30 seconds").tag(30)
                    Text("60 seconds").tag(60)
                    Text("120 seconds").tag(120)
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
                Spacer()
                Button(keyboardClean.isLocked ? "Unlock Keyboard" : "Start Cleaning Mode") {
                    keyboardClean.toggleLock(durationSeconds: duration)
                }
                .buttonStyle(.borderedProminent)
                .tint(IsleTheme.mediaAccent)
            }
            .padding(14)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text("Safety Unlock Options: (1) Click Unlock in the Dynamic Island, (2) Press Esc 5× within 2 seconds, or (3) Wait for the automatic countdown timer.")
                .font(IsleFont.label)
                .foregroundStyle(IsleTheme.textSecondary)

            if !keyboardClean.statusMessage.isEmpty {
                Text(keyboardClean.statusMessage)
                    .font(IsleFont.label)
                    .foregroundStyle(IsleTheme.systemAccent)
            }
        }
    }
}

private struct QuickShortcutsDetailSettingsView: View {
    @ObservedObject var shortcuts: QuickShortcutsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Do Not Disturb (Apple Shortcut)")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text("Create a Shortcut named \"\(QuickShortcutsModule.dndShortcutName)\" with action \"Set Focus → Toggle Do Not Disturb\" for 1-click toggle.")
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                Spacer()
                Button("Test DND") { shortcuts.toggleDoNotDisturb() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.cleanerAccent)
            }
            .padding(14)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 10) {
                Button("Toggle Dark / Light Mode") { shortcuts.toggleDarkMode() }
                    .buttonStyle(.bordered)
                Button("Lock Screen") { shortcuts.lockScreen() }
                    .buttonStyle(.bordered)
                Button("Screenshot to Clipboard") { shortcuts.captureScreenshotToClipboard() }
                    .buttonStyle(.bordered)
            }
        }
    }
}

private struct HardwareDetailSettingsView: View {
    @ObservedObject var hardware: HardwareControlModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("System Volume (CoreAudio Real-Time): \(hardware.isMuted ? "Muted" : "\(Int((hardware.volume * 100).rounded()))%")")
                    .font(IsleFont.bodyMedium)
                    .foregroundStyle(IsleTheme.textPrimary)
                Slider(value: Binding(get: { hardware.volume }, set: { hardware.setVolume($0) }), in: 0...1)
                    .tint(IsleTheme.mediaAccent)
            }
            .padding(14)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("Display Brightness (DisplayServices): \(hardware.brightnessSupported ? "\(Int((hardware.brightness * 100).rounded()))%" : "Not Supported")")
                    .font(IsleFont.bodyMedium)
                    .foregroundStyle(IsleTheme.textPrimary)
                Slider(value: Binding(get: { hardware.brightness }, set: { hardware.setBrightness($0) }), in: 0...1)
                    .tint(IsleTheme.systemAccent)
                    .disabled(!hardware.brightnessSupported)
            }
            .padding(14)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

private struct LiquidGlassDetailSettingsView: View {
    @ObservedObject var hub: IsleHubState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Enable Liquid Glass Backdrop (WindowServer Blur + Specular Rim)", isOn: $hub.liquidGlassEnabled)
                .toggleStyle(.switch)
                .font(IsleFont.bodyMedium)
                .padding(14)
                .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Toggle("Keep Dynamic Island Pinned Open", isOn: $hub.isPinned)
                .toggleStyle(.switch)
                .font(IsleFont.bodyMedium)
                .padding(14)
                .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

private struct FileShelfDetailSettingsView: View {
    @ObservedObject var fileShelf: FileShelfModule

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Staged Files: \(fileShelf.stagedFiles.count)")
                .font(IsleFont.title)
                .foregroundStyle(IsleTheme.textPrimary)
            HStack {
                Button("Send via AirDrop") { fileShelf.sendViaAirDrop() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.shelfAccent)
                    .disabled(fileShelf.stagedFiles.isEmpty)
                Button("Clear Shelf") { fileShelf.clear() }
                    .buttonStyle(.bordered)
                    .disabled(fileShelf.stagedFiles.isEmpty)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct GenericFeatureDetailView: View {
    let hub: IsleHubState
    let featureID: String

    var body: some View {
        Text("This feature is currently installed and active inside your Dynamic Island.")
            .font(IsleFont.body)
            .foregroundStyle(IsleTheme.textSecondary)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Developer & Vorssaint-Inspired Detail Pages

private struct HomebrewDetailSettingsView: View {
    @ObservedObject var homebrew: HomebrewModule

    var body: some View {
        let q = homebrew.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredFormulae = q.isEmpty ? homebrew.formulae : homebrew.formulae.filter { $0.lowercased().contains(q) }
        let filteredCasks = q.isEmpty ? homebrew.casks : homebrew.casks.filter { $0.lowercased().contains(q) }

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button(homebrew.isBusy ? "Working..." : "Refresh") { homebrew.refresh() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.shelfAccent)
                    .disabled(homebrew.isBusy)

                if !homebrew.outdated.isEmpty {
                    Button("Upgrade All (\(homebrew.outdated.count))") { homebrew.upgradeAll() }
                        .buttonStyle(.borderedProminent)
                        .tint(IsleTheme.clipboardAccent)
                        .disabled(homebrew.isBusy)
                }

                Button("Brew Cleanup") { homebrew.cleanup() }
                    .buttonStyle(.bordered)
                    .disabled(homebrew.isBusy)

                Spacer()
                TextField("Filter packages...", text: $homebrew.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }

            if !homebrew.logOutput.isEmpty {
                Text(homebrew.logOutput)
                    .font(IsleFont.label)
                    .foregroundStyle(IsleTheme.shelfSecondary)
                    .lineLimit(2)
            }

            if !homebrew.outdated.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Outdated Packages (\(homebrew.outdated.count))")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    ForEach(homebrew.outdated) { pkg in
                        HStack {
                            Text(pkg.kind)
                                .font(IsleFont.micro)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(pkg.kind == "Cask" ? IsleTheme.cleanerAccent : IsleTheme.shelfAccent, in: Capsule())
                            Text(pkg.name)
                                .font(IsleFont.bodyMedium)
                                .foregroundStyle(IsleTheme.textPrimary)
                            Spacer()
                            Text("\(pkg.installedVersion) → \(pkg.latestVersion ?? "latest")")
                                .font(IsleFont.valueMono)
                                .foregroundStyle(IsleTheme.systemAccent)
                            Button("Upgrade") { homebrew.upgradePackage(pkg) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(homebrew.isBusy)
                        }
                        .padding(10)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }

            if !filteredFormulae.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Installed Formulae (\(filteredFormulae.count))")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    ForEach(filteredFormulae.prefix(40), id: \.self) { name in
                        HStack {
                            Text(name).font(IsleFont.body).foregroundStyle(IsleTheme.textPrimary)
                            Spacer()
                            Button("Uninstall") { homebrew.uninstallPackage(name: name, isCask: false) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(homebrew.isBusy)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            if !filteredCasks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Installed Casks (\(filteredCasks.count))")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    ForEach(filteredCasks.prefix(40), id: \.self) { name in
                        HStack {
                            Text(name).font(IsleFont.body).foregroundStyle(IsleTheme.textPrimary)
                            Spacer()
                            Button("Uninstall") { homebrew.uninstallPackage(name: name, isCask: true) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(homebrew.isBusy)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .onAppear {
            if homebrew.formulae.isEmpty && !homebrew.isBusy {
                homebrew.refresh()
            }
        }
    }
}

private struct EnvManagerDetailSettingsView: View {
    @ObservedObject var envManager: EnvManagerModule
    @State private var newKey: String = ""
    @State private var newValue: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // File Selector Bar
            HStack(spacing: 8) {
                ForEach(envManager.presetProfiles, id: \.path) { profile in
                    let active = envManager.selectedFilePath == profile.path
                    Button(profile.label) {
                        envManager.selectedFilePath = profile.path
                        envManager.loadSelectedFile()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(active ? IsleTheme.shelfAccent : IsleTheme.controlSurface)
                    .controlSize(.small)
                }

                Button("Open .env File…") { envManager.chooseProjectDotEnvFile() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Spacer()
                Button("Reload") { envManager.loadSelectedFile() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            Text("Active file: \(envManager.selectedFilePath)")
                .font(IsleFont.caption)
                .foregroundStyle(IsleTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            // Add / Update Variable Form
            HStack(spacing: 8) {
                TextField("KEY (e.g. API_BASE_URL)", text: $newKey)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                TextField("Value", text: $newValue)
                    .textFieldStyle(.roundedBorder)
                Button("Save Variable") {
                    envManager.upsertVariable(key: newKey, value: newValue)
                    newKey = ""
                    newValue = ""
                }
                .buttonStyle(.borderedProminent)
                .tint(IsleTheme.clipboardAccent)
                .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            HStack {
                TextField("Filter variables...", text: $envManager.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                Spacer()
                if !envManager.statusMessage.isEmpty {
                    Text(envManager.statusMessage)
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.shelfSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            // Variable Rows
            VStack(spacing: 6) {
                ForEach(envManager.filteredEntries) { entry in
                    let isRevealed = envManager.revealedKeys.contains(entry.key)
                    HStack(spacing: 10) {
                        Text(entry.key)
                            .font(IsleFont.valueMono)
                            .foregroundStyle(IsleTheme.textPrimary)
                            .lineLimit(1)
                            .frame(width: 190, alignment: .leading)

                        Text(entry.isSecret && !isRevealed ? "••••••••••••" : entry.value)
                            .font(IsleFont.label)
                            .foregroundStyle(entry.isSecret && !isRevealed ? IsleTheme.textTertiary : IsleTheme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()

                        if entry.isManaged {
                            Text("Isle")
                                .font(IsleFont.micro)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(IsleTheme.shelfAccent, in: Capsule())
                        }

                        if entry.isSecret {
                            Button {
                                envManager.toggleReveal(entry.key)
                            } label: {
                                Image(systemName: isRevealed ? "eye.slash" : "eye")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button("Copy") { envManager.copyValue(entry) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                        if entry.isManaged {
                            Button {
                                envManager.deleteVariable(entry)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(IsleTheme.mediaAccent)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }

            Text("Safe editing: Isle only writes inside `# >>> isle-env >>>` blocks for shell profiles (leaving your scripts untouched) and keeps a `.isle.bak` backup before every write.")
                .font(IsleFont.caption)
                .foregroundStyle(IsleTheme.textTertiary)
        }
        .onAppear { envManager.loadSelectedFile() }
    }
}

private struct PortProcessDetailSettingsView: View {
    @ObservedObject var portProcess: PortProcessModule
    @State private var mode: Int = 0 // 0 = Ports, 1 = Processes

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Picker("", selection: $mode) {
                    Text("Listening Ports (\(portProcess.ports.count))").tag(0)
                    Text("Processes").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 280)

                TextField("Filter port, name, or PID...", text: $portProcess.searchQuery)
                    .textFieldStyle(.roundedBorder)

                Button("Refresh") { portProcess.refresh() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.shelfAccent)
            }

            if !portProcess.statusMessage.isEmpty {
                Text(portProcess.statusMessage)
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.shelfSecondary)
            }

            if mode == 0 {
                VStack(spacing: 6) {
                    ForEach(portProcess.filteredPorts) { entry in
                        HStack(spacing: 10) {
                            Text(":\(entry.port)")
                                .font(IsleFont.valueMono)
                                .foregroundStyle(IsleTheme.clipboardAccent)
                                .frame(width: 64, alignment: .leading)
                            Text(entry.processName)
                                .font(IsleFont.bodyMedium)
                                .foregroundStyle(IsleTheme.textPrimary)
                            Text("PID \(entry.pid)")
                                .font(IsleFont.caption)
                                .foregroundStyle(IsleTheme.textSecondary)
                            Spacer()
                            Button("Kill") { portProcess.terminate(pid: entry.pid, force: false) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Button("Force") { portProcess.terminate(pid: entry.pid, force: true) }
                                .buttonStyle(.borderedProminent)
                                .tint(IsleTheme.mediaAccent)
                                .controlSize(.small)
                        }
                        .padding(10)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            } else {
                VStack(spacing: 6) {
                    ForEach(portProcess.filteredProcesses) { proc in
                        HStack(spacing: 10) {
                            Text(proc.name)
                                .font(IsleFont.bodyMedium)
                                .foregroundStyle(IsleTheme.textPrimary)
                                .lineLimit(1)
                            Text("PID \(proc.id)")
                                .font(IsleFont.caption)
                                .foregroundStyle(IsleTheme.textSecondary)
                            Spacer()
                            Text(String(format: "%.1f%% CPU • %.0f MB", proc.cpuPercent, proc.memoryMB))
                                .font(IsleFont.valueMono)
                                .foregroundStyle(IsleTheme.textSecondary)
                            Button("Quit") { portProcess.terminate(pid: proc.id, force: false) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Button("Force") { portProcess.terminate(pid: proc.id, force: true) }
                                .buttonStyle(.borderedProminent)
                                .tint(IsleTheme.mediaAccent)
                                .controlSize(.small)
                        }
                        .padding(10)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
        }
        .onAppear { portProcess.refresh() }
    }
}

private struct DisksDetailSettingsView: View {
    @ObservedObject var devTools: DevToolsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mounted Volumes")
                    .font(IsleFont.title)
                    .foregroundStyle(IsleTheme.textPrimary)
                Spacer()
                Button("Refresh") { devTools.refreshVolumes() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            ForEach(devTools.volumes) { vol in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: vol.isExternal ? "externaldrive.fill" : "internaldrive.fill")
                            .foregroundStyle(vol.isExternal ? IsleTheme.systemAccent : IsleTheme.shelfAccent)
                        Text(vol.name)
                            .font(IsleFont.bodyMedium)
                            .foregroundStyle(IsleTheme.textPrimary)
                        Spacer()
                        Text("\(ByteCountFormatter.string(fromByteCount: vol.availableBytes, countStyle: .file)) free of \(ByteCountFormatter.string(fromByteCount: vol.totalBytes, countStyle: .file))")
                            .font(IsleFont.valueMono)
                            .foregroundStyle(IsleTheme.textSecondary)
                        if vol.isExternal {
                            Button("Eject") { devTools.ejectVolume(at: vol.path) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(IsleTheme.controlSurface)
                            Capsule()
                                .fill(vol.usedFraction > 0.9 ? IsleTheme.mediaAccent : IsleTheme.shelfAccent)
                                .frame(width: max(6, geo.size.width * CGFloat(vol.usedFraction)))
                        }
                    }
                    .frame(height: 6)
                }
                .padding(14)
                .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
        .onAppear { devTools.refreshVolumes() }
    }
}

private struct QuitAppsDetailSettingsView: View {
    @ObservedObject var devTools: DevToolsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button("Refresh List") { devTools.refreshRunningApps() }
                    .buttonStyle(.bordered)
                Button("Quit Others (Keep Front App)") { devTools.quitOtherApps() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.systemAccent)
                Button("Quit All Listed") { devTools.quitAllApps() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.mediaAccent)
            }

            VStack(spacing: 6) {
                ForEach(devTools.runningApps) { app in
                    HStack {
                        Text(app.name)
                            .font(IsleFont.bodyMedium)
                            .foregroundStyle(IsleTheme.textPrimary)
                        if app.isFrontmost {
                            Text("Front")
                                .font(IsleFont.micro)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(IsleTheme.shelfAccent, in: Capsule())
                        }
                        Spacer()
                        Text(app.bundleID)
                            .font(IsleFont.caption)
                            .foregroundStyle(IsleTheme.textTertiary)
                        Button("Quit") { devTools.quitApp(pid: app.id) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
        .onAppear { devTools.refreshRunningApps() }
    }
}

private struct ScreenOCRDetailSettingsView: View {
    @ObservedObject var devTools: DevToolsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Capture Text or QR from Screen") {
                    devTools.captureAndRecognizeText()
                }
                .buttonStyle(.borderedProminent)
                .tint(IsleTheme.clipboardAccent)

                if !devTools.statusMessage.isEmpty {
                    Text(devTools.statusMessage)
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                }
            }

            if !devTools.lastOCRResult.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Last Extracted Text")
                        .font(IsleFont.labelSemibold)
                        .foregroundStyle(IsleTheme.textSecondary)
                    Text(devTools.lastOCRResult)
                        .font(IsleFont.body)
                        .foregroundStyle(IsleTheme.textPrimary)
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }
}

private struct ScratchpadDetailSettingsView: View {
    @ObservedObject var devTools: DevToolsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Auto-saved locally (`0600` private permissions)")
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textSecondary)
                Spacer()
                Button("Copy All") {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(devTools.scratchpadText, forType: .string)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Clear") { devTools.scratchpadText = "" }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            TextEditor(text: $devTools.scratchpadText)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 340)
                .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(IsleTheme.borderSubtle, lineWidth: 1.0)
                )
        }
    }
}

// MARK: - Additional Vorssaint Feature Detail Pages

private struct TimerDetailSettingsView: View {
    @ObservedObject var timerDownloads: TimerAndDownloadsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Countdown / Pomodoro Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Focus Timer (Live in Dynamic Island)")
                            .font(IsleFont.title)
                            .foregroundStyle(IsleTheme.textPrimary)
                        Text(TimerFormatter.format(seconds: timerDownloads.timerRemainingSeconds))
                            .font(.system(size: 32, weight: .bold).monospacedDigit())
                            .foregroundStyle(timerDownloads.timerActive ? IsleTheme.systemAccent : IsleTheme.textPrimary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Button(timerDownloads.timerActive ? "Pause" : "Start") {
                            if timerDownloads.timerActive {
                                timerDownloads.pauseTimer()
                            } else {
                                timerDownloads.resumeTimer()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(IsleTheme.systemAccent)

                        Button("Reset") { timerDownloads.stopTimer() }
                            .buttonStyle(.bordered)
                    }
                }

                HStack(spacing: 8) {
                    ForEach([("5m Break", 5), ("15m Sprint", 15), ("25m Pomodoro", 25), ("45m Deep Work", 45)], id: \.1) { label, mins in
                        Button(label) {
                            timerDownloads.startTimer(minutes: mins, label: label)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(16)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Stopwatch Card
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stopwatch")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text(TimerFormatter.format(seconds: timerDownloads.stopwatchElapsedSeconds))
                        .font(.system(size: 24, weight: .semibold).monospacedDigit())
                        .foregroundStyle(IsleTheme.shelfSecondary)
                }
                Spacer()
                Button(timerDownloads.stopwatchActive ? "Pause" : "Start Stopwatch") {
                    timerDownloads.toggleStopwatch()
                }
                .buttonStyle(.borderedProminent)
                .tint(IsleTheme.shelfAccent)

                Button("Reset") { timerDownloads.stopStopwatch() }
                    .buttonStyle(.bordered)
            }
            .padding(16)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

private struct DownloadsDetailSettingsView: View {
    @ObservedObject var timerDownloads: TimerAndDownloadsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent files in ~/Downloads")
                    .font(IsleFont.title)
                    .foregroundStyle(IsleTheme.textPrimary)
                Spacer()
                Button("Refresh") { timerDownloads.refreshDownloads() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            VStack(spacing: 6) {
                ForEach(timerDownloads.recentDownloads) { item in
                    HStack(spacing: 10) {
                        Image(systemName: IsleTheme.fileIcon(for: item.url))
                            .foregroundStyle(IsleTheme.shelfSecondary)
                        Text(item.name)
                            .font(IsleFont.body)
                            .foregroundStyle(IsleTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file))
                            .font(IsleFont.valueMono)
                            .foregroundStyle(IsleTheme.textSecondary)
                        Button("Finder") { timerDownloads.revealInFinder(item.url) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("AirDrop") { timerDownloads.airDropFile(item.url) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button { timerDownloads.trashDownload(item.url) } label: {
                            Image(systemName: "trash").foregroundStyle(IsleTheme.mediaAccent)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
        .onAppear { timerDownloads.refreshDownloads() }
    }
}

private struct AudioOutputDetailSettingsView: View {
    @ObservedObject var audioWindow: AudioAndWindowModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Cycle Next Output") { audioWindow.cycleNextOutputDevice() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.shelfAccent)
                Button("Refresh Devices") { audioWindow.refreshAudioDevices() }
                    .buttonStyle(.bordered)
            }

            VStack(spacing: 6) {
                ForEach(audioWindow.outputDevices) { dev in
                    HStack {
                        Image(systemName: dev.isDefault ? "speaker.wave.2.fill" : "speaker.wave.2")
                            .foregroundStyle(dev.isDefault ? IsleTheme.clipboardAccent : IsleTheme.textSecondary)
                        Text(dev.name)
                            .font(IsleFont.bodyMedium)
                            .foregroundStyle(IsleTheme.textPrimary)
                        Spacer()
                        if dev.isDefault {
                            Text("Active")
                                .font(IsleFont.micro)
                                .foregroundStyle(IsleTheme.islandBase)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(IsleTheme.clipboardAccent, in: Capsule())
                        } else {
                            Button("Select") { audioWindow.selectOutputDevice(dev.id) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
        .onAppear { audioWindow.refreshAudioDevices() }
    }
}

private struct MicMuteDetailSettingsView: View {
    @ObservedObject var audioWindow: AudioAndWindowModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: audioWindow.isMicMuted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(audioWindow.isMicMuted ? IsleTheme.mediaAccent : IsleTheme.clipboardAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(audioWindow.isMicMuted ? "Microphone is Muted" : "Microphone is Live")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text("Controls the macOS default input device globally across Zoom, Meet, and Discord.")
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                Spacer()
                Button(audioWindow.isMicMuted ? "Unmute Mic" : "Mute Mic") {
                    audioWindow.toggleMicMute()
                }
                .buttonStyle(.borderedProminent)
                .tint(audioWindow.isMicMuted ? IsleTheme.clipboardAccent : IsleTheme.mediaAccent)
            }
            .padding(14)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if !audioWindow.statusMessage.isEmpty {
                Text(audioWindow.statusMessage)
                    .font(IsleFont.label)
                    .foregroundStyle(IsleTheme.systemAccent)
            }
        }
        .onAppear { audioWindow.refreshMicMuteState() }
    }
}

private struct NetworkUSBDetailSettingsView: View {
    @ObservedObject var cameraSensors: CameraAndSensorsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Download")
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.textSecondary)
                    Text(NetworkSpeedFormatter.format(bytesPerSecond: cameraSensors.downloadBytesPerSec))
                        .font(.system(size: 18, weight: .bold).monospacedDigit())
                        .foregroundStyle(IsleTheme.clipboardAccent)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Upload")
                        .font(IsleFont.caption)
                        .foregroundStyle(IsleTheme.textSecondary)
                    Text(NetworkSpeedFormatter.format(bytesPerSecond: cameraSensors.uploadBytesPerSec))
                        .font(.system(size: 18, weight: .bold).monospacedDigit())
                        .foregroundStyle(IsleTheme.shelfSecondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                Button("Sample Now") { cameraSensors.sampleNetworkAndUSB() }
                    .buttonStyle(.borderedProminent)
                    .tint(IsleTheme.shelfAccent)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Connected USB Peripherals (\(cameraSensors.usbDevices.count))")
                    .font(IsleFont.title)
                    .foregroundStyle(IsleTheme.textPrimary)
                if cameraSensors.usbDevices.isEmpty {
                    Text("No external USB peripherals detected.")
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                } else {
                    ForEach(cameraSensors.usbDevices) { dev in
                        HStack {
                            Image(systemName: "cable.connector").foregroundStyle(IsleTheme.shelfSecondary)
                            Text(dev.name).font(IsleFont.body).foregroundStyle(IsleTheme.textPrimary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
        }
        .onAppear { cameraSensors.sampleNetworkAndUSB() }
    }
}

private struct WindowLayoutDetailSettingsView: View {
    @ObservedObject var audioWindow: AudioAndWindowModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Quick Window Snap Presets (applies to the active non-Isle window via Accessibility)")
                .font(IsleFont.label)
                .foregroundStyle(IsleTheme.textSecondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(WindowSnapPreset.allCases) { preset in
                    Button {
                        audioWindow.snapFrontmostWindow(preset)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: preset.icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(IsleTheme.shelfAccent)
                            Text(preset.rawValue)
                                .font(IsleFont.labelSemibold)
                                .foregroundStyle(IsleTheme.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(IsleTheme.borderSubtle, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !audioWindow.statusMessage.isEmpty {
                Text(audioWindow.statusMessage)
                    .font(IsleFont.label)
                    .foregroundStyle(IsleTheme.systemAccent)
            }
        }
    }
}

private struct CameraMirrorDetailSettingsView: View {
    @ObservedObject var cameraSensors: CameraAndSensorsModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Floating Camera Mirror")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)
                    Text("Quickly check framing before a call. Camera turns off immediately when you close the mirror.")
                        .font(IsleFont.label)
                        .foregroundStyle(IsleTheme.textSecondary)
                }
                Spacer()
                Button(cameraSensors.isMirrorOpen ? "Close Mirror" : "Open Camera Mirror") {
                    cameraSensors.toggleCameraMirror()
                }
                .buttonStyle(.borderedProminent)
                .tint(cameraSensors.isMirrorOpen ? IsleTheme.mediaAccent : IsleTheme.shelfAccent)
            }
            .padding(14)
            .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if !cameraSensors.cameraStatusMessage.isEmpty {
                Text(cameraSensors.cameraStatusMessage)
                    .font(IsleFont.label)
                    .foregroundStyle(IsleTheme.systemAccent)
            }
        }
    }
}

// MARK: - Floating Menu Customizer Page

private struct FloatingMenuSettingsView: View {
    @ObservedObject var satellites: SatelliteLayoutStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Floating Menu")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(IsleTheme.textPrimary)
                        Text("Customize which shortcut buttons float on the Left and Right outside the Dynamic Island (up to \(SatelliteLayoutStore.maxPerSide) per side).")
                            .font(IsleFont.body)
                            .foregroundStyle(IsleTheme.textSecondary)
                    }
                    Spacer()
                    Button("Reset Defaults") {
                        satellites.resetToDefaults()
                    }
                    .buttonStyle(.bordered)
                }

                Toggle("Show Floating Shortcut Buttons Outside Dynamic Island", isOn: $satellites.showFloatingMenu)
                    .toggleStyle(.switch)
                    .font(IsleFont.bodyMedium)
                    .padding(14)
                    .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Active Left & Right Side Columns
                HStack(alignment: .top, spacing: 14) {
                    sideEditorColumn(side: .left, actions: satellites.leftActions)
                    sideEditorColumn(side: .right, actions: satellites.rightActions)
                }
                .opacity(satellites.showFloatingMenu ? 1.0 : 0.45)

                // Available Actions Palette
                VStack(alignment: .leading, spacing: 10) {
                    Text("Available Shortcuts (\(satellites.unassignedActions.count))")
                        .font(IsleFont.title)
                        .foregroundStyle(IsleTheme.textPrimary)

                    if satellites.unassignedActions.isEmpty {
                        Text("All shortcuts are currently assigned.")
                            .font(IsleFont.label)
                            .foregroundStyle(IsleTheme.textSecondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(satellites.unassignedActions) { action in
                                HStack(spacing: 10) {
                                    Image(systemName: action.defaultIcon)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(IsleTheme.shelfSecondary)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(action.title)
                                            .font(IsleFont.bodyMedium)
                                            .foregroundStyle(IsleTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("Label: \(action.shortLabel)")
                                            .font(IsleFont.caption)
                                            .foregroundStyle(IsleTheme.textTertiary)
                                    }
                                    Spacer()
                                    Button("+ Left") { satellites.add(action, to: .left) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .disabled(satellites.leftActions.count >= SatelliteLayoutStore.maxPerSide)
                                    Button("+ Right") { satellites.add(action, to: .right) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .disabled(satellites.rightActions.count >= SatelliteLayoutStore.maxPerSide)
                                }
                                .padding(10)
                                .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(IsleTheme.borderSubtle, lineWidth: 0.8))
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func sideEditorColumn(side: SatelliteSide, actions: [SatelliteAction]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(side.rawValue) Side")
                    .font(IsleFont.title)
                    .foregroundStyle(IsleTheme.textPrimary)
                Spacer()
                Text("\(actions.count)/\(SatelliteLayoutStore.maxPerSide)")
                    .font(IsleFont.valueMono)
                    .foregroundStyle(IsleTheme.textSecondary)
            }

            if actions.isEmpty {
                Text("No buttons on \(side.rawValue.lowercased()) side. Add one below.")
                    .font(IsleFont.caption)
                    .foregroundStyle(IsleTheme.textTertiary)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(Array(actions.enumerated()), id: \.element.id) { idx, action in
                    HStack(spacing: 8) {
                        Image(systemName: action.defaultIcon)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(IsleTheme.shelfAccent)
                            .frame(width: 18)
                        Text(action.title)
                            .font(IsleFont.labelSemibold)
                            .foregroundStyle(IsleTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Button { satellites.moveUp(action, in: side) } label: {
                            Image(systemName: "chevron.up").font(.system(size: 10))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(idx == 0)

                        Button { satellites.moveDown(action, in: side) } label: {
                            Image(systemName: "chevron.down").font(.system(size: 10))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(idx == actions.count - 1)

                        Button { satellites.swapSide(action) } label: {
                            Image(systemName: "arrow.left.arrow.right").font(.system(size: 10))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Move to \(side == .left ? "Right" : "Left") side")

                        Button { satellites.remove(action) } label: {
                            Image(systemName: "xmark").font(.system(size: 10)).foregroundStyle(IsleTheme.mediaAccent)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(IsleTheme.controlSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(IsleTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(IsleTheme.borderSubtle, lineWidth: 1.0))
    }
}
