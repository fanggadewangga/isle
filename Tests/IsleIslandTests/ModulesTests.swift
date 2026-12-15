import Foundation
import XCTest
@testable import IsleCore
@testable import IsleIsland

final class ModulesTests: XCTestCase {
    @MainActor
    func testFileShelfDeduplicatesAndClears() {
        let shelf = FileShelfModule()
        let fileA = URL(fileURLWithPath: "/tmp/a.txt")
        let fileB = URL(fileURLWithPath: "/tmp/b.txt")

        shelf.add(urls: [fileA, fileB, fileA])
        XCTAssertEqual(shelf.stagedFiles, [fileA, fileB])

        shelf.remove(fileA)
        XCTAssertEqual(shelf.stagedFiles, [fileB])

        shelf.clear()
        XCTAssertTrue(shelf.stagedFiles.isEmpty)
    }

    @MainActor
    func testClipboardModuleReloadSearchAndClear() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("isle-clipmod-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        RustCoreBridge.clipboardUpsert(
            dataDir: tmp.path,
            text: "https://example.com/clean",
            sourceApp: "Safari"
        )
        RustCoreBridge.clipboardUpsert(
            dataDir: tmp.path,
            text: "swiftui notch island",
            sourceApp: "Terminal"
        )

        let module = ClipboardModule(dataDir: tmp.path)
        module.reload()
        XCTAssertEqual(module.records.count, 2)

        module.searchQuery = "notch"
        XCTAssertEqual(module.records.count, 1)
        XCTAssertEqual(module.records[0].content, "swiftui notch island")

        module.searchQuery = ""
        module.clearAll()
        XCTAssertTrue(module.records.isEmpty)
    }

    @MainActor
    func testNonCriticalCacheScannerExcludesSourceFilesAndCleansSelectedSafely() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("isle-cleaner-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let fm = FileManager.default
        let uvFile = fakeHome.appendingPathComponent(".cache/uv/wheel.bin")
        let gradleFile = fakeHome.appendingPathComponent(".gradle/caches/8.14/data.bin")
        let studioFile = fakeHome.appendingPathComponent("Library/Caches/Google/AndroidStudio2025.3.4/index.dat")
        let updaterFile = fakeHome.appendingPathComponent("Library/Caches/bruno-updater/update.zip")
        let pubFile = fakeHome.appendingPathComponent(".pub-cache/hosted/pkg.tar.gz")
        let criticalSource = fakeHome.appendingPathComponent("Personal/main.swift")

        for file in [uvFile, gradleFile, studioFile, updaterFile, pubFile, criticalSource] {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }

        try Data(repeating: 1, count: 4096).write(to: uvFile)
        try Data(repeating: 2, count: 8192).write(to: gradleFile)
        try Data(repeating: 3, count: 2048).write(to: studioFile)
        try Data(repeating: 4, count: 1024).write(to: updaterFile)
        try Data(repeating: 5, count: 16384).write(to: pubFile)
        try Data("print(\"keep me\")".utf8).write(to: criticalSource)

        let snapshotFile = fakeHome.appendingPathComponent("cleaner-snapshot.json")
        let cleaner = CleanerModule(homeURL: fakeHome, snapshotURL: snapshotFile)
        cleaner.scanNonCriticalCachesSync()

        let ids = Set(cleaner.cacheItems.map(\.id))
        XCTAssertTrue(ids.contains("uv-cache"))
        XCTAssertTrue(ids.contains("gradle-caches"))
        XCTAssertTrue(ids.contains("android-studio-cache"))
        XCTAssertTrue(ids.contains("app-updaters-logs"))
        XCTAssertTrue(ids.contains("pub-hosted"))

        // pub-hosted is unchecked by default so active Flutter projects stay offline-ready
        let pubItem = cleaner.cacheItems.first(where: { $0.id == "pub-hosted" })
        XCTAssertEqual(pubItem?.isSelected, false)

        // Verify instant snapshot reload populates items without re-scanning
        let reloaded = CleanerModule(homeURL: fakeHome, snapshotURL: snapshotFile)
        XCTAssertEqual(reloaded.cacheItems.count, cleaner.cacheItems.count)

        // Deselect uv-cache explicitly and verify gradle/android/updater get trashed
        cleaner.toggleCacheSelection(id: "uv-cache")
        let outcome = cleaner.moveSelectedCachesToTrashSync()
        XCTAssertGreaterThan(outcome.trashedCount, 0)
        XCTAssertGreaterThan(outcome.reclaimedBytes, 0)

        // Selected caches cleaned; unselected cache & critical source code intact
        XCTAssertFalse(fm.fileExists(atPath: gradleFile.path))
        XCTAssertFalse(fm.fileExists(atPath: studioFile.path))
        XCTAssertFalse(fm.fileExists(atPath: updaterFile.path))
        XCTAssertTrue(fm.fileExists(atPath: uvFile.path))
        XCTAssertTrue(fm.fileExists(atPath: pubFile.path))
        XCTAssertTrue(fm.fileExists(atPath: criticalSource.path))
    }
}
