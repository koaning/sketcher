import Foundation
import Testing
@testable import Sketcher
@testable import SketcherCore

/// Records requests and answers them from a script, standing in for the network.
private final class FakeServer: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private var replies: [Result<(Int, String), URLError>]

    init(_ replies: [Result<(Int, String), URLError>]) { self.replies = replies }
    convenience init(status: Int = 200, _ json: String) { self.init([.success((status, json))]) }

    var requests: [URLRequest] { lock.withLock { _requests } }

    func body(_ i: Int = 0) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: requests[i].httpBody ?? Data())) as? [String: Any] ?? [:]
    }

    var transport: HTTPTransport {
        HTTPTransport { request in
            let reply: Result<(Int, String), URLError> = self.lock.withLock {
                self._requests.append(request)
                return self.replies.count > 1 ? self.replies.removeFirst() : self.replies[0]
            }
            let (status, json) = try reply.get()
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        }
    }
}

private let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
private let pngBase64 = png.base64EncodedString()

@Suite struct LatexSettingsTests {
    private func defaults() -> UserDefaults {
        let name = "sketcher-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }
    /// A Keychain service nothing is ever saved under.
    private let keychain = APIKeyStore(service: "com.koaning.sketcher.tests-\(UUID().uuidString)")

    @Test func defaultsToClaudeAndKeepsTheOldKeys() throws {
        let d = defaults()
        d.set("/opt/claude", forKey: "ClaudePath")
        d.set("opus", forKey: "LatexModel")
        let s = LatexSettings.load(defaults: d, keychain: keychain, environment: [:])
        #expect(s == LatexSettings(provider: .claudeCode, model: "opus", executablePath: "/opt/claude"))
        #expect(try s.makeBackend() is ClaudeCLIRecognizer)
    }

    @Test func readsTheChosenProviderWithDefaultServerAndEnvironmentKey() throws {
        let d = defaults()
        d.set("openrouter", forKey: LatexSettingsKeys.provider)
        d.set(" some/model ", forKey: LatexSettingsKeys.model(.openRouter))
        let s = LatexSettings.load(defaults: d, keychain: keychain, environment: ["OPENROUTER_API_KEY": "sk-or"])
        #expect(s.provider == .openRouter)
        #expect(s.model == "some/model")
        #expect(s.baseURL == "https://openrouter.ai/api/v1")
        #expect(s.apiKey == "sk-or")
        let backend = try #require(try s.makeBackend() as? OpenAIChatRecognizer)
        #expect(backend.provider == .openRouter)

        d.set("http://gpu-box:11434", forKey: LatexSettingsKeys.baseURL(.ollama))
        #expect(LatexSettings.load(.ollama, defaults: d, keychain: keychain, environment: [:]).baseURL
            == "http://gpu-box:11434")
    }

    @Test func explainsWhatIsMissing() throws {
        #expect(throws: RecognizerError.missingAPIKey(.openAI)) {
            try LatexSettings(provider: .openAI, model: "m", baseURL: "https://api.openai.com/v1").makeBackend()
        }
        #expect(throws: RecognizerError.missingModel(.gemini)) {
            try LatexSettings(provider: .gemini, baseURL: "https://x", apiKey: "k").makeBackend()
        }
        #expect(throws: RecognizerError.self) {
            try LatexSettings(provider: .ollama, model: "m", baseURL: "localhost:11434").makeBackend()
        }
        // Claude Code has its own default model.
        #expect(try LatexSettings(provider: .claudeCode).makeBackend() is ClaudeCLIRecognizer)
    }

    @Test func everyErrorReadsLikeASentence() {
        for p in LatexProvider.allCases {
            for e: RecognizerError in [.notInstalled(p), .notLoggedIn(p), .missingAPIKey(p), .rejectedAPIKey(p),
                                       .missingModel(p), .unreachable(p, "http://x"), .timedOut(p), .empty(p)] {
                #expect(!(e.errorDescription ?? "").isEmpty)
            }
        }
        #expect(RecognizerError.unreachable(.ollama, "http://localhost:11434").errorDescription!.contains("ollama serve"))
    }
}

@Suite struct HTTPProviderTests {
    @Test func openAISendsTheImageAndReadsStructuredOutput() async throws {
        let server = FakeServer(#"{"choices":[{"message":{"role":"assistant","content":"{\"latex\":\"x^{2}\"}"}}]}"#)
        let backend = OpenAIChatRecognizer(provider: .openAI, baseURL: URL(string: "https://api.openai.com/v1/")!,
                                           apiKey: "sk-test", model: "vision-model", transport: server.transport)
        #expect(try await backend.transcribe(png: png, note: nil) == "x^{2}")

        let request = server.requests[0]
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let body = server.body()
        #expect(body["model"] as? String == "vision-model")
        let format = try #require(body["response_format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages[0]["content"] as? String == LatexPrompt.system)
        let parts = try #require(messages[1]["content"] as? [[String: Any]])
        let image = try #require(parts[1]["image_url"] as? [String: Any])
        #expect(image["url"] as? String == "data:image/png;base64,\(pngBase64)")
    }

    @Test func retriesWithoutASchemaWhenTheModelDoesntTakeOne() async throws {
        let server = FakeServer([
            .success((400, #"{"error":{"message":"Invalid parameter: 'response_format' of type 'json_schema' is not supported with this model."}}"#)),
            .success((200, #"{"choices":[{"message":{"content":"$$a+b$$"}}]}"#)),
        ])
        let backend = OpenAIChatRecognizer(provider: .openRouter, baseURL: URL(string: "https://openrouter.ai/api/v1")!,
                                           apiKey: "k", model: "m", transport: server.transport)
        #expect(try await backend.transcribe(png: png, note: nil) == "a+b")
        #expect(server.requests.count == 2)
        #expect(server.body(1)["response_format"] == nil)
        #expect(server.requests[0].value(forHTTPHeaderField: "X-Title") == "Sketcher")
    }

    @Test func mapsHTTPFailures() async {
        let make = { (server: FakeServer) in
            OpenAIChatRecognizer(provider: .openAI, baseURL: URL(string: "https://api.openai.com/v1")!,
                                 apiKey: "bad", model: "m", transport: server.transport)
        }
        await #expect(throws: RecognizerError.rejectedAPIKey(.openAI)) {
            try await make(FakeServer(status: 401, #"{"error":{"message":"Incorrect API key provided"}}"#))
                .transcribe(png: png, note: nil)
        }
        // OpenRouter reports some failures inside a 200.
        await #expect(throws: RecognizerError.failed("OpenAI: No endpoints found (HTTP 200)")) {
            try await make(FakeServer(#"{"error":{"message":"No endpoints found","code":404}}"#))
                .transcribe(png: png, note: nil)
        }
        await #expect(throws: RecognizerError.empty(.openAI)) {
            try await make(FakeServer(#"{"choices":[{"message":{"content":"{\"latex\":\"\"}"}}]}"#))
                .transcribe(png: png, note: nil)
        }
        await #expect(throws: RecognizerError.timedOut(.openAI)) {
            try await make(FakeServer([.failure(URLError(.timedOut))])).transcribe(png: png, note: nil)
        }
    }

    @Test func ollamaUsesItsChatAPI() async throws {
        let server = FakeServer(#"{"model":"qwen2.5vl","message":{"role":"assistant","content":"{\"latex\": \"\\\\frac{1}{2}\"}"},"done":true}"#)
        let backend = OllamaRecognizer(baseURL: URL(string: "http://localhost:11434")!, model: "qwen2.5vl",
                                       transport: server.transport)
        #expect(try await backend.transcribe(png: png, note: "try again") == #"\frac{1}{2}"#)
        #expect(server.requests[0].url?.absoluteString == "http://localhost:11434/api/chat")
        #expect(server.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
        let body = server.body()
        #expect(body["stream"] as? Bool == false)
        #expect(body["format"] is [String: Any])
        let user = try #require((body["messages"] as? [[String: Any]])?.last)
        #expect(user["images"] as? [String] == [pngBase64])
        #expect((user["content"] as? String)?.hasSuffix("try again") == true)
    }

    @Test func ollamaExplainsAMissingServerOrModel() async {
        let base = URL(string: "http://localhost:11434")!
        await #expect(throws: RecognizerError.unreachable(.ollama, "http://localhost:11434")) {
            try await OllamaRecognizer(baseURL: base, model: "m",
                                       transport: FakeServer([.failure(URLError(.cannotConnectToHost))]).transport)
                .transcribe(png: png, note: nil)
        }
        do {
            _ = try await OllamaRecognizer(baseURL: base, model: "llava",
                                           transport: FakeServer(status: 404, #"{"error":"model \"llava\" not found, try pulling it first"}"#).transport)
                .transcribe(png: png, note: nil)
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription.contains("ollama pull llava"))
        }
    }

    @Test func geminiSendsInlineDataWithTheKeyHeader() async throws {
        let server = FakeServer(#"{"candidates":[{"content":{"parts":[{"text":"{\"latex\":\"e^{i\\\\pi}\"}"}],"role":"model"}}]}"#)
        let backend = GeminiRecognizer(baseURL: URL(string: "https://generativelanguage.googleapis.com/v1beta")!,
                                       apiKey: "AIza", model: "models/gemini-x", transport: server.transport)
        #expect(try await backend.transcribe(png: png, note: nil) == #"e^{i\pi}"#)
        let request = server.requests[0]
        #expect(request.url?.absoluteString
            == "https://generativelanguage.googleapis.com/v1beta/models/gemini-x:generateContent")
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "AIza")
        let parts = try #require(((server.body()["contents"] as? [[String: Any]])?.first?["parts"]) as? [[String: Any]])
        #expect((parts[0]["inlineData"] as? [String: Any])?["data"] as? String == pngBase64)
        let config = try #require(server.body()["generationConfig"] as? [String: Any])
        #expect(config["responseMimeType"] as? String == "application/json")
    }

    @Test func geminiRecognizesABadKey() async {
        let server = FakeServer(status: 400, #"{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}"#)
        await #expect(throws: RecognizerError.rejectedAPIKey(.gemini)) {
            try await GeminiRecognizer(baseURL: URL(string: "https://g")!, apiKey: "x", model: "m",
                                       transport: server.transport).transcribe(png: png, note: nil)
        }
    }

    @Test func listsModels() async throws {
        let openRouter = FakeServer(#"{"data":[{"id":"b/vision","architecture":{"input_modalities":["text","image"]}},{"id":"a/text-only","architecture":{"input_modalities":["text"]}},{"id":"a/vision","architecture":{"input_modalities":["image","text"]}}]}"#)
        let settings = LatexSettings(provider: .openRouter, baseURL: "https://openrouter.ai/api/v1")
        #expect(try await ModelCatalog.models(for: settings, transport: openRouter.transport) == ["a/vision", "b/vision"])
        #expect(openRouter.requests[0].url?.absoluteString == "https://openrouter.ai/api/v1/models")

        let ollama = FakeServer(#"{"models":[{"name":"qwen2.5vl:7b"},{"name":"llava:latest"}]}"#)
        #expect(try await ModelCatalog.models(for: LatexSettings(provider: .ollama, baseURL: "http://localhost:11434"),
                                              transport: ollama.transport) == ["llava:latest", "qwen2.5vl:7b"])

        let gemini = FakeServer(#"{"models":[{"name":"models/gemini-x","supportedGenerationMethods":["generateContent"]},{"name":"models/embed","supportedGenerationMethods":["embedContent"]}]}"#)
        #expect(try await ModelCatalog.models(for: LatexSettings(provider: .gemini, baseURL: "https://g", apiKey: "k"),
                                              transport: gemini.transport) == ["gemini-x"])
        await #expect(throws: RecognizerError.missingAPIKey(.openAI)) {
            try await ModelCatalog.models(for: LatexSettings(provider: .openAI, baseURL: "https://api.openai.com/v1"))
        }
    }
}

@Suite struct RetryTests {
    private struct Scripted: LatexBackend {
        let answers: [String]
        let notes = Notes()
        var provider: LatexProvider { .ollama }

        final class Notes: @unchecked Sendable {
            let lock = NSLock()
            var all: [String?] = []
        }

        func transcribe(png: Data, note: String?) async throws -> String {
            notes.lock.withLock {
                notes.all.append(note)
                return answers[min(notes.all.count - 1, answers.count - 1)]
            }
        }
    }

    @Test func asksAgainWhenTheAnswerDoesntTypeset() async throws {
        let backend = Scripted(answers: [#"\frac{"#, #"\frac{1}{2}"#])
        #expect(try await RetryingRecognizer(backend: backend).latex(forPNG: png) == #"\frac{1}{2}"#)
        #expect(backend.notes.all.count == 2)
        #expect(backend.notes.all.last??.contains(#"\frac{"#) == true)
    }

    @Test func readsAnswersInEveryShape() throws {
        #expect(try LatexPrompt.latex(fromAnswer: "```json\n{\"latex\": \"$x$\"}\n```", provider: .gemini) == "x")
        #expect(try LatexPrompt.latex(fromAnswer: "  y = 2 ", provider: .gemini) == "y = 2")
        #expect(throws: RecognizerError.empty(.gemini)) { try LatexPrompt.latex(fromAnswer: "{\"latex\":\"\"}", provider: .gemini) }
    }

    @Test func sampleHandwritingRendersAndMatches() throws {
        #expect(try #require(SampleHandwriting.png).starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(SampleHandwriting.matches("x = 2") && SampleHandwriting.matches("X=2"))
        #expect(!SampleHandwriting.matches("x^2"))
    }
}

/// Claude Code, run against a small shell script that acts like `claude`.
@Suite struct CLIProviderTests {
    private func script(_ body: String) throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sketcher-fake-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("fake")
        try ("#!/bin/sh\n" + body).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    @Test func claudeGetsTheImageOnStdin() async throws {
        // Answers only if the image arrived as a stream-json message on stdin.
        let fake = try script("""
            grep -q '"media_type":"image.\\{0,1\\}/png"' || { echo 'no image' >&2; exit 3; }
            echo '{"type":"result","is_error":false,"structured_output":{"latex":"x=2"}}'
            """)
        let latex = try await ClaudeCLIRecognizer(model: "sonnet", executablePath: fake).transcribe(png: png, note: nil)
        #expect(latex == "x=2")
    }

    @Test func aMissingExecutableIsReported() async {
        await #expect(throws: RecognizerError.notInstalled(.claudeCode)) {
            try await ClaudeCLIRecognizer(executablePath: "/nonexistent/claude").transcribe(png: png, note: nil)
        }
    }
}
