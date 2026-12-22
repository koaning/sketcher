import AppKit
import Foundation
import Testing
@testable import Sketcher
@testable import SketcherCore

/// Sharing the view with coding agents: the throttled `state.json`, driven through the real canvas.
@MainActor
@Suite(.serialized) struct AgentLinkTests {
    typealias Harness = CanvasInteractionTests.Harness

    @MainActor struct Setup {
        let harness: Harness
        let link: AgentLink
        let defaults: UserDefaults
        let directory: URL
        let stroke: Stroke

        var state: LiveState? {
            FileManager.default.contents(atPath: link.stateFile.path).flatMap { try? LiveState.decode($0) }
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: "AgentLinkTests")
            ToolState.shared.tool = .pen
        }
    }

    private func setUp(delay: Int) -> Setup {
        let defaults = UserDefaults(suiteName: "AgentLinkTests")!
        defaults.removePersistentDomain(forName: "AgentLinkTests")
        defaults.set(true, forKey: AgentSharing.enabledKey)
        defaults.set(delay, forKey: AgentSharing.delayKey)
        let directory = FileManager.default.temporaryDirectory.appending(path: "sketcher-agent-\(UUID().uuidString)")
        let link = AgentLink(directory: directory, isActive: true, defaults: defaults)

        ToolState.shared.tool = .pen
        let h = Harness()
        h.canvas.agentLink = link
        h.stroke(CanvasInteractionTests.line(CGPoint(x: 200, y: 200), CGPoint(x: 320, y: 230)))
        ToolState.shared.tool = .select
        h.settle()
        return Setup(harness: h, link: link, defaults: defaults, directory: directory, stroke: h.document.drawing.strokes[0])
    }

    private func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    @Test func writesTheSelectionAfterTheDelay() throws {
        let s = setUp(delay: 300)
        defer { s.cleanUp() }
        wait(0.4)
        try? FileManager.default.removeItem(at: s.link.stateFile)

        s.harness.stroke(SelectionTests.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        #expect(s.harness.canvas.selection == [s.stroke.id])
        // Throttled: nothing yet, a write pending.
        #expect(s.link.hasPendingWrite)
        #expect(s.state == nil)

        wait(0.45)
        let state = try #require(s.state)
        #expect(state.selection == [s.stroke.id])
        #expect(state.selectionBounds != nil)
        #expect(state.name == "Sketch")
        #expect(state.zoom == Double(s.harness.canvas.viewport.scale))
        #expect(state.visibleRect.cgRect == LiveRect(s.harness.canvas.viewport.toCanvas(s.harness.canvas.bounds)).cgRect)
    }

    @Test func manyChangesCoalesceIntoOneWrite() throws {
        let s = setUp(delay: 200)
        defer { s.cleanUp() }
        wait(0.3)
        try? FileManager.default.removeItem(at: s.link.stateFile)

        // A pan of many small steps, each sooner than the delay.
        for _ in 0..<5 {
            s.harness.canvas.viewport.pan(by: CGVector(dx: 10, dy: 0))
            wait(0.05)
            #expect(s.state == nil)
        }
        wait(0.3)
        let state = try #require(s.state)
        #expect(state.visibleRect.cgRect == LiveRect(s.harness.canvas.viewport.toCanvas(s.harness.canvas.bounds)).cgRect)
        #expect(!s.link.hasPendingWrite)
    }

    @Test func flushWritesImmediately() throws {
        let s = setUp(delay: 5000)
        defer { s.cleanUp() }
        s.harness.canvas.selection = [s.stroke.id]
        #expect(s.state == nil)
        s.link.flush() // what leaving the app does
        #expect(s.state?.selection == [s.stroke.id])
        #expect(!s.link.hasPendingWrite)
    }

    @Test func turningItOffRemovesTheFileAndStopsWriting() throws {
        let s = setUp(delay: 0)
        defer { s.cleanUp() }
        wait(0.1)
        #expect(s.state != nil)

        s.defaults.set(false, forKey: AgentSharing.enabledKey)
        wait(0.1)
        #expect(!FileManager.default.fileExists(atPath: s.link.stateFile.path))

        s.harness.canvas.selection = [s.stroke.id]
        wait(0.1)
        #expect(!FileManager.default.fileExists(atPath: s.link.stateFile.path))

        // Back on: written again straight away.
        s.defaults.set(true, forKey: AgentSharing.enabledKey)
        wait(0.1)
        #expect(s.state?.selection == [s.stroke.id])
    }

    @Test func sharedLinkStaysQuietOutsideTheApp() {
        // Test runs aren't the Sketcher bundle, so they never touch the user's real state file.
        #expect(!AgentLink.shared.isEnabled)
    }
}
