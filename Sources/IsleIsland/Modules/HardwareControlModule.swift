import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import IOKit.graphics
import IsleCore

/// Low-level wrapper for macOS `DisplayServices.framework` brightness with IOKit fallback.
/// Uses `dlopen` so it compiles cleanly on all SDKs without private headers.
private final class DisplayBrightnessBridge: @unchecked Sendable {
    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private var handle: UnsafeMutableRawPointer?
    private var getFn: GetBrightnessFn?
    private var setFn: SetBrightnessFn?

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        if let h = dlopen(path, RTLD_LAZY) {
            handle = h
            if let sym = dlsym(h, "DisplayServicesGetBrightness") {
                getFn = unsafeBitCast(sym, to: GetBrightnessFn.self)
            }
            if let sym = dlsym(h, "DisplayServicesSetBrightness") {
                setFn = unsafeBitCast(sym, to: SetBrightnessFn.self)
            }
        }
    }

    deinit {
        if let handle {
            dlclose(handle)
        }
    }

    func getBrightness() -> Double? {
        let displayID = CGMainDisplayID()
        if let getFn {
            var value: Float = 0
            if getFn(displayID, &value) == 0 {
                return Double(min(max(value, 0), 1))
            }
        }
        return getIOKitBrightness()
    }

    @discardableResult
    func setBrightness(_ level: Double) -> Bool {
        let clamped = Float(min(max(level, 0.0), 1.0))
        let displayID = CGMainDisplayID()
        if let setFn, setFn(displayID, clamped) == 0 {
            return true
        }
        return setIOKitBrightness(clamped)
    }

    private func getIOKitBrightness() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator) == kIOReturnSuccess else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service) }
            var level: Float = 0
            if IODisplayGetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, &level) == kIOReturnSuccess {
                return Double(min(max(level, 0), 1))
            }
            service = IOIteratorNext(iterator)
        }
        return nil
    }

    private func setIOKitBrightness(_ level: Float) -> Bool {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator) == kIOReturnSuccess else {
            return false
        }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service) }
            if IODisplaySetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, level) == kIOReturnSuccess {
                return true
            }
            service = IOIteratorNext(iterator)
        }
        return false
    }
}

/// Real-time CoreAudio HAL volume/mute controller + DisplayServices brightness controller.
/// Reacts immediately to keyboard Volume/Mute/Brightness keys and updates both sliders and notch HUD.
@MainActor
public final class HardwareControlModule: ObservableObject, IsleModule {
    public let id = "hardware-control"
    public let title = "Volume & Brightness HUD"
    public let summary = "Real-time CoreAudio volume and DisplayServices brightness synced with keyboard keys"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public var volume: Double = 0.5
    @Published public var isMuted: Bool = false
    @Published public var brightness: Double = 0.7
    @Published public private(set) var brightnessSupported: Bool = true

    private weak var bus: IslandEventBus?
    private let brightnessBridge = DisplayBrightnessBridge()

    private var monitoredDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var brightnessPollTask: Task<Void, Never>?
    private var suppressVolumeHUDUntil: Date = .distantPast
    private var suppressBrightnessHUDUntil: Date = .distantPast
    private var lastObservedBrightness: Double = -1

    public init(bus: IslandEventBus) {
        self.bus = bus
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true

        attachDefaultDeviceListener()
        rebindOutputDeviceListeners()
        syncVolumeFromHardware(showHUD: false)
        syncBrightnessFromHardware(showHUD: false)

        // Lightweight brightness observer (500ms) so keyboard F1/F2 changes stay synced with minimal wakeups
        brightnessPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.syncBrightnessFromHardware(showHUD: true)
            }
        }
    }

    public func stop() {
        isRunning = false
        brightnessPollTask?.cancel()
        brightnessPollTask = nil
        detachOutputDeviceListeners()
        detachDefaultDeviceListener()
    }

    // MARK: - User-Initiated Slider Actions

    public func setVolume(_ level: Double) {
        let clamped = min(max(level, 0.0), 1.0)
        suppressVolumeHUDUntil = Date().addingTimeInterval(0.35)
        volume = clamped
        if clamped > 0.005, isMuted {
            isMuted = false
            writeMute(false)
        }
        writeVolume(clamped)
    }

    public func toggleMute() {
        suppressVolumeHUDUntil = Date().addingTimeInterval(0.35)
        let next = !isMuted
        isMuted = next
        writeMute(next)
        if bus?.mode != .expanded {
            bus?.showHUD(title: next ? "Muted" : "Volume \(Int((volume * 100).rounded()))%", level: next ? 0 : volume)
        }
    }

    public func setBrightness(_ level: Double) {
        let clamped = min(max(level, 0.0), 1.0)
        suppressBrightnessHUDUntil = Date().addingTimeInterval(0.55)
        brightness = clamped
        lastObservedBrightness = clamped
        _ = brightnessBridge.setBrightness(clamped)
    }

    // MARK: - Hardware Synchronization

    private func syncBrightnessFromHardware(showHUD: Bool) {
        guard let current = brightnessBridge.getBrightness() else {
            if brightnessSupported { brightnessSupported = false }
            return
        }
        if !brightnessSupported { brightnessSupported = true }
        let changed = lastObservedBrightness >= 0 && abs(current - lastObservedBrightness) >= 0.015
        lastObservedBrightness = current
        if abs(brightness - current) >= 0.005 {
            brightness = current
        }
        if showHUD, changed, Date() > suppressBrightnessHUDUntil {
            let pct = Int((current * 100.0).rounded())
            if bus?.mode != .expanded {
                bus?.showHUD(title: "Brightness \(pct)%", level: current)
            }
        }
    }

    private func syncVolumeFromHardware(showHUD: Bool) {
        guard monitoredDeviceID != kAudioObjectUnknown else { return }
        let hwVol = readVolume(for: monitoredDeviceID) ?? volume
        let hwMute = readMute(for: monitoredDeviceID) ?? false

        let changed = abs(hwVol - volume) >= 0.005 || hwMute != isMuted
        volume = hwVol
        isMuted = hwMute

        if showHUD, changed, Date() > suppressVolumeHUDUntil {
            let pct = Int((hwVol * 100.0).rounded())
            if bus?.mode != .expanded {
                bus?.showHUD(
                    title: hwMute ? "Muted" : "Volume \(pct)%",
                    level: hwMute ? 0.0 : hwVol
                )
            }
        }
    }

    // MARK: - CoreAudio HAL Listeners & I/O

    private func defaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : AudioDeviceID(kAudioObjectUnknown)
    }

    private func attachDefaultDeviceListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.rebindOutputDeviceListeners()
                self?.syncVolumeFromHardware(showHUD: false)
            }
        }
        defaultDeviceListener = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
    }

    private func detachDefaultDeviceListener() {
        guard let block = defaultDeviceListener else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
        defaultDeviceListener = nil
    }

    private func rebindOutputDeviceListeners() {
        detachOutputDeviceListeners()
        let deviceID = defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }
        monitoredDeviceID = deviceID

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let volBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.syncVolumeFromHardware(showHUD: true)
            }
        }
        volumeListener = volBlock
        AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, DispatchQueue.main, volBlock)

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let muteBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.syncVolumeFromHardware(showHUD: true)
            }
        }
        muteListener = muteBlock
        AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.main, muteBlock)
    }

    private func detachOutputDeviceListeners() {
        guard monitoredDeviceID != kAudioObjectUnknown else { return }
        if let volBlock = volumeListener {
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(monitoredDeviceID, &volAddr, DispatchQueue.main, volBlock)
            volumeListener = nil
        }
        if let muteBlock = muteListener {
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(monitoredDeviceID, &muteAddr, DispatchQueue.main, muteBlock)
            muteListener = nil
        }
        monitoredDeviceID = kAudioObjectUnknown
    }

    private func readVolume(for deviceID: AudioDeviceID) -> Double? {
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &volume) == noErr {
            return Double(min(max(volume, 0), 1))
        }
        return nil
    }

    private func readMute(for deviceID: AudioDeviceID) -> Bool? {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return nil
    }

    private func writeVolume(_ level: Double) {
        let deviceID = monitoredDeviceID != kAudioObjectUnknown ? monitoredDeviceID : defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }
        var scalar = Float32(min(max(level, 0.0), 1.0))
        let size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &scalar)
    }

    private func writeMute(_ muted: Bool) {
        let deviceID = monitoredDeviceID != kAudioObjectUnknown ? monitoredDeviceID : defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &value)
    }
}
