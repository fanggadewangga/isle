import Darwin
import Foundation
import IsleCore

public struct ListeningPortEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let port: Int
    public let address: String
    public let pid: Int32
    public let processName: String
    public let user: String

    public init(port: Int, address: String, pid: Int32, processName: String, user: String) {
        self.id = "\(pid):\(port):\(address)"
        self.port = port
        self.address = address
        self.pid = pid
        self.processName = processName
        self.user = user
    }
}

public struct ProcessItem: Identifiable, Equatable, Sendable {
    public let id: Int32
    public let name: String
    public let cpuPercent: Double
    public let memoryMB: Double

    public init(id: Int32, name: String, cpuPercent: Double, memoryMB: Double) {
        self.id = id
        self.name = name
        self.cpuPercent = cpuPercent
        self.memoryMB = memoryMB
    }
}

public enum PortListParser {
    /// Parses `lsof -iTCP -sTCP:LISTEN -P -n` lines into structured listening port records.
    public static func parseLsofOutput(_ text: String) -> [ListeningPortEntry] {
        var results: [ListeningPortEntry] = []
        var seen = Set<String>()

        for line in text.components(separatedBy: .newlines).dropFirst() {
            let cols = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard cols.count >= 9, let pid = Int32(cols[1]) else { continue }
            let command = cols[0]
            let user = cols[2]
            // Typically cols[8] is `*:3000` or `127.0.0.1:8080` followed by `(LISTEN)`
            let nameField = cols.count >= 10 && cols.last == "(LISTEN)" ? cols[cols.count - 2] : cols[8]
            guard let colonIdx = nameField.lastIndex(of: ":") else { continue }
            let portStr = String(nameField[nameField.index(after: colonIdx)...])
            guard let port = Int(portStr) else { continue }
            let addr = String(nameField[..<colonIdx])

            let entry = ListeningPortEntry(
                port: port,
                address: addr,
                pid: pid,
                processName: command,
                user: user
            )
            if seen.insert(entry.id).inserted {
                results.append(entry)
            }
        }
        return results.sorted { $0.port < $1.port }
    }
}

/// Zero-load Port Manager & Kill Process module (scans only on demand).
@MainActor
public final class PortProcessModule: ObservableObject, IsleModule {
    public let id = "port-manager"
    public let title = "Port Manager & Kill Process"
    public let summary = "Inspect active listening TCP ports and running processes, then terminate stuck servers cleanly"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var ports: [ListeningPortEntry] = []
    @Published public private(set) var processes: [ProcessItem] = []
    @Published public var searchQuery: String = ""
    @Published public private(set) var statusMessage: String = ""

    public init() {}

    public func start() { isRunning = true }
    public func stop() { isRunning = false }

    public var filteredPorts: [ListeningPortEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return ports }
        return ports.filter {
            "\($0.port)".contains(q) || $0.processName.lowercased().contains(q) || "\($0.pid)".contains(q)
        }
    }

    public var filteredProcesses: [ProcessItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(processes.prefix(30)) }
        return processes.filter {
            $0.name.lowercased().contains(q) || "\($0.id)".contains(q)
        }
    }

    public func refresh() {
        Task { @MainActor [weak self] in
            let data = await Task.detached(priority: .userInitiated) {
                let lsofOut = Self.exec("/usr/sbin/lsof", args: ["-iTCP", "-sTCP:LISTEN", "-P", "-n"])
                let psOut = Self.exec("/bin/ps", args: ["-axo", "pid=,pcpu=,rss=,comm="])
                let parsedPorts = PortListParser.parseLsofOutput(lsofOut)
                let parsedProcs = Self.parsePS(psOut)
                return (parsedPorts, parsedProcs)
            }.value

            guard let self else { return }
            self.ports = data.0
            self.processes = data.1
            self.statusMessage = "\(data.0.count) active listening ports • \(data.1.count) processes"
        }
    }

    public func terminate(pid: Int32, force: Bool = false) {
        guard pid > 1, pid != getpid() else { return }
        let sig = force ? SIGKILL : SIGTERM
        if kill(pid, sig) == 0 {
            statusMessage = "\(force ? "Force-killed" : "Terminated") PID \(pid)"
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                self?.refresh()
            }
        } else {
            statusMessage = "Permission denied terminating PID \(pid) (owned by another user/root)"
        }
    }

    private nonisolated static func parsePS(_ text: String) -> [ProcessItem] {
        var list: [ProcessItem] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 4,
                  let pid = Int32(parts[0]),
                  let cpu = Double(parts[1]),
                  let rssKB = Double(parts[2])
            else { continue }
            let fullCmd = String(parts[3])
            let baseName = URL(fileURLWithPath: fullCmd).lastPathComponent
            list.append(ProcessItem(id: pid, name: baseName, cpuPercent: cpu, memoryMB: rssKB / 1024.0))
        }
        return list.sorted { $0.memoryMB > $1.memoryMB }
    }

    private nonisolated static func exec(_ path: String, args: [String]) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
