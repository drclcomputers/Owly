import Foundation

// Turns a conversation into each provider's request format and back.

public enum Provider: String, CaseIterable, Sendable, Codable {
    case openrouter = "OpenRouter", anthropic = "Claude", openai = "OpenAI", custom = "Other (OpenAI-compatible)"

    public var defaultModel: String {
        switch self {
        case .openrouter: "anthropic/claude-sonnet-5.6"
        case .anthropic: "claude-sonnet-5-6"
        case .openai: "gpt-6.2-sol"
        case .custom: ""
        }
    }
    public var defaultBase: String {
        switch self {
        case .openrouter: "https://openrouter.ai/api/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .openai: "https://api.openai.com/v1"
        case .custom: "http://localhost:11434/v1"
        }
    }
    public var keyPage: String? {
        switch self {
        case .openrouter: "https://openrouter.ai/settings/keys"
        case .anthropic: "https://platform.claude.com/settings/keys"
        case .openai: "https://platform.openai.com/api-keys"
        case .custom: nil
        }
    }
    /// OpenAI's current models only accept tools on the Responses API; the others use their own or the older format.
    var path: String {
        switch self {
        case .openrouter, .custom: "/chat/completions"
        case .anthropic: "/messages"
        case .openai: "/responses"
        }
    }
}

public struct ToolCall: Sendable, Equatable {
    public var id: String, name: String, arguments: String   // arguments are a JSON object
    public init(id: String, name: String, arguments: String) { self.id = id; self.name = name; self.arguments = arguments }
    public var values: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any] ?? [:]
    }
}

public enum Turn: Sendable {
    case user(String)
    /// `raw` is the provider's own encoding, replayed verbatim to the same model so its reasoning is kept.
    case assistant(text: String, calls: [ToolCall], raw: Data?, origin: String)
    case results([(id: String, output: String)])
}

public struct Reply: Sendable {
    public var text: String, calls: [ToolCall], raw: Data?, truncated: Bool
}

public struct WireError: LocalizedError, Sendable {
    public var message: String
    public init(_ m: String) { message = m }
    public var errorDescription: String? { message }
}

public struct Wire: Sendable {
    public var provider: Provider, model: String, base: String, key: String
    public init(provider: Provider, model: String, base: String, key: String) {
        self.provider = provider; self.model = model; self.base = base; self.key = key
    }
    public var origin: String { "\(provider.rawValue)|\(model)" }

    public func request(system: String, turns: [Turn], tools: [ToolSpec]) throws -> URLRequest {
        let root = base.hasSuffix("/") ? String(base.dropLast()) : base
        guard let url = URL(string: root + provider.path), let host = url.host else { throw WireError("That server address isn't valid.") }
        // Keys only travel encrypted, except to a server on this Mac.
        guard url.scheme == "https" || ["localhost", "127.0.0.1", "::1"].contains(host) else {
            throw WireError("Use an https address (plain http is only allowed for localhost).")
        }
        var r = URLRequest(url: url, timeoutInterval: 180)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if provider == .anthropic {
            r.setValue(key, forHTTPHeaderField: "x-api-key")
            r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if provider == .openrouter { r.setValue("Owly", forHTTPHeaderField: "X-Title") }
        r.httpBody = try JSONSerialization.data(withJSONObject: body(system: system, turns: turns, tools: tools), options: [.sortedKeys])
        return r
    }

    func body(system: String, turns: [Turn], tools: [ToolSpec]) -> [String: Any] {
        var b: [String: Any] = ["model": model]
        switch provider {
        case .anthropic:
            b["max_tokens"] = 8192
            b["system"] = system
            b["messages"] = turns.map(anthropicTurn)
            if !tools.isEmpty { b["tools"] = tools.map { ["name": $0.name, "description": $0.about, "input_schema": $0.jsonSchema] } }
        case .openai:
            b["instructions"] = system
            b["input"] = turns.flatMap(responsesItems)
            b["store"] = false
            if !model.hasPrefix("gpt-4") { b["include"] = ["reasoning.encrypted_content"] }   // GPT-4 models reject this
            if !tools.isEmpty {
                b["tools"] = tools.map { ["type": "function", "name": $0.name, "description": $0.about, "parameters": $0.jsonSchema, "strict": false] as [String: Any] }
            }
        case .openrouter, .custom:
            b["messages"] = [["role": "system", "content": system]] + turns.flatMap(chatMessages)
            if !tools.isEmpty {
                b["tools"] = tools.map { ["type": "function", "function": ["name": $0.name, "description": $0.about, "parameters": $0.jsonSchema]] as [String: Any] }
            }
        }
        return b
    }

    private func replay(_ raw: Data?, _ from: String) -> Any? {
        guard let raw, from == origin else { return nil }
        return try? JSONSerialization.jsonObject(with: raw)
    }

    private func anthropicTurn(_ t: Turn) -> [String: Any] {
        switch t {
        case .user(let s): return ["role": "user", "content": s]
        case .assistant(let text, let calls, let raw, let from):
            if let c = replay(raw, from) { return ["role": "assistant", "content": c] }
            var c: [[String: Any]] = text.isEmpty ? [] : [["type": "text", "text": text]]
            c += calls.map { ["type": "tool_use", "id": $0.id, "name": $0.name, "input": $0.values] }
            return ["role": "assistant", "content": c]
        case .results(let r):
            return ["role": "user", "content": r.map { ["type": "tool_result", "tool_use_id": $0.id, "content": $0.output] }]
        }
    }

    private func responsesItems(_ t: Turn) -> [[String: Any]] {
        switch t {
        case .user(let s): return [["role": "user", "content": s]]
        case .assistant(let text, let calls, let raw, let from):
            if let items = replay(raw, from) as? [[String: Any]] { return items }
            var out: [[String: Any]] = text.isEmpty ? [] : [["role": "assistant", "content": text]]
            out += calls.map { ["type": "function_call", "call_id": $0.id, "name": $0.name, "arguments": $0.arguments] }
            return out
        case .results(let r): return r.map { ["type": "function_call_output", "call_id": $0.id, "output": $0.output] }
        }
    }

    private func chatMessages(_ t: Turn) -> [[String: Any]] {
        switch t {
        case .user(let s): return [["role": "user", "content": s]]
        case .assistant(let text, let calls, let raw, let from):
            if let m = replay(raw, from) as? [String: Any] { return [m] }
            var m: [String: Any] = ["role": "assistant", "content": text]
            if !calls.isEmpty {
                m["tool_calls"] = calls.map { ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments]] as [String: Any] }
            }
            return [m]
        case .results(let r): return r.map { ["role": "tool", "tool_call_id": $0.id, "content": $0.output] }
        }
    }

    public func parse(_ data: Data, status: Int) throws -> Reply {
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        // OpenRouter can report an upstream failure inside a 200.
        let err = j?["error"] as? [String: Any]
        guard (200..<300).contains(status), let j, err == nil else {
            let detail = err?["message"] as? String ?? (j?["error"] as? String)
            switch status {
            case 401, 403: throw WireError("\(provider.rawValue) rejected the API key." + (detail.map { " (\($0))" } ?? ""))
            case 402: throw WireError("That \(provider.rawValue) account is out of credit.")
            case 404: throw WireError("\(provider.rawValue) doesn't know the model “\(model)”. Check the name in Settings.")
            case 429: throw WireError("\(provider.rawValue) says to slow down. Try again in a bit.")
            default: throw WireError(detail ?? "\(provider.rawValue) returned an error (\(status)).")
            }
        }
        switch provider {
        case .anthropic:
            guard let c = j["content"] as? [[String: Any]] else { throw WireError("Unexpected reply from Claude.") }
            let stop = j["stop_reason"] as? String
            let text = c.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            let calls = c.compactMap { b -> ToolCall? in
                guard b["type"] as? String == "tool_use", let id = b["id"] as? String, let n = b["name"] as? String else { return nil }
                return ToolCall(id: id, name: n, arguments: Self.string(b["input"] ?? [:]))
            }
            return Reply(text: stop == "refusal" && text.isEmpty ? "I can't help with that one." : text, calls: calls, raw: Self.encode(c), truncated: stop == "max_tokens")
        case .openai:
            guard let items = j["output"] as? [[String: Any]] else { throw WireError("Unexpected reply from OpenAI.") }
            let text = items.filter { $0["type"] as? String == "message" }
                .flatMap { $0["content"] as? [[String: Any]] ?? [] }
                .compactMap { $0["text"] as? String ?? $0["refusal"] as? String }.joined(separator: "\n")
            let calls = items.compactMap { b -> ToolCall? in
                guard b["type"] as? String == "function_call", let id = b["call_id"] as? String, let n = b["name"] as? String else { return nil }
                return ToolCall(id: id, name: n, arguments: b["arguments"] as? String ?? "{}")
            }
            return Reply(text: text, calls: calls, raw: Self.encode(items), truncated: j["status"] as? String == "incomplete")
        case .openrouter, .custom:
            guard let choice = (j["choices"] as? [[String: Any]])?.first, let m = choice["message"] as? [String: Any] else {
                throw WireError("Unexpected reply from the server.")
            }
            let calls = (m["tool_calls"] as? [[String: Any]] ?? []).compactMap { c -> ToolCall? in
                guard let f = c["function"] as? [String: Any], let n = f["name"] as? String else { return nil }
                // Some local servers send arguments as an object rather than a string.
                let a = f["arguments"] as? String ?? Self.string(f["arguments"] ?? [:])
                return ToolCall(id: c["id"] as? String ?? n, name: n, arguments: a)
            }
            var keep: [String: Any] = ["role": "assistant"]
            for k in ["content", "tool_calls", "reasoning_details"] { if let v = m[k] { keep[k] = v } }
            if keep["content"] == nil || keep["content"] is NSNull { keep["content"] = "" }
            return Reply(text: m["content"] as? String ?? "", calls: calls, raw: Self.encode(keep), truncated: choice["finish_reason"] as? String == "length")
        }
    }

    static func encode(_ o: Any) -> Data? { try? JSONSerialization.data(withJSONObject: o) }
    static func string(_ o: Any) -> String { encode(o).flatMap { String(data: $0, encoding: .utf8) } ?? "{}" }
}
