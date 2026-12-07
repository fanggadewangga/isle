import AppKit
import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import IsleCore

@MainActor
public final class SystemMonitorModule: ObservableObject, IsleModule {
    public let id = "system-monitor"
    public let title = "System Monitor & Quick Tools"
    public let summary = "Live battery, RAM, CPU load, Keep Awake, and Color Picker"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var batteryPercent: Int = 100
    @Published public private(set) var isCharging: Bool = false
    @Published public private(set) var memoryUsedGB: Double = 0
    @Published public private(set) var memoryTotalGB: Double = 0
    @Published public private(set) var loadAverage1m: Double = 0
    @Published public private(set) var keepAwakeActive: Bool = false
    @Published public private(set) var lastPickedHex: String?

    private var assertionID: IOPMAssertionID = 0
    private var pollTask: Task<Void, Never>?

    public init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        refreshStats()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshStats()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    public func stop() {
        isRunning = false
        pollTask?.cancel()
        pollTask = nil
        if keepAwakeActive {
            toggleKeepAwake()
        }
    }

    public func toggleKeepAwake() {
        if keepAwakeActive {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            keepAwakeActive = false
        } else {
            var id: IOPMAssertionID = 0
            let res = IOPMAssertionCreateWithName(
                kIOPMAssertionTypeNoDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Isle Keep Awake" as CFString,
                &id
            )
            if res == kIOReturnSuccess {
                assertionID = id
                keepAwakeActive = true
            }
        }
    }

    public func pickColorToClipboard() {
        let sampler = NSColorSampler()
        sampler.show { [weak self] selected in
            guard let color = selected?.usingColorSpace(.sRGB) else { return }
            let r = Int((color.redComponent * 255).rounded())
            let g = Int((color.greenComponent * 255).rounded())
            let b = Int((color.blueComponent * 255).rounded())
            let hex = String(format: "#%02X%02X%02X", r, g, b)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            Task { @MainActor [weak self] in
                self?.lastPickedHex = hex
            }
        }
    }

    private func refreshStats() {
        // Battery via IOKit (diff-guarded to avoid redundant SwiftUI invalidations)
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
           let first = list.first,
           let desc = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any]
        {
            if let cap = desc[kIOPSCurrentCapacityKey] as? Int, cap != batteryPercent {
                batteryPercent = cap
            }
            if let state = desc[kIOPSPowerSourceStateKey] as? String {
                let charging = (state == kIOPSACPowerValue)
                if charging != isCharging {
                    isCharging = charging
                }
            }
        }

        // Total RAM & active/wired memory via Mach vm_statistics64
        let totalGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        if abs(totalGB - memoryTotalGB) > 0.01 {
            memoryTotalGB = totalGB
        }

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let hostPort = mach_host_self()
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let pageSize = Double(sysconf(_SC_PAGESIZE))
            let usedPages = Double(stats.active_count + stats.wire_count + stats.compressor_page_count)
            let usedGB = (usedPages * pageSize) / 1_073_741_824.0
            if abs(usedGB - memoryUsedGB) >= 0.05 {
                memoryUsedGB = usedGB
            }
        }

        // 1-minute CPU load average
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) > 0, abs(loads[0] - loadAverage1m) >= 0.05 {
            loadAverage1m = loads[0]
        }
    }
}
