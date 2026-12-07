import AppKit
import Foundation
import IsleCore

@MainActor
public final class NowPlayingModule: ObservableObject, IsleModule {
    public let id = "now-playing"
    public let title = "Now Playing"
    public let summary = "Controls Spotify & Apple Music playback directly from the notch"
    public let requiredPermissions: [RequiredPermission] = [.automation]

    @Published public private(set) var isRunning = false
    @Published public private(set) var trackTitle: String = ""
    @Published public private(set) var artist: String = ""
    @Published public private(set) var sourceApp: String = ""
    @Published public private(set) var isPlaying = false

    private weak var bus: IslandEventBus?
    private var pollTask: Task<Void, Never>?

    public init(bus: IslandEventBus) {
        self.bus = bus
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshMediaState()
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        }
    }

    public func stop() {
        isRunning = false
        pollTask?.cancel()
        pollTask = nil
        bus?.setCompactActivity(nil)
    }

    public func playPause() {
        let target = sourceApp.isEmpty ? "Spotify" : sourceApp
        runAppleScriptAsync("if application \"\(target)\" is running then tell application \"\(target)\" to playpause")
        isPlaying.toggle()
    }

    public func nextTrack() {
        let target = sourceApp.isEmpty ? "Spotify" : sourceApp
        runAppleScriptAsync("if application \"\(target)\" is running then tell application \"\(target)\" to next track")
    }

    public func previousTrack() {
        let target = sourceApp.isEmpty ? "Spotify" : sourceApp
        runAppleScriptAsync("if application \"\(target)\" is running then tell application \"\(target)\" to previous track")
    }

    private func refreshMediaState() async {
        // Fast zero-subprocess check: skip spawning osascript if neither Spotify nor Music is running.
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let hasSpotify = runningIDs.contains("com.spotify.client")
        let hasMusic = runningIDs.contains("com.apple.Music")
        guard hasSpotify || hasMusic else {
            if isPlaying { isPlaying = false }
            if !trackTitle.isEmpty {
                trackTitle = ""
                artist = ""
                sourceApp = ""
                bus?.setCompactActivity(nil)
            }
            return
        }

        let script = """
        if application "Spotify" is running then
            tell application "Spotify"
                if player state is playing then
                    return "Spotify|||" & name of current track & "|||" & artist of current track & "|||1"
                end if
            end tell
        end if
        if application "Music" is running then
            tell application "Music"
                if player state is playing then
                    return "Music|||" & name of current track & "|||" & artist of current track & "|||1"
                end if
            end tell
        end if
        return ""
        """
        let result = await runAppleScriptCapture(script)
        let parts = result.components(separatedBy: "|||")
        if parts.count == 4, !parts[1].isEmpty {
            if sourceApp != parts[0] { sourceApp = parts[0] }
            if trackTitle != parts[1] { trackTitle = parts[1] }
            if artist != parts[2] { artist = parts[2] }
            let playingNow = parts[3].trimmingCharacters(in: .whitespacesAndNewlines) == "1"
            if isPlaying != playingNow { isPlaying = playingNow }
            bus?.setCompactActivity("\(trackTitle)")
        } else {
            if isPlaying { isPlaying = false }
            if trackTitle.isEmpty {
                bus?.setCompactActivity(nil)
            }
        }
    }

    private func runAppleScriptAsync(_ script: String) {
        Task.detached(priority: .utility) {
            _ = Self.execOsascript(script)
        }
    }

    private func runAppleScriptCapture(_ script: String) async -> String {
        await Task.detached(priority: .utility) {
            Self.execOsascript(script)
        }.value
    }

    private nonisolated static func execOsascript(_ script: String) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        } catch {
            return ""
        }
    }
}
