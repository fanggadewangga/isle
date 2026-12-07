import AppKit
import Foundation
import IsleCore

/// Drives hover-to-expand, auto-collapse, and transparent click-passthrough for `IslandPanel`.
/// Uses global + local `mouseMoved` / `leftMouseDragged` monitors (no Accessibility permission required).
@MainActor
public final class IslandHoverController {
    private weak var panel: IslandPanel?
    private let hub: IsleHubState
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var expandTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?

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
            Task { @MainActor [weak self] in
                self?.handlePointer(at: NSEvent.mouseLocation, isDragging: isDragging)
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .keyDown]
        ) { [weak self] event in
            if event.type == .keyDown, event.keyCode == 53 { // Escape
                Task { @MainActor [weak self] in
                    self?.hub.isPinned = false
                    self?.hub.bus.setExpanded(false)
                }
                return event
            }
            let isDragging = event.type == .leftMouseDragged
            Task { @MainActor [weak self] in
                self?.handlePointer(at: NSEvent.mouseLocation, isDragging: isDragging)
            }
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

    private func handlePointer(at point: CGPoint, isDragging: Bool) {
        guard let panel else { return }
        let placement = hub.placement
        let triggerRect = NotchGeometry.hoverTriggerRect(from: placement)
        let currentVisibleRect = NotchGeometry.visibleRect(
            inside: panel.frame,
            visibleSize: hub.currentPanelSize
        )

        // Ensure clicks in transparent areas around the pill always pass through to apps underneath.
        let hitRect = hub.bus.mode == .expanded
            ? currentVisibleRect.insetBy(dx: -6, dy: -6)
            : triggerRect
        panel.ignoresMouseEvents = !hitRect.contains(point)

        if hub.bus.mode == .expanded {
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
            if triggerRect.contains(point) {
                if isDragging {
                    expandTask?.cancel()
                    expandTask = nil
                    hub.activeTab = .shelf
                    hub.bus.setExpanded(true)
                } else if expandTask == nil {
                    expandTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 100_000_000)
                        guard !Task.isCancelled, let self else { return }
                        let latestPoint = NSEvent.mouseLocation
                        let latestTrigger = NotchGeometry.hoverTriggerRect(from: self.hub.placement)
                        if latestTrigger.contains(latestPoint) {
                            self.hub.bus.setExpanded(true)
                        }
                        self.expandTask = nil
                    }
                }
            } else {
                expandTask?.cancel()
                expandTask = nil
            }
        }
    }
}
