import AppKit
import Foundation
import IsleCore
import Vision

public struct RunningAppItem: Identifiable, Equatable, Sendable {
    public let id: Int32
    public let name: String
    public let bundleID: String
    public let isFrontmost: Bool
}

public struct DiskVolumeItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let totalBytes: Int64
    public let availableBytes: Int64
    public let isExternal: Bool

    public var usedBytes: Int64 { max(0, totalBytes - availableBytes) }
    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }
}

/// Houses lightweight zero-load macOS utilities inspired by Vorssaint:
/// Quit Apps, Copy Text/QR from Screen (Vision OCR), Local Scratchpad, and Disk Volumes Monitor.
@MainActor
public final class DevToolsModule: ObservableObject, IsleModule {
    public let id = "dev-tools"
    public let title = "Developer & Everyday Utilities"
    public let summary = "Quit Apps list, local Vision Screen OCR, persistent Scratchpad, and Disk Volumes monitor"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var runningApps: [RunningAppItem] = []
    @Published public private(set) var volumes: [DiskVolumeItem] = []
    @Published public var scratchpadText: String = "" {
        didSet { saveScratchpad() }
    }
    @Published public private(set) var lastOCRResult: String = ""
    @Published public private(set) var statusMessage: String = ""

    private weak var bus: IslandEventBus?
    private let scratchpadURL: URL

    public init(bus: IslandEventBus? = nil, scratchpadURL: URL? = nil) {
        self.bus = bus
        if let customURL = scratchpadURL {
            self.scratchpadURL = customURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let dir = appSupport.appendingPathComponent("dev.isle.macos")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.scratchpadURL = dir.appendingPathComponent("scratchpad.txt")
        }
        loadScratchpad()
    }

    public func start() { isRunning = true }
    public func stop() { isRunning = false }

    // MARK: - Quit Apps

    public func refreshRunningApps() {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let myPID = ProcessInfo.processInfo.processIdentifier
        runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != myPID }
            .map { app in
                RunningAppItem(
                    id: app.processIdentifier,
                    name: app.localizedName ?? "App",
                    bundleID: app.bundleIdentifier ?? "",
                    isFrontmost: app.processIdentifier == frontPID
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func quitApp(pid: Int32) {
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.terminate()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.refreshRunningApps()
            }
        }
    }

    public func quitOtherApps() {
        for item in runningApps where !item.isFrontmost {
            NSRunningApplication(processIdentifier: item.id)?.terminate()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            self?.refreshRunningApps()
        }
    }

    public func quitAllApps() {
        for item in runningApps {
            NSRunningApplication(processIdentifier: item.id)?.terminate()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            self?.refreshRunningApps()
        }
    }

    // MARK: - Copy Text / QR from Screen (Native Apple Vision OCR)

    public func captureAndRecognizeText() {
        bus?.setExpanded(false)
        statusMessage = "Select an area on screen to copy text or QR..."
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            let tmpPath = NSTemporaryDirectory() + "isle-ocr-\(UUID().uuidString).png"
            let extracted = await Task.detached(priority: .userInitiated) { () -> String? in
                defer { try? FileManager.default.removeItem(atPath: tmpPath) }
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                proc.arguments = ["-i", "-x", tmpPath]
                do {
                    try proc.run()
                    proc.waitUntilExit()
                } catch {
                    return nil
                }
                guard proc.terminationStatus == 0,
                      let img = NSImage(contentsOfFile: tmpPath),
                      let cgImage = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
                else {
                    return nil
                }
                return Self.runVisionOCRAndQR(on: cgImage)
            }.value

            guard let self else { return }
            if let text = extracted, !text.isEmpty {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                self.lastOCRResult = text
                self.statusMessage = "Copied \(text.count) characters to clipboard!"
                self.bus?.showHUD(title: "Copied Screen Text", level: 1.0, durationNanoseconds: 1_300_000_000)
            } else {
                self.statusMessage = "No text/QR detected (or capture cancelled)."
            }
        }
    }

    private nonisolated static func runVisionOCRAndQR(on cgImage: CGImage) -> String {
        var lines: [String] = []
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

        let barcodeReq = VNDetectBarcodesRequest()
        let textReq = VNRecognizeTextRequest()
        textReq.recognitionLevel = .accurate
        textReq.usesLanguageCorrection = true

        try? handler.perform([barcodeReq, textReq])

        if let barcodes = barcodeReq.results {
            for obs in barcodes {
                if let payload = obs.payloadStringValue, !payload.isEmpty {
                    lines.append(payload)
                }
            }
        }
        if let observations = textReq.results {
            for obs in observations {
                if let candidate = obs.topCandidates(1).first?.string {
                    lines.append(candidate)
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Disks Monitor

    public func refreshVolumes() {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsRemovableKey,
            .volumeIsInternalKey,
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) else {
            volumes = []
            return
        }
        volumes = urls.compactMap { url in
            guard let vals = try? url.resourceValues(forKeys: Set(keys)),
                  let total = vals.volumeTotalCapacity, total > 0
            else { return nil }
            let avail = vals.volumeAvailableCapacityForImportantUsage ?? 0
            let isExternal = (vals.volumeIsRemovable == true) || (vals.volumeIsInternal == false)
            return DiskVolumeItem(
                id: url.path,
                name: vals.volumeName ?? url.lastPathComponent,
                path: url.path,
                totalBytes: Int64(total),
                availableBytes: avail,
                isExternal: isExternal
            )
        }
    }

    public func ejectVolume(at path: String) {
        let url = URL(fileURLWithPath: path)
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            statusMessage = "Ejected \(url.lastPathComponent)"
            refreshVolumes()
        } catch {
            statusMessage = "Could not eject: \(error.localizedDescription)"
        }
    }

    // MARK: - Scratchpad Persistence (0600 local-only)

    public func loadScratchpad() {
        if let text = try? String(contentsOf: scratchpadURL, encoding: .utf8) {
            scratchpadText = text
        }
    }

    private func saveScratchpad() {
        do {
            try scratchpadText.write(to: scratchpadURL, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: scratchpadURL.path)
        } catch {
            // Non-fatal
        }
    }
}
