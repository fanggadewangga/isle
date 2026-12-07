import Foundation
import XCTest
@testable import IsleIsland

final class DevModulesTests: XCTestCase {
    func testEnvFileParserPreservesUserShellAndMasksSecrets() {
        let original = """
        # User custom zshrc
        alias ll="ls -la"
        export PATH="/opt/homebrew/bin:$PATH"
        export OPENAI_API_KEY="sk-live-secret"

        # >>> isle-env >>>
        export APP_ENV="staging"
        # <<< isle-env <<<
        """

        let parsed = EnvFileParser.parse(content: original, isDotEnv: false)
        XCTAssertEqual(parsed.count, 3)

        let apiKey = parsed.first { $0.key == "OPENAI_API_KEY" }
        XCTAssertEqual(apiKey?.isSecret, true)
        XCTAssertEqual(apiKey?.isManaged, false)

        let appEnv = parsed.first { $0.key == "APP_ENV" }
        XCTAssertEqual(appEnv?.isSecret, false)
        XCTAssertEqual(appEnv?.isManaged, true)

        XCTAssertTrue(EnvFileParser.isValidEnvKey("MY_VAR_2"))
        XCTAssertFalse(EnvFileParser.isValidEnvKey("2BAD"))
        XCTAssertFalse(EnvFileParser.isValidEnvKey("BAD-KEY"))

        let updatedManaged = [
            EnvEntry(key: "APP_ENV", value: "production", isManaged: true),
            EnvEntry(key: "STRIPE_TOKEN", value: "tok_123", isManaged: true),
        ]
        let serialized = EnvFileParser.serialize(
            originalContent: original,
            managedEntries: updatedManaged,
            isDotEnv: false
        )
        XCTAssertTrue(serialized.contains("alias ll=\"ls -la\""))
        XCTAssertTrue(serialized.contains("export OPENAI_API_KEY=\"sk-live-secret\""))
        XCTAssertTrue(serialized.contains("export APP_ENV=\"production\""))
        XCTAssertTrue(serialized.contains("export STRIPE_TOKEN=\"tok_123\""))
        XCTAssertFalse(serialized.contains("export APP_ENV=\"staging\""))
    }

    func testPortListParserExtractsAndSortsListeningPorts() {
        let sample = """
        COMMAND   PID   USER   FD   TYPE DEVICE SIZE/OFF NODE NAME
        node    12345 fangga   21u  IPv6 0x1234      0t0  TCP *:3000 (LISTEN)
        postgres  998 fangga    7u  IPv4 0x5678      0t0  TCP 127.0.0.1:5432 (LISTEN)
        vite    22222 fangga   19u  IPv4 0x9999      0t0  TCP localhost:5173 (LISTEN)
        """
        let ports = PortListParser.parseLsofOutput(sample)
        XCTAssertEqual(ports.count, 3)
        XCTAssertEqual(ports[0].port, 3000)
        XCTAssertEqual(ports[0].processName, "node")
        XCTAssertEqual(ports[0].pid, 12345)
        XCTAssertEqual(ports[1].port, 5173)
        XCTAssertEqual(ports[2].port, 5432)
    }

    func testBrewOutdatedJSONParserHandlesFormulaeAndCasks() throws {
        let json = """
        {
          "formulae": [
            { "name": "ripgrep", "installed_versions": ["14.0.0"], "current_version": "14.1.1" }
          ],
          "casks": [
            { "name": "raycast", "installed_versions": ["1.80.0"], "current_version": "1.82.0" }
          ]
        }
        """
        let items = BrewOutputParser.parseOutdatedJSON(Data(json.utf8))
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].name, "raycast")
        XCTAssertEqual(items[0].kind, "Cask")
        XCTAssertEqual(items[1].name, "ripgrep")
        XCTAssertEqual(items[1].kind, "Formula")
        XCTAssertEqual(items[1].latestVersion, "14.1.1")
    }

    @MainActor
    func testScratchpadPersistsLocallyAcrossReloads() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("isle-scratch-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let tools = DevToolsModule(scratchpadURL: tmp)
        tools.scratchpadText = "Remember to check port 3000"

        let reloaded = DevToolsModule(scratchpadURL: tmp)
        XCTAssertEqual(reloaded.scratchpadText, "Remember to check port 3000")
    }
}
