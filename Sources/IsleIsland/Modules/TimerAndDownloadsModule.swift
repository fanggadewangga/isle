import AppKit
import Foundation
import IsleCore

/// Pure formatter for Timer & Stopwatch durations (tested deterministically).
public enum TimerFormatter {
    public static func format(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

public struct DownloadFileEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let byteSize: Int64
    public let modifiedAt: Date
}

/// Vorssaint-style Timer/Pomodoro + Stopwatch (with Dynamic Island live activity),
/// recent `~/Downloads` tray, and 1-click Paste as Plain Text.
@MainActor
public final class TimerAndDownloadsModule: ObservableObject, IsleModule {
    public let id = "timer-pomodoro"
    public let title = "Timer, Stopwatch & Downloads"
    public let summary = "Focus timers & stopwatch in the Dynamic Island plus recent ~/Downloads access"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public private(set) var isRunning = false

    // Timer / Pomodoro
    @Published public private(set) var timerActive = false
    @Published public private(set) var timerRemainingSeconds: Int = 25 * 60
    @Published public private(set) var timerTotalSeconds: Int = 25 * 60
    @Published public var timerLabel: String = "Focus"

    // Stopwatch
    @Published public private(set) var stopwatchActive = false
    @Published public private(set) var stopwatchElapsedSeconds: Int = 0

    // Recent Downloads
    @Published public private(set) var recentDownloads: [DownloadFileEntry] = []

    private weak var bus: IslandEventBus?
    private var timerTask: Task<Void, Never>?
    private var stopwatchTask: Task<Void, Never>?

    public init(bus: IslandEventBus? = nil) {
        self.bus = bus
    }

    public func start() {
        isRunning = true
    }

    public func stop() {
        stopTimer()
        stopStopwatch()
        isRunning = false
    }

    // MARK: - Countdown Timer / Pomodoro

    public func startTimer(minutes: Int, label: String = "Focus") {
        let secs = max(10, minutes * 60)
        timerTotalSeconds = secs
        timerRemainingSeconds = secs
        timerLabel = label
        resumeTimer()
    }

    public func resumeTimer() {
        guard !timerActive, timerRemainingSeconds > 0 else { return }
        timerActive = true
        updateCompactActivity()
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.timerActive else { break }
                if self.timerRemainingSeconds <= 1 {
                    self.timerRemainingSeconds = 0
                    self.timerActive = false
                    self.bus?.setCompactActivity(nil)
                    self.bus?.showHUD(title: "\(self.timerLabel) Complete!", level: 1.0, durationNanoseconds: 2_600_000_000)
                    NSSound(named: NSSound.Name("Glass"))?.play()
                    break
                }
                self.timerRemainingSeconds -= 1
                self.updateCompactActivity()
            }
        }
    }

    public func pauseTimer() {
        timerActive = false
        timerTask?.cancel()
        timerTask = nil
        bus?.setCompactActivity(nil)
    }

    public func stopTimer() {
        pauseTimer()
        timerRemainingSeconds = timerTotalSeconds
    }

    private func updateCompactActivity() {
        if timerActive {
            bus?.setCompactActivity("\(timerLabel) \(TimerFormatter.format(seconds: timerRemainingSeconds))")
        } else if stopwatchActive {
            bus?.setCompactActivity("⏱ \(TimerFormatter.format(seconds: stopwatchElapsedSeconds))")
        }
    }

    // MARK: - Stopwatch

    public func toggleStopwatch() {
        if stopwatchActive {
            stopwatchActive = false
            stopwatchTask?.cancel()
            stopwatchTask = nil
            if !timerActive { bus?.setCompactActivity(nil) }
        } else {
            stopwatchActive = true
            updateCompactActivity()
            stopwatchTask?.cancel()
            stopwatchTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self, self.stopwatchActive else { break }
                    self.stopwatchElapsedSeconds += 1
                    if !self.timerActive {
                        self.updateCompactActivity()
                    }
                }
            }
        }
    }

    public func stopStopwatch() {
        stopwatchActive = false
        stopwatchTask?.cancel()
        stopwatchTask = nil
        stopwatchElapsedSeconds = 0
        if !timerActive { bus?.setCompactActivity(nil) }
    }

    // MARK: - Recent ~/Downloads

    public func refreshDownloads(limit: Int = 15) {
        let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: (NSHomeDirectory() as NSString).appendingPathComponent("Downloads"))

        Task { @MainActor [weak self] in
            let entries = await Task.detached(priority: .utility) { () -> [DownloadFileEntry] in
                let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isHiddenKey]
                guard let urls = try? FileManager.default.contentsOfDirectory(
                    at: downloadsURL,
                    includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles]
                ) else { return [] }

                return urls.compactMap { url in
                    guard let vals = try? url.resourceValues(forKeys: Set(keys)),
                          vals.isHidden != true
                    else { return nil }
                    return DownloadFileEntry(
                        id: url.path,
                        url: url,
                        name: url.lastPathComponent,
                        byteSize: Int64(vals.fileSize ?? 0),
                        modifiedAt: vals.contentModificationDate ?? .distantPast
                    )
                }
                .sorted { $0.modifiedAt > $1.modifiedAt }
                .prefix(limit)
                .map { $0 }
            }.value
            self?.recentDownloads = entries
        }
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func airDropFile(_ url: URL) {
        if let svc = NSSharingService(named: .sendViaAirDrop) {
            svc.perform(withItems: [url])
        }
    }

    public func trashDownload(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        refreshDownloads()
    }

    // MARK: - Paste as Plain Text

    /// Strips all RTF/HTML formatting from the current clipboard, leaving clean UTF-8 plain text.
    @discardableResult
    public func stripClipboardFormatting() -> Bool {
        let pb = NSPasteboard.general
        guard let plain = pb.string(forType: .string) else { return false }
        pb.clearContents()
        pb.setString(plain, forType: .string)
        bus?.showHUD(title: "Plain Text Ready", level: 1.0, durationNanoseconds: 1_000_000_000)
        return true
    }
}
