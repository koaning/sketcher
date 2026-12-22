import Foundation

/// Recognizes math by running the `claude` CLI, so it uses the user's existing Claude login.
///
/// The selection is sent inline as an image block over `--input-format stream-json`, with no tools
/// enabled, and the answer comes back as structured output matching `{"latex": String}`.
struct ClaudeCLIRecognizer: LatexBackend {
    static let timeout: TimeInterval = 90

    var provider: LatexProvider { .claudeCode }
    var model = ""
    var executablePath = ""

    func transcribe(png: Data, note: String?) async throws -> String {
        let claude = try await ExecutableLocator.shared.locate("claude", override: executablePath, for: provider)
        var args = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
            "--tools", "",
            "--json-schema", LatexPrompt.schema,
            "--system-prompt", LatexPrompt.system,
            "--no-session-persistence",
            "--strict-mcp-config",
            "--disable-slash-commands",
        ]
        if !model.isEmpty { args += ["--model", model] }

        let message: [String: Any] = [
            "type": "user",
            "message": [
                "role": "user",
                "content": [
                    ["type": "image", "source": ["type": "base64", "media_type": "image/png",
                                                 "data": png.base64EncodedString()]],
                    ["type": "text", "text": LatexPrompt.userText(note: note)],
                ],
            ],
        ]
        var input = try JSONSerialization.data(withJSONObject: message)
        input.append(0x0A)

        let result = try await ProcessRunner.run(
            executable: claude.executable, arguments: args, input: input,
            environment: claude.environment, timeout: Self.timeout, provider: provider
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
            return .notLoggedIn(.claudeCode)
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

        if let structured = result["structured_output"] as? [String: Any], let latex = structured["latex"] as? String {
            return try LatexPrompt.latex(fromAnswer: latex, provider: .claudeCode)
        }
        // The text result is usually the same JSON again; `latex(fromAnswer:)` falls back to plain text.
        return try LatexPrompt.latex(fromAnswer: result["result"] as? String ?? "", provider: .claudeCode)
    }
}

/// Finds a CLI such as `claude`. Apps started from Finder get a minimal PATH, so this
/// checks the usual install locations and finally asks the user's login shell.
actor ExecutableLocator {
    static let shared = ExecutableLocator()

    struct Located: Sendable {
        let executable: URL
        let environment: [String: String]
    }

    private var cached: [String: Located] = [:]

    /// `override` is a path from Settings; empty means search.
    func locate(_ name: String, override: String, for provider: LatexProvider) async throws -> Located {
        let key = name + "\u{0}" + override
        if let hit = cached[key], FileManager.default.isExecutableFile(atPath: hit.executable.path) { return hit }
        guard let located = await find(name, override: override) else { throw RecognizerError.notInstalled(provider) }
        cached[key] = located
        return located
    }

    private func find(_ name: String, override: String) async -> Located? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var environment = ProcessInfo.processInfo.environment
        // Don't let a parent Claude Code session (e.g. while testing) leak into the child.
        environment.removeValue(forKey: "CLAUDECODE")
        environment.removeValue(forKey: "CLAUDE_CODE_ENTRYPOINT")

        let commonDirs = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        let basePath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"

        if !override.isEmpty {
            let path = (override as NSString).expandingTildeInPath
            guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
            let shellPath = await Self.loginShellPath()
            environment["PATH"] = ([(path as NSString).deletingLastPathComponent] + commonDirs + [shellPath ?? basePath])
                .joined(separator: ":")
            return Located(executable: URL(fileURLWithPath: path), environment: environment)
        }

        for dir in commonDirs {
            let path = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: path) {
                environment["PATH"] = (commonDirs + [basePath]).joined(separator: ":")
                return Located(executable: URL(fileURLWithPath: path), environment: environment)
            }
        }

        // nvm and friends only show up in the login shell's PATH.
        guard let shellPath = await Self.loginShellPath() else { return nil }
        for dir in shellPath.split(separator: ":").map(String.init) {
            let path = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: path) {
                environment["PATH"] = shellPath
                return Located(executable: URL(fileURLWithPath: path), environment: environment)
            }
        }
        return nil
    }

    /// `$PATH` as the user's interactive login shell sees it.
    private static func loginShellPath() async -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let marker = "__SKETCHER_PATH__"
        guard let result = try? await ProcessRunner.run(
            executable: URL(fileURLWithPath: shell),
            arguments: ["-l", "-i", "-c", "printf '\(marker)%s\(marker)' \"$PATH\""],
            input: Data(), environment: ProcessInfo.processInfo.environment, timeout: 8, provider: .claudeCode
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

    /// A timeout throws `RecognizerError.timedOut(provider)`.
    static func run(
        executable: URL, arguments: [String], input: Data, environment: [String: String],
        timeout: TimeInterval, provider: LatexProvider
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
                        continuation.resume(throwing: RecognizerError.timedOut(provider))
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
