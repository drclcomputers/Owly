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
	@Published var exact = WorldScanner.dockIsExact
	@Published var waiting = false

	func load() { key = Keychain.read(prefs.provider) ?? ""; status = ""; checkAccess() }

	private func checkAccess() { trusted = AXIsProcessTrusted(); exact = trusted && WorldScanner.dockIsExact }

	/// On some macOS versions the system's own permission prompt never appears, so don't rely on it:
	/// open the right settings page, show the app to add, and watch for the switch being turned on.
	func askForAccess() {
		_ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
		NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
		if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
		guard !waiting else { return }
		waiting = true
		Task {
			for _ in 0..<300 where !exact {
				try? await Task.sleep(nanoseconds: 1_000_000_000)
				if AXIsProcessTrusted() { WorldScanner.refreshDock() }
				checkAccess()
			}
			waiting = false
		}
	}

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
				Toggle("Sounds", isOn: $prefs.sounds)
				Toggle("Open at login", isOn: $model.login)
					.onChange(of: model.login) { model.applyLogin() }
			}
			Section("Dock") {
				if model.exact {
					LabeledContent("Dock position", value: "Exact")
				} else {
					Slider(value: $prefs.dockTrim, in: -400...400) { Text("Length") }
					Slider(value: $prefs.dockLift, in: -40...40) { Text("Thickness") }
					HStack {
						Button("Show outline") { prefs.onDockTrim() }
						Button("Reset") { prefs.dockTrim = 0; prefs.dockLift = 0 }
					}
					Text(WorldScanner.dockFrame == nil
						 ? "I can't see your Dock. If it hides automatically, there's nothing to line up."
						 : "I guess the size of your Dock so I can climb it. Move the sliders until the orange outline matches it. When apps open or close, I adjust the length myself.")
						.font(.caption).foregroundColor(.secondary)
					Button(model.waiting ? "Waiting for access…" : "Use the exact position instead…") { model.askForAccess() }
					if model.waiting || model.trusted {
						Text(model.trusted
							 ? "Access is on, but the Dock isn't answering. Quit Owly and open him again."
							 : "I've opened Accessibility settings and shown Owly in Finder. Click + there and choose Owly, or drag him into the list, then switch him on. If he's already listed, remove him first: after a rebuild, macOS sees a different app.")
							.font(.caption).foregroundColor(.secondary)
					}
				}
			}
			Section("About") {
				LabeledContent("Version", value: info("CFBundleShortVersionString"))
				LabeledContent("Build", value: info("CFBundleVersion"))
				LabeledContent("Developer", value: "drclcomputers")
				LabeledContent("GitHub") {
					if let u = URL(string: "https://github.com/drclcomputers") { Link("github.com/drclcomputers", destination: u) }
				}
			}
		}
		.formStyle(.grouped)
		.frame(width: 460, height: 640)
		.onAppear { model.load() }
		.onChange(of: prefs.provider) { model.load() }
	}

	/// Set in Xcode: Owly target > General > Identity.
	private func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?" }

	private var modelName: Binding<String> {
		Binding(get: { prefs.models[prefs.provider.rawValue] ?? "" }, set: { prefs.models[prefs.provider.rawValue] = $0 })
	}
}
