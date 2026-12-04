import Foundation

public enum IslandDisplayMode: Equatable, Sendable {
    case collapsed
    case compact(label: String)
    case expanded
    case hud(title: String, level: Double)
}

/// Priority-driven state coordinator for the Dynamic Island surface.
/// Priority: HUD > Expanded > Compact > Collapsed.
@MainActor
public final class IslandEventBus: ObservableObject {
    @Published public private(set) var mode: IslandDisplayMode = .collapsed

    private var activeCompactLabel: String?
    private var isExpanded = false
    private var hudTask: Task<Void, Never>?

    public init() {}

    public func setCompactActivity(_ label: String?) {
        activeCompactLabel = label
        if case .hud = mode { return }
        recomputeSteadyState()
    }

    public func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        if case .hud = mode { return }
        recomputeSteadyState()
    }

    public func showHUD(title: String, level: Double, durationNanoseconds: UInt64 = 1_500_000_000) {
        hudTask?.cancel()
        let clamped = min(max(level, 0.0), 1.0)
        mode = .hud(title: title, level: clamped)
        hudTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationNanoseconds)
            guard !Task.isCancelled else { return }
            self?.recomputeSteadyState()
        }
    }

    public func dismissHUDImmediately() {
        hudTask?.cancel()
        recomputeSteadyState()
    }

    private func recomputeSteadyState() {
        if isExpanded {
            mode = .expanded
        } else if let label = activeCompactLabel, !label.isEmpty {
            mode = .compact(label: label)
        } else {
            mode = .collapsed
        }
    }
}
