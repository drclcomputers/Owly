// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import SwiftUI

enum Mention {
	static func query(in text: String) -> String? {
		guard let at = text.lastIndex(of: "@") else { return nil }
		if at > text.startIndex, !text[text.index(before: at)].isWhitespace { return nil }
		let q = text[text.index(after: at)...]
		return q.contains(where: \.isWhitespace) ? nil : String(q)
	}

	static func removed(from text: String) -> String {
		guard query(in: text) != nil, let at = text.lastIndex(of: "@") else { return text }
		return String(text[..<at])
	}

	static func best(_ paths: [String], for query: String, home: String, limit: Int = 5) -> [String] {
		let q = query.lowercased()
		func score(_ p: String) -> (Int, Int, Int) {
			let name = (p as NSString).lastPathComponent.lowercased()
			let handy = ["/Desktop/", "/Documents/", "/Downloads/"].contains { p.hasPrefix(home + $0) }
			return (name.hasPrefix(q) ? 0 : 1, handy ? 0 : 1, p.count)
		}
		return Array(paths.filter { p in
			let parts = p.dropFirst(home.count).split(separator: "/")
			return p.hasPrefix(home + "/") && !parts.contains { $0.hasPrefix(".") || $0 == "Library" || $0 == "node_modules" }
				&& !parts.dropLast().contains { $0.hasSuffix(".app") }
		}.map { ($0, score($0)) }.sorted { $0.1 < $1.1 }.map(\.0).prefix(limit))
	}
}

@MainActor final class ChatModel: ObservableObject {
	struct Line: Identifiable {
		enum Who { case user, owl, trouble }
		let id = UUID()
		var who: Who, text: String
		var brain: String? = nil          // which model answered
	}
	@Published var lines: [Line] = []
	@Published var draft = "" { didSet { if draft != oldValue { lookUp() } } }
	@Published var step: String?
	@Published var approval: Approval?
	@Published var files: [URL] = [] { didSet { if step == nil { onFiles(!files.isEmpty) } } }
	@Published var matches: [URL]?
	var onFiles: (Bool) -> Void = { _ in }
	var onPicked: () -> Void = {}
	private var search: Task<Void, Never>?

	let assistant: Assistant
	var onWorking: (Bool) -> Void = { _ in }
	var onReply: (String) -> Void = { _ in }
	private var task: Task<Void, Never>?
	private var round = 0
	private var answer: CheckedContinuation<Bool, Never>?

	init(assistant: Assistant) {
		self.assistant = assistant
		assistant.onStep = { [weak self] s in if self?.task != nil { self?.step = s } }
		assistant.tools.ask = { [weak self] a in await self?.request(a) ?? false }
	}

	func send() {
		let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard task == nil, !text.isEmpty || !files.isEmpty else { return }
		let attached = files
		lines.append(Line(who: .user, text: text + ((text.isEmpty || attached.isEmpty ? "" : "\n") + attached.map { "📎 " + $0.lastPathComponent }.joined(separator: "\n"))))
		step = "Thinking…"; draft = ""; files = []
		onWorking(true)
		round += 1
		let mine = round
		task = Task {
			do {
				let a = try await assistant.send(text.isEmpty ? (attached.count == 1 ? "Take a look at this file and tell me what it is." : "Take a look at these files and tell me what they are.") : text, files: attached)
				if !Task.isCancelled { lines.append(Line(who: .owl, text: a.text, brain: a.brain)); onReply(a.text) }
			} catch {
				if !Task.isCancelled { lines.append(Line(who: .trouble, text: error.localizedDescription)) }
			}
			
			guard mine == round else { return }
			task = nil; step = nil
			onWorking(false)
		}
	}

	func stop() {
		guard let task else { return }
		task.cancel()
		round += 1
		self.task = nil; step = nil
		decide(false)
		onWorking(false)
		lines.append(Line(who: .trouble, text: "Stopped."))
	}

	func clear() { stop(); lines = []; files = []; assistant.reset() }

	// MARK: Files

	func attach(_ urls: [URL]) {
		for u in urls.map(\.standardizedFileURL) where !files.contains(u) { files.append(u) }
	}

	/// The + button
	func chooseFiles() {
		let p = NSOpenPanel()
		p.allowsMultipleSelection = true
		p.canChooseDirectories = true
		p.canChooseFiles = true
		p.message = "Choose files or folders to give Owly"
		p.prompt = "Give"
		p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
		NSApp.activate(ignoringOtherApps: true)
		p.begin { [weak self] response in
			MainActor.assumeIsolated {
				self?.onPicked()
				if response == .OK { self?.attach(p.urls) }
			}
		}
	}

	func enter() {
		if let first = matches?.first { pick(first) } else { send() }
	}

	func pick(_ u: URL) {
		draft = Mention.removed(from: draft)
		attach([u])
	}

	private func lookUp() {
		search?.cancel()
		guard let q = Mention.query(in: draft) else { matches = nil; return }
		guard q.count >= 2 else { matches = []; return }
		search = Task {
			try? await Task.sleep(nanoseconds: 200_000_000)
			guard !Task.isCancelled else { return }
			let home = NSHomeDirectory()
			let r = try? await Shell.run("/usr/bin/mdfind", ["-onlyin", home, "-name", q], timeout: 5)
			guard !Task.isCancelled else { return }
			matches = Mention.best((r?.output ?? "").split(separator: "\n").map(String.init), for: q, home: home).map { URL(fileURLWithPath: $0) }
		}
	}

	private func request(_ a: Approval) async -> Bool {
		guard !Task.isCancelled else { return false }
		decide(false)
		return await withCheckedContinuation { c in answer = c; approval = a }
	}
	func decide(_ yes: Bool) {
		approval = nil
		let c = answer
		answer = nil
		c?.resume(returning: yes)
	}
}

struct ChatView: View {
	@ObservedObject var model: ChatModel
	var close: () -> Void
	var settings: () -> Void
	@FocusState private var typing: Bool

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 10) {
				Text("OWLY").font(.system(size: 13, weight: .bold, design: .monospaced))
				Spacer()
				icon("trash", "Clear chat") { model.clear() }
				icon("gearshape", "Settings", settings)
				icon("xmark", "Close", close)
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 3)

			ScrollViewReader { scroll in
				ScrollView {
					VStack(alignment: .leading, spacing: 10) {
						if model.lines.isEmpty {
							Text("Ask me something, or tell me to do something. To give me files, press +, type @ and a name, or drop them on me.")
								.font(.system(size: 13, design: .rounded)).opacity(0.75).padding(.top, 4)
						}
						ForEach(model.lines) { LineView(line: $0) }
						if let a = model.approval { ApprovalView(approval: a, decide: model.decide) }
						else if let s = model.step { Text(s).font(.system(size: 12, design: .monospaced)).opacity(0.75) }
						Color.clear.frame(height: 1).id("end")
					}
					.padding(14)
					.frame(maxWidth: .infinity, alignment: .leading)
				}
				.onChange(of: model.lines.count) { scroll.scrollTo("end", anchor: .bottom) }
				.onChange(of: model.approval?.id) { scroll.scrollTo("end", anchor: .bottom) }
			}

			Rectangle().fill(Ink.line).frame(height: 3)
			if let found = model.matches { MatchesView(found: found, typed: Mention.query(in: model.draft) ?? "", pick: model.pick) }
			if !model.files.isEmpty {
				ScrollView {
					VStack(spacing: 4) {
						ForEach(model.files, id: \.self) { f in
							HStack {
								Text("📎 " + f.lastPathComponent).font(.system(size: 12, design: .rounded)).lineLimit(1).truncationMode(.middle)
								Spacer()
								icon("xmark", "Remove \(f.lastPathComponent)") { model.files.removeAll { $0 == f } }
							}
						}
					}
				}
				.frame(height: CGFloat(min(3, model.files.count)) * 24)
				.padding(.horizontal, 14).padding(.top, 8)
			}
			HStack(alignment: .bottom, spacing: 8) {
				icon("plus", "Give Owly files") { model.chooseFiles() }
				TextField("Say something…", text: $model.draft, axis: .vertical)
					.textFieldStyle(.plain)
					.font(.system(size: 13, design: .rounded))
					.lineLimit(1...5)
					.focused($typing)
					.onSubmit { model.enter(); typing = true }
				if model.step != nil { icon("stop.fill", "Stop") { model.stop() } }
				else { icon("arrow.up", "Send") { model.send() } }
			}
			.padding(14)
		}
		.foregroundColor(Ink.line)
		.frame(width: 340, height: 420)
		.modifier(PixelBox())
		.environment(\.colorScheme, .light)
		.onAppear { typing = true }
	}

	private func icon(_ name: String, _ help: String, _ action: @escaping () -> Void) -> some View {
		Button(action: action) { Image(systemName: name).font(.system(size: 12, weight: .bold)).frame(width: 20, height: 20) }
			.buttonStyle(.plain).help(help).accessibilityLabel(help)
	}
}

private struct MatchesView: View {
	let found: [URL]
	let typed: String
	let pick: (URL) -> Void
	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			if found.isEmpty {
				Text(typed.count < 2 ? "Keep typing a file name…" : "No files found for “\(typed)” yet.")
					.font(.system(size: 12, design: .rounded)).opacity(0.75)
			}
			ForEach(found, id: \.self) { u in
				Button(action: { pick(u) }) {
					VStack(alignment: .leading, spacing: 0) {
						Text(u.lastPathComponent).font(.system(size: 12, weight: .bold, design: .rounded)).lineLimit(1).truncationMode(.middle)
						Text((u.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
							.font(.system(size: 10, design: .monospaced)).opacity(0.7).lineLimit(1).truncationMode(.middle)
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
			}
		}
		.padding(10)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(PixelRect(step: 2).fill(Ink.shade))
		.padding(.horizontal, 10).padding(.top, 8)
	}
}

private struct LineView: View {
	let line: ChatModel.Line
	var body: some View {
		VStack(alignment: line.who == .user ? .trailing : .leading, spacing: 3) {
			Text(styled)
				.font(.system(size: 13, design: .rounded))
				.textSelection(.enabled)
				.fixedSize(horizontal: false, vertical: true)
				.padding(.horizontal, line.who == .user ? 10 : 0).padding(.vertical, line.who == .user ? 6 : 0)
				.background(PixelRect(step: 2).fill(line.who == .user ? Ink.shade : Color.clear))
				.foregroundColor(line.who == .trouble ? Ink.accent : Ink.line)
			if let b = line.brain { Text(b).font(.system(size: 10, design: .monospaced)).opacity(0.6) }
		}
		.frame(maxWidth: .infinity, alignment: line.who == .user ? .trailing : .leading)
	}
	private var styled: AttributedString {
		let o = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
		return line.who == .owl ? (try? AttributedString(markdown: line.text, options: o)) ?? AttributedString(line.text) : AttributedString(line.text)
	}
}

private struct ApprovalView: View {
	let approval: Approval
	let decide: (Bool) -> Void
	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text(approval.title).font(.system(size: 13, weight: .bold, design: .rounded))
			ScrollView {
				Text(approval.detail).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
					.frame(maxWidth: .infinity, alignment: .leading)
			}
			.frame(maxHeight: 130)
			HStack {
				Button("Don't allow") { decide(false) }
				Spacer()
				Button(approval.button) { decide(true) }
			}
		}
		.padding(10)
		.background(PixelRect(step: 2).fill(Ink.shade))
	}
}

final class ChatPanel: NSPanel {
	var onEscape: () -> Void = {}
	init() {
		super.init(contentRect: CGRect(x: 0, y: 0, width: 346, height: 426), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
		isOpaque = false
		backgroundColor = .clear
		hasShadow = false
		level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
		collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
		hidesOnDeactivate = false
		isReleasedWhenClosed = false
		isMovableByWindowBackground = true
		appearance = NSAppearance(named: .aqua)
	}
	override var canBecomeKey: Bool { true }
	override func cancelOperation(_ sender: Any?) { onEscape() }

	func place(beside owl: CGRect) {
		let s = frame.size
		let c = CGPoint(x: owl.midX, y: owl.midY)
		let f = (NSScreen.screens.first { $0.frame.contains(c) } ?? NSScreen.main)?.visibleFrame ?? .zero
		var o = CGPoint(x: owl.midX - s.width / 2, y: owl.maxY + 10)
		if o.y + s.height > f.maxY {
			o.y = min(owl.minY, f.maxY - s.height)
			o.x = owl.midX > f.midX ? owl.minX - s.width - 24 : owl.maxX + 24
		}
		setFrameOrigin(CGPoint(x: max(f.minX + 6, min(f.maxX - s.width - 6, o.x)), y: max(f.minY + 6, o.y)))
	}
}
