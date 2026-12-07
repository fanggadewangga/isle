import AppKit
import Foundation
import IsleCore

public struct EnvEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public var key: String
    public var value: String
    public let isManaged: Bool
    public let isSecret: Bool

    public init(key: String, value: String, isManaged: Bool) {
        self.id = "\(isManaged ? "m" : "e"):\(key)"
        self.key = key
        self.value = value
        self.isManaged = isManaged
        self.isSecret = EnvFileParser.isLikelySecretKey(key)
    }
}

/// Pure, safe parser & writer for shell profiles (`~/.zshrc`, `~/.zshenv`) and `.env` project files.
/// Never destroys existing shell lines: managed variables are stored inside a delimited `# >>> isle-env >>>` block.
public enum EnvFileParser {
    public static let blockStart = "# >>> isle-env >>>"
    public static let blockEnd = "# <<< isle-env <<<"

    private static let secretPatterns = [
        "KEY", "TOKEN", "SECRET", "PASS", "PWD", "AUTH", "CREDENTIAL", "PRIVATE", "API",
    ]

    public static func isLikelySecretKey(_ key: String) -> Bool {
        let upper = key.uppercased()
        return secretPatterns.contains { upper.contains($0) }
    }

    public static func isValidEnvKey(_ key: String) -> Bool {
        guard let first = key.first, first.isLetter || first == "_" else { return false }
        return key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    public static func parse(content: String, isDotEnv: Bool) -> [EnvEntry] {
        var entries: [EnvEntry] = []
        var seenKeys: [String: Int] = [:]
        var inManagedBlock = false

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line == blockStart {
                inManagedBlock = true
                continue
            }
            if line == blockEnd {
                inManagedBlock = false
                continue
            }
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }

            let assignment: String
            if line.hasPrefix("export ") {
                assignment = String(line.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces)
            } else if isDotEnv {
                assignment = line
            } else {
                continue
            }

            guard let eqIdx = assignment.firstIndex(of: "=") else { continue }
            let key = String(assignment[..<eqIdx]).trimmingCharacters(in: .whitespaces)
            guard isValidEnvKey(key) else { continue }

            var val = String(assignment[assignment.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            if (val.hasPrefix("\"") && val.hasSuffix("\"")) || (val.hasPrefix("'") && val.hasSuffix("'")), val.count >= 2 {
                val = String(val.dropFirst().dropLast())
            }

            let entry = EnvEntry(key: key, value: val, isManaged: isDotEnv || inManagedBlock)
            if let existingIdx = seenKeys[key] {
                entries[existingIdx] = entry
            } else {
                seenKeys[key] = entries.count
                entries.append(entry)
            }
        }
        return entries
    }

    /// Rewrites only the `# >>> isle-env >>>` block in a shell profile (or all managed keys in a `.env` file),
    /// preserving all user comments and scripts verbatim.
    public static func serialize(
        originalContent: String,
        managedEntries: [EnvEntry],
        isDotEnv: Bool
    ) -> String {
        if isDotEnv {
            let lines = managedEntries
                .sorted { $0.key < $1.key }
                .map { "\($0.key)=\(escapeValue($0.value))" }
            return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
        }

        // Strip previous managed block while preserving everything else
        var preservedLines: [String] = []
        var skipping = false
        for line in originalContent.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == blockStart {
                skipping = true
                continue
            }
            if trimmed == blockEnd {
                skipping = false
                continue
            }
            if !skipping {
                preservedLines.append(line)
            }
        }

        while preservedLines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            preservedLines.removeLast()
        }

        guard !managedEntries.isEmpty else {
            return preservedLines.joined(separator: "\n") + (preservedLines.isEmpty ? "" : "\n")
        }

        var block: [String] = [blockStart]
        for entry in managedEntries.sorted(by: { $0.key < $1.key }) {
            block.append("export \(entry.key)=\(escapeValue(entry.value))")
        }
        block.append(blockEnd)

        if !preservedLines.isEmpty {
            preservedLines.append("")
        }
        preservedLines.append(contentsOf: block)
        return preservedLines.joined(separator: "\n") + "\n"
    }

    private static func escapeValue(_ raw: String) -> String {
        let escaped = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

/// Safe Environment Variables manager supporting `~/.zshrc`, `~/.zshenv`, and custom `.env` project files.
@MainActor
public final class EnvManagerModule: ObservableObject, IsleModule {
    public let id = "env-manager"
    public let title = "Environment Variables"
    public let summary = "Safely view, mask secrets, edit, and manage ~/.zshrc, ~/.zshenv, or project .env variables"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false
    @Published public var selectedFilePath: String
    @Published public private(set) var entries: [EnvEntry] = []
    @Published public var searchQuery: String = ""
    @Published public var revealedKeys: Set<String> = []
    @Published public private(set) var statusMessage: String = ""

    public var isDotEnvMode: Bool {
        URL(fileURLWithPath: selectedFilePath).lastPathComponent.hasPrefix(".env")
    }

    public init() {
        self.selectedFilePath = (NSHomeDirectory() as NSString).appendingPathComponent(".zshrc")
    }

    public func start() {
        isRunning = true
    }

    public func stop() {
        isRunning = false
    }

    public var presetProfiles: [(label: String, path: String)] {
        let home = NSHomeDirectory() as NSString
        return [
            ("~/.zshrc", home.appendingPathComponent(".zshrc")),
            ("~/.zshenv", home.appendingPathComponent(".zshenv")),
            ("~/.bash_profile", home.appendingPathComponent(".bash_profile")),
        ]
    }

    public var filteredEntries: [EnvEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter {
            $0.key.lowercased().contains(q) || (!$0.isSecret && $0.value.lowercased().contains(q))
        }
    }

    public func loadSelectedFile() {
        let url = URL(fileURLWithPath: selectedFilePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            entries = []
            statusMessage = "File not found yet — adding a variable will create it safely."
            return
        }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            entries = EnvFileParser.parse(content: content, isDotEnv: isDotEnvMode)
            statusMessage = "Loaded \(entries.count) variables from \(url.lastPathComponent)"
        } catch {
            statusMessage = "Could not read \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    public func chooseProjectDotEnvFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.title = "Select a .env or shell profile file"
        if panel.runModal() == .OK, let url = panel.url {
            selectedFilePath = url.path
            loadSelectedFile()
        }
    }

    public func upsertVariable(key: String, value: String) {
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EnvFileParser.isValidEnvKey(cleanKey) else {
            statusMessage = "Invalid key name (use A-Z, 0-9, underscore; must not start with a digit)."
            return
        }

        let url = URL(fileURLWithPath: selectedFilePath)
        let original = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        var managed = entries.filter(\.isManaged)
        let newEntry = EnvEntry(key: cleanKey, value: value, isManaged: true)

        if let idx = managed.firstIndex(where: { $0.key == cleanKey }) {
            managed[idx] = newEntry
        } else {
            managed.append(newEntry)
        }

        writeWithBackup(original: original, managed: managed, to: url)
    }

    public func deleteVariable(_ entry: EnvEntry) {
        guard entry.isManaged else {
            statusMessage = "\(entry.key) is outside Isle's managed block — edit \(URL(fileURLWithPath: selectedFilePath).lastPathComponent) directly to remove it."
            return
        }
        let url = URL(fileURLWithPath: selectedFilePath)
        let original = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let managed = entries.filter { $0.isManaged && $0.key != entry.key }
        writeWithBackup(original: original, managed: managed, to: url)
    }

    public func copyValue(_ entry: EnvEntry) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(entry.value, forType: .string)
        statusMessage = "Copied \(entry.key) value to clipboard"
    }

    public func toggleReveal(_ key: String) {
        if revealedKeys.contains(key) {
            revealedKeys.remove(key)
        } else {
            revealedKeys.insert(key)
        }
    }

    private func writeWithBackup(original: String, managed: [EnvEntry], to url: URL) {
        let updated = EnvFileParser.serialize(
            originalContent: original,
            managedEntries: managed,
            isDotEnv: isDotEnvMode
        )
        do {
            if !original.isEmpty {
                let backupURL = URL(fileURLWithPath: url.path + ".isle.bak")
                try? original.write(to: backupURL, atomically: true, encoding: .utf8)
            }
            try updated.write(to: url, atomically: true, encoding: .utf8)
            if isDotEnvMode {
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
            loadSelectedFile()
            statusMessage = "Saved to \(url.lastPathComponent) (backup kept at .isle.bak) • run `source \(url.lastPathComponent)` in open terminals"
        } catch {
            statusMessage = "Failed to save: \(error.localizedDescription)"
        }
    }
}
