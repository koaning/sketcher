import Combine
import SketcherCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let sketcherBoard = UTType(exportedAs: "com.koaning.sketcher.board")
}

/// `drawing` is only mutated on the main actor; SwiftUI takes value snapshots for saving,
/// so the unchecked Sendable conformance required by `ReferenceFileDocument` is safe.
final class SketchDocument: ReferenceFileDocument, @unchecked Sendable {
    static let readableContentTypes: [UTType] = [.sketcherBoard]

    @Published var drawing: Drawing

    init(drawing: Drawing = Drawing()) {
        self.drawing = drawing
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        drawing = try Drawing.decode(data)
    }

    func snapshot(contentType: UTType) throws -> Drawing {
        drawing
    }

    func fileWrapper(snapshot: Drawing, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try snapshot.encoded())
    }

    /// Replaces the drawing and registers an undo step that restores the previous one.
    @MainActor
    func apply(_ newDrawing: Drawing, actionName: String, undoManager: UndoManager?) {
        let old = drawing
        guard old != newDrawing else { return }
        drawing = newDrawing
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                doc.apply(old, actionName: actionName, undoManager: undoManager)
            }
        }
        undoManager?.setActionName(actionName)
    }
}
