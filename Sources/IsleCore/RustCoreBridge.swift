import CIsleCore
import Foundation

public struct CleanCandidateDTO: Codable, Equatable, Sendable, Identifiable {
    public var id: String { path }
    public let path: String
    public let category: String
    public let byteSize: UInt64
}

public struct ClipRecordDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: Int64
    public let content: String
    public let sourceApp: String?
    public let isPinned: Bool
    public let useCount: UInt32
    public let byteSize: Int
    public let createdAt: Int64
    public let lastUsedAt: Int64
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

    @discardableResult
    public static func clipboardUpsert(
        dataDir: String,
        text: String,
        sourceApp: String?,
        maxHistory: UInt32 = 200
    ) -> Int64 {
        dataDir.withCString { dirPtr in
            text.withCString { textPtr in
                if let app = sourceApp {
                    return app.withCString { appPtr in
                        isle_clipboard_upsert(dirPtr, textPtr, appPtr, maxHistory)
                    }
                }
                return isle_clipboard_upsert(dirPtr, textPtr, nil, maxHistory)
            }
        }
    }

    public static func clipboardList(
        dataDir: String,
        query: String? = nil,
        limit: UInt32 = 50
    ) -> [ClipRecordDTO] {
        dataDir.withCString { dirPtr in
            let ptr: UnsafeMutablePointer<CChar>?
            if let q = query, !q.isEmpty {
                ptr = q.withCString { qPtr in
                    isle_clipboard_list_json(dirPtr, qPtr, limit)
                }
            } else {
                ptr = isle_clipboard_list_json(dirPtr, nil, limit)
            }
            guard let ptr else { return [] }
            defer { isle_free_string(ptr) }
            let json = String(cString: ptr)
            guard let data = json.data(using: .utf8) else { return [] }
            return (try? JSONDecoder().decode([ClipRecordDTO].self, from: data)) ?? []
        }
    }

    @discardableResult
    public static func clipboardClearAll(dataDir: String) -> Int64 {
        dataDir.withCString { dirPtr in
            isle_clipboard_clear_all(dirPtr)
        }
    }
}
