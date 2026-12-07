import AppKit
import Foundation
import IOKit
import IsleCore

// MARK: - AppleSMC Low-Level IOKit Structs (80-byte exact ABI)

struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
    var _pad0: UInt8 = 0
    var _pad1: UInt8 = 0
    var _pad2: UInt8 = 0
}

struct SMCKeyData {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )
}

/// Pure testable safety policy for fan RPM clamping and thermal auto-revert.
public enum FanSafetyPolicy {
    public static let overheatThresholdCelsius: Double = 88.0

    public static func clampRPM(_ rpm: Double, minRPM: Double, maxRPM: Double) -> Double {
        let lower = max(0, minRPM)
        let upper = max(lower, maxRPM)
        return min(max(rpm, lower), upper)
    }

    /// Returns true if CPU/SoC temperature is unsafe while fans are pinned manually below 90% max speed.
    public static func shouldAutoRevertToAuto(
        temperatureCelsius: Double?,
        fans: [FanChannelState]
    ) -> Bool {
        guard let temp = temperatureCelsius, temp >= overheatThresholdCelsius else {
            return false
        }
        return fans.contains { fan in
            fan.mode == .manual && fan.targetRPM < (fan.maxRPM * 0.90)
        }
    }
}

public enum FanControlMode: String, Equatable, Sendable {
    case auto = "Auto"
    case manual = "Manual"
}

public struct FanChannelState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String // "Left Fan" (0) / "Right Fan" (1)
    public var actualRPM: Double
    public var minRPM: Double
    public var maxRPM: Double
    public var targetRPM: Double
    public var mode: FanControlMode

    public init(
        id: Int,
        name: String,
        actualRPM: Double,
        minRPM: Double,
        maxRPM: Double,
        targetRPM: Double,
        mode: FanControlMode
    ) {
        self.id = id
        self.name = name
        self.actualRPM = actualRPM
        self.minRPM = minRPM
        self.maxRPM = maxRPM
        self.targetRPM = targetRPM
        self.mode = mode
    }

    public var speedFraction: Double {
        guard maxRPM > 0 else { return 0 }
        return min(max(actualRPM / maxRPM, 0), 1)
    }
}

/// Direct IOKit AppleSMC client supporting both Apple Silicon (`flt `) and Intel (`fpe2`) keys.
public final class AppleSMCClient: @unchecked Sendable {
    private static let kSMCHandleYPCEvent: UInt32 = 2
    private static let kSMCReadKey: UInt8 = 5
    private static let kSMCWriteKey: UInt8 = 6
    private static let kSMCGetKeyInfo: UInt8 = 9

    private var connection: io_connect_t = 0

    public init() {}

    deinit {
        close()
    }

    public var isOpen: Bool { connection != 0 }

    @discardableResult
    public func open() -> Bool {
        guard connection == 0 else { return true }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        let kr = IOServiceOpen(service, mach_task_self_, 0, &conn)
        guard kr == kIOReturnSuccess else { return false }
        connection = conn
        return true
    }

    public func close() {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
    }

    public static func fourCC(_ key: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in key.utf8.prefix(4) {
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    private func callSMC(_ input: SMCKeyData) -> (kern_return_t, SMCKeyData) {
        var inputCopy = input
        var output = SMCKeyData()
        let structSize = MemoryLayout<SMCKeyData>.size
        var outputSize = structSize
        let kr = IOConnectCallStructMethod(
            connection,
            Self.kSMCHandleYPCEvent,
            &inputCopy,
            structSize,
            &output,
            &outputSize
        )
        return (kr, output)
    }

    private func readKeyInfo(_ key: String) -> SMCKeyInfoData? {
        guard open() else { return nil }
        var input = SMCKeyData()
        input.key = Self.fourCC(key)
        input.data8 = Self.kSMCGetKeyInfo
        let (kr, output) = callSMC(input)
        guard kr == kIOReturnSuccess, output.result == 0, output.keyInfo.dataSize > 0 else {
            return nil
        }
        return output.keyInfo
    }

    public func readRawBytes(_ key: String) -> (type: UInt32, bytes: [UInt8])? {
        guard let info = readKeyInfo(key) else { return nil }
        var input = SMCKeyData()
        input.key = Self.fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Self.kSMCReadKey
        let (kr, output) = callSMC(input)
        guard kr == kIOReturnSuccess, output.result == 0 else { return nil }

        let raw: [UInt8] = withUnsafeBytes(of: output.bytes) { buf in
            Array(buf.prefix(Int(min(info.dataSize, 32))))
        }
        return (info.dataType, raw)
    }

    public func readNumber(_ key: String) -> Double? {
        guard let (dataType, bytes) = readRawBytes(key) else { return nil }
        let fltType = Self.fourCC("flt ")
        let fpe2Type = Self.fourCC("fpe2")
        let ui8Type = Self.fourCC("ui8 ")
        let ui16Type = Self.fourCC("ui16")
        let sp78Type = Self.fourCC("sp78")

        switch dataType {
        case fltType where bytes.count >= 4:
            let bits = UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
            return Double(Float(bitPattern: bits))
        case fpe2Type where bytes.count >= 2:
            let val = (UInt16(bytes[0]) << 6) | (UInt16(bytes[1]) >> 2)
            return Double(val)
        case ui8Type where bytes.count >= 1:
            return Double(bytes[0])
        case ui16Type where bytes.count >= 2:
            let val = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(val)
        case sp78Type where bytes.count >= 2:
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw) / 256.0
        default:
            return nil
        }
    }

    @discardableResult
    public func writeNumber(_ key: String, value: Double) -> Bool {
        guard let info = readKeyInfo(key) else { return false }
        let fltType = Self.fourCC("flt ")
        let fpe2Type = Self.fourCC("fpe2")
        let ui8Type = Self.fourCC("ui8 ")
        let ui16Type = Self.fourCC("ui16")

        var payload = [UInt8](repeating: 0, count: Int(min(info.dataSize, 32)))
        switch info.dataType {
        case fltType where payload.count >= 4:
            let bits = Float(value).bitPattern
            payload[0] = UInt8(bits & 0xFF)
            payload[1] = UInt8((bits >> 8) & 0xFF)
            payload[2] = UInt8((bits >> 16) & 0xFF)
            payload[3] = UInt8((bits >> 24) & 0xFF)
        case fpe2Type where payload.count >= 2:
            let shifted = UInt16(max(0, min(16383, Int(value.rounded())))) << 2
            payload[0] = UInt8((shifted >> 8) & 0xFF)
            payload[1] = UInt8(shifted & 0xFF)
        case ui8Type where payload.count >= 1:
            payload[0] = UInt8(max(0, min(255, Int(value.rounded()))))
        case ui16Type where payload.count >= 2:
            let v = UInt16(max(0, min(65535, Int(value.rounded()))))
            payload[0] = UInt8((v >> 8) & 0xFF)
            payload[1] = UInt8(v & 0xFF)
        default:
            return false
        }

        var input = SMCKeyData()
        input.key = Self.fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.keyInfo.dataType = info.dataType
        input.data8 = Self.kSMCWriteKey
        withUnsafeMutableBytes(of: &input.bytes) { dst in
            for i in 0..<min(payload.count, dst.count) {
                dst[i] = payload[i]
            }
        }
        let (kr, output) = callSMC(input)
        return kr == kIOReturnSuccess && output.result == 0
    }

    /// Applies Auto or Manual RPM directly via AppleSMC (handles both Apple Silicon `F{i}Md`/`Ftst` and Intel `FS! `).
    public func applyFanSetting(fanIndex: Int, mode: FanControlMode, targetRPM: Double) -> Bool {
        guard open() else { return false }
        let modeKey = "F\(fanIndex)Md"
        let targetKey = "F\(fanIndex)Tg"

        switch mode {
        case .auto:
            // Try Apple Silicon per-fan mode key first, then Intel force-bitmask fallback
            let okMode = writeNumber(modeKey, value: 0)
            if okMode {
                _ = writeNumber("Ftst", value: 0)
                return true
            }
            if let currentMask = readNumber("FS! ") {
                let cleared = Int(currentMask) & ~(1 << fanIndex)
                return writeNumber("FS! ", value: Double(cleared))
            }
            return false

        case .manual:
            // On M2/M3/M4 Apple Silicon, writing Ftst=1 unlocks thermalmonitord manual override when privileged
            _ = writeNumber("Ftst", value: 1)
            let okMode = writeNumber(modeKey, value: 1)
            let okTarget = writeNumber(targetKey, value: targetRPM)
            if okMode && okTarget {
                return true
            }
            if let currentMask = readNumber("FS! ") {
                let updated = Int(currentMask) | (1 << fanIndex)
                if writeNumber("FS! ", value: Double(updated)) {
                    return writeNumber(targetKey, value: targetRPM)
                }
            }
            return false
        }
    }

    /// Reads CPU/SoC die temperature across Apple Silicon (`Tp09`/`Tp01`/`Tp05`) and Intel (`TC0P`/`TC0D`) sensors.
    public func readCPUTemperature() -> Double? {
        let candidateKeys = ["Tp09", "Tp01", "Tp05", "Tp0D", "TC0P", "TC0D", "TC0E"]
        var readings: [Double] = []
        for key in candidateKeys {
            if let val = readNumber(key), val > 10.0, val < 125.0 {
                readings.append(val)
            }
        }
        guard !readings.isEmpty else { return nil }
        return readings.max()
    }
}

/// Modular SMC Fan Controller supporting Left Fan (Fan 0), Right Fan (Fan 1) independently,
/// plus global Auto mode and automatic thermal overheat fail-safe (> 88°C).
@MainActor
public final class FanControllerModule: ObservableObject, IsleModule {
    public let id = "fan-controller"
    public let title = "Fan Controller"
    public let summary = "Independent Left & Right Mac fan control with Auto mode and 88°C thermal fail-safe"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var fans: [FanChannelState] = []
    @Published public private(set) var cpuTempCelsius: Double?
    @Published public private(set) var isFanlessMac: Bool = false
    @Published public private(set) var statusMessage: String = ""

    private weak var bus: IslandEventBus?
    private let smc = AppleSMCClient()
    private var pollTask: Task<Void, Never>?
    private var sleepObserver: NSObjectProtocol?

    public init(bus: IslandEventBus? = nil) {
        self.bus = bus
    }

    public var isAllAuto: Bool {
        fans.allSatisfy { $0.mode == .auto }
    }

    public var primaryRPMText: String {
        guard let maxRPM = fans.map(\.actualRPM).max(), maxRPM > 0 else {
            return isFanlessMac ? "Fanless" : "0 RPM"
        }
        if maxRPM >= 1000 {
            return String(format: "%.1fk", maxRPM / 1000.0)
        }
        return "\(Int(maxRPM))"
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        refreshSensors()

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resetAllFansToAuto(allowAdminPrompt: false)
            }
        }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                self?.refreshSensors()
            }
        }
    }

    public func stop() {
        resetAllFansToAuto(allowAdminPrompt: false)
        isRunning = false
        pollTask?.cancel()
        pollTask = nil
        if let obs = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            sleepObserver = nil
        }
        smc.close()
    }

    private struct SMCSensorSnapshot: Sendable {
        let isFanless: Bool
        let cpuTemp: Double?
        let fans: [FanChannelState]
    }

    public func refreshSensors() {
        let client = smc
        Task { @MainActor [weak self] in
            let snapshot = await Task.detached(priority: .utility) { () -> SMCSensorSnapshot in
                let count = Int((client.readNumber("FNum") ?? 0).rounded())
                let temp = client.readCPUTemperature()
                if count <= 0 {
                    return SMCSensorSnapshot(isFanless: true, cpuTemp: temp, fans: [])
                }

                var updated: [FanChannelState] = []
                for idx in 0..<min(count, 4) {
                    let actual = client.readNumber("F\(idx)Ac") ?? 0
                    let minR = client.readNumber("F\(idx)Mn") ?? 1200
                    let maxR = max(minR + 500, client.readNumber("F\(idx)Mx") ?? 6000)
                    let target = client.readNumber("F\(idx)Tg") ?? actual
                    let modeVal = client.readNumber("F\(idx)Md") ?? 0
                    let mode: FanControlMode = modeVal >= 1 ? .manual : .auto

                    let label: String
                    if count == 1 {
                        label = "System Fan"
                    } else if idx == 0 {
                        label = "Left Fan"
                    } else if idx == 1 {
                        label = "Right Fan"
                    } else {
                        label = "Fan \(idx + 1)"
                    }

                    updated.append(
                        FanChannelState(
                            id: idx,
                            name: label,
                            actualRPM: actual,
                            minRPM: minR,
                            maxRPM: maxR,
                            targetRPM: FanSafetyPolicy.clampRPM(target, minRPM: minR, maxRPM: maxR),
                            mode: mode
                        )
                    )
                }
                return SMCSensorSnapshot(isFanless: false, cpuTemp: temp, fans: updated)
            }.value

            guard let self else { return }

            if let t = snapshot.cpuTemp {
                if self.cpuTempCelsius == nil || abs((self.cpuTempCelsius ?? 0) - t) >= 0.5 {
                    self.cpuTempCelsius = t
                }
            } else if self.cpuTempCelsius != nil {
                self.cpuTempCelsius = nil
            }

            if snapshot.isFanless {
                if !self.isFanlessMac { self.isFanlessMac = true }
                if !self.fans.isEmpty { self.fans = [] }
                return
            }

            if self.isFanlessMac { self.isFanlessMac = false }
            let changed = snapshot.fans.count != self.fans.count || zip(snapshot.fans, self.fans).contains { lhs, rhs in
                lhs.mode != rhs.mode
                    || abs(lhs.actualRPM - rhs.actualRPM) >= 25
                    || abs(lhs.targetRPM - rhs.targetRPM) >= 25
            }
            if changed {
                self.fans = snapshot.fans
            }

            // Thermal fail-safe: revert manual fans to Auto if SoC/CPU hits >= 88°C
            if FanSafetyPolicy.shouldAutoRevertToAuto(temperatureCelsius: self.cpuTempCelsius, fans: self.fans) {
                self.statusMessage = "Thermal fail-safe (≥88°C): reverted fans to Auto"
                self.resetAllFansToAuto(allowAdminPrompt: false)
                self.bus?.showHUD(title: "Thermal Fail-Safe → Auto Fan", level: 1.0, durationNanoseconds: 2_000_000_000)
            }
        }
    }

    /// Sets an individual fan (Left = 0, Right = 1) to Manual at a clamped RPM.
    public func setManualSpeed(fanID: Int, rpm: Double) {
        guard let idx = fans.firstIndex(where: { $0.id == fanID }) else { return }
        let clamped = FanSafetyPolicy.clampRPM(rpm, minRPM: fans[idx].minRPM, maxRPM: fans[idx].maxRPM)
        fans[idx].mode = .manual
        fans[idx].targetRPM = clamped
        applySettingWithElevationFallback(fanIndex: fanID, mode: .manual, rpm: clamped, allowAdminPrompt: true)
    }

    /// Sets an individual fan back to macOS Auto control.
    public func setFanAuto(fanID: Int) {
        guard let idx = fans.firstIndex(where: { $0.id == fanID }) else { return }
        fans[idx].mode = .auto
        applySettingWithElevationFallback(fanIndex: fanID, mode: .auto, rpm: 0, allowAdminPrompt: true)
    }

    /// Sets all detected fans to macOS Auto control.
    public func resetAllFansToAuto(allowAdminPrompt: Bool = true) {
        guard !fans.isEmpty else { return }
        for i in fans.indices {
            fans[i].mode = .auto
        }
        let fanIDs = fans.map(\.id)
        for id in fanIDs {
            if smc.applyFanSetting(fanIndex: id, mode: .auto, targetRPM: 0) {
                continue
            }
            if allowAdminPrompt {
                runElevatedSMCCommand(args: ["--smc-write", "all", "auto", "0"])
                return
            }
        }
    }

    /// Quick cycle for the Orbital Fan button: Auto -> Max Blast -> Auto.
    public func cycleQuickPreset() {
        guard !fans.isEmpty else {
            statusMessage = "Fanless Mac — thermal monitor only"
            return
        }
        if isAllAuto {
            for i in fans.indices {
                fans[i].mode = .manual
                fans[i].targetRPM = fans[i].maxRPM
            }
            let maxTarget = fans.first?.maxRPM ?? 5500
            applyAllManualWithElevationFallback(rpm: maxTarget)
        } else {
            resetAllFansToAuto(allowAdminPrompt: true)
        }
    }

    private func applySettingWithElevationFallback(
        fanIndex: Int,
        mode: FanControlMode,
        rpm: Double,
        allowAdminPrompt: Bool
    ) {
        if smc.applyFanSetting(fanIndex: fanIndex, mode: mode, targetRPM: rpm) {
            statusMessage = ""
            refreshSensors()
            return
        }
        guard allowAdminPrompt else { return }
        let modeArg = mode == .auto ? "auto" : "manual"
        runElevatedSMCCommand(args: ["--smc-write", "\(fanIndex)", modeArg, "\(Int(rpm.rounded()))"])
    }

    private func applyAllManualWithElevationFallback(rpm: Double) {
        var allDirectOK = true
        for fan in fans {
            if !smc.applyFanSetting(fanIndex: fan.id, mode: .manual, targetRPM: fan.maxRPM) {
                allDirectOK = false
            }
        }
        if allDirectOK {
            statusMessage = ""
            refreshSensors()
            return
        }
        runElevatedSMCCommand(args: ["--smc-write", "all", "manual", "\(Int(rpm.rounded()))"])
    }

    private func runElevatedSMCCommand(args: [String]) {
        guard let exe = Bundle.main.executablePath else {
            statusMessage = "Read-only SMC (bundled app required for admin fan control)"
            return
        }
        let escapedExe = exe.replacingOccurrences(of: "'", with: "'\\''")
        let joinedArgs = args.joined(separator: " ")
        let shellCmd = "'\(escapedExe)' \(joinedArgs)"
        let script = "do shell script \"\(shellCmd)\" with administrator privileges"

        Task { @MainActor [weak self] in
            let exitCode = await Task.detached(priority: .userInitiated) {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", script]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    return proc.terminationStatus
                } catch {
                    return -1
                }
            }.value

            guard let self else { return }
            if exitCode == 0 {
                self.statusMessage = ""
                self.refreshSensors()
            } else {
                self.statusMessage = "Admin approval needed to adjust SMC fan speed (read-only active)"
                self.refreshSensors()
            }
        }
    }
}
