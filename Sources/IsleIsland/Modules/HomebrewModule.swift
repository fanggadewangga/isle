import Foundation
import IsleCore

public struct BrewPackageItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let kind: String // "Formula" or "Cask"
    public let installedVersion: String
    public let latestVersion: String?

    public var isOutdated: Bool { latestVersion != nil }

    public init(id: String, name: String, kind: String, installedVersion: String, latestVersion: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
    }
}

/// Pure parser for `brew outdated --json=v2` output so it can be unit tested deterministically.
public enum BrewOutputParser {
    public static func parseOutdatedJSON(_ data: Data) -> [BrewPackageItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var results: [BrewPackageItem] = []

        if let formulae = root["formulae"] as? [[String: Any]] {
            for f in formulae {
                guard let name = f["name"] as? String else { continue }
                let installed = (f["installed_versions"] as? [String])?.first ?? "?"
                let current = f["current_version"] as? String ?? "latest"
                results.append(
                    BrewPackageItem(
                        id: "formula:\(name)",
                        name: name,
                        kind: "Formula",
                        installedVersion: installed,
                        latestVersion: current
                    )
                )
            }
        }

        if let casks = root["casks"] as? [[String: Any]] {
            for c in casks {
                guard let name = c["name"] as? String else { continue }
                let installed = (c["installed_versions"] as? [String])?.first
                    ?? (c["installed_versions"] as? String)
                    ?? "?"
                let current = c["current_version"] as? String ?? "latest"
                results.append(
                    BrewPackageItem(
                        id: "cask:\(name)",
                        name: name,
                        kind: "Cask",
                        installedVersion: installed,
                        latestVersion: current
                    )
                )
            }
        }

        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Zero-load Homebrew management module (runs only when user opens Homebrew settings or clicks Refresh).
@MainActor
public final class HomebrewModule: ObservableObject, IsleModule {
    public let id = "homebrew-manager"
    public let title = "Homebrew"
    public let summary = "Inspect installed formulae/casks, check outdated packages, upgrade, and run brew cleanup"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public private(set) var isBusy = false
    @Published public private(set) var brewPath: String?
    @Published public private(set) var outdated: [BrewPackageItem] = []
    @Published public private(set) var formulae: [String] = []
    @Published public private(set) var casks: [String] = []
    @Published public private(set) var logOutput: String = ""
    @Published public var searchQuery: String = ""

    public init() {
        self.brewPath = Self.detectBrewBinary()
    }

    public func start() {
        isRunning = true
        brewPath = Self.detectBrewBinary()
    }

    public func stop() {
        isRunning = false
    }

    public static func detectBrewBinary() -> String? {
        let candidates = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public func refresh() {
        guard let brew = brewPath ?? Self.detectBrewBinary() else {
            logOutput = "Homebrew not found at /opt/homebrew/bin/brew or /usr/local/bin/brew."
            return
        }
        brewPath = brew
        guard !isBusy else { return }
        isBusy = true
        logOutput = "Checking Homebrew packages..."

        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                let outdatedRes = Self.runBrew(brew, args: ["outdated", "--json=v2"])
                let formulaeRes = Self.runBrew(brew, args: ["list", "--formula", "-1"])
                let casksRes = Self.runBrew(brew, args: ["list", "--cask", "-1"])
                let parsedOutdated = BrewOutputParser.parseOutdatedJSON(outdatedRes.data)
                let fList = formulaeRes.text.split(separator: "\n").map(String.init).sorted()
                let cList = casksRes.text.split(separator: "\n").map(String.init).sorted()
                return (parsedOutdated, fList, cList)
            }.value

            guard let self else { return }
            self.outdated = result.0
            self.formulae = result.1
            self.casks = result.2
            self.isBusy = false
            self.logOutput = "\(result.1.count) formulae, \(result.2.count) casks • \(result.0.count) outdated"
        }
    }

    public func upgradeAll() {
        runAction(args: ["upgrade"], label: "Upgrading all Homebrew packages...")
    }

    public func upgradePackage(_ item: BrewPackageItem) {
        let args = item.kind == "Cask" ? ["upgrade", "--cask", item.name] : ["upgrade", item.name]
        runAction(args: args, label: "Upgrading \(item.name)...")
    }

    public func uninstallPackage(name: String, isCask: Bool) {
        let args = isCask ? ["uninstall", "--cask", name] : ["uninstall", name]
        runAction(args: args, label: "Uninstalling \(name)...")
    }

    public func cleanup() {
        runAction(args: ["cleanup", "--prune=all"], label: "Running brew cleanup...")
    }

    private func runAction(args: [String], label: String) {
        guard let brew = brewPath, !isBusy else { return }
        isBusy = true
        logOutput = label
        Task { @MainActor [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                Self.runBrew(brew, args: args)
            }.value
            guard let self else { return }
            self.isBusy = false
            let summary = res.text.split(separator: "\n").last.map(String.init) ?? (res.exitCode == 0 ? "Done" : "Failed (exit \(res.exitCode))")
            self.logOutput = summary
            self.refresh()
        }
    }

    private nonisolated static func runBrew(_ brewPath: String, args: [String]) -> (exitCode: Int32, data: Data, text: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: brewPath)
        proc.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (proc.terminationStatus, data, text)
        } catch {
            return (-1, Data(), error.localizedDescription)
        }
    }
}
