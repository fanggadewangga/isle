import Foundation

/// Opt-in, zero-load module lifecycle manager (inspired by Vorssaint's modular architecture).
@MainActor
public final class ModuleRegistry: ObservableObject {
    @Published public private(set) var enabledModuleIDs: Set<String> = []
    private var modules: [String: any IsleModule] = [:]
    private var orderedIDs: [String] = []

    public init() {}

    public func register(_ module: any IsleModule) {
        if modules[module.id] == nil {
            orderedIDs.append(module.id)
        }
        modules[module.id] = module
    }

    public var allModules: [any IsleModule] {
        orderedIDs.compactMap { modules[$0] }
    }

    public func isEnabled(_ id: String) -> Bool {
        enabledModuleIDs.contains(id)
    }

    public func setEnabled(_ enabled: Bool, for id: String) {
        guard let module = modules[id] else { return }
        if enabled {
            guard !enabledModuleIDs.contains(id) else { return }
            enabledModuleIDs.insert(id)
            module.start()
        } else {
            guard enabledModuleIDs.contains(id) else { return }
            enabledModuleIDs.remove(id)
            module.stop()
        }
    }

    public func stopAll() {
        for id in orderedIDs where enabledModuleIDs.contains(id) {
            modules[id]?.stop()
        }
        enabledModuleIDs.removeAll()
    }
}
