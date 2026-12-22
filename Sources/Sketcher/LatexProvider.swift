import Foundation
import Security

/// Who reads handwriting for Convert to LaTeX.
enum LatexProvider: String, CaseIterable, Identifiable, Sendable {
    case claudeCode = "claude"
    case openAI = "openai"
    case openRouter = "openrouter"
    case ollama
    case gemini

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .openAI: "OpenAI"
        case .openRouter: "OpenRouter"
        case .ollama: "Ollama"
        case .gemini: "Gemini API"
        }
    }

    /// For sentences like "Gemini took too long".
    var shortName: String {
        switch self {
        case .claudeCode: "Claude"
        case .gemini: "Gemini"
        default: title
        }
    }

    /// A command-line tool that brings its own login.
    var executableName: String? {
        switch self {
        case .claudeCode: "claude"
        default: nil
        }
    }

    var needsAPIKey: Bool { [.openAI, .openRouter, .gemini].contains(self) }

    /// Used when no key is saved in Settings (handy with `swift run`; Finder-launched apps don't see shell variables).
    var apiKeyEnvironmentVariable: String? {
        switch self {
        case .openAI: "OPENAI_API_KEY"
        case .openRouter: "OPENROUTER_API_KEY"
        case .gemini: "GEMINI_API_KEY"
        default: nil
        }
    }

    var defaultBaseURL: String? {
        switch self {
        case .openAI: "https://api.openai.com/v1"
        case .openRouter: "https://openrouter.ai/api/v1"
        case .ollama: "http://localhost:11434"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta"
        default: nil
        }
    }

    /// Where to get a key.
    var keyPage: URL? {
        switch self {
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .openRouter: URL(string: "https://openrouter.ai/keys")
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        default: nil
        }
    }

    /// Whether a model has to be chosen (Claude Code falls back to its own default).
    var needsModel: Bool { executableName == nil }

    var canListModels: Bool { executableName == nil }

    var modelPlaceholder: String {
        switch self {
        case .claudeCode: "Claude Code's default (e.g. sonnet, opus)"
        case .ollama: "a vision model, e.g. qwen2.5vl"
        default: "required"
        }
    }
}

/// UserDefaults keys. Claude's keep their original names so existing `defaults write` setups still work.
enum LatexSettingsKeys {
    static let provider = "LatexProvider"

    static func model(_ p: LatexProvider) -> String { p == .claudeCode ? "LatexModel" : "LatexModel.\(p.rawValue)" }
    static func baseURL(_ p: LatexProvider) -> String { "LatexBaseURL.\(p.rawValue)" }
    static func executable(_ p: LatexProvider) -> String {
        p == .claudeCode ? "ClaudePath" : "LatexExecutable.\(p.rawValue)"
    }
}

/// Everything needed to talk to one provider.
struct LatexSettings: Sendable, Equatable {
    var provider: LatexProvider
    var model = ""
    var baseURL = ""
    var executablePath = ""
    var apiKey = ""

    static func load(
        defaults: UserDefaults = .standard, keychain: APIKeyStore = .shared,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> LatexSettings {
        let provider = defaults.string(forKey: LatexSettingsKeys.provider).flatMap(LatexProvider.init) ?? .claudeCode
        return load(provider, defaults: defaults, keychain: keychain, environment: environment)
    }

    static func load(
        _ provider: LatexProvider, defaults: UserDefaults = .standard, keychain: APIKeyStore = .shared,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> LatexSettings {
        func value(_ key: String) -> String {
            (defaults.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var settings = LatexSettings(provider: provider)
        settings.model = value(LatexSettingsKeys.model(provider))
        settings.executablePath = value(LatexSettingsKeys.executable(provider))
        let base = value(LatexSettingsKeys.baseURL(provider))
        settings.baseURL = base.isEmpty ? provider.defaultBaseURL ?? "" : base
        if provider.needsAPIKey {
            let saved = keychain.key(for: provider) ?? ""
            settings.apiKey = saved.isEmpty
                ? provider.apiKeyEnvironmentVariable.flatMap { environment[$0] } ?? ""
                : saved
            settings.apiKey = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return settings
    }

    /// The backend these settings describe, or the reason they're not usable yet.
    func makeBackend(transport: HTTPTransport = .live) throws -> any LatexBackend {
        if provider.needsAPIKey, apiKey.isEmpty { throw RecognizerError.missingAPIKey(provider) }
        if provider.needsModel, model.isEmpty { throw RecognizerError.missingModel(provider) }
        func base() throws -> URL {
            guard let url = URL(string: baseURL), let scheme = url.scheme, ["http", "https"].contains(scheme),
                  url.host != nil
            else { throw RecognizerError.failed("“\(baseURL)” isn't a valid server address. Fix it in Settings.") }
            return url
        }
        switch provider {
        case .claudeCode:
            return ClaudeCLIRecognizer(model: model, executablePath: executablePath)
        case .openAI, .openRouter:
            return OpenAIChatRecognizer(provider: provider, baseURL: try base(), apiKey: apiKey, model: model,
                                        transport: transport)
        case .ollama:
            return OllamaRecognizer(baseURL: try base(), model: model, transport: transport)
        case .gemini:
            return GeminiRecognizer(baseURL: try base(), apiKey: apiKey, model: model, transport: transport)
        }
    }
}

/// API keys live in the login Keychain, one generic password per provider.
struct APIKeyStore: Sendable {
    static let shared = APIKeyStore(service: "com.koaning.sketcher.api-key")

    let service: String

    private func query(_ provider: LatexProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: provider.rawValue]
    }

    func key(for provider: LatexProvider) -> String? {
        var q = query(provider)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves `key`, or deletes the saved one when it's empty.
    @discardableResult
    func setKey(_ key: String, for provider: LatexProvider) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let status = SecItemDelete(query(provider) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(trimmed.utf8)
        let status = SecItemUpdate(query(provider) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query(provider)
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "Sketcher – \(provider.title) API key"
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}
