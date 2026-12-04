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
    public let registry: ModuleRegistry
    public let bus: IslandEventBus
    public let nowPlaying: NowPlayingModule
    public let fileShelf: FileShelfModule
    public let clipboard: ClipboardModule
    public let cleaner: CleanerModule
    public let monitor: SystemMonitorModule

    @Published public var activeTab: IslandTab = .media

    public init(registry: ModuleRegistry, bus: IslandEventBus) {
        self.registry = registry
        self.bus = bus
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

        // Enable default core modules on launch
        registry.setEnabled(true, for: nowPlaying.id)
        registry.setEnabled(true, for: fileShelf.id)
        registry.setEnabled(true, for: clipboard.id)
        registry.setEnabled(true, for: cleaner.id)
        registry.setEnabled(true, for: monitor.id)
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

    @State private var isDropTargeted = false

    public init(hub: IsleHubState) {
        self.hub = hub
        self.bus = hub.bus
        self.nowPlaying = hub.nowPlaying
        self.fileShelf = hub.fileShelf
        self.clipboard = hub.clipboard
        self.cleaner = hub.cleaner
        self.monitor = hub.monitor
    }

    public var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.black.opacity(0.95))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(
                                isDropTargeted ? Color.cyan : Color.white.opacity(0.14),
                                lineWidth: isDropTargeted ? 1.5 : 0.75
                            )
                    )
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 6)

                content
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .frame(width: panelSize.width, height: panelSize.height)
            .contentShape(Rectangle())
            .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                handleFileDrop(providers)
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.78), value: bus.mode)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var cornerRadius: CGFloat {
        switch bus.mode {
        case .expanded: return 22
        default: return 16
        }
    }

    private var panelSize: CGSize {
        switch bus.mode {
        case .collapsed: return CGSize(width: 210, height: 32)
        case .compact: return CGSize(width: 290, height: 34)
        case .hud: return CGSize(width: 280, height: 42)
        case .expanded: return CGSize(width: 480, height: 248)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch bus.mode {
        case .collapsed:
            HStack(spacing: 8) {
                Circle()
                    .fill(monitor.keepAwakeActive ? Color.orange : Color.cyan)
                    .frame(width: 6, height: 6)
                Text("Isle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("\(monitor.batteryPercent)%")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
            }
            .onTapGesture { bus.setExpanded(true) }

        case let .compact(label):
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.cyan)
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Text("\(monitor.batteryPercent)%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .onTapGesture { bus.setExpanded(true) }

        case let .hud(title, level):
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.cyan)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 82, alignment: .leading)
                ProgressView(value: level)
                    .tint(.cyan)
            }

        case .expanded:
            VStack(spacing: 10) {
                headerTabs
                Divider().background(Color.white.opacity(0.12))
                tabBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var headerTabs: some View {
        HStack(spacing: 6) {
            ForEach(IslandTab.allCases) { tab in
                let active = hub.activeTab == tab
                Button {
                    hub.activeTab = tab
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tab.icon).font(.system(size: 10))
                        Text(tab.rawValue).font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(active ? .black : .white.opacity(0.8))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        active ? Color.white : Color.white.opacity(0.1),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button {
                bus.setExpanded(false)
            } label: {
                Image(systemName: "chevron.up.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .help("Collapse Isle")
        }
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

    private var mediaTabView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 48, height: 48)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(nowPlaying.trackTitle.isEmpty ? "Nothing Playing" : nowPlaying.trackTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(nowPlaying.artist.isEmpty ? "Open Spotify or Apple Music" : "\(nowPlaying.artist) • \(nowPlaying.sourceApp)")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
                Spacer()
                HStack(spacing: 10) {
                    Button { nowPlaying.previousTrack() } label: {
                        Image(systemName: "backward.fill").foregroundStyle(.white)
                    }.buttonStyle(.plain)
                    Button { nowPlaying.playPause() } label: {
                        Image(systemName: nowPlaying.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(.white)
                    }.buttonStyle(.plain)
                    Button { nowPlaying.nextTrack() } label: {
                        Image(systemName: "forward.fill").foregroundStyle(.white)
                    }.buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                Slider(value: Binding(
                    get: { nowPlaying.volumeLevel },
                    set: { nowPlaying.setSystemVolume($0) }
                ), in: 0...1)
                .tint(.cyan)
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private var shelfTabView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if fileShelf.stagedFiles.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 20))
                        .foregroundStyle(.cyan.opacity(0.85))
                    Text("Drag & drop files onto the Isle notch")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Park files temporarily or share immediately via AirDrop")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(fileShelf.stagedFiles, id: \.self) { url in
                            HStack(spacing: 6) {
                                Image(systemName: "doc.fill").foregroundStyle(.cyan)
                                Text(url.lastPathComponent)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Button { fileShelf.remove(url) } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.5))
                                }.buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                HStack {
                    Button("Send via AirDrop") { fileShelf.sendViaAirDrop() }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .controlSize(.small)
                    Button("Clear Shelf") { fileShelf.clear() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }
    }

    private var clipboardTabView: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                TextField("Search clipboard (Rust FTS5)...", text: $clipboard.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                Toggle("Clean URL", isOn: $clipboard.cleanURLEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.8))
                Button("Clear") { clipboard.clearAll() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if clipboard.records.isEmpty {
                        Text("Copy text anywhere — Isle tracks history locally & strips tracking URLs.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                            .padding(.top, 18)
                    } else {
                        ForEach(clipboard.records) { rec in
                            Button {
                                clipboard.copyToClipboard(rec)
                                bus.showHUD(title: "Copied", level: 1.0, durationNanoseconds: 900_000_000)
                            } label: {
                                HStack {
                                    Text(rec.content)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    if let app = rec.sourceApp {
                                        Text(app)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.white.opacity(0.45))
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var cleanerTabView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("App", selection: $cleaner.selectedApp) {
                    Text("Select an app...").tag(Optional<InstalledAppEntry>.none)
                    ForEach(cleaner.installedApps) { app in
                        Text(app.name).tag(Optional(app))
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Button("Scan") { cleaner.scanSelectedApp() }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .controlSize(.small)
                    .disabled(cleaner.selectedApp == nil)

                if !cleaner.candidates.isEmpty {
                    Button("Trash All") { cleaner.moveAllCandidatesToTrash() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                }
            }

            if !cleaner.statusMessage.isEmpty {
                Text(cleaner.statusMessage)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.cyan)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(cleaner.candidates) { item in
                        HStack {
                            Text(item.category)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.cyan)
                                .frame(width: 96, alignment: .leading)
                            Text(URL(fileURLWithPath: item.path).lastPathComponent)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
            }
        }
    }

    private var systemTabView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                statBox(title: "Battery", value: "\(monitor.batteryPercent)%", subtitle: monitor.isCharging ? "Charging" : "On Battery")
                statBox(title: "Memory", value: String(format: "%.1f GB", monitor.memoryUsedGB), subtitle: String(format: "of %.0f GB", monitor.memoryTotalGB))
                statBox(title: "CPU Load", value: String(format: "%.2f", monitor.loadAverage1m), subtitle: "1m avg")
            }

            HStack(spacing: 8) {
                Button {
                    monitor.toggleKeepAwake()
                } label: {
                    Label(
                        monitor.keepAwakeActive ? "Keep Awake: ON" : "Keep Awake: OFF",
                        systemImage: monitor.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(monitor.keepAwakeActive ? .orange : .gray.opacity(0.4))
                .controlSize(.small)

                Button {
                    monitor.pickColorToClipboard()
                } label: {
                    Label(
                        monitor.lastPickedHex ?? "Color Picker",
                        systemImage: "eyedropper"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func statBox(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
            Text(value).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(.white)
            Text(subtitle).font(.system(size: 9.5)).foregroundStyle(.cyan.opacity(0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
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
