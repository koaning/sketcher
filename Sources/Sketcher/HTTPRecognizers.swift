import Foundation

/// Sends one HTTP request. Swapped out in tests.
struct HTTPTransport: Sendable {
    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let live = HTTPTransport { request in try await URLSession.shared.data(for: request) }
}

/// Shared request plumbing: JSON in and out, and errors a person can act on.
struct HTTPAPI: Sendable {
    let provider: LatexProvider
    let baseURL: URL
    var headers: [String: String] = [:]
    var timeout: TimeInterval = 90
    var transport: HTTPTransport = .live

    func url(_ path: String) -> URL {
        // Keep any path already in the base URL (".../v1", ".../api/v1").
        URL(string: baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/" + path)!
    }

    func get(_ path: String) async throws -> [String: Any] {
        try await send(URLRequest(url: url(path)))
    }

    func post(_ path: String, json body: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: url(path))
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> [String: Any] {
        var request = request
        request.timeoutInterval = timeout
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError {
            throw map(error)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = object.flatMap(Self.errorMessage) ?? ""

        if !(200..<300).contains(status) || !message.isEmpty {
            if status == 401 || (provider == .gemini && message.lowercased().contains("api key")) {
                throw RecognizerError.rejectedAPIKey(provider)
            }
            let detail = message.isEmpty
                ? String(decoding: data.prefix(400), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                : message
            throw RecognizerError.failed("\(provider.shortName): \(detail.isEmpty ? "no details" : detail) (HTTP \(status))")
        }
        guard let object else {
            throw RecognizerError.failed("\(provider.shortName) sent back something that isn't JSON.")
        }
        return object
    }

    private func map(_ error: URLError) -> any Error {
        switch error.code {
        case .cancelled:
            CancellationError()
        case .timedOut:
            RecognizerError.timedOut(provider)
        case .cannotConnectToHost, .cannotFindHost, .notConnectedToInternet, .networkConnectionLost,
             .dnsLookupFailed, .secureConnectionFailed:
            RecognizerError.unreachable(provider, baseURL.absoluteString)
        default:
            RecognizerError.failed("\(provider.shortName): \(error.localizedDescription)")
        }
    }

    /// `{"error": {"message": ...}}` (OpenAI, OpenRouter, Gemini) or `{"error": "..."}` (Ollama).
    static func errorMessage(_ object: [String: Any]) -> String? {
        switch object["error"] {
        case let text as String: text
        case let detail as [String: Any]: (detail["message"] as? String) ?? "\(detail)"
        default: nil
        }
    }
}

/// OpenAI's Chat Completions API, which OpenRouter speaks too.
struct OpenAIChatRecognizer: LatexBackend {
    let provider: LatexProvider
    let api: HTTPAPI
    let model: String

    init(provider: LatexProvider, baseURL: URL, apiKey: String, model: String, transport: HTTPTransport = .live) {
        self.provider = provider
        var headers = ["Authorization": "Bearer \(apiKey)"]
        // OpenRouter's optional app attribution.
        if provider == .openRouter { headers["X-Title"] = "Sketcher" }
        api = HTTPAPI(provider: provider, baseURL: baseURL, headers: headers, transport: transport)
        self.model = model
    }

    func transcribe(png: Data, note: String?) async throws -> String {
        do {
            return try await ask(png: png, note: note, structured: true)
        } catch RecognizerError.failed(let message) where Self.rejectsStructuredOutput(message) {
            // Not every model (especially on OpenRouter) takes a JSON schema; plain text works too.
            return try await ask(png: png, note: note, structured: false)
        }
    }

    static func rejectsStructuredOutput(_ message: String) -> Bool {
        let m = message.lowercased()
        return m.contains("response_format") || m.contains("json_schema") || m.contains("structured output")
    }

    func body(png: Data, note: String?, structured: Bool) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": LatexPrompt.system],
                ["role": "user", "content": [
                    ["type": "text", "text": LatexPrompt.userText(note: note)],
                    ["type": "image_url", "image_url": ["url": "data:image/png;base64,\(png.base64EncodedString())"]],
                ]],
            ],
        ]
        if structured {
            body["response_format"] = [
                "type": "json_schema",
                "json_schema": ["name": "latex", "strict": true, "schema": LatexPrompt.schemaObject],
            ]
        }
        return body
    }

    private func ask(png: Data, note: String?, structured: Bool) async throws -> String {
        let reply = try await api.post("chat/completions", json: body(png: png, note: note, structured: structured))
        let message = ((reply["choices"] as? [[String: Any]])?.first?["message"]) as? [String: Any]
        if let refusal = message?["refusal"] as? String, !refusal.isEmpty {
            throw RecognizerError.failed("\(provider.shortName): \(refusal)")
        }
        return try LatexPrompt.latex(fromAnswer: Self.text(of: message?["content"]), provider: provider)
    }

    /// `content` is usually a string, but some OpenRouter models return a list of parts.
    static func text(of content: Any?) -> String {
        switch content {
        case let text as String: text
        case let parts as [[String: Any]]: parts.compactMap { $0["text"] as? String }.joined()
        default: ""
        }
    }
}

/// Ollama's own chat API on a local (or remote) server. No key; the model must accept images.
struct OllamaRecognizer: LatexBackend {
    var provider: LatexProvider { .ollama }
    let api: HTTPAPI
    let model: String

    init(baseURL: URL, model: String, transport: HTTPTransport = .live) {
        // Local models can be slow, especially while they load.
        api = HTTPAPI(provider: .ollama, baseURL: baseURL, timeout: 180, transport: transport)
        self.model = model
    }

    func body(png: Data, note: String?) -> [String: Any] {
        [
            "model": model,
            "stream": false,
            "format": LatexPrompt.schemaObject,
            "messages": [
                ["role": "system", "content": LatexPrompt.system],
                ["role": "user", "content": LatexPrompt.userText(note: note), "images": [png.base64EncodedString()]],
            ],
        ]
    }

    func transcribe(png: Data, note: String?) async throws -> String {
        let reply: [String: Any]
        do {
            reply = try await api.post("api/chat", json: body(png: png, note: note))
        } catch RecognizerError.failed(let message) where message.contains("not found") {
            throw RecognizerError.failed("\(message)\nDownload it with `ollama pull \(model)`, or pick another model in Settings.")
        }
        let content = (reply["message"] as? [String: Any])?["content"] as? String ?? ""
        return try LatexPrompt.latex(fromAnswer: content, provider: .ollama)
    }
}

/// Google's Gemini API (generativelanguage.googleapis.com) with an AI Studio key.
struct GeminiRecognizer: LatexBackend {
    var provider: LatexProvider { .gemini }
    let api: HTTPAPI
    let model: String

    init(baseURL: URL, apiKey: String, model: String, transport: HTTPTransport = .live) {
        api = HTTPAPI(provider: .gemini, baseURL: baseURL, headers: ["x-goog-api-key": apiKey], transport: transport)
        self.model = model.hasPrefix("models/") ? String(model.dropFirst("models/".count)) : model
    }

    func body(png: Data, note: String?) -> [String: Any] {
        [
            "systemInstruction": ["parts": [["text": LatexPrompt.system]]],
            "contents": [[
                "role": "user",
                "parts": [
                    ["inlineData": ["mimeType": "image/png", "data": png.base64EncodedString()]],
                    ["text": LatexPrompt.userText(note: note)],
                ],
            ]],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseSchema": [
                    "type": "OBJECT",
                    "properties": ["latex": ["type": "STRING"]],
                    "required": ["latex"],
                ],
            ],
        ]
    }

    func transcribe(png: Data, note: String?) async throws -> String {
        let reply = try await api.post("models/\(model):generateContent", json: body(png: png, note: note))
        if let blocked = (reply["promptFeedback"] as? [String: Any])?["blockReason"] as? String {
            throw RecognizerError.failed("Gemini declined the image (\(blocked)).")
        }
        let parts = (((reply["candidates"] as? [[String: Any]])?.first?["content"]) as? [String: Any])?["parts"]
        let text = (parts as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
        return try LatexPrompt.latex(fromAnswer: text, provider: .gemini)
    }
}

/// Lists the models a provider offers, for the Settings window.
enum ModelCatalog {
    static func models(for settings: LatexSettings, transport: HTTPTransport = .live) async throws -> [String] {
        let provider = settings.provider
        guard let base = URL(string: settings.baseURL), base.scheme != nil else {
            throw RecognizerError.failed("“\(settings.baseURL)” isn't a valid server address.")
        }
        var api = HTTPAPI(provider: provider, baseURL: base, timeout: 20, transport: transport)
        switch provider {
        case .openAI, .openRouter:
            if provider == .openAI {
                guard !settings.apiKey.isEmpty else { throw RecognizerError.missingAPIKey(provider) }
                api.headers["Authorization"] = "Bearer \(settings.apiKey)"
            }
            let data = try await api.get("models")["data"] as? [[String: Any]] ?? []
            let usable = data.filter { model in
                // OpenRouter says which models read images; OpenAI doesn't, so list everything.
                guard let modalities = (model["architecture"] as? [String: Any])?["input_modalities"] as? [String]
                else { return true }
                return modalities.contains("image")
            }
            return usable.compactMap { $0["id"] as? String }.sorted()
        case .ollama:
            let models = try await api.get("api/tags")["models"] as? [[String: Any]] ?? []
            return models.compactMap { $0["name"] as? String }.sorted()
        case .gemini:
            guard !settings.apiKey.isEmpty else { throw RecognizerError.missingAPIKey(provider) }
            api.headers["x-goog-api-key"] = settings.apiKey
            let models = try await api.get("models?pageSize=1000")["models"] as? [[String: Any]] ?? []
            return models
                .filter { ($0["supportedGenerationMethods"] as? [String])?.contains("generateContent") ?? true }
                .compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }
                .sorted()
        case .claudeCode:
            return []
        }
    }
}
