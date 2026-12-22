import AppKit

/// Tells `AgentLink` when what this canvas shows or has selected changes.
extension CanvasNSView {
    func agentStateChanged() {
        guard window != nil else { return }
        agentLink.canvasChanged(self)
    }

    /// Follows the window this canvas is in: becoming key makes it the shared board, closing ends that.
    func observeWindowForAgents() {
        let center = NotificationCenter.default
        windowObservers.forEach(center.removeObserver)
        windowObservers = []
        guard let window else {
            agentLink.canvasClosed(self)
            return
        }
        windowObservers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.agentLink.canvasBecameKey(self)
                }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.agentLink.canvasClosed(self)
                }
            },
        ]
        agentStateChanged()
    }
}
