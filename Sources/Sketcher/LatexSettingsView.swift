import AppKit
import SwiftUI

/// Sketcher ▸ Settings: who reads handwriting for Convert to LaTeX, and a button to check it works.
struct LatexSettingsView: View {
    @AppStorage(LatexSettingsKeys.provider) private var provider = LatexProvider.claudeCode

    var body: some View {
        // Rebuilt per provider, so each field's `@AppStorage` points at that provider's own keys.
        ProviderForm(provider: provider, selection: $provider)
            .id(provider)
            .frame(width: 540)
            .fixedSize(horizontal: false, vertical: true)
    }

    static func blurb(_ provider: LatexProvider) -> String {
        switch provider {
        case .claudeCode:
            "Runs Claude Code (`claude -p`) with your existing Claude login. No API key needed."
        case .openAI:
            "Calls the OpenAI API with your key. Pick a model that accepts images."
        case .openRouter:
            "One key for models from many providers. The model list only shows models that accept images."
        case .ollama:
            "Runs a vision model on your own Mac (or another Ollama server). Free and private, though local "
                + "models read handwriting less reliably."
        case .gemini:
            "Calls Google's Gemini API with an AI Studio key."
        }
    }
}

/// The settings for one provider: server, key, model or executable, then the check.
private struct ProviderForm: View {
    let provider: LatexProvider
    @Binding var selection: LatexProvider

    @AppStorage private var model: String
    @AppStorage private var baseURL: String
    @AppStorage private var executable: String
    @State private var apiKey: String
    @State private var models: [String] = []
    @State private var modelError: String?
    @State private var loadingModels = false

    init(provider: LatexProvider, selection: Binding<LatexProvider>) {
        self.provider = provider
        _selection = selection
        _model = AppStorage(wrappedValue: "", LatexSettingsKeys.model(provider))
        _baseURL = AppStorage(wrappedValue: "", LatexSettingsKeys.baseURL(provider))
        _executable = AppStorage(wrappedValue: "", LatexSettingsKeys.executable(provider))
        _apiKey = State(initialValue: provider.needsAPIKey ? APIKeyStore.shared.key(for: provider) ?? "" : "")
    }

    var body: some View {
        Form {
            Section {
                Picker("Provider", selection: $selection) {
                    ForEach(LatexProvider.allCases) { p in
                        Text(p.title).tag(p)
                    }
                }
                Text(LatexSettingsView.blurb(provider))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Convert to LaTeX")
            } footer: {
                Text("Only a picture of the selected strokes is sent.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            fields

            Section {
                ConnectionCheck(provider: provider)
            } header: {
                Text("Check")
            } footer: {
                Text("Sends this sample to \(provider.title) with the settings above and shows what it read.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var fields: some View {
        Section {
            if let name = provider.executableName {
                LabeledContent("Location") {
                    HStack {
                        TextField("Location", text: $executable, prompt: Text("Found automatically"))
                            .labelsHidden()
                        Button("Choose…") { chooseExecutable(name) }
                    }
                }
            }

            if provider.needsAPIKey {
                LabeledContent("API key") {
                    HStack {
                        SecureField("API key", text: $apiKey, prompt: Text(keyPrompt))
                            .labelsHidden()
                            .onChange(of: apiKey) { _, key in APIKeyStore.shared.setKey(key, for: provider) }
                        if let page = provider.keyPage {
                            Link("Get a key", destination: page)
                        }
                    }
                }
            }

            if let fallback = provider.defaultBaseURL {
                LabeledContent("Server") {
                    HStack {
                        TextField("Server", text: $baseURL, prompt: Text(fallback))
                            .labelsHidden()
                        if !baseURL.isEmpty {
                            Button("Reset") { baseURL = "" }
                        }
                    }
                }
            }

            LabeledContent("Model") {
                HStack {
                    TextField("Model", text: $model, prompt: Text(provider.modelPlaceholder))
                        .labelsHidden()
                    if provider.canListModels {
                        if loadingModels {
                            ProgressView().controlSize(.small)
                        } else if models.isEmpty {
                            Button("Load list") { loadModels() }
                        } else {
                            Menu("Choose") {
                                ForEach(models, id: \.self) { name in
                                    Button(name) { model = name }
                                }
                            }
                            .fixedSize()
                        }
                    }
                }
            }
            if let modelError {
                Text(modelError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text(provider.title)
        }
    }

    private var keyPrompt: String {
        if let variable = provider.apiKeyEnvironmentVariable, ProcessInfo.processInfo.environment[variable] != nil {
            return "Using $\(variable)"
        }
        return "Saved in your Keychain"
    }

    private func loadModels() {
        loadingModels = true
        modelError = nil
        let settings = LatexSettings.load(provider)
        Task {
            do {
                let list = try await ModelCatalog.models(for: settings)
                models = list
                if list.isEmpty {
                    modelError = provider == .ollama
                        ? "No models installed yet. Download a vision model, e.g. `ollama pull qwen2.5vl`."
                        : "\(provider.title) didn't list any models."
                }
            } catch {
                modelError = error.localizedDescription
            }
            loadingModels = false
        }
    }

    private func chooseExecutable(_ name: String) {
        let panel = NSOpenPanel()
        panel.message = "Choose the \(name) executable"
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin")
        if panel.runModal() == .OK, let url = panel.url { executable = url.path }
    }
}

/// Runs the configured provider on a sample of handwriting and says what happened.
private struct ConnectionCheck: View {
    let provider: LatexProvider

    enum Outcome: Equatable {
        case idle
        case running
        case passed(latex: String, seconds: Double)
        case misread(latex: String)
        case failed(String)
    }

    @State private var outcome = Outcome.idle
    @State private var task: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
                if let png = SampleHandwriting.png, let image = NSImage(data: png) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 36)
                        .padding(4)
                        .background(.white, in: RoundedRectangle(cornerRadius: 4))
                        .accessibilityLabel("Sample handwriting: x = 2")
                }
                status
                    .frame(maxWidth: .infinity, alignment: .leading)
                if outcome == .running {
                    Button("Stop") { task?.cancel() }
                } else {
                    Button("Check") { run() }
                        .keyboardShortcut(.defaultAction)
                }
        }
        .onDisappear { task?.cancel() }
    }

    @ViewBuilder private var status: some View {
        switch outcome {
        case .idle:
            Text("Not checked yet.").foregroundStyle(.secondary)
        case .running:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Asking \(provider.shortName)…").foregroundStyle(.secondary)
            }
        case .passed(let latex, let seconds):
            Label("Works. Read “\(latex)” in \(String(format: "%.1f", seconds)) s.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .misread(let latex):
            Label("Connected, but it read “\(latex)” instead of x = 2. Try a stronger model.",
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func run() {
        outcome = .running
        let settings = LatexSettings.load(provider)
        task = Task {
            let start = Date()
            do {
                guard let png = SampleHandwriting.png else { throw RecognizerError.failed("Couldn't draw the sample.") }
                let backend = try settings.makeBackend()
                let latex = try await RetryingRecognizer(backend: backend).latex(forPNG: png)
                outcome = SampleHandwriting.matches(latex)
                    ? .passed(latex: latex, seconds: Date().timeIntervalSince(start))
                    : .misread(latex: latex)
            } catch is CancellationError {
                outcome = .idle
            } catch {
                outcome = .failed(error.localizedDescription)
            }
        }
    }
}
