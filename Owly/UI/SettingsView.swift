import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

/// What the settings window is currently showing.
@MainActor final class SettingsModel: ObservableObject {
    private let prefs = Prefs.shared
    @Published var key = ""
    @Published var status = ""
    @Published var testing = false
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var trusted = AXIsProcessTrusted()

    func load() { key = Keychain.read(prefs.provider) ?? ""; status = ""; trusted = AXIsProcessTrusted() }

    func applyLogin() {
        let on = SMAppService.mainApp.status == .enabled
        guard login != on else { return }
        do { if login { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { login = on; status = error.localizedDescription }
    }

    func test() {
        guard Keychain.write(key.trimmingCharacters(in: .whitespacesAndNewlines), for: prefs.provider) else { status = "The Keychain wouldn't save the key."; return }
        guard let wire = prefs.wire else { status = "Fill in the key and model first."; return }
        testing = true; status = "Testing…"
        Task {
            do {
                let r = try wire.request(system: "Reply with one word.", turns: [.user("Say hoot.")], tools: [])
                let (data, response) = try await URLSession.shared.data(for: r)
                _ = try wire.parse(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
                status = "Works. Talking to \(wire.model)."
            } catch { status = error.localizedDescription }
            testing = false
        }
    }
}

struct SettingsView: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section("Brain") {
                Picker("Use", selection: $prefs.brain) { ForEach(BrainMode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                LabeledContent("On-device model", value: AppleBrain.problem ?? "Ready")
            }
            if prefs.brain != .local {
                Section("Cloud model") {
                    Picker("Provider", selection: $prefs.provider) { ForEach(Provider.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    if prefs.provider == .custom { TextField("Server address", text: $prefs.customBase) }
                    TextField("Model", text: modelName, prompt: Text(prefs.provider.defaultModel.isEmpty ? "e.g. qwen3" : prefs.provider.defaultModel))
                    SecureField("API key", text: $model.key, prompt: Text(prefs.provider == .custom ? "Optional" : "Paste your key"))
                    HStack {
                        Button("Save and test") { model.test() }.disabled(model.testing)
                        if let page = prefs.provider.keyPage, let url = URL(string: page) { Link("Get a key", destination: url) }
                    }
                    if !model.status.isEmpty { Text(model.status).foregroundColor(.secondary) }
                    Text("Your key is kept in the macOS Keychain. Messages that go to the cloud are sent straight to this provider and may cost money.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Section("Behaviour") {
                Toggle("Random remarks", isOn: $prefs.chatty)
                Toggle("Open at login", isOn: $model.login)
                    .onChange(of: model.login) { model.applyLogin() }
                LabeledContent("Dock position") {
                    if model.trusted { Text("Exact") } else {
                        Button("Allow Accessibility…") {
                            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                        }
                    }
                }
                if !model.trusted {
                    Text("Optional. macOS only reveals the Dock's exact edges with Accessibility access. Without it I estimate, and may walk slightly past the end.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 560)
        .onAppear { model.load() }
        .onChange(of: prefs.provider) { model.load() }
    }

    private var modelName: Binding<String> {
        Binding(get: { prefs.models[prefs.provider.rawValue] ?? "" }, set: { prefs.models[prefs.provider.rawValue] = $0 })
    }
}
