import AppKit
import PDFKit
import UniformTypeIdentifiers

struct Approval: Identifiable {
    let id = UUID()
    var title: String, detail: String, button: String
}

/// Carries out what the AI asks for. Anything that changes files, runs code or sends private
/// text to a cloud model stops and asks first, showing exactly what will happen.
@MainActor final class MacTools {
    /// Shows a card in the chat and returns the user's answer.
    var ask: (Approval) async -> Bool = { _ in false }
    var remind: (Date, String) -> Void = { _, _ in }
    /// Returns false if he can't do it right now.
    var trick: (Trick) -> Bool = { _ in false }

    /// Files the user handed over themselves; reading those needs no further permission.
    var handedOver: Set<String> = []
    /// Set once text from a file, page, clipboard or command has entered the conversation. That text could
    /// contain instructions aimed at the AI, so from then on even harmless-looking actions are confirmed.
    var tainted = false

    private let fm = FileManager.default
    private static let declined = "The user said no to this. Do not retry it; ask what they would prefer."

    func run(_ call: ToolCall, cloud: Bool) async -> String {
        do { return try await perform(call, cloud: cloud) }
        catch is CancellationError { return "Cancelled." }
        catch { return "That failed: \(error.localizedDescription)" }
    }

    private func perform(_ call: ToolCall, cloud: Bool) async throws -> String {
        let v = call.values
        func text(_ k: String) throws -> String {
            guard let s = v[k] as? String, !s.isEmpty else { throw WireError("Missing “\(k)”.") }
            return s
        }
        func number(_ k: String) throws -> Double {
            guard let n = (v[k] as? NSNumber)?.doubleValue ?? (v[k] as? String).flatMap(Double.init), n.isFinite else { throw WireError("Missing “\(k)”.") }
            return n
        }
        let limit = cloud ? 20_000 : 3_000

        switch call.name {
        case "open_app":
            let name = try text("name")
            guard let url = findApp(name) else { return "No app called “\(name)” is installed." }
            let shown = url.deletingPathExtension().lastPathComponent
            guard await okIfTainted("Open \(shown)?", url.path, "Open") else { return Self.declined }
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return "Opened \(shown)."

        case "open_website":
            var s = try text("url")
            if !s.contains("://") { s = "https://" + s }
            guard let url = URL(string: s), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return "That isn't a web address." }
            guard await okIfTainted("Open this page?", url.absoluteString, "Open") else { return Self.declined }
            return NSWorkspace.shared.open(url) ? "Opened \(url.absoluteString)." : "The browser wouldn't open it."

        case "web_search":
            let q = try text("query")
            var c = URLComponents(string: "https://duckduckgo.com/")!
            c.queryItems = [URLQueryItem(name: "q", value: q)]
            guard await okIfTainted("Search the web for this?", q, "Search") else { return Self.declined }
            NSWorkspace.shared.open(c.url!)
            return "A search for “\(q)” is open in the browser. You can't see the results."

        case "find_files":
            let r = try await Shell.run("/usr/bin/mdfind", ["-name", try text("query")], timeout: 15)
            let hits = r.output.split(separator: "\n").map(String.init).filter { !$0.contains("/Library/") && !$0.hasPrefix("/System/") }.prefix(15)
            return hits.isEmpty ? "No files found." : hits.joined(separator: "\n")

        case "list_folder":
            let url = path(try text("path"))
            let names = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
                .map { $0.lastPathComponent + ((try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? "/" : "") }.sorted()
            let cap = cloud ? 300 : 40
            return names.isEmpty ? "The folder is empty." : names.prefix(cap).joined(separator: "\n") + (names.count > cap ? "\n…and \(names.count - cap) more" : "")

        case "open_file":
            let url = path(try text("path"))
            guard fm.fileExists(atPath: url.path) else { return "There is no file at \(url.path)." }
            if tainted || !isPlainDocument(url) {
                guard await ask(Approval(title: "Open \(url.lastPathComponent)?", detail: url.path + (isPlainDocument(url) ? "" : "\nThis kind of file can run code."), button: "Open")) else { return Self.declined }
            }
            return NSWorkspace.shared.open(url) ? "Opened \(url.lastPathComponent)." : "No app could open it."

        case "read_file":
            let url = path(try text("path"))
            guard fm.fileExists(atPath: url.path) else { return "There is no file at \(url.path)." }
            if cloud && !handedOver.contains(url.path) {
                guard await ask(Approval(title: "Send this file to \(Prefs.shared.provider.rawValue)?", detail: url.path, button: "Send")) else { return Self.declined }
            }
            let s = try readText(url)
            tainted = true
            return clip(s, limit)

        case "write_file":
            let url = path(try text("path")), body = v["text"] as? String ?? ""
            let exists = fm.fileExists(atPath: url.path)
            guard await ask(Approval(title: exists ? "Replace \(url.lastPathComponent)?" : "Create \(url.lastPathComponent)?",
                                     detail: url.path + (exists ? "\nThe old version goes to the Trash." : "") + "\n\n" + body, button: exists ? "Replace" : "Create")) else { return Self.declined }
            if exists { try fm.trashItem(at: url, resultingItemURL: nil) }
            try body.write(to: url, atomically: true, encoding: .utf8)
            return "Saved \(url.path)."

        case "move_file":
            let from = path(try text("from"))
            var to = path(try text("to"))
            var dir: ObjCBool = false
            if fm.fileExists(atPath: to.path, isDirectory: &dir), dir.boolValue { to.appendPathComponent(from.lastPathComponent) }
            guard fm.fileExists(atPath: from.path) else { return "There is no file at \(from.path)." }
            guard !fm.fileExists(atPath: to.path) else { return "Something is already at \(to.path)." }
            guard await ask(Approval(title: "Move \(from.lastPathComponent)?", detail: "From: \(from.path)\nTo: \(to.path)", button: "Move")) else { return Self.declined }
            try fm.moveItem(at: from, to: to)
            return "Moved to \(to.path)."

        case "trash_file":
            let url = path(try text("path"))
            guard fm.fileExists(atPath: url.path) else { return "There is no file at \(url.path)." }
            guard await ask(Approval(title: "Move \(url.lastPathComponent) to the Trash?", detail: url.path, button: "Move to Trash")) else { return Self.declined }
            try fm.trashItem(at: url, resultingItemURL: nil)
            return "Moved to the Trash. It can still be put back."

        case "set_timer":
            let m = try number("minutes")
            guard m > 0, m <= 60 * 24 * 7 else { return "Timers can be up to a week long." }
            let at = Date().addingTimeInterval(m * 60)
            remind(at, v["message"] as? String ?? "Time's up!")
            return "Set for \(at.formatted(date: .omitted, time: .shortened))."

        case "mac_status":
            let battery = try? await Shell.run("/usr/bin/pmset", ["-g", "batt"], timeout: 5).output
            let free = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
            let hours = ProcessInfo.processInfo.systemUptime / 3600
            return """
            Now: \(Date().formatted(date: .complete, time: .shortened))
            \(ProcessInfo.processInfo.operatingSystemVersionString)
            Free disk space: \(free.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "unknown")
            Awake for: \(String(format: "%.1f", hours)) hours
            Frontmost app: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "unknown")
            Power: \(battery?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown")
            """

        case "read_clipboard":
            guard let s = NSPasteboard.general.string(forType: .string), !s.isEmpty else { return "There is no text on the clipboard." }
            if cloud {
                guard await ask(Approval(title: "Send your clipboard to \(Prefs.shared.provider.rawValue)?", detail: clip(s, 600), button: "Send")) else { return Self.declined }
            }
            tainted = true
            return clip(s, limit)

        case "copy_text":
            let s = try text("text")
            guard await okIfTainted("Put this on the clipboard?", s, "Copy") else { return Self.declined }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(s, forType: .string)
            return "Copied."

        case "set_volume":
            let n = Int(max(0, min(100, try number("percent"))))
            try await appleScript("set volume output volume \(n)")
            return "Volume is at \(n)%."

        case "music":
            let verbs = ["play": "play", "pause": "pause", "next": "next track", "previous": "previous track"]
            guard let verb = verbs[try text("action")] else { return "Use play, pause, next or previous." }
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            guard let id = ["com.spotify.client", "com.apple.Music"].first(where: running.contains) else { return "Neither Music nor Spotify is running. Open one first." }
            try await appleScript("tell application id \"\(id)\" to \(verb)")
            return "Done."

        case "dark_mode":
            let on = try text("state") == "on"
            try await appleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)")
            return "Dark mode is \(on ? "on" : "off")."

        case "owl_trick":
            guard let t = Trick(rawValue: try text("trick")) else { return "I don't know that trick." }
            return trick(t) ? "Doing it now." : "You're in your cage, so that trick isn't possible until the user lets you out."

        case "fetch_page":
            guard let url = URL(string: try text("url")), isPublic(url) else { return "Only public https pages can be fetched." }
            guard await okIfTainted("Download this page?", url.absoluteString, "Download") else { return Self.declined }
            var r = URLRequest(url: url, timeoutInterval: 20)
            r.setValue("Mozilla/5.0 (Macintosh) Owly", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: r)
            guard let end = response.url, isPublic(end) else { return "The page redirected somewhere that isn't public." }
            tainted = true
            return clip(Self.plainText(html: String(decoding: data.prefix(2_000_000), as: UTF8.self)), limit)

        case "applescript":
            let script = try text("script")
            guard await ask(Approval(title: "Run this AppleScript?", detail: why(v) + script, button: "Run script")) else { return Self.declined }
            let out = try await appleScript(script)
            tainted = true
            return out.isEmpty ? "Done." : clip(out, limit)

        case "shell":
            let cmd = try text("command")
            guard await ask(Approval(title: "Run this Terminal command?", detail: why(v) + cmd, button: "Run command")) else { return Self.declined }
            let r = try await Shell.run("/bin/zsh", ["-c", cmd], timeout: 60)
            tainted = true
            return "Exit code \(r.code)\(r.timedOut ? " (stopped after 60 seconds)" : "")\n" + clip(r.output, limit)

        default:
            return "There is no tool called \(call.name)."
        }
    }

    // MARK: Helpers

    /// The AI's explanation is labelled as such; the code itself is always shown underneath.
    private func why(_ v: [String: Any]) -> String { (v["purpose"] as? String).map { "Owly says: \($0)\n\n" } ?? "" }

    private func okIfTainted(_ title: String, _ detail: String, _ button: String) async -> Bool {
        if !tainted { return true }
        return await ask(Approval(title: title, detail: detail, button: button))
    }

    private func clip(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(n)) + "\n…(cut off here)" : s }

    private func path(_ s: String) -> URL {
        let p = (s as NSString).expandingTildeInPath
        return URL(fileURLWithPath: p.hasPrefix("/") ? p : NSHomeDirectory() + "/" + p).standardizedFileURL
    }

    private func findApp(_ name: String) -> URL? {
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"]
        let apps = dirs.flatMap { (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: $0), includingPropertiesForKeys: nil)) ?? [] }.filter { $0.pathExtension == "app" }
        var want = name.lowercased()
        if want.hasSuffix(".app") { want.removeLast(4) }
        func title(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent.lowercased() }
        return apps.first { title($0) == want } ?? apps.first { title($0).hasPrefix(want) } ?? apps.first { title($0).contains(want) }
    }

    /// Documents that just get displayed, as opposed to things that could run.
    private func isPlainDocument(_ url: URL) -> Bool {
        guard let v = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey, .isPackageKey]) else { return false }
        if v.isDirectory == true { return v.isPackage != true }
        guard let t = v.contentType, !fm.isExecutableFile(atPath: url.path) else { return false }
        if t.conforms(to: .sourceCode) || t.conforms(to: .html) { return false }
        return [UTType.image, .audiovisualContent, .pdf, .presentation, .spreadsheet, .text].contains { t.conforms(to: $0) } || ["docx", "pages"].contains(url.pathExtension.lowercased())
    }

    private func readText(_ url: URL) throws -> String {
        switch url.pathExtension.lowercased() {
        case "pdf":
            guard let s = PDFDocument(url: url)?.string, !s.isEmpty else { throw WireError("This PDF has no readable text (it may be a scan).") }
            return s
        case "docx", "doc", "rtf", "odt":
            return try NSAttributedString(url: url, options: [:], documentAttributes: nil).string
        default:
            let size = try fm.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0
            guard size < 5_000_000 else { throw WireError("That file is too big to read.") }
            guard let s = String(data: try Data(contentsOf: url), encoding: .utf8) else { throw WireError("That isn't a text file.") }
            return s
        }
    }

    private func isPublic(_ u: URL) -> Bool {
        guard u.scheme == "https", let h = u.host?.lowercased(), h.contains("."), !h.contains(":") else { return false }
        return !h.hasSuffix(".local") && !h.hasSuffix(".internal") && h.contains { $0.isLetter }
    }

    static func plainText(html: String) -> String {
        var s = html
        for (p, r) in [("(?is)<(script|style|noscript|svg|head)\\b.*?</\\1>", " "), ("(?is)<!--.*?-->", " "), ("(?i)<(br|/p|/div|/li|/h[1-6]|/tr)[^>]*>", "\n"), ("(?s)<[^>]+>", " "),
                       ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&"), ("[ \\t]+", " "), ("\\s*\\n\\s*", "\n")] {
            s = s.replacingOccurrences(of: p, with: r, options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult private func appleScript(_ source: String) async throws -> String {
        let r = try await Shell.run("/usr/bin/osascript", ["-e", source], timeout: 60)
        guard r.code == 0 else {
            if r.output.contains("-1743") { throw WireError("macOS blocked it. Allow Owly under System Settings > Privacy & Security > Automation.") }
            throw WireError(r.timedOut ? "The script took too long." : r.output)
        }
        return r.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum Shell {
    struct Result: Sendable { var code: Int32, output: String, timedOut: Bool }

    /// Output goes to a temporary file, so a chatty command can't fill a pipe and hang.
    static func run(_ tool: String, _ args: [String], timeout: Double) async throws -> Result {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("owly-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw WireError("Couldn't start the command.") }
        defer { try? FileManager.default.removeItem(at: log) }
        let out = try FileHandle(forWritingTo: log)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = out
        let start = Date()
        let code: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Int32, Error>) in
                p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
                do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error); return }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout + 3) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
            }
        } onCancel: { if p.isRunning { p.terminate() } }
        try? out.close()
        let data = (try? Data(contentsOf: log)) ?? Data()
        return Result(code: code, output: String(decoding: data.prefix(200_000), as: UTF8.self), timedOut: Date().timeIntervalSince(start) >= timeout)
    }
}
