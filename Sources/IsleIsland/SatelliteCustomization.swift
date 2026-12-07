import Foundation

public enum SatelliteSide: String, CaseIterable, Sendable {
    case left = "Left"
    case right = "Right"
}

/// Every shortcut action that a user can place on the floating buttons outside the Dynamic Island.
public enum SatelliteAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case dnd
    case cleanKeyboard
    case colorPicker
    case darkMode
    case fanControl
    case keepAwake
    case lockScreen
    case screenOCR
    case screenshot
    case micMute
    case audioOutput
    case cameraMirror
    case timer
    case plainText
    case homebrew
    case envManager
    case portManager
    case scratchpad
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dnd: return "Do Not Disturb"
        case .cleanKeyboard: return "Keyboard Clean Mode"
        case .colorPicker: return "Color Picker"
        case .darkMode: return "Dark / Light Mode"
        case .fanControl: return "Fan Controller"
        case .keepAwake: return "Keep Awake"
        case .lockScreen: return "Lock Screen"
        case .screenOCR: return "Copy Text (OCR)"
        case .screenshot: return "Screenshot"
        case .micMute: return "Mute Microphone"
        case .audioOutput: return "Switch Audio Output"
        case .cameraMirror: return "Camera Mirror"
        case .timer: return "Focus Timer (25m)"
        case .plainText: return "Plain Text Clipboard"
        case .homebrew: return "Homebrew Manager"
        case .envManager: return "Env Variables"
        case .portManager: return "Port Manager"
        case .scratchpad: return "Scratchpad"
        case .settings: return "Isle Settings"
        }
    }

    /// Short 1-word label displayed underneath the icon on the floating button (guaranteed single-line).
    public var shortLabel: String {
        switch self {
        case .dnd: return "DND"
        case .cleanKeyboard: return "Clean"
        case .colorPicker: return "Color"
        case .darkMode: return "Theme"
        case .fanControl: return "Fan"
        case .keepAwake: return "Awake"
        case .lockScreen: return "Lock"
        case .screenOCR: return "OCR"
        case .screenshot: return "Shot"
        case .micMute: return "Mic"
        case .audioOutput: return "Audio"
        case .cameraMirror: return "Mirror"
        case .timer: return "Timer"
        case .plainText: return "Plain"
        case .homebrew: return "Brew"
        case .envManager: return "Env"
        case .portManager: return "Ports"
        case .scratchpad: return "Notes"
        case .settings: return "Prefs"
        }
    }

    public var defaultIcon: String {
        switch self {
        case .dnd: return "moon"
        case .cleanKeyboard: return "keyboard"
        case .colorPicker: return "eyedropper"
        case .darkMode: return "moon.stars.fill"
        case .fanControl: return "fan.fill"
        case .keepAwake: return "cup.and.saucer"
        case .lockScreen: return "lock.desktopcomputer"
        case .screenOCR: return "text.viewfinder"
        case .screenshot: return "camera.viewfinder"
        case .micMute: return "mic.fill"
        case .audioOutput: return "airplayaudio"
        case .cameraMirror: return "camera.fill"
        case .timer: return "timer"
        case .plainText: return "doc.plaintext"
        case .homebrew: return "mug.fill"
        case .envManager: return "key.horizontal.fill"
        case .portManager: return "network"
        case .scratchpad: return "note.text"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Persists user customization of the floating shortcut buttons outside the Dynamic Island.
@MainActor
public final class SatelliteLayoutStore: ObservableObject {
    public static let maxPerSide = 5

    public static let defaultLeft: [SatelliteAction] = [
        .dnd, .cleanKeyboard, .colorPicker, .darkMode,
    ]
    public static let defaultRight: [SatelliteAction] = [
        .fanControl, .keepAwake, .lockScreen, .screenOCR,
    ]

    @Published public var showFloatingMenu: Bool {
        didSet { persist() }
    }
    @Published public var leftActions: [SatelliteAction] {
        didSet { persist() }
    }
    @Published public var rightActions: [SatelliteAction] {
        didSet { persist() }
    }

    private let defaults: UserDefaults
    private let storageKey: String

    private struct StoredPayload: Codable {
        let showFloatingMenu: Bool
        let left: [SatelliteAction]
        let right: [SatelliteAction]
    }

    public init(
        defaults: UserDefaults = .standard,
        storageKey: String = "isle.satelliteLayout.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey

        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(StoredPayload.self, from: data)
        {
            self.showFloatingMenu = decoded.showFloatingMenu
            self.leftActions = decoded.left
            self.rightActions = decoded.right
        } else {
            self.showFloatingMenu = true
            self.leftActions = Self.defaultLeft
            self.rightActions = Self.defaultRight
        }
    }

    public func actions(for side: SatelliteSide) -> [SatelliteAction] {
        side == .left ? leftActions : rightActions
    }

    public var unassignedActions: [SatelliteAction] {
        let used = Set(leftActions).union(rightActions)
        return SatelliteAction.allCases.filter { !used.contains($0) }
    }

    public func add(_ action: SatelliteAction, to side: SatelliteSide) {
        remove(action)
        switch side {
        case .left:
            guard leftActions.count < Self.maxPerSide else { return }
            leftActions.append(action)
        case .right:
            guard rightActions.count < Self.maxPerSide else { return }
            rightActions.append(action)
        }
    }

    public func remove(_ action: SatelliteAction) {
        leftActions.removeAll { $0 == action }
        rightActions.removeAll { $0 == action }
    }

    public func moveUp(_ action: SatelliteAction, in side: SatelliteSide) {
        switch side {
        case .left:
            guard let idx = leftActions.firstIndex(of: action), idx > 0 else { return }
            leftActions.swapAt(idx, idx - 1)
        case .right:
            guard let idx = rightActions.firstIndex(of: action), idx > 0 else { return }
            rightActions.swapAt(idx, idx - 1)
        }
    }

    public func moveDown(_ action: SatelliteAction, in side: SatelliteSide) {
        switch side {
        case .left:
            guard let idx = leftActions.firstIndex(of: action), idx + 1 < leftActions.count else { return }
            leftActions.swapAt(idx, idx + 1)
        case .right:
            guard let idx = rightActions.firstIndex(of: action), idx + 1 < rightActions.count else { return }
            rightActions.swapAt(idx, idx + 1)
        }
    }

    public func swapSide(_ action: SatelliteAction) {
        if leftActions.contains(action) {
            guard rightActions.count < Self.maxPerSide else { return }
            leftActions.removeAll { $0 == action }
            rightActions.append(action)
        } else if rightActions.contains(action) {
            guard leftActions.count < Self.maxPerSide else { return }
            rightActions.removeAll { $0 == action }
            leftActions.append(action)
        }
    }

    public func resetToDefaults() {
        showFloatingMenu = true
        leftActions = Self.defaultLeft
        rightActions = Self.defaultRight
    }

    private func persist() {
        let payload = StoredPayload(
            showFloatingMenu: showFloatingMenu,
            left: leftActions,
            right: rightActions
        )
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
