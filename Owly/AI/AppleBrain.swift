// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device model (macOS 26 or later with Apple Intelligence turned on).
enum AppleBrain {
	static var problem: String? {
		#if canImport(FoundationModels)
		guard #available(macOS 26.0, *) else { return "The on-device model needs macOS 26 or later." }
		switch SystemLanguageModel.default.availability {
		case .available: return nil
		case .unavailable(.deviceNotEligible): return "This Mac can't run Apple Intelligence."
		case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in System Settings to use the on-device model."
		case .unavailable(.modelNotReady): return "The on-device model is still downloading. Try again later."
		default: return "The on-device model isn't available right now."
		}
		#else
		return "This copy of Owly was built without on-device support. Rebuild it with Xcode 26 or later."
		#endif
	}

	static func respond(instructions: String, prompt: String, tools specs: [ToolSpec],
						run: @escaping @Sendable (ToolCall) async throws -> String) async throws -> String {
		#if canImport(FoundationModels)
		if #available(macOS 26.0, *) {
			let tools: [any Tool] = try specs.map { try AppleTool($0, run: run) }
			let session = LanguageModelSession(tools: tools) { instructions }
			#if DEBUG
			let started = Date()
			print("Owly: on-device model started")
			defer { print(String(format: "Owly: on-device model stopped after %.1f s%@", Date().timeIntervalSince(started), Task.isCancelled ? " (cancelled)" : "")) }
			#endif
			
			var text = ""
			// Streamed so that cancelling stops the model.
			for try await part in session.streamResponse(to: prompt) {
				try Task.checkCancellation()
				text = part.content
			}
			try Task.checkCancellation()
			return text
		}
		#endif
		throw WireError(problem ?? "The on-device model isn't available.")
	}
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
struct AppleTool: Tool {
	typealias Arguments = GeneratedContent
	let name: String
	let description: String
	let parameters: GenerationSchema
	let run: @Sendable (ToolCall) async throws -> String

	init(_ spec: ToolSpec, run: @escaping @Sendable (ToolCall) async throws -> String) throws {
		name = spec.name
		description = spec.about
		self.run = run
		let props = spec.params.map { p -> DynamicGenerationSchema.Property in
			let type: DynamicGenerationSchema
			if let c = p.choices { type = DynamicGenerationSchema(name: "\(spec.name)_\(p.name)", description: p.about, anyOf: c) }
			else if p.kind == .number { type = DynamicGenerationSchema(type: Double.self) }
			else { type = DynamicGenerationSchema(type: String.self) }
			return DynamicGenerationSchema.Property(name: p.name, description: p.about, schema: type, isOptional: !p.required)
		}
		parameters = try GenerationSchema(root: DynamicGenerationSchema(name: "\(spec.name)_arguments", description: nil, properties: props), dependencies: [])
	}

	func call(arguments: GeneratedContent) async throws -> String {
		try await run(ToolCall(id: UUID().uuidString, name: name, arguments: arguments.jsonString))
	}
}
#endif
