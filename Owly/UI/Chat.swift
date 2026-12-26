import AppKit
import SwiftUI

@MainActor final class ChatModel: ObservableObject {
    struct Line: Identifiable {
        enum Who { case user, owl, trouble }
        let id = UUID()
        var who: Who, text: String
        var brain: String? = nil          // which model answered
    }
    @Published var lines: [Line] = []
    @Published var draft = ""
    @Published var step: String?              // non-nil while working
    @Published var approval: Approval?
    @Published var file: URL?

    let assistant: Assistant
    var onWorking: (Bool) -> Void = { _ in }
    var onReply: (String) -> Void = { _ in }
    private var task: Task<Void, Never>?
    private var answer: CheckedContinuation<Bool, Never>?

    init(assistant: Assistant) {
        self.assistant = assistant
        assistant.onStep = { [weak self] s in self?.step = s }
        assistant.tools.ask = { [weak self] a in await self?.request(a) ?? false }
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard task == nil, !text.isEmpty || file != nil else { return }
        let attached = file
        lines.append(Line(who: .user, text: text + (attached.map { (text.isEmpty ? "" : "\n") + "📎 " + $0.lastPathComponent } ?? "")))
        draft = ""; file = nil; step = "Thinking…"
        onWorking(true)
        task = Task {
            do {
                let a = try await assistant.send(text.isEmpty ? "Take a look at this file and tell me what it is." : text, file: attached)
                if !Task.isCancelled { lines.append(Line(who: .owl, text: a.text, brain: a.brain)); onReply(a.text) }
            } catch {
                if !Task.isCancelled { lines.append(Line(who: .trouble, text: error.localizedDescription)) }
            }
            task = nil; step = nil
            onWorking(false)
        }
    }

    func stop() {
        guard let task else { return }
        task.cancel()
        decide(false)
        lines.append(Line(who: .trouble, text: "Stopped."))
    }

    func clear() { stop(); lines = []; file = nil; assistant.reset() }

    private func request(_ a: Approval) async -> Bool {
        guard !Task.isCancelled else { return false }
        decide(false)                       // never leave an earlier question hanging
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
                            Text("Ask me something, or tell me to do something. You can also drop a file on me.")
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
            if let f = model.file {
                HStack {
                    Text("📎 " + f.lastPathComponent).font(.system(size: 12, design: .rounded)).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    icon("xmark", "Remove file") { model.file = nil }
                }
                .padding(.horizontal, 14).padding(.top, 8)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Say something…", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .rounded))
                    .lineLimit(1...5)
                    .focused($typing)
                    .onSubmit { model.send() }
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

/// A borderless panel that can still take typing, without pulling focus from the app you're in.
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
        if o.y + s.height > f.maxY {          // no room above, so sit beside him
            o.y = min(owl.minY, f.maxY - s.height)
            o.x = owl.midX > f.midX ? owl.minX - s.width - 24 : owl.maxX + 24
        }
        setFrameOrigin(CGPoint(x: max(f.minX + 6, min(f.maxX - s.width - 6, o.x)), y: max(f.minY + 6, o.y)))
    }
}
