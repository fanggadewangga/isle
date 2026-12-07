import AppKit
import IsleCore
import SwiftUI

public enum SettingsSection: Hashable, Identifiable {
    case catalog
    case feature(String)

    public var id: String {
        switch self {
        case .catalog: return "catalog"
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
        case let .feature(id):
            FeatureDetailRouterView(hub: hub, featureID: id)
        }
    }

    private func iconForFeature(_ id: String) -> String {
        switch id {
        case "now-playing": return "music.note"
        case "hardware-control": return "slider.horizontal.3"
        case "liquid-glass": return "drop.halffull"
        case "system-monitor": return "cpu"
        case "fan-controller": return "fan.fill"
        case "clipboard": return "doc.on.clipboard"
        case "file-shelf": return "tray.and.arrow.down"
        case "quick-shortcuts": return "bolt.fill"
        case "keyboard-clean": return "keyboard"
        case "cleaner": return "sparkles"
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

                    HStack(spacing: 12) {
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
                Button("All Auto") {
                    fanController.resetAllFansToAuto(allowAdminPrompt: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(IsleTheme.clipboardAccent)
                .controlSize(.small)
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
                            Text("\(Int(fan.actualRPM.rounded())) RPM (Range: \(Int(fan.minRPM))–\(Int(fan.maxRPM)))")
                                .font(IsleFont.valueMono)
                                .foregroundStyle(IsleTheme.shelfSecondary)
                            Button(fan.mode == .auto ? "Auto" : "Manual") {
                                if fan.mode == .manual {
                                    fanController.setFanAuto(fanID: fan.id)
                                } else {
                                    fanController.setManualSpeed(fanID: fan.id, rpm: (fan.minRPM + fan.maxRPM) * 0.55)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Slider(
                            value: Binding(
                                get: { fan.mode == .manual ? fan.targetRPM : fan.actualRPM },
                                set: { fanController.setManualSpeed(fanID: fan.id, rpm: $0) }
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
        VStack(alignment: .leading, spacing: 12) {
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
