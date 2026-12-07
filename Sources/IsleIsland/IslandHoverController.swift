import AppKit
import Foundation
import IsleCore

/// Drives hover-to-expand, auto-collapse, and transparent click-passthrough for `IslandPanel`.
/// Throttled to ~30Hz with diff-guarded `ignoresMouseEvents` to keep idle CPU near 0%.
@MainActor
public final class IslandHoverController {
    private weak var panel: IslandPanel?
    private let hub: IsleHubState
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var expandTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var lastProcessedTime: CFAbsoluteTime = 0
    private static let throttleInterval: CFTimeInterval = 0.032 // ~30Hz

    public init(panel: IslandPanel, hub: IsleHubState) {
        self.panel = panel
        self.hub = hub
    }

    public func start() {
        stop()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged]
        ) { [weak self] event in
            let isDragging = event.type == .leftMouseDragged
            let point = NSEvent.mouseLocation
            DispatchQueue.main.async { [weak self] in
                self?.handlePointerThrottled(at: point, isDragging: isDragging)
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .keyDown]
        ) { [weak self] event in
            if event.type == .keyDown, event.keyCode == 53 { // Escape
                self?.hub.isPinned = false
                self?.hub.bus.setExpanded(false)
                return event
            }
            let isDragging = event.type == .leftMouseDragged
            self?.handlePointerThrottled(at: NSEvent.mouseLocation, isDragging: isDragging)
            return event
        }
    }

    public func stop() {
        expandTask?.cancel()
        collapseTask?.cancel()
        expandTask = nil
        collapseTask = nil
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
    }

    private func handlePointerThrottled(at point: CGPoint, isDragging: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        if !isDragging, (now - lastProcessedTime) < Self.throttleInterval {
            return
        }
        lastProcessedTime = now
        handlePointer(at: point, isDragging: isDragging)
    }

    private func handlePointer(at point: CGPoint, isDragging: Bool) {
        guard let panel else { return }
        let placement = hub.placement
        let triggerRect = NotchGeometry.hoverTriggerRect(from: placement)
        let currentVisibleRect = NotchGeometry.visibleRect(
            inside: panel.frame,
            visibleSize: hub.currentPanelSize
        )

        // Diff-guard: only call into WindowServer when ignoresMouseEvents actually flips.
        let peekActiveRect = hub.isHoveringNotch
            ? triggerRect.union(currentVisibleRect.insetBy(dx: -6, dy: -6))
            : triggerRect
        let hitRect = hub.bus.mode == .expanded
            ? currentVisibleRect.insetBy(dx: -6, dy: -6)
            : peekActiveRect
        let shouldIgnore = !hitRect.contains(point)
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }

        if hub.bus.mode == .expanded {
            if hub.isHoveringNotch { hub.isHoveringNotch = false }
            let keepOpenRect = currentVisibleRect.insetBy(dx: -18, dy: -18)
            if keepOpenRect.contains(point)
                || hub.isPinned
                || hub.isDropTargeted
                || hub.isEditingSearch
                || hub.keyboardClean.isLocked
            {
                collapseTask?.cancel()
                collapseTask = nil
            } else if collapseTask == nil {
                collapseTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 380_000_000)
                    guard !Task.isCancelled, let self else { return }
                    let latestPoint = NSEvent.mouseLocation
                    let latestKeepOpen = NotchGeometry.visibleRect(
                        inside: panel.frame,
                        visibleSize: self.hub.currentPanelSize
                    ).insetBy(dx: -18, dy: -18)
                    if !latestKeepOpen.contains(latestPoint),
                       !self.hub.isPinned,
                       !self.hub.isDropTargeted,
                       !self.hub.isEditingSearch,
                       !self.hub.keyboardClean.isLocked
                    {
                        self.hub.bus.setExpanded(false)
                    }
                    self.collapseTask = nil
                }
            }
        } else {
            collapseTask?.cancel()
            collapseTask = nil
            if peekActiveRect.contains(point) {
                if isDragging {
                    // Dragging files onto the notch still opens Shelf immediately for effortless drop
                    expandTask?.cancel()
                    expandTask = nil
                    if hub.isHoveringNotch { hub.isHoveringNotch = false }
                    hub.activeTab = .shelf
                    hub.bus.setExpanded(true)
                    if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
                } else {
                    // Vorssaint-style hover peek: expand slightly on hover; user clicks to open fully
                    if !hub.isHoveringNotch {
                        hub.isHoveringNotch = true
                    }
                    if panel.ignoresMouseEvents {
                        panel.ignoresMouseEvents = false
                    }
                }
            } else {
                expandTask?.cancel()
                expandTask = nil
                if hub.isHoveringNotch {
                    hub.isHoveringNotch = false
                }
            }
        }
    }
}
