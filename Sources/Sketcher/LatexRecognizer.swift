import Foundation
import SketcherCore

/// Turns an image of handwritten math into LaTeX.
protocol LatexRecognizer: Sendable {
    func latex(forPNG png: Data) async throws -> String
}

enum RecognizerError: LocalizedError, Equatable {
    case claudeNotFound
    case notLoggedIn
    case timedOut
    case empty
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .claudeNotFound:
            "Couldn't find Claude Code. Install it (claude.com/claude-code), or point Sketcher at it with: "
                + "defaults write com.koaning.sketcher ClaudePath /path/to/claude"
        case .notLoggedIn:
            "Claude Code isn't logged in. Run `claude` in Terminal once and log in, then try again."
        case .timedOut:
            "Claude took too long to answer. Try again, or select less at once."
        case .empty:
            "Claude didn't find any math in the selection."
        case .failed(let message):
            message
        }
    }
}

/// Recognizes math by running the `claude` CLI, so it uses the user's existing Claude login.
///
/// The selection is sent inline as an image block over `--input-format stream-json`, with no tools
/// enabled, and the answer comes back as structured output matching `{"latex": String}`.
struct ClaudeCLIRecognizer: LatexRecognizer {
    static let timeout: TimeInterval = 90

    static let systemPrompt = """
        You transcribe handwritten math from an image into LaTeX.
        Rules:
        - Output only the math-mode content: no $ or \\[ \\] delimiters, no preamble, no \\begin{equation}.
        - For several lines, use \\begin{aligned} ... \\end{aligned} with \\\\ between lines and an & alignment point on every line (for example before =), or \\begin{gather} ... \\end{gather} for plain stacked lines.
        - The result is typeset with iosMath (SwiftMath). Stick to common commands: \\frac, \\sqrt, ^ and _, \\sum, \\int, \\prod, \\lim, Greek letters, \\cdot, \\times, \\le, \\ge, \\neq, \\approx, \\infty, \\to, \\left( \\right), \\mathrm, \\mathbf, \\text, pmatrix, bmatrix, cases, aligned, gather.
        - Words written next to the math go in \\text{...}.
        - Transcribe what is written; don't solve, simplify or correct it.
        - If there is no math or text at all, return an empty string.
        """

    static let schema = #"{"type":"object","properties":{"latex":{"type":"string"}},"required":["latex"],"additionalProperties":false}"#

    func latex(forPNG png: Data) async throws -> String {
        let claude = try await ClaudeLocator.shared.locate()
        let first = try await ask(claude, png: png, note: nil)
        if MathRenderer.isValid(first) { return first }

        // Not every LaTeX command is available in SwiftMath; give Claude one chance to rephrase.
        let note = """
            Your previous answer was: \(first)
            The renderer (iosMath/SwiftMath) could not typeset it. Rewrite the same math using only basic, \
            widely supported commands.
            """
        if let second = try? await ask(claude, png: png, note: note), MathRenderer.isValid(second) {
            return second
        }
        return first
    }

    private func ask(_ claude: ClaudeLocator.Located, png: Data, note: String?) async throws -> String {
        var args = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
            "--tools", "",
            "--json-schema", Self.schema,
            "--system-prompt", Self.systemPrompt,
            "--no-session-persistence",
            "--strict-mcp-config",
            "--disable-slash-commands",
        ]
        if let model = UserDefaults.standard.string(forKey: "LatexModel"), !model.isEmpty {
            args += ["--model", model]
        }

        let message: [String: Any] = [
            "type": "user",
            "message": [
                "role": "user",
                "content": [
                    ["type": "image", "source": ["type": "base64", "media_type": "image/png",
                                                 "data": png.base64EncodedString()]],
                    ["type": "text", "text": "Transcribe the handwritten math in this image to LaTeX."
                        + (note.map { "\n\n" + $0 } ?? "")],
                ],
            ],
        ]
        var input = try JSONSerialization.data(withJSONObject: message)
        input.append(0x0A)

        let result = try await ProcessRunner.run(
            executable: claude.executable, arguments: args, input: input,
            environment: claude.environment, timeout: Self.timeout
        )
        do {
            return try Self.parseOutput(result.stdout)
        } catch let error as RecognizerError {
            throw Self.explain(error, stderr: result.stderr, status: result.status)
        }
    }

    /// Maps raw failures to something a person can act on.
    static func explain(_ error: RecognizerError, stderr: Data, status: Int32) -> RecognizerError {
        let text = String(decoding: stderr, as: UTF8.self)
        let detail: String = if case .failed(let m) = error { m } else { "" }
        let haystack = (text + " " + detail).lowercased()
        if haystack.contains("not logged in") || haystack.contains("/login") || haystack.contains("invalid api key")
            || haystack.contains("authentication") {
            return .notLoggedIn
        }
        if case .failed(let m) = error, m.isEmpty {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(trimmed.isEmpty ? "Claude exited with status \(status)." : String(trimmed.suffix(600)))
        }
        return error
    }

    /// Pulls the LaTeX out of `claude -p` output (`stream-json` lines, or a single `json` object).
    static func parseOutput(_ stdout: Data) throws -> String {
        let text = String(decoding: stdout, as: UTF8.self)
        var resultObject: [String: Any]?
        for line in text.split(whereSeparator: \.isNewline).reversed() {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
                continue
            }
            if object["type"] as? String == "result" {
                resultObject = object
                break
            }
        }
        guard let result = resultObject else { throw RecognizerError.failed("") }

        if result["is_error"] as? Bool == true {
            let message = (result["result"] as? String) ?? (result["subtype"] as? String) ?? ""
            throw RecognizerError.failed(message)
        }

        var latex: String?
        if let structured = result["structured_output"] as? [String: Any] {
            latex = structured["latex"] as? String
        }
        if latex == nil, let raw = result["result"] as? String {
            // The text result is usually the same JSON again; fall back to plain text.
            if let data = raw.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let value = object["latex"] as? String {
                latex = value
            } else {
                latex = raw
            }
        }
        let cleaned = cleanLatex(latex ?? "")
        guard !cleaned.isEmpty else { throw RecognizerError.empty }
        return cleaned
    }

    /// Removes delimiters and wrappers models sometimes add anyway.
    static func cleanLatex(_ input: String) -> String {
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

/// Finds the `claude` executable. Apps started from Finder get a minimal PATH, so this checks
/// the usual install locations and finally asks the user's login shell.
actor ClaudeLocator {
    static let shared = ClaudeLocator()

    struct Located: Sendable {
        let executable: URL
        let environment: [String: String]
    }

    private var cached: Located?

    func locate() async throws -> Located {
        if let cached, FileManager.default.isExecutableFile(atPath: cached.executable.path) { return cached }
        let located = try await find()
        cached = located
        return located
    }

    private func find() async throws -> Located {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var environment = ProcessInfo.processInfo.environment
        // Don't let a parent Claude Code session (e.g. while testing) leak into the child.
        environment.removeValue(forKey: "CLAUDECODE")
        environment.removeValue(forKey: "CLAUDE_CODE_ENTRYPOINT")

        let commonDirs = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        let basePath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"

        if let override = UserDefaults.standard.string(forKey: "ClaudePath"), !override.isEmpty {
            let path = (override as NSString).expandingTildeInPath
            guard FileManager.default.isExecutableFile(atPath: path) else { throw RecognizerError.claudeNotFound }
            let shellPath = await Self.loginShellPath()
            environment["PATH"] = ([(path as NSString).deletingLastPathComponent] + commonDirs + [shellPath ?? basePath])
                .joined(separator: ":")
            return Located(executable: URL(fileURLWithPath: path), environment: environment)
        }

        for dir in commonDirs {
            let path = "\(dir)/claude"
            if FileManager.default.isExecutableFile(atPath: path) {
                environment["PATH"] = (commonDirs + [basePath]).joined(separator: ":")
                return Located(executable: URL(fileURLWithPath: path), environment: environment)
            }
        }

        // nvm and friends only show up in the login shell's PATH.
        guard let shellPath = await Self.loginShellPath() else { throw RecognizerError.claudeNotFound }
        for dir in shellPath.split(separator: ":").map(String.init) {
            let path = "\(dir)/claude"
            if FileManager.default.isExecutableFile(atPath: path) {
                environment["PATH"] = shellPath
                return Located(executable: URL(fileURLWithPath: path), environment: environment)
            }
        }
        throw RecognizerError.claudeNotFound
    }

    /// `$PATH` as the user's interactive login shell sees it.
    private static func loginShellPath() async -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let marker = "__SKETCHER_PATH__"
        guard let result = try? await ProcessRunner.run(
            executable: URL(fileURLWithPath: shell),
            arguments: ["-l", "-i", "-c", "printf '\(marker)%s\(marker)' \"$PATH\""],
            input: Data(), environment: ProcessInfo.processInfo.environment, timeout: 8
        ) else { return nil }
        let out = String(decoding: result.stdout, as: UTF8.self)
        let parts = out.components(separatedBy: marker)
        guard parts.count >= 3, !parts[1].isEmpty else { return nil }
        return parts[1]
    }
}

/// Runs a process to completion off the main thread, with a timeout and cancellation.
enum ProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    static func run(
        executable: URL, arguments: [String], input: Data, environment: [String: String], timeout: TimeInterval
    ) async throws -> Output {
        // Files instead of pipes: no buffer deadlocks, no reader threads.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sketcher-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let inURL = dir.appendingPathComponent("stdin"), outURL = dir.appendingPathComponent("stdout"),
            errURL = dir.appendingPathComponent("stderr")
        try input.write(to: inURL)
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        // An empty scratch directory: no project settings or CLAUDE.md get picked up.
        process.currentDirectoryURL = dir
        process.standardInput = try FileHandle(forReadingFrom: inURL)
        process.standardOutput = try FileHandle(forWritingTo: outURL)
        process.standardError = try FileHandle(forWritingTo: errURL)

        let box = ProcessBox(process)
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int32, Error>) in
                process.terminationHandler = { p in
                    if box.timedOut {
                        continuation.resume(throwing: RecognizerError.timedOut)
                    } else if box.cancelled {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        continuation.resume(returning: p.terminationStatus)
                    }
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: RecognizerError.failed("Couldn't start \(executable.path): \(error.localizedDescription)"))
                    return
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    box.terminate(timedOut: true)
                }
            }
        } onCancel: {
            box.terminate(timedOut: false)
        }
        return Output(
            status: status,
            stdout: (try? Data(contentsOf: outURL)) ?? Data(),
            stderr: (try? Data(contentsOf: errURL)) ?? Data()
        )
    }

    /// Shares the process between the continuation, the timeout and the cancel handler.
    private final class ProcessBox: @unchecked Sendable {
        private let lock = NSLock()
        private let process: Process
        private var _timedOut = false
        private var _cancelled = false

        init(_ process: Process) { self.process = process }

        var timedOut: Bool { lock.withLock { _timedOut } }
        var cancelled: Bool { lock.withLock { _cancelled } }

        func terminate(timedOut: Bool) {
            lock.withLock {
                guard process.isRunning else { return }
                if timedOut { _timedOut = true } else { _cancelled = true }
                process.terminate()
            }
        }
    }
}
