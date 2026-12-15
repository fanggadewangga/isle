import Darwin
import Foundation
import IsleCore

public struct InstalledAppEntry: Identifiable, Hashable, Sendable {
    public var id: String { appURL.path }
    public let name: String
    public let bundleID: String
    public let appURL: URL
}

public enum CleanerMode: String, CaseIterable, Identifiable, Sendable {
    case nonCriticalCaches = "Dev & Caches"
    case appLeftovers = "App Leftovers"

    public var id: String { rawValue }
}

public struct NonCriticalCacheItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let category: String
    public let detail: String
    public let resolvedPaths: [String]
    public let trashContentsOnly: Bool
    public let defaultSelected: Bool
    public let byteSize: UInt64
    public var isSelected: Bool

    public init(
        id: String,
        name: String,
        category: String,
        detail: String,
        resolvedPaths: [String],
        trashContentsOnly: Bool,
        defaultSelected: Bool,
        byteSize: UInt64,
        isSelected: Bool
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.detail = detail
        self.resolvedPaths = resolvedPaths
        self.trashContentsOnly = trashContentsOnly
        self.defaultSelected = defaultSelected
        self.byteSize = byteSize
        self.isSelected = isSelected
    }
}

/// Curated, strictly non-critical & rebuildable developer / macOS user cache targets.
/// Scans concurrently across worker shards using zero-allocation POSIX `fts_open` traversal
/// and cleans exclusively via Trash (`O(1)` APFS rename).
public enum NonCriticalCacheCatalog {
    fileprivate struct Rule: Sendable {
        let id: String
        let name: String
        let category: String
        let detail: String
        let relativePaths: [String]
        let dynamicMatchers: [(parentRelative: String, prefix: String?, suffix: String?)]
        let trashContentsOnly: Bool
        let defaultSelected: Bool
    }

    private static let rules: [Rule] = [
        Rule(
            id: "uv-cache",
            name: "uv Python Wheel Cache",
            category: "Python",
            detail: "Re-downloads Python packages on next uv run (~/.cache/uv)",
            relativePaths: [".cache/uv"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "gradle-caches",
            name: "Gradle Build & Transform Cache",
            category: "Gradle",
            detail: "Transforms, temp files & stopped daemon logs (~/.gradle/caches)",
            relativePaths: [".gradle/caches", ".gradle/.tmp", ".gradle/daemon"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "gradle-wrappers",
            name: "Gradle Wrapper Distributions",
            category: "Gradle",
            detail: "Old Gradle ZIP distributions; projects re-fetch needed version",
            relativePaths: [".gradle/wrapper/dists"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: false
        ),
        Rule(
            id: "android-studio-cache",
            name: "Android Studio Index & DerivedData",
            category: "Android",
            detail: "IDE caches & indexes (rebuilt when project opens)",
            relativePaths: [],
            dynamicMatchers: [("Library/Caches/Google", "AndroidStudio", nil)],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "pub-hosted",
            name: "Flutter / Dart Pub Cache",
            category: "Flutter",
            detail: "Cached pub packages; run flutter pub get in active projects",
            relativePaths: [".pub-cache/hosted", ".pub-cache/_temp"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: false
        ),
        Rule(
            id: "dart-server",
            name: "Dart Analysis Server Cache",
            category: "Dart",
            detail: "IDE analyzer cache (~/.dartServer), rebuilt automatically",
            relativePaths: [".dartServer"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "npm-yarn",
            name: "npm & Yarn Package Caches",
            category: "Node",
            detail: "Tarball & download caches (~/.npm, ~/Library/Caches/Yarn)",
            relativePaths: [".npm", "Library/Caches/Yarn", "Library/Caches/node-gyp"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "cocoapods-cache",
            name: "CocoaPods Download Cache",
            category: "iOS",
            detail: "Pod archive cache (~/Library/Caches/CocoaPods)",
            relativePaths: ["Library/Caches/CocoaPods"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "cocoapods-repos",
            name: "CocoaPods Legacy Spec Repos",
            category: "iOS",
            detail: "Local git spec mirrors (~/.cocoapods/repos); modern Pods uses CDN",
            relativePaths: [".cocoapods/repos"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: false
        ),
        Rule(
            id: "go-cache",
            name: "Go Build & Tool Caches",
            category: "Go",
            detail: "Compiled object cache (go-build & goimports)",
            relativePaths: ["Library/Caches/go-build", "Library/Caches/goimports"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "xcode-derived",
            name: "Xcode DerivedData & SwiftPM",
            category: "Xcode",
            detail: "Build intermediates & SwiftPM cache (rebuilds on next build)",
            relativePaths: ["Library/Developer/Xcode/DerivedData", "Library/Caches/org.swift.swiftpm"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "ios-device-support",
            name: "iOS DeviceSupport Symbols",
            category: "Xcode",
            detail: "Debug symbols extracted from connected iPhones (re-extracts on plug-in)",
            relativePaths: ["Library/Developer/Xcode/iOS DeviceSupport"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: false
        ),
        Rule(
            id: "sim-user-caches",
            name: "Simulator & Xcode User Caches",
            category: "Xcode",
            detail: "User-level CoreSimulator & Xcode caches",
            relativePaths: ["Library/Developer/CoreSimulator/Caches", "Library/Caches/com.apple.dt.Xcode"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "browser-test",
            name: "Playwright & Puppeteer Caches",
            category: "Web Test",
            detail: "Headless browser binaries (~/.cache/puppeteer, ms-playwright)",
            relativePaths: [
                "Library/Caches/ms-playwright",
                "Library/Caches/ms-playwright-go",
                ".cache/puppeteer",
                "Library/Caches/Google/Chrome-headless",
                "Library/Caches/electron",
            ],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "brew-cache",
            name: "Homebrew Download Cache",
            category: "Brew",
            detail: "Downloaded formula & cask bottles (~/Library/Caches/Homebrew)",
            relativePaths: ["Library/Caches/Homebrew"],
            dynamicMatchers: [],
            trashContentsOnly: true,
            defaultSelected: true
        ),
        Rule(
            id: "app-updaters-logs",
            name: "App Updaters & User Logs",
            category: "macOS",
            detail: "Cached installer zips (*-updater, *.ShipIt) & ~/Library/Logs",
            relativePaths: ["Library/Logs"],
            dynamicMatchers: [
                ("Library/Caches", nil, "-updater"),
                ("Library/Caches", nil, ".ShipIt"),
            ],
            trashContentsOnly: true,
            defaultSelected: true
        ),
    ]

    /// Synchronous scan (used by deterministic unit tests).
    public static func scan(
        homeURL: URL,
        previousSelection: [String: Bool] = [:]
    ) -> [NonCriticalCacheItem] {
        let canonicalHome = homeURL.resolvingSymlinksInPath().path
        var results: [NonCriticalCacheItem] = []

        for rule in rules {
            if let item = scanRule(rule, homeURL: homeURL, canonicalHome: canonicalHome, previousSelection: previousSelection) {
                results.append(item)
            }
        }
        return results.sorted { $0.byteSize > $1.byteSize }
    }

    /// Parallel multi-core scan that streams each completed cache group immediately as it finishes.
    public static func scanStreaming(
        homeURL: URL,
        previousSelection: [String: Bool] = [:],
        onItem: @escaping @Sendable (NonCriticalCacheItem) -> Void
    ) async -> [NonCriticalCacheItem] {
        let canonicalHome = homeURL.resolvingSymlinksInPath().path
        let activeRules = rules

        return await withTaskGroup(of: NonCriticalCacheItem?.self) { group in
            for rule in activeRules {
                group.addTask {
                    let uniqueURLs = resolveRuleURLs(rule, homeURL: homeURL, canonicalHome: canonicalHome)
                    guard !uniqueURLs.isEmpty else { return nil }
                    let totalBytes = await parallelByteSize(of: uniqueURLs)
                    guard totalBytes > 0 else { return nil }

                    let selected = previousSelection[rule.id] ?? rule.defaultSelected
                    let item = NonCriticalCacheItem(
                        id: rule.id,
                        name: rule.name,
                        category: rule.category,
                        detail: rule.detail,
                        resolvedPaths: uniqueURLs.map(\.path),
                        trashContentsOnly: rule.trashContentsOnly,
                        defaultSelected: rule.defaultSelected,
                        byteSize: totalBytes,
                        isSelected: selected
                    )
                    onItem(item)
                    return item
                }
            }

            var collected: [NonCriticalCacheItem] = []
            for await maybeItem in group {
                if let item = maybeItem {
                    collected.append(item)
                }
            }
            return collected.sorted { $0.byteSize > $1.byteSize }
        }
    }

    private static func scanRule(
        _ rule: Rule,
        homeURL: URL,
        canonicalHome: String,
        previousSelection: [String: Bool]
    ) -> NonCriticalCacheItem? {
        let uniqueURLs = resolveRuleURLs(rule, homeURL: homeURL, canonicalHome: canonicalHome)
        guard !uniqueURLs.isEmpty else { return nil }
        let totalBytes = uniqueURLs.reduce(UInt64(0)) { $0 + byteSize(at: $1) }
        guard totalBytes > 0 else { return nil }

        let selected = previousSelection[rule.id] ?? rule.defaultSelected
        return NonCriticalCacheItem(
            id: rule.id,
            name: rule.name,
            category: rule.category,
            detail: rule.detail,
            resolvedPaths: uniqueURLs.map(\.path),
            trashContentsOnly: rule.trashContentsOnly,
            defaultSelected: rule.defaultSelected,
            byteSize: totalBytes,
            isSelected: selected
        )
    }

    private static func resolveRuleURLs(_ rule: Rule, homeURL: URL, canonicalHome: String) -> [URL] {
        var matchedURLs: [URL] = []
        let fm = FileManager.default

        for rel in rule.relativePaths {
            let candidate = homeURL.appendingPathComponent(rel, isDirectory: true)
            if isSafeDirectoryOrFile(candidate, insideHomePath: canonicalHome) {
                matchedURLs.append(candidate)
            }
        }

        for matcher in rule.dynamicMatchers {
            let parent = homeURL.appendingPathComponent(matcher.parentRelative, isDirectory: true)
            if let entries = try? fm.contentsOfDirectory(
                at: parent,
                includingPropertiesForKeys: [.isSymbolicLinkKey],
                options: []
            ) {
                for entry in entries {
                    let name = entry.lastPathComponent
                    if let prefix = matcher.prefix, !name.hasPrefix(prefix) { continue }
                    if let suffix = matcher.suffix, !name.hasSuffix(suffix) { continue }
                    if isSafeDirectoryOrFile(entry, insideHomePath: canonicalHome) {
                        matchedURLs.append(entry)
                    }
                }
            }
        }

        var seen = Set<String>()
        return matchedURLs.filter { seen.insert($0.path).inserted }
    }

    public static func moveToTrash(items: [NonCriticalCacheItem], homeURL: URL) -> (trashedCount: Int, reclaimedBytes: UInt64) {
        let fm = FileManager.default
        let canonicalHome = homeURL.resolvingSymlinksInPath().path
        var trashedCount = 0
        var reclaimedBytes: UInt64 = 0

        for item in items where item.isSelected {
            for rawPath in item.resolvedPaths {
                let url = URL(fileURLWithPath: rawPath)
                guard isSafeDirectoryOrFile(url, insideHomePath: canonicalHome) else { continue }

                if item.trashContentsOnly {
                    guard let children = try? fm.contentsOfDirectory(
                        at: url,
                        includingPropertiesForKeys: [.isSymbolicLinkKey],
                        options: []
                    ) else { continue }

                    for child in children {
                        let childSize = byteSize(at: child)
                        if (try? fm.trashItem(at: child, resultingItemURL: nil)) != nil {
                            trashedCount += 1
                            reclaimedBytes += childSize
                        }
                    }
                } else {
                    let size = byteSize(at: url)
                    if (try? fm.trashItem(at: url, resultingItemURL: nil)) != nil {
                        trashedCount += 1
                        reclaimedBytes += size
                    }
                }
            }
        }
        return (trashedCount, reclaimedBytes)
    }

    private static func isSafeDirectoryOrFile(_ url: URL, insideHomePath homePath: String) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return false }
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
        if values?.isSymbolicLink == true { return false }
        let resolved = url.resolvingSymlinksInPath().path
        return resolved == homePath || resolved.hasPrefix(homePath + "/")
    }

    /// Fans out top-level subdirectories of large roots across Swift concurrency workers so multi-million-file
    /// caches (`uv`, `gradle`, `pub-cache`) saturate NVMe I/O queues instead of walking single-threaded.
    private static func parallelByteSize(of roots: [URL]) async -> UInt64 {
        var shards: [URL] = []
        let fm = FileManager.default
        var directFileBytes: UInt64 = 0

        for root in roots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                directFileBytes += byteSize(at: root)
                continue
            }
            if let children = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            ), !children.isEmpty {
                shards.append(contentsOf: children)
            } else {
                shards.append(root)
            }
        }

        guard !shards.isEmpty else { return directFileBytes }

        // Cap concurrent tasks per root batch to avoid thread pool oversubscription while still keeping NVMe busy.
        let batchSize = 8
        var total = directFileBytes
        var idx = 0
        while idx < shards.count {
            let end = min(idx + batchSize, shards.count)
            let slice = Array(shards[idx..<end])
            let chunkSum = await withTaskGroup(of: UInt64.self) { group in
                for shard in slice {
                    group.addTask { byteSize(at: shard) }
                }
                var s: UInt64 = 0
                for await val in group { s += val }
                return s
            }
            total += chunkSum
            idx = end
        }
        return total
    }

    /// Ultra-fast POSIX `fts_open` size calculation (`O(1)` C struct reads per entry, skips symlinks safely).
    public static func byteSize(at url: URL) -> UInt64 {
        let path = url.path
        return path.withCString { cPath in
            var paths: [UnsafeMutablePointer<CChar>?] = [strdup(cPath), nil]
            defer { free(paths[0]) }

            guard let fts = paths.withUnsafeMutableBufferPointer({ buf in
                fts_open(buf.baseAddress, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil)
            }) else {
                return 0
            }
            defer { fts_close(fts) }

            var total: UInt64 = 0
            while let entry = fts_read(fts) {
                let info = Int32(entry.pointee.fts_info)
                if info == FTS_SL || info == FTS_SLNONE {
                    fts_set(fts, entry, FTS_SKIP)
                    continue
                }
                if info == FTS_F, let statPtr = entry.pointee.fts_statp {
                    let blocks = statPtr.pointee.st_blocks
                    if blocks > 0 {
                        total += UInt64(blocks) * 512
                    } else if statPtr.pointee.st_size > 0 {
                        total += UInt64(statPtr.pointee.st_size)
                    }
                }
            }
            return total
        }
    }
}

@MainActor
public final class CleanerModule: ObservableObject, IsleModule {
    public let id = "cleaner"
    public let title = "Safe Cleaner & Dev Caches"
    public let summary = "Background-scans non-critical dev caches and cleans safely via Trash"
    public let requiredPermissions: [RequiredPermission] = []

    @Published public var mode: CleanerMode = .nonCriticalCaches
    @Published public private(set) var isRunning = false
    @Published public private(set) var installedApps: [InstalledAppEntry] = []
    @Published public var selectedApp: InstalledAppEntry?
    @Published public private(set) var candidates: [CleanCandidateDTO] = []
    @Published public private(set) var statusMessage: String = ""

    @Published public private(set) var cacheItems: [NonCriticalCacheItem] = []
    @Published public private(set) var isScanningCaches = false
    @Published public private(set) var cacheStatusMessage: String = ""
    @Published public private(set) var diskFreeBytes: UInt64 = 0
    @Published public private(set) var diskTotalBytes: UInt64 = 0
    @Published public private(set) var lastScanDate: Date?

    private let homeURL: URL
    private let snapshotURL: URL?
    private var scanGeneration: UInt64 = 0

    private struct CacheSnapshotPayload: Codable {
        let timestamp: Date
        let items: [NonCriticalCacheItem]
    }

    public init(
        homeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        snapshotURL: URL? = CleanerModule.defaultSnapshotURL()
    ) {
        self.homeURL = homeURL
        self.snapshotURL = snapshotURL
        loadSnapshotIfAvailable()
        refreshDiskSpace()
    }

    public static func defaultSnapshotURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent("Isle/cleaner-snapshot.json")
    }

    public var totalCacheBytes: UInt64 {
        cacheItems.reduce(0) { $0 + $1.byteSize }
    }

    public var selectedCacheBytes: UInt64 {
        cacheItems.filter(\.isSelected).reduce(0) { $0 + $1.byteSize }
    }

    public var selectedCacheCount: Int {
        cacheItems.filter(\.isSelected).count
    }

    public var diskFreePercent: Double {
        guard diskTotalBytes > 0 else { return 1.0 }
        return Double(diskFreeBytes) / Double(diskTotalBytes)
    }

    public func start() {
        isRunning = true
        refreshInstalledApps()
        refreshDiskSpace()
        // Pre-scan silently in the background immediately when Isle starts so Cleaner tab opens ready!
        if !isScanningCaches {
            scanNonCriticalCaches()
        }
    }

    public func stop() {
        isRunning = false
    }

    public func refreshDiskSpace() {
        let rootURL = URL(fileURLWithPath: "/")
        if let vals = try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            if let avail = vals.volumeAvailableCapacityForImportantUsage, avail >= 0 {
                diskFreeBytes = UInt64(avail)
            }
            if let total = vals.volumeTotalCapacity, total >= 0 {
                diskTotalBytes = UInt64(total)
            }
        }
    }

    public func scanCachesIfNeeded() {
        guard lastScanDate == nil, !isScanningCaches else { return }
        scanNonCriticalCaches()
    }

    public func scanNonCriticalCaches() {
        guard !isScanningCaches else { return }
        scanGeneration &+= 1
        let activeGen = scanGeneration
        isScanningCaches = true
        if cacheItems.isEmpty {
            cacheStatusMessage = "Scanning non-critical caches in background..."
        } else {
            let cachedTotal = ByteCountFormatter.string(fromByteCount: Int64(totalCacheBytes), countStyle: .file)
            cacheStatusMessage = "Refreshing in background (last scan: \(cachedTotal))..."
        }

        let previous = Dictionary(uniqueKeysWithValues: cacheItems.map { ($0.id, $0.isSelected) })
        let targetHome = homeURL
        let hadExistingItems = !cacheItems.isEmpty

        let onItem: @Sendable (NonCriticalCacheItem) -> Void = { [weak self] item in
            Task { @MainActor in
                guard let self, self.scanGeneration == activeGen else { return }
                // Stream items immediately on cold start so fast folders appear within <1s!
                if !hadExistingItems {
                    self.upsertStreamedItem(item)
                }
            }
        }

        Task { @MainActor [weak self] in
            let scanned = await Task.detached(priority: .utility) {
                await NonCriticalCacheCatalog.scanStreaming(
                    homeURL: targetHome,
                    previousSelection: previous,
                    onItem: onItem
                )
            }.value

            guard let self, self.scanGeneration == activeGen else { return }
            self.cacheItems = scanned
            self.isScanningCaches = false
            self.lastScanDate = Date()
            self.refreshDiskSpace()
            self.persistSnapshot()
            self.updateSummaryStatus()
        }
    }

    private func upsertStreamedItem(_ item: NonCriticalCacheItem) {
        if let idx = cacheItems.firstIndex(where: { $0.id == item.id }) {
            cacheItems[idx] = item
        } else {
            cacheItems.append(item)
            cacheItems.sort { $0.byteSize > $1.byteSize }
        }
        let selStr = ByteCountFormatter.string(fromByteCount: Int64(selectedCacheBytes), countStyle: .file)
        cacheStatusMessage = "Scanning... \(cacheItems.count) group(s) found (\(selStr) selected)"
    }

    private func updateSummaryStatus() {
        if cacheItems.isEmpty {
            cacheStatusMessage = "All non-critical caches are already clean."
        } else {
            let totalStr = ByteCountFormatter.string(fromByteCount: Int64(totalCacheBytes), countStyle: .file)
            let selStr = ByteCountFormatter.string(fromByteCount: Int64(selectedCacheBytes), countStyle: .file)
            cacheStatusMessage = "Found \(totalStr) across \(cacheItems.count) cache groups (\(selStr) selected)."
        }
    }

    /// Synchronous scan helper for deterministic unit tests.
    public func scanNonCriticalCachesSync() {
        let previous = Dictionary(uniqueKeysWithValues: cacheItems.map { ($0.id, $0.isSelected) })
        cacheItems = NonCriticalCacheCatalog.scan(homeURL: homeURL, previousSelection: previous)
        lastScanDate = Date()
        refreshDiskSpace()
        persistSnapshot()
        updateSummaryStatus()
    }

    public func toggleCacheSelection(id: String) {
        guard let idx = cacheItems.firstIndex(where: { $0.id == id }) else { return }
        cacheItems[idx].isSelected.toggle()
        persistSnapshot()
        if !isScanningCaches { updateSummaryStatus() }
    }

    public func applySafeDefaults() {
        for idx in cacheItems.indices {
            cacheItems[idx].isSelected = cacheItems[idx].defaultSelected
        }
        persistSnapshot()
        if !isScanningCaches { updateSummaryStatus() }
    }

    public func setAllCachesSelected(_ selected: Bool) {
        for idx in cacheItems.indices {
            cacheItems[idx].isSelected = selected
        }
        persistSnapshot()
        if !isScanningCaches { updateSummaryStatus() }
    }

    public func moveSelectedCachesToTrash() {
        let selected = cacheItems.filter(\.isSelected)
        guard !selected.isEmpty, !isScanningCaches else { return }
        isScanningCaches = true
        cacheStatusMessage = "Moving selected caches safely to Trash..."
        let targetHome = homeURL
        let previous = Dictionary(uniqueKeysWithValues: cacheItems.map { ($0.id, $0.isSelected) })

        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (Int, UInt64, [NonCriticalCacheItem]) in
                let result = NonCriticalCacheCatalog.moveToTrash(items: selected, homeURL: targetHome)
                let refreshed = await NonCriticalCacheCatalog.scanStreaming(homeURL: targetHome, previousSelection: previous) { _ in }
                return (result.trashedCount, result.reclaimedBytes, refreshed)
            }.value
            guard let self else { return }
            self.cacheItems = outcome.2
            self.isScanningCaches = false
            self.lastScanDate = Date()
            self.refreshDiskSpace()
            self.persistSnapshot()
            let reclaimedStr = ByteCountFormatter.string(fromByteCount: Int64(outcome.1), countStyle: .file)
            self.cacheStatusMessage = "Moved \(outcome.0) item(s) (\(reclaimedStr)) to Trash. Empty Trash to free APFS space."
        }
    }

    /// Synchronous cleanup helper for deterministic unit tests.
    @discardableResult
    public func moveSelectedCachesToTrashSync() -> (trashedCount: Int, reclaimedBytes: UInt64) {
        let selected = cacheItems.filter(\.isSelected)
        let result = NonCriticalCacheCatalog.moveToTrash(items: selected, homeURL: homeURL)
        scanNonCriticalCachesSync()
        return result
    }

    private func loadSnapshotIfAvailable() {
        guard let snapshotURL,
              let data = try? Data(contentsOf: snapshotURL),
              let payload = try? JSONDecoder().decode(CacheSnapshotPayload.self, from: data)
        else { return }
        self.cacheItems = payload.items
        if !payload.items.isEmpty {
            let totalStr = ByteCountFormatter.string(fromByteCount: Int64(totalCacheBytes), countStyle: .file)
            self.cacheStatusMessage = "Cached snapshot (\(totalStr)) — refreshing in background..."
        }
    }

    private func persistSnapshot() {
        guard let snapshotURL else { return }
        let payload = CacheSnapshotPayload(timestamp: Date(), items: cacheItems)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let dir = snapshotURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: snapshotURL, options: .atomic)
    }

    public func refreshInstalledApps() {
        let appsURL = URL(fileURLWithPath: "/Applications")
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: appsURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        installedApps = items
            .filter { $0.pathExtension == "app" }
            .map { url in
                let bundle = Bundle(url: url)
                let name = url.deletingPathExtension().lastPathComponent
                let bid = bundle?.bundleIdentifier ?? ""
                return InstalledAppEntry(name: name, bundleID: bid, appURL: url)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func scanSelectedApp() {
        guard let app = selectedApp else { return }
        candidates = RustCoreBridge.scanAppLeftovers(
            bundleID: app.bundleID,
            appName: app.name
        )
        if candidates.isEmpty {
            statusMessage = "No leftover files found for \(app.name)."
        } else {
            let total = candidates.reduce(UInt64(0)) { $0 + $1.byteSize }
            statusMessage = "\(candidates.count) items (\(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)))"
        }
    }

    public func moveAllCandidatesToTrash() {
        var moved = 0
        for item in candidates {
            let url = URL(fileURLWithPath: item.path)
            if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil {
                moved += 1
            }
        }
        statusMessage = "Moved \(moved) item(s) to Trash."
        scanSelectedApp()
    }
}
