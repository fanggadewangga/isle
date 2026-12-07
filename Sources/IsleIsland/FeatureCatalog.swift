import Foundation
import IsleCore

public enum FeatureCategory: String, CaseIterable, Identifiable, Sendable {
    case dynamicIsland = "Dynamic Island"
    case developer = "Developer"
    case sound = "Sound"
    case systemMonitor = "System monitor"
    case windows = "Windows"
    case clipboardAndFiles = "Clipboard and files"
    case tools = "Tools"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .dynamicIsland: return "rectangle.topthird.inset.filled"
        case .developer: return "terminal.fill"
        case .sound: return "speaker.wave.2.fill"
        case .systemMonitor: return "chart.xyaxis.line"
        case .windows: return "macwindow.on.rectangle"
        case .clipboardAndFiles: return "doc.on.clipboard"
        case .tools: return "wrench.and.screwdriver"
        }
    }
}

public enum FeatureRuntimeCost: String, Sendable {
    case nothingAtRest = "Nothing at rest"
    case checksOnInterval = "Checks on an interval"
    case listensToHardware = "Listens to hardware"
    case permissions = "Permissions"
}

public struct IsleFeatureDescriptor: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let category: FeatureCategory
    public let runtimeCost: FeatureRuntimeCost
    public let isBeta: Bool
    public let hasDetailPage: Bool
    public let backedModuleID: String?

    public init(
        id: String,
        title: String,
        subtitle: String,
        category: FeatureCategory,
        runtimeCost: FeatureRuntimeCost,
        isBeta: Bool = false,
        hasDetailPage: Bool = true,
        backedModuleID: String? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.runtimeCost = runtimeCost
        self.isBeta = isBeta
        self.hasDetailPage = hasDetailPage
        self.backedModuleID = backedModuleID
    }
}

public struct StarterBundle: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let icon: String
    public let featureIDs: [String]
}

/// Central catalog of every modular Isle feature and starter bundle.
/// Uninstalling a feature stops its background module immediately (zero CPU/RAM load) while preserving user data.
public enum FeatureCatalog {
    public static let allFeatures: [IsleFeatureDescriptor] = [
        // Dynamic Island
        IsleFeatureDescriptor(
            id: "now-playing",
            title: "Now Playing",
            subtitle: "Control Spotify and Apple Music directly from the notch",
            category: .dynamicIsland,
            runtimeCost: .checksOnInterval,
            backedModuleID: "now-playing"
        ),
        IsleFeatureDescriptor(
            id: "hardware-control",
            title: "Volume & Brightness HUD",
            subtitle: "Reactive CoreAudio volume and display brightness sliders synced with keyboard keys",
            category: .dynamicIsland,
            runtimeCost: .listensToHardware,
            backedModuleID: "hardware-control"
        ),
        IsleFeatureDescriptor(
            id: "liquid-glass",
            title: "Liquid Glass Appearance",
            subtitle: "Translucent WindowServer glass surface with specular rim for the expanded island",
            category: .dynamicIsland,
            runtimeCost: .nothingAtRest,
            hasDetailPage: true,
            backedModuleID: nil
        ),
        IsleFeatureDescriptor(
            id: "timer-pomodoro",
            title: "Timer & Stopwatch",
            subtitle: "Focus timers and a live stopwatch displayed right in the Dynamic Island",
            category: .dynamicIsland,
            runtimeCost: .nothingAtRest,
            backedModuleID: "timer-pomodoro"
        ),
        IsleFeatureDescriptor(
            id: "downloads-watcher",
            title: "Downloads",
            subtitle: "See recent files arriving in ~/Downloads with 1-click Reveal, AirDrop, or Trash",
            category: .dynamicIsland,
            runtimeCost: .nothingAtRest,
            backedModuleID: "timer-pomodoro"
        ),

        // Sound
        IsleFeatureDescriptor(
            id: "audio-output-switcher",
            title: "Output Switcher",
            subtitle: "Switch or cycle sound output devices (Speakers, AirPods, HDMI) in one click",
            category: .sound,
            runtimeCost: .nothingAtRest,
            backedModuleID: "audio-window-tools"
        ),
        IsleFeatureDescriptor(
            id: "mute-microphone",
            title: "Mute Microphone",
            subtitle: "Mute or unmute your default system microphone from anywhere with HUD feedback",
            category: .sound,
            runtimeCost: .nothingAtRest,
            backedModuleID: "audio-window-tools"
        ),

        // Developer
        IsleFeatureDescriptor(
            id: "homebrew-manager",
            title: "Homebrew",
            subtitle: "Keep Homebrew formulae & casks up to date, upgrade packages, and run cleanup",
            category: .developer,
            runtimeCost: .nothingAtRest,
            backedModuleID: "homebrew-manager"
        ),
        IsleFeatureDescriptor(
            id: "env-manager",
            title: "Environment Variables",
            subtitle: "Safely manage ~/.zshrc, ~/.zshenv, or project .env variables with automatic secret masking",
            category: .developer,
            runtimeCost: .nothingAtRest,
            backedModuleID: "env-manager"
        ),
        IsleFeatureDescriptor(
            id: "port-manager",
            title: "Port Manager & Kill Process",
            subtitle: "View active listening TCP ports and processes, and terminate stuck dev servers in 1 click",
            category: .developer,
            runtimeCost: .nothingAtRest,
            isBeta: true,
            backedModuleID: "port-manager"
        ),

        // System monitor
        IsleFeatureDescriptor(
            id: "system-monitor",
            title: "Battery, Memory & CPU",
            subtitle: "Live battery, RAM usage, and CPU load telemetry in the notch",
            category: .systemMonitor,
            runtimeCost: .checksOnInterval,
            backedModuleID: "system-monitor"
        ),
        IsleFeatureDescriptor(
            id: "disks-monitor",
            title: "Disks",
            subtitle: "Inspect internal & external volume usage and safely eject mounted drives",
            category: .systemMonitor,
            runtimeCost: .nothingAtRest,
            backedModuleID: "dev-tools"
        ),
        IsleFeatureDescriptor(
            id: "network-usb",
            title: "Network & USB Devices",
            subtitle: "Check live download/upload speed and connected external USB peripherals",
            category: .systemMonitor,
            runtimeCost: .nothingAtRest,
            backedModuleID: "network-usb-camera"
        ),

        // Windows
        IsleFeatureDescriptor(
            id: "window-layout",
            title: "Window Layout",
            subtitle: "Snap the active window to Left Half, Right Half, Maximize, Center, Top, or Bottom",
            category: .windows,
            runtimeCost: .permissions,
            backedModuleID: "audio-window-tools"
        ),
        IsleFeatureDescriptor(
            id: "fan-controller",
            title: "Fan Control",
            subtitle: "Control Left & Right Mac fans manually or Auto with 88°C thermal fail-safe",
            category: .systemMonitor,
            runtimeCost: .checksOnInterval,
            isBeta: true,
            backedModuleID: "fan-controller"
        ),
        IsleFeatureDescriptor(
            id: "keep-awake",
            title: "Keep Awake",
            subtitle: "Prevent your Mac display and system from sleeping on demand",
            category: .systemMonitor,
            runtimeCost: .nothingAtRest,
            hasDetailPage: false,
            backedModuleID: nil
        ),

        // Clipboard and files
        IsleFeatureDescriptor(
            id: "clipboard",
            title: "Clipboard & CleanURL",
            subtitle: "Local Rust SQLite FTS5 history with automatic UTM/tracker stripping",
            category: .clipboardAndFiles,
            runtimeCost: .checksOnInterval,
            backedModuleID: "clipboard"
        ),
        IsleFeatureDescriptor(
            id: "file-shelf",
            title: "File Shelf & AirDrop",
            subtitle: "Drop files onto the notch to stage them across Spaces or send via AirDrop",
            category: .clipboardAndFiles,
            runtimeCost: .nothingAtRest,
            backedModuleID: "file-shelf"
        ),
        IsleFeatureDescriptor(
            id: "paste-plain-text",
            title: "Paste as Plain Text",
            subtitle: "Strip rich formatting (RTF/HTML) from your clipboard in one click",
            category: .clipboardAndFiles,
            runtimeCost: .nothingAtRest,
            hasDetailPage: false,
            backedModuleID: "timer-pomodoro"
        ),

        // Tools
        IsleFeatureDescriptor(
            id: "quick-shortcuts",
            title: "Quick Toggles",
            subtitle: "One-click Do Not Disturb, Dark Mode, Lock Screen, and Screenshot",
            category: .tools,
            runtimeCost: .nothingAtRest,
            backedModuleID: "quick-shortcuts"
        ),
        IsleFeatureDescriptor(
            id: "keyboard-clean",
            title: "Cleaning Mode",
            subtitle: "Lock keyboard input temporarily with 5× Esc & timer fail-safe to wipe your Mac",
            category: .tools,
            runtimeCost: .permissions,
            backedModuleID: "keyboard-clean"
        ),
        IsleFeatureDescriptor(
            id: "cleaner",
            title: "App Leftover Cleaner",
            subtitle: "Scan ~/Library caches safely in Rust and move leftovers to Trash",
            category: .tools,
            runtimeCost: .nothingAtRest,
            backedModuleID: "cleaner"
        ),
        IsleFeatureDescriptor(
            id: "quit-apps",
            title: "Quit Apps",
            subtitle: "List running apps to quit one by one, all at once, or all except the front app",
            category: .tools,
            runtimeCost: .nothingAtRest,
            backedModuleID: "dev-tools"
        ),
        IsleFeatureDescriptor(
            id: "screen-ocr",
            title: "Copy Text from Screen (OCR)",
            subtitle: "Extract text or QR codes from any screen area locally via Apple Vision",
            category: .tools,
            runtimeCost: .permissions,
            backedModuleID: "dev-tools"
        ),
        IsleFeatureDescriptor(
            id: "scratchpad",
            title: "Scratchpad",
            subtitle: "Private local pad for short-lived notes saved automatically on disk",
            category: .tools,
            runtimeCost: .nothingAtRest,
            backedModuleID: "dev-tools"
        ),
        IsleFeatureDescriptor(
            id: "camera-preview",
            title: "Camera Preview",
            subtitle: "Open a floating camera mirror before meetings — camera shuts off immediately on close",
            category: .tools,
            runtimeCost: .permissions,
            backedModuleID: "network-usb-camera"
        ),
        IsleFeatureDescriptor(
            id: "color-picker",
            title: "Color Picker",
            subtitle: "Sample any pixel on screen and copy its HEX code to clipboard",
            category: .tools,
            runtimeCost: .nothingAtRest,
            hasDetailPage: false,
            backedModuleID: nil
        ),
    ]

    public static let starterBundles: [StarterBundle] = [
        StarterBundle(
            id: "essentials",
            title: "Essentials",
            subtitle: "Now Playing, reactive Volume & Brightness, Quick Toggles, and Keep Awake.",
            icon: "star.fill",
            featureIDs: ["now-playing", "hardware-control", "liquid-glass", "system-monitor", "keep-awake", "quick-shortcuts"]
        ),
        StarterBundle(
            id: "creator-dev",
            title: "All-in-One Pro",
            subtitle: "Full suite including File Shelf, Clipboard + CleanURL, Cleaner, Fan Control & Clean Mode.",
            icon: "square.grid.2x2.fill",
            featureIDs: allFeatures.map(\.id)
        ),
        StarterBundle(
            id: "developer",
            title: "Developer",
            subtitle: "Homebrew, Env Variables, Port Manager, Clipboard + CleanURL, Screen OCR, and Fan Control.",
            icon: "terminal.fill",
            featureIDs: [
                "hardware-control", "liquid-glass", "homebrew-manager", "env-manager",
                "port-manager", "clipboard", "screen-ocr", "scratchpad", "fan-controller", "system-monitor",
            ]
        ),
        StarterBundle(
            id: "battery-quiet",
            title: "Battery & Quiet",
            subtitle: "Lean setup with zero polling at rest — File Shelf, Quick Toggles, Cleaning Mode & Keep Awake.",
            icon: "battery.100",
            featureIDs: ["hardware-control", "file-shelf", "quick-shortcuts", "keyboard-clean", "keep-awake", "color-picker"]
        ),
    ]

    public static let defaultInstalledIDs: Set<String> = Set(allFeatures.map(\.id))

    public static func descriptor(for id: String) -> IsleFeatureDescriptor? {
        allFeatures.first { $0.id == id }
    }

    public static func features(in category: FeatureCategory) -> [IsleFeatureDescriptor] {
        allFeatures.filter { $0.category == category }
    }
}

/// Manages installed/uninstalled feature states with UserDefaults persistence
/// and synchronizes directly with `ModuleRegistry` for true zero-load behavior.
@MainActor
public final class FeatureManager: ObservableObject {
    @Published public private(set) var installedIDs: Set<String>

    private let registry: ModuleRegistry
    private let defaults: UserDefaults
    private let storageKey: String

    public init(
        registry: ModuleRegistry,
        defaults: UserDefaults = .standard,
        storageKey: String = "isle.installedFeatures.v1"
    ) {
        self.registry = registry
        self.defaults = defaults
        self.storageKey = storageKey

        if let saved = defaults.stringArray(forKey: storageKey) {
            self.installedIDs = Set(saved)
        } else {
            self.installedIDs = FeatureCatalog.defaultInstalledIDs
        }
    }

    public func isInstalled(_ featureID: String) -> Bool {
        installedIDs.contains(featureID)
    }

    public func installedCount(in category: FeatureCategory) -> Int {
        FeatureCatalog.features(in: category).filter { installedIDs.contains($0.id) }.count
    }

    /// Synchronizes all registered modules with the current `installedIDs` set.
    public func syncRegistry() {
        for feature in FeatureCatalog.allFeatures {
            if let moduleID = feature.backedModuleID {
                registry.setEnabled(installedIDs.contains(feature.id), for: moduleID)
            }
        }
    }

    public func install(_ featureID: String) {
        guard !installedIDs.contains(featureID) else { return }
        installedIDs.insert(featureID)
        persist()
        if let moduleID = FeatureCatalog.descriptor(for: featureID)?.backedModuleID {
            registry.setEnabled(true, for: moduleID)
        }
    }

    public func uninstall(_ featureID: String) {
        guard installedIDs.contains(featureID) else { return }
        installedIDs.remove(featureID)
        persist()
        if let moduleID = FeatureCatalog.descriptor(for: featureID)?.backedModuleID {
            registry.setEnabled(false, for: moduleID)
        }
    }

    public func applyBundle(_ bundle: StarterBundle) {
        installedIDs = Set(bundle.featureIDs)
        persist()
        syncRegistry()
    }

    private func persist() {
        defaults.set(Array(installedIDs).sorted(), forKey: storageKey)
    }
}
