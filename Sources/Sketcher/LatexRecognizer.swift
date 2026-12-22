import Foundation
import SketcherCore

/// Turns an image of handwritten math into LaTeX.
protocol LatexRecognizer: Sendable {
    func latex(forPNG png: Data) async throws -> String
}

/// One provider's way of asking a model to read a PNG. `note` is extra text for a retry.
/// Returns cleaned LaTeX, or throws `RecognizerError.empty` when nothing was found.
protocol LatexBackend: Sendable {
    var provider: LatexProvider { get }
    func transcribe(png: Data, note: String?) async throws -> String
}

/// Asks the backend, and if the answer doesn't typeset gives it one chance to rephrase.
/// If that fails too, the first answer is kept (it shows as fixable source).
struct RetryingRecognizer: LatexRecognizer {
    let backend: any LatexBackend

    func latex(forPNG png: Data) async throws -> String {
        let first = try await backend.transcribe(png: png, note: nil)
        if MathRenderer.isValid(first) { return first }
        if let second = try? await backend.transcribe(png: png, note: LatexPrompt.retryNote(first)),
           MathRenderer.isValid(second) {
            return second
        }
        return first
    }
}

/// Reads Settings on every conversion, so changes apply without reopening the board.
struct ConfiguredRecognizer: LatexRecognizer {
    func latex(forPNG png: Data) async throws -> String {
        let backend = try LatexSettings.load().makeBackend()
        return try await RetryingRecognizer(backend: backend).latex(forPNG: png)
    }
}

enum RecognizerError: LocalizedError, Equatable {
    case notInstalled(LatexProvider)
    case notLoggedIn(LatexProvider)
    case missingAPIKey(LatexProvider)
    case rejectedAPIKey(LatexProvider)
    case missingModel(LatexProvider)
    case unreachable(LatexProvider, String)
    case timedOut(LatexProvider)
    case empty(LatexProvider)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled(let p):
            "Couldn't find \(p.title). Install it (claude.com/claude-code), or set its location in Sketcher ▸ Settings."
        case .notLoggedIn(let p):
            "\(p.title) isn't logged in. Run `claude` in Terminal once and log in, then try again."
        case .missingAPIKey(let p):
            "Add your \(p.title) API key in Sketcher ▸ Settings (⌘,)."
        case .rejectedAPIKey(let p):
            "\(p.title) didn't accept the API key. Check it in Sketcher ▸ Settings (⌘,)."
        case .missingModel(let p):
            "Choose a \(p.title) model in Sketcher ▸ Settings (⌘,)."
        case .unreachable(.ollama, let url):
            "Couldn't reach Ollama at \(url). Is it running? Start the Ollama app, or run `ollama serve`."
        case .unreachable(let p, let url):
            "Couldn't reach \(p.title) at \(url). Check your connection and the server address in Settings."
        case .timedOut(let p):
            "\(p.shortName) took too long to answer. Try again, or select less at once."
        case .empty(let p):
            "\(p.shortName) didn't find any math in the selection."
        case .failed(let message):
            message
        }
    }
}

/// The instructions every provider gets, and how their answers are read back.
enum LatexPrompt {
    static let system = """
        You transcribe handwritten math from an image into LaTeX.
        Rules:
        - Output only the math-mode content: no $ or \\[ \\] delimiters, no preamble, no \\begin{equation}.
        - For several lines, use \\begin{aligned} ... \\end{aligned} with \\\\ between lines and an & alignment point on every line (for example before =), or \\begin{gather} ... \\end{gather} for plain stacked lines.
        - The result is typeset with iosMath (SwiftMath). Stick to common commands: \\frac, \\sqrt, ^ and _, \\sum, \\int, \\prod, \\lim, Greek letters, \\cdot, \\times, \\le, \\ge, \\neq, \\approx, \\infty, \\to, \\left( \\right), \\mathrm, \\mathbf, \\text, pmatrix, bmatrix, cases, aligned, gather.
        - Words written next to the math go in \\text{...}.
        - Transcribe what is written; don't solve, simplify or correct it.
        - If there is no math or text at all, return an empty string.
        """

    static let instruction = "Transcribe the handwritten math in this image to LaTeX."

    /// The answer's shape, as a JSON Schema string.
    static let schema = #"{"type":"object","properties":{"latex":{"type":"string"}},"required":["latex"],"additionalProperties":false}"#

    static var schemaObject: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(schema.utf8)) as? [String: Any]) ?? [:]
    }

    static func userText(note: String?) -> String {
        instruction + (note.map { "\n\n" + $0 } ?? "")
    }

    static func retryNote(_ previous: String) -> String {
        """
        Your previous answer was: \(previous)
        The renderer (iosMath/SwiftMath) could not typeset it. Rewrite the same math using only basic, \
        widely supported commands.
        """
    }

    /// Reads a model's text answer: `{"latex": ...}` JSON if it is that, else the text itself.
    static func latex(fromAnswer answer: String, provider: LatexProvider) throws -> String {
        var text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        // Some models wrap the JSON in a code fence.
        if text.hasPrefix("```") { text = clean(text) }
        if let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let value = object["latex"] as? String {
            text = value
        }
        let cleaned = clean(text)
        guard !cleaned.isEmpty else { throw RecognizerError.empty(provider) }
        return cleaned
    }

    /// Removes delimiters and wrappers models sometimes add anyway.
    static func clean(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)

        if s.hasPrefix("```") {
            var lines = s.components(separatedBy: .newlines)
            lines.removeFirst()
            if lines.last?.trimmingCharacters(in: .whitespaces).hasPrefix("```") == true { lines.removeLast() }
            s = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let pairs: [(String, String)] = [
            ("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"), ("$", "$"),
            ("\\begin{equation*}", "\\end{equation*}"), ("\\begin{equation}", "\\end{equation}"),
            ("\\begin{displaymath}", "\\end{displaymath}"),
        ]
        var changed = true
        while changed {
            changed = false
            for (open, close) in pairs where s.count >= open.count + close.count && s.hasPrefix(open) && s.hasSuffix(close) {
                s = String(s.dropFirst(open.count).dropLast(close.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
            }
        }
        return s
    }
}
