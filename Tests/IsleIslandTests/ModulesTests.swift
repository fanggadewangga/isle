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
}
