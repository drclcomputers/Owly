import AppKit
import Combine
import Security

enum BrainMode: String, CaseIterable {
	case auto = "On-device first, cloud for hard things"
	case local = "On-device only"
	case cloud = "Cloud only"
}

@MainActor final class Prefs: ObservableObject {
	static let shared = Prefs()
	private let d = UserDefaults.standard

	@Published var brain: BrainMode { didSet { d.set(brain.rawValue, forKey: "brain") } }
	@Published var provider: Provider { didSet { d.set(provider.rawValue, forKey: "provider") } }
	@Published var theme: OwlTheme { didSet { d.set(theme.rawValue, forKey: "theme") } }
	@Published var scale: Int { didSet { d.set(scale, forKey: "scale") } }
	@Published var chatty: Bool { didSet { d.set(chatty, forKey: "chatty") } }
	@Published var sounds: Bool { didSet { d.set(sounds, forKey: "sounds") } }
	/// How much wider (or narrower) the Dock is than my estimate, in points.
	@Published var dockTrim: Double { didSet { d.set(dockTrim, forKey: "dockTrim"); onDockTrim() } }
	/// How much taller (or shorter).
	@Published var dockLift: Double { didSet { d.set(dockLift, forKey: "dockLift"); onDockTrim() } }
	var onDockTrim: () -> Void = {}
	@Published var models: [String: String] { didSet { d.set(models, forKey: "models") } }
	@Published var customBase: String { didSet { d.set(customBase, forKey: "customBase") } }

	private init() {
		brain = BrainMode(rawValue: d.string(forKey: "brain") ?? "") ?? .auto
		provider = Provider(rawValue: d.string(forKey: "provider") ?? "") ?? .openrouter
		theme = OwlTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .barn
		let s = d.integer(forKey: "scale")
		scale = (2...4).contains(s) ? s : 3
		chatty = d.object(forKey: "chatty") as? Bool ?? true
		sounds = d.object(forKey: "sounds") as? Bool ?? true
		dockTrim = d.double(forKey: "dockTrim")
		dockLift = d.double(forKey: "dockLift")
		models = d.dictionary(forKey: "models") as? [String: String] ?? [:]
		customBase = d.string(forKey: "customBase") ?? Provider.custom.defaultBase
	}

	func model(for p: Provider) -> String {
		let m = (models[p.rawValue] ?? "").trimmingCharacters(in: .whitespaces)
		return m.isEmpty ? p.defaultModel : m
	}

	/// The configured cloud connection, or nil if there isn't a usable one.
	var wire: Wire? {
		let key = Keychain.read(provider) ?? "", model = model(for: provider)
		guard !model.isEmpty, !key.isEmpty || provider == .custom else { return nil }
		return Wire(provider: provider, model: model, base: provider == .custom ? customBase : provider.defaultBase, key: key)
	}
}

/// API keys live in the login Keychain, never in preferences or on disk in the clear.
enum Keychain {
	private static func query(_ p: Provider) -> [String: Any] {
		[kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Owly API key", kSecAttrAccount as String: p.rawValue]
	}
	static func read(_ p: Provider) -> String? {
		var q = query(p), out: CFTypeRef?
		q[kSecReturnData as String] = true
		guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
		return String(data: data, encoding: .utf8)
	}
	@discardableResult static func write(_ key: String, for p: Provider) -> Bool {
		SecItemDelete(query(p) as CFDictionary)
		guard !key.isEmpty else { return true }
		var q = query(p)
		q[kSecValueData as String] = Data(key.utf8)
		return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
	}
}
