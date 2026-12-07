import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import IsleCore

/// Pure, deterministic fail-safe detector: pressing Escape 5 times within 2.0 seconds unlocks Clean Mode
/// even if the user isn't using a trackpad or mouse.
public struct EscapeUnlockDetector: Sendable {
    public let requiredPresses: Int
    public let windowSeconds: TimeInterval
    private var timestamps: [TimeInterval] = []

    public init(requiredPresses: Int = 5, windowSeconds: TimeInterval = 2.0) {
        self.requiredPresses = max(2, requiredPresses)
        self.windowSeconds = max(0.5, windowSeconds)
    }

    public mutating func recordEscape(at timestamp: TimeInterval) -> Bool {
        timestamps.append(timestamp)
        let cutoff = timestamp - windowSeconds
        timestamps.removeAll { $0 < cutoff }
        if timestamps.count >= requiredPresses {
            timestamps.removeAll()
            return true
        }
        return false
    }

    public mutating func reset() {
        timestamps.removeAll()
    }
}

/// Shared non-isolated state accessed by the Quartz CGEventTap callback.
private final class EventTapBridge: @unchecked Sendable {
    let lock = NSLock()
    var detector = EscapeUnlockDetector(requiredPresses: 5, windowSeconds: 2.0)
    var onFailSafeUnlock: (@Sendable () -> Void)?

    func handleKeyDown(keyCode: Int64) {
        guard keyCode == 53 else { return } // Escape
        let now = Date().timeIntervalSinceReferenceDate
        lock.lock()
        let triggered = detector.recordEscape(at: now)
        let callback = triggered ? onFailSafeUnlock : nil
        lock.unlock()
        callback?()
    }

    func reset() {
        lock.lock()
        detector.reset()
        lock.unlock()
    }
}

private func keyboardCleanEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        return Unmanaged.passUnretained(event)
    }
    if type == .keyDown, let userInfo {
        let bridge = Unmanaged<EventTapBridge>.fromOpaque(userInfo).takeUnretainedValue()
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        bridge.handleKeyDown(keyCode: keyCode)
    }
    // Swallow all keyboard events while Keyboard Clean Mode is active
    return nil
}

/// Locks keyboard input temporarily via a Quartz CGEventTap so the user can safely wipe/clean their MacBook.
/// Features 3 fail-safe unlock mechanisms: trackpad Unlock button, 5x rapid Escape presses, and auto-unlock countdown.
@MainActor
public final class KeyboardCleanModule: ObservableObject, IsleModule {
    public let id = "keyboard-clean"
    public let title = "Keyboard Clean Mode"
    public let summary = "Temporarily blocks all keyboard keys so you can clean your Mac without accidental presses"
    public let requiredPermissions: [RequiredPermission] = [.accessibility]

    @Published public private(set) var isRunning = false
    @Published public private(set) var isLocked = false
    @Published public private(set) var remainingSeconds: Int = 0
    @Published public private(set) var statusMessage: String = ""

    private weak var bus: IslandEventBus?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var countdownTask: Task<Void, Never>?
    private let bridge = EventTapBridge()

    public init(bus: IslandEventBus? = nil) {
        self.bus = bus
        bridge.onFailSafeUnlock = { [weak self] in
            Task { @MainActor [weak self] in
                self?.unlock()
            }
        }
    }

    public func start() {
        isRunning = true
    }

    public func stop() {
        unlock()
        isRunning = false
    }

    public func toggleLock(durationSeconds: Int = 60) {
        if isLocked {
            unlock()
        } else {
            lock(durationSeconds: durationSeconds)
        }
    }

    public func lock(durationSeconds: Int = 60) {
        guard !isLocked else { return }

        // Just-in-time Accessibility check (never prompts at app launch!)
        let trusted = AXIsProcessTrusted()
        if !trusted {
            let promptKey = "AXTrustedCheckOptionPrompt" as CFString
            let options = [promptKey: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            statusMessage = "Enable Accessibility for Isle in System Settings to lock keyboard."
            return
        }

        bridge.reset()

        var mask: CGEventMask = 0
        mask |= (1 << CGEventType.keyDown.rawValue)
        mask |= (1 << CGEventType.keyUp.rawValue)
        mask |= (1 << CGEventType.flagsChanged.rawValue)
        // NX_SYSDEFINED = 14 (Volume, Brightness, Media keys on keyboard)
        mask |= (1 << 14)

        let userInfo = Unmanaged.passUnretained(bridge).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: keyboardCleanEventCallback,
            userInfo: userInfo
        ) else {
            statusMessage = "Could not create keyboard event tap — verify Accessibility access."
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        isLocked = true
        remainingSeconds = max(15, durationSeconds)
        statusMessage = ""

        countdownTask?.cancel()
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.isLocked else { break }
                if self.remainingSeconds <= 1 {
                    self.unlock()
                    break
                }
                self.remainingSeconds -= 1
            }
        }
    }

    public func extendTimer(by seconds: Int = 30) {
        guard isLocked else { return }
        remainingSeconds = min(remainingSeconds + seconds, 300)
    }

    public func unlock() {
        countdownTask?.cancel()
        countdownTask = nil

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }

        let wasLocked = isLocked
        isLocked = false
        remainingSeconds = 0
        bridge.reset()
        if wasLocked {
            bus?.showHUD(title: "Keyboard Unlocked", level: 1.0, durationNanoseconds: 1_100_000_000)
        }
    }
}
