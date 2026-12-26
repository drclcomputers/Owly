import Foundation

// What the AI is allowed to ask for. The app side (MacTools.swift) carries these out.

public struct ToolParam: Sendable {
    public enum Kind: String, Sendable { case string, number }
    public var name: String, kind: Kind, about: String, required: Bool, choices: [String]?
    public init(_ name: String, _ kind: Kind, _ about: String, required: Bool = true, choices: [String]? = nil) {
        self.name = name; self.kind = kind; self.about = about; self.required = required; self.choices = choices
    }
    public init(_ name: String, _ about: String, choices: [String]? = nil) { self.init(name, .string, about, choices: choices) }
}

public struct ToolSpec: Sendable {
    public var name: String, about: String, params: [ToolParam]
    /// Words that make this tool worth offering to the small on-device model. nil = cloud only.
    public var hints: [String]?

    public init(name: String, about: String, params: [ToolParam], hints: [String]?) {
        self.name = name; self.about = about; self.params = params; self.hints = hints
    }

    public var jsonSchema: [String: Any] {
        var props: [String: Any] = [:]
        for p in params {
            var d: [String: Any] = ["type": p.kind.rawValue, "description": p.about]
            if let c = p.choices { d["enum"] = c }
            props[p.name] = d
        }
        return ["type": "object", "properties": props, "required": params.filter(\.required).map(\.name)]
    }
}

public enum Toolbox {
    public static let all: [ToolSpec] = [
        ToolSpec(name: "open_app", about: "Open or switch to an app on this Mac.",
                 params: [ToolParam("name", "App name, e.g. Safari")], hints: ["open", "launch", "start", "app", "switch"]),
        ToolSpec(name: "open_website", about: "Open a web page in the user's browser.",
                 params: [ToolParam("url", "Full https URL")], hints: ["open", "website", "site", "url", "http", "www", ".com", "page", "youtube"]),
        ToolSpec(name: "web_search", about: "Open a web search in the browser for the user to read. You do not see the results.",
                 params: [ToolParam("query", "Search words")], hints: ["search", "google", "look up", "find out", "news", "weather", "price"]),
        ToolSpec(name: "find_files", about: "Search this Mac for files by name. Returns paths.",
                 params: [ToolParam("query", "Part of the file name")], hints: ["find", "file", "where", "document", "pdf", "photo", "locate"]),
        ToolSpec(name: "list_folder", about: "List what is in a folder.",
                 params: [ToolParam("path", "Folder path, e.g. ~/Downloads")], hints: ["folder", "downloads", "desktop", "documents", "list", "files"]),
        ToolSpec(name: "open_file", about: "Open a file or folder in its default app.",
                 params: [ToolParam("path", "File path")], hints: ["file", "folder", "document", "pdf", "attached", "downloads"]),
        ToolSpec(name: "read_file", about: "Read the text of a file (plain text, code, PDF, Word, RTF).",
                 params: [ToolParam("path", "File path")], hints: ["read", "summar", "attached", "what does", "file", "explain"]),
        ToolSpec(name: "write_file", about: "Create a text file, or replace one. The user approves it first.",
                 params: [ToolParam("path", "File path"), ToolParam("text", "Full contents")], hints: ["write", "save", "note", "create", "file"]),
        ToolSpec(name: "move_file", about: "Move or rename a file or folder. The user approves it first.",
                 params: [ToolParam("from", "Current path"), ToolParam("to", "New path, or a destination folder")], hints: ["move", "rename", "file", "put"]),
        ToolSpec(name: "trash_file", about: "Move a file to the Trash. The user approves it first.",
                 params: [ToolParam("path", "File path")], hints: ["delete", "trash", "remove", "throw", "bin"]),
        ToolSpec(name: "set_timer", about: "Remind the user after some minutes. Lost if Owly quits.",
                 params: [ToolParam("minutes", .number, "Minutes from now"), ToolParam("message", "What to say when it goes off")],
                 hints: ["timer", "remind", "minute", "hour", "alarm", "later"]),
        ToolSpec(name: "mac_status", about: "Get the date and time, battery, disk space, uptime and frontmost app.",
                 params: [], hints: ["battery", "time", "date", "today", "disk", "space", "storage", "uptime", "status", "mac"]),
        ToolSpec(name: "read_clipboard", about: "Read the text on the clipboard.",
                 params: [], hints: ["clipboard", "copied", "paste"]),
        ToolSpec(name: "copy_text", about: "Put text on the clipboard.",
                 params: [ToolParam("text", "Text to copy")], hints: ["copy", "clipboard"]),
        ToolSpec(name: "set_volume", about: "Set the sound volume.",
                 params: [ToolParam("percent", .number, "0 to 100")], hints: ["volume", "loud", "quiet", "mute", "sound"]),
        ToolSpec(name: "music", about: "Control Music or Spotify, whichever is running.",
                 params: [ToolParam("action", "What to do", choices: ["play", "pause", "next", "previous"])], hints: ["music", "song", "spotify", "play", "pause", "skip", "track"]),
        ToolSpec(name: "dark_mode", about: "Switch dark mode on or off.",
                 params: [ToolParam("state", "on or off", choices: ["on", "off"])], hints: ["dark", "light mode", "appearance", "theme"]),
        ToolSpec(name: "owl_trick", about: "Make your own owl body do a trick.",
                 params: [ToolParam("trick", "Which trick", choices: Trick.allCases.map(\.rawValue))],
                 hints: ["dance", "trick", "fly", "jump", "wave", "sing", "sleep", "spin", "climb", "fetch", "hang"]),
        ToolSpec(name: "fetch_page", about: "Download a public web page and return its text, so you can read it.",
                 params: [ToolParam("url", "Full https URL")], hints: nil),
        ToolSpec(name: "applescript", about: "Run AppleScript to control Mac apps (Mail drafts, Calendar, Reminders, Notes, Finder, windows). The user approves each script first.",
                 params: [ToolParam("purpose", "One plain sentence saying what it does"), ToolParam("script", "The AppleScript source")], hints: nil),
        ToolSpec(name: "shell", about: "Run a zsh command on this Mac. The user approves each command first. 60 second limit, no input.",
                 params: [ToolParam("purpose", "One plain sentence saying what it does"), ToolParam("command", "The command")], hints: nil),
    ]

    public static func named(_ n: String) -> ToolSpec? { all.first { $0.name == n } }

    /// The on-device model has a small context window and gets muddled by long tool lists,
    /// so it only sees the handful that look relevant to the message.
    public static func onDevice(for message: String, limit: Int = 6) -> [ToolSpec] {
        let m = message.lowercased()
        let scored = all.enumerated().compactMap { i, t -> (Int, Int, ToolSpec)? in
            guard let h = t.hints else { return nil }
            let s = h.reduce(0) { $0 + (m.contains($1) ? 1 : 0) }
            return s > 0 ? (s, i, t) : nil
        }.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.map(\.2)
        var out = Array(scored.prefix(limit))
        for n in ["open_app", "web_search", "set_timer", "mac_status"] where out.count < 4 && !out.contains(where: { $0.name == n }) {
            out.append(named(n)!)
        }
        return out
    }

    /// A quick guess at whether a request is beyond the small on-device model.
    public static func looksHard(_ message: String) -> Bool {
        if message.count > 1200 || message.contains("```") { return true }
        let m = message.lowercased()
        return ["write code", "script", "applescript", "terminal", "python", "swift", "javascript", "debug", "refactor", "essay",
                "analyse", "analyze", "step by step", "research", "calendar", "email", "e-mail", "organize", "organise"].contains { m.contains($0) }
    }
}
