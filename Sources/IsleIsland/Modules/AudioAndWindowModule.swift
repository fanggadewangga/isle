import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio
import Foundation
import IsleCore

public struct AudioOutputDeviceItem: Identifiable, Equatable, Sendable {
    public let id: AudioDeviceID
    public let name: String
    public let isDefault: Bool
}

public enum WindowSnapPreset: String, CaseIterable, Identifiable, Sendable {
    case leftHalf = "Left Half"
    case rightHalf = "Right Half"
    case maximize = "Maximize"
    case centerLarge = "Center 80%"
    case topHalf = "Top Half"
    case bottomHalf = "Bottom Half"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .maximize: return "rectangle.inset.filled"
        case .centerLarge: return "rectangle.center.inset.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        }
    }

    /// Computes the target Quartz screen rect (top-left origin) for a given visible screen frame.
    public func targetQuartzRect(screenFrame: CGRect, visibleFrame: CGRect) -> CGRect {
        // Convert Cocoa bottom-left visibleFrame to Quartz top-left coordinates
        let topY = screenFrame.maxY - visibleFrame.maxY
        let x = visibleFrame.minX
        let w = visibleFrame.width
        let h = visibleFrame.height

        switch self {
        case .leftHalf:
            return CGRect(x: x, y: topY, width: floor(w / 2), height: h)
        case .rightHalf:
            return CGRect(x: x + floor(w / 2), y: topY, width: ceil(w / 2), height: h)
        case .maximize:
            return CGRect(x: x, y: topY, width: w, height: h)
        case .centerLarge:
            let cw = floor(w * 0.80)
            let ch = floor(h * 0.84)
            return CGRect(x: x + floor((w - cw) / 2), y: topY + floor((h - ch) / 2), width: cw, height: ch)
        case .topHalf:
            return CGRect(x: x, y: topY, width: w, height: floor(h / 2))
        case .bottomHalf:
            return CGRect(x: x, y: topY + floor(h / 2), width: w, height: ceil(h / 2))
        }
    }
}

/// Vorssaint-style Sound Tools (Audio Output Switcher + Global Microphone Mute)
/// and AXUIElement Window Layout snapping (zero background load).
@MainActor
public final class AudioAndWindowModule: ObservableObject, IsleModule {
    public let id = "audio-window-tools"
    public let title = "Sound & Window Layout"
    public let summary = "Switch audio outputs, mute microphone globally, and snap active windows via Accessibility"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var outputDevices: [AudioOutputDeviceItem] = []
    @Published public private(set) var isMicMuted: Bool = false
    @Published public private(set) var statusMessage: String = ""

    private weak var bus: IslandEventBus?

    public init(bus: IslandEventBus? = nil) {
        self.bus = bus
    }

    public func start() {
        isRunning = true
        refreshAudioDevices()
    }

    public func stop() {
        isRunning = false
    }

    // MARK: - CoreAudio Output Switcher

    public func refreshAudioDevices() {
        let defaultOut = Self.getDefaultDevice(selector: kAudioHardwarePropertyDefaultOutputDevice)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0
        else { return }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return
        }

        outputDevices = deviceIDs.compactMap { id in
            guard Self.hasOutputChannels(deviceID: id), let name = Self.deviceName(deviceID: id) else {
                return nil
            }
            return AudioOutputDeviceItem(id: id, name: name, isDefault: id == defaultOut)
        }

        refreshMicMuteState()
    }

    public func selectOutputDevice(_ deviceID: AudioDeviceID) {
        var mutableID = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &mutableID)
        if status == noErr {
            refreshAudioDevices()
            if let dev = outputDevices.first(where: { $0.id == deviceID }) {
                bus?.showHUD(title: "Audio → \(dev.name)", level: 1.0, durationNanoseconds: 1_300_000_000)
            }
        }
    }

    public func cycleNextOutputDevice() {
        refreshAudioDevices()
        guard outputDevices.count > 1 else { return }
        if let idx = outputDevices.firstIndex(where: \.isDefault) {
            let next = outputDevices[(idx + 1) % outputDevices.count]
            selectOutputDevice(next.id)
        } else if let first = outputDevices.first {
            selectOutputDevice(first.id)
        }
    }

    // MARK: - Global Microphone Mute

    public func refreshMicMuteState() {
        let inputID = Self.getDefaultDevice(selector: kAudioHardwarePropertyDefaultInputDevice)
        guard inputID != kAudioObjectUnknown else { return }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(inputID, &addr, 0, nil, &size, &muted) == noErr {
            isMicMuted = (muted != 0)
            return
        }
        // Fallback: check scalar input volume == 0
        var vol: Float32 = 1.0
        var volSize = UInt32(MemoryLayout<Float32>.size)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(inputID, &volAddr, 0, nil, &volSize, &vol) == noErr {
            isMicMuted = (vol <= 0.001)
        }
    }

    public func toggleMicMute() {
        let inputID = Self.getDefaultDevice(selector: kAudioHardwarePropertyDefaultInputDevice)
        guard inputID != kAudioObjectUnknown else {
            statusMessage = "No default microphone detected."
            return
        }
        let next = !isMicMuted
        var muteVal: UInt32 = next ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var ok = AudioObjectSetPropertyData(inputID, &addr, 0, nil, size, &muteVal) == noErr
        if !ok {
            var vol: Float32 = next ? 0.0 : 0.75
            let volSize = UInt32(MemoryLayout<Float32>.size)
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            ok = AudioObjectSetPropertyData(inputID, &volAddr, 0, nil, volSize, &vol) == noErr
        }
        if ok {
            isMicMuted = next
            statusMessage = ""
            bus?.showHUD(
                title: next ? "Microphone Muted" : "Microphone Live",
                level: next ? 0.0 : 1.0,
                durationNanoseconds: 1_200_000_000
            )
        } else {
            statusMessage = "This input device does not support software mute."
        }
    }

    // MARK: - Window Layout Snapping (AXUIElement)

    public func snapFrontmostWindow(_ preset: WindowSnapPreset) {
        if !AXIsProcessTrusted() {
            let key = "AXTrustedCheckOptionPrompt" as CFString
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            statusMessage = "Enable Accessibility for Isle to arrange windows."
            return
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != myPID
        else {
            statusMessage = "Switch to another app window first, then pick a layout."
            return
        }

        let appRef = AXUIElementCreateApplication(frontApp.processIdentifier)
        var windowObj: AnyObject?
        guard AXUIElementCopyAttributeValue(appRef, kAXFocusedWindowAttribute as CFString, &windowObj) == .success,
              let windowRef = windowObj
        else {
            statusMessage = "Could not find a resizable front window."
            return
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? screenFrame
        let target = preset.targetQuartzRect(screenFrame: screenFrame, visibleFrame: visibleFrame)

        var origin = target.origin
        var size = target.size
        let axWindow = windowRef as! AXUIElement
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(axWindow, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(axWindow, kAXSizeAttribute as CFString, sizeVal)
        }
        statusMessage = "Snapped \(frontApp.localizedName ?? "window") → \(preset.rawValue)"
    }

    // MARK: - CoreAudio Helpers

    private static func getDefaultDevice(selector: AudioObjectPropertySelector) -> AudioDeviceID {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return status == noErr ? deviceID : AudioDeviceID(kAudioObjectUnknown)
    }

    private static func hasOutputChannels(deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        let rawPtr = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawPtr.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, rawPtr) == noErr else {
            return false
        }
        let bufferList = UnsafeMutableAudioBufferListPointer(rawPtr.assumingMemoryBound(to: AudioBufferList.self))
        return bufferList.reduce(0) { $0 + Int($1.mNumberChannels) } > 0
    }

    private static func deviceName(deviceID: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var nameRef: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &nameRef)
        guard status == noErr, let cfStr = nameRef?.takeRetainedValue() else { return nil }
        return cfStr as String
    }
}
