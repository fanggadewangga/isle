import AppKit
import AVFoundation
import Darwin
import Foundation
import IOKit
import IsleCore
import SwiftUI

public struct USBPeripheralItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
}

/// Formats bytes-per-second into human-readable throughput (e.g. `1.4 MB/s`, `420 KB/s`).
public enum NetworkSpeedFormatter {
    public static func format(bytesPerSecond: Double) -> String {
        let bps = max(0, bytesPerSecond)
        if bps >= 1_048_576 {
            return String(format: "%.1f MB/s", bps / 1_048_576.0)
        }
        if bps >= 1024 {
            return String(format: "%.0f KB/s", bps / 1024.0)
        }
        return String(format: "%.0f B/s", bps)
    }
}

/// Thread-safe wrapper for `AVCaptureSession` start/stop calls off the main thread.
private final class CaptureSessionBox: @unchecked Sendable {
    let session = AVCaptureSession()
    func start() { session.startRunning() }
    func stop() {
        if session.isRunning { session.stopRunning() }
    }
}

/// Live AVFoundation Camera Preview view (camera turns OFF immediately when window closes).
private final class CameraPreviewNSView: NSView {
    private let sessionBox = CaptureSessionBox()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        setupSession()
    }

    required init?(coder: NSCoder) { nil }

    private func setupSession() {
        let session = sessionBox.session
        session.sessionPreset = .high
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return }
        session.addInput(input)

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.connection?.automaticallyAdjustsVideoMirroring = false
        preview.connection?.isVideoMirrored = true
        preview.frame = bounds
        preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(preview)
        previewLayer = preview

        let box = sessionBox
        DispatchQueue.global(qos: .userInitiated).async {
            box.start()
        }
    }

    func stopCamera() {
        let box = sessionBox
        DispatchQueue.global(qos: .userInitiated).async {
            box.stop()
        }
    }
}

/// Vorssaint-style floating Camera Mirror, Network Speed monitor (`getifaddrs`),
/// and Connected USB Peripherals inspector (`IOUSBHostDevice`).
@MainActor
public final class CameraAndSensorsModule: NSObject, ObservableObject, IsleModule, NSWindowDelegate {
    public let id = "network-usb-camera"
    public let title = "Network, USB & Camera Mirror"
    public let summary = "Live download/upload throughput, connected USB peripherals, and a floating camera mirror"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var downloadBytesPerSec: Double = 0
    @Published public private(set) var uploadBytesPerSec: Double = 0
    @Published public private(set) var usbDevices: [USBPeripheralItem] = []
    @Published public private(set) var isMirrorOpen: Bool = false
    @Published public private(set) var cameraStatusMessage: String = ""

    private var mirrorWindow: NSWindow?
    private var mirrorView: CameraPreviewNSView?
    private var lastNetSample: (time: CFAbsoluteTime, rx: UInt64, tx: UInt64)?

    public override init() {
        super.init()
    }

    public func start() { isRunning = true }

    public func stop() {
        closeCameraMirror()
        isRunning = false
    }

    // MARK: - Network Speed & USB Peripherals (On-Demand)

    public func sampleNetworkAndUSB() {
        Task { @MainActor [weak self] in
            let sample = await Task.detached(priority: .utility) { () -> (UInt64, UInt64, [USBPeripheralItem]) in
                let (rx, tx) = Self.readInterfaceByteCounters()
                let devices = Self.readUSBDevices()
                return (rx, tx, devices)
            }.value

            guard let self else { return }
            let now = CFAbsoluteTimeGetCurrent()
            if let prev = self.lastNetSample {
                let dt = max(0.2, now - prev.time)
                let dRx = sample.0 >= prev.rx ? Double(sample.0 - prev.rx) : 0
                let dTx = sample.1 >= prev.tx ? Double(sample.1 - prev.tx) : 0
                self.downloadBytesPerSec = dRx / dt
                self.uploadBytesPerSec = dTx / dt
            }
            self.lastNetSample = (now, sample.0, sample.1)
            self.usbDevices = sample.2
        }
    }

    // MARK: - Floating Camera Mirror

    public func toggleCameraMirror() {
        if isMirrorOpen {
            closeCameraMirror()
        } else {
            openCameraMirror()
        }
    }

    public func openCameraMirror() {
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .denied || auth == .restricted {
            cameraStatusMessage = "Enable Camera access for Isle in System Settings → Privacy & Security."
            return
        }
        if auth == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    if granted {
                        self?.presentMirrorWindow()
                    } else {
                        self?.cameraStatusMessage = "Camera access denied."
                    }
                }
            }
            return
        }
        presentMirrorWindow()
    }

    private func presentMirrorWindow() {
        if let existing = mirrorWindow {
            existing.makeKeyAndOrderFront(nil)
            isMirrorOpen = true
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 240),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Isle Mirror"
        win.titlebarAppearsTransparent = true
        win.level = .floating
        win.isMovableByWindowBackground = true
        win.delegate = self
        win.center()

        let preview = CameraPreviewNSView(frame: win.contentView?.bounds ?? .zero)
        preview.autoresizingMask = [.width, .height]
        win.contentView = preview
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        mirrorView = preview
        mirrorWindow = win
        isMirrorOpen = true
        cameraStatusMessage = ""
    }

    public func closeCameraMirror() {
        mirrorView?.stopCamera()
        mirrorView = nil
        mirrorWindow?.close()
        mirrorWindow = nil
        isMirrorOpen = false
    }

    public func windowWillClose(_ notification: Notification) {
        mirrorView?.stopCamera()
        mirrorView = nil
        mirrorWindow = nil
        isMirrorOpen = false
    }

    // MARK: - Low-Level Readers

    private nonisolated static func readInterfaceByteCounters() -> (rx: UInt64, tx: UInt64) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (0, 0) }
        defer { freeifaddrs(ifaddr) }

        var totalRx: UInt64 = 0
        var totalTx: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cursor {
            let iface = ptr.pointee
            let name = String(cString: iface.ifa_name)
            if name.hasPrefix("en"),
               let addr = iface.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let data = iface.ifa_data
            {
                let ifData = data.assumingMemoryBound(to: if_data.self).pointee
                totalRx &+= UInt64(ifData.ifi_ibytes)
                totalTx &+= UInt64(ifData.ifi_obytes)
            }
            cursor = iface.ifa_next
        }
        return (totalRx, totalTx)
    }

    private nonisolated static func readUSBDevices() -> [USBPeripheralItem] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOUSBHostDevice"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == kIOReturnSuccess
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var items: [USBPeripheralItem] = []
        var seen = Set<String>()
        var device = IOIteratorNext(iterator)
        while device != 0 {
            defer {
                IOObjectRelease(device)
                device = IOIteratorNext(iterator)
            }
            if let prop = IORegistryEntryCreateCFProperty(device, "USB Product Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                let trimmed = prop.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                    items.append(USBPeripheralItem(id: trimmed, name: trimmed))
                }
            }
        }
        return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
