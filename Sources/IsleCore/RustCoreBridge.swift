import CIsleCore
import Foundation

public struct CleanCandidateDTO: Codable, Equatable, Sendable {
    public let path: String
    public let category: String
    public let byteSize: UInt64
}

/// Safe Swift wrapper around `libisle_core.a` (Rust static core).
public enum RustCoreBridge {
    public static func cleanURL(_ raw: String) -> String {
        raw.withCString { cStr in
            guard let ptr = isle_clean_url(cStr) else { return raw }
            defer { isle_free_string(ptr) }
            return String(cString: ptr)
        }
    }

    public static func scanAppLeftovers(
        homeDirectory: String = NSHomeDirectory(),
        bundleID: String,
        appName: String
    ) -> [CleanCandidateDTO] {
        homeDirectory.withCString { homePtr in
            bundleID.withCString { bidPtr in
                appName.withCString { namePtr in
                    guard let ptr = isle_scan_app_leftovers_json(homePtr, bidPtr, namePtr) else {
                        return []
                    }
                    defer { isle_free_string(ptr) }
                    let json = String(cString: ptr)
                    guard let data = json.data(using: .utf8) else { return [] }
                    return (try? JSONDecoder().decode([CleanCandidateDTO].self, from: data)) ?? []
                }
            }
        }
    }
}
