import AppKit
import SwiftUI

enum Ink {
    static let line = Color(red: 0.23, green: 0.14, blue: 0.13)
    static let paper = Color(red: 1.0, green: 0.97, blue: 0.90)
    static let shade = Color(red: 0.95, green: 0.88, blue: 0.75)
    static let accent = Color(red: 0.77, green: 0.39, blue: 0.10)
}

/// A rectangle with stair-stepped corners.
struct PixelRect: Shape {
    var step: CGFloat = 3
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRect(CGRect(x: r.minX + 2 * step, y: r.minY, width: r.width - 4 * step, height: r.height))
        p.addRect(CGRect(x: r.minX + step, y: r.minY + step, width: r.width - 2 * step, height: r.height - 2 * step))
        p.addRect(CGRect(x: r.minX, y: r.minY + 2 * step, width: r.width, height: r.height - 4 * step))
        return p
    }
}

struct PixelBox: ViewModifier {
    var fill = Ink.paper
    func body(content: Content) -> some View {
        content.padding(3).background(ZStack { PixelRect().fill(Ink.line); PixelRect().fill(fill).padding(3) })
    }
}

struct BubbleView: View {
    let text: String
    var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(Ink.line)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .modifier(PixelBox())
            // The tail
            Rectangle().fill(Ink.line).frame(width: 9, height: 3)
            Rectangle().fill(Ink.line).frame(width: 3, height: 3)
        }
        .frame(maxWidth: 240)
    }
}

@MainActor final class BubblePanel {
    private let panel = GhostPanel(size: CGSize(width: 10, height: 10))
    private var until = Date.distantPast

    init() { panel.ignoresMouseEvents = true }

    func show(_ text: String, for seconds: Double) {
        let host = NSHostingView(rootView: BubbleView(text: text))
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        until = Date().addingTimeInterval(seconds)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }

    func follow(_ owl: CGRect) {
        guard panel.isVisible else { return }
        if Date() > until { hide(); return }
        let s = panel.frame.size
        var o = CGPoint(x: owl.midX - s.width / 2, y: owl.maxY + 4)
        if let f = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: owl.midX, y: owl.midY)) })?.visibleFrame {
            o.x = max(f.minX + 4, min(f.maxX - s.width - 4, o.x))
            if o.y + s.height > f.maxY { o.y = f.maxY - s.height; o.x = owl.midX > f.midX ? owl.minX - s.width : owl.maxX }
        }
        panel.setFrameOrigin(CGPoint(x: o.x.rounded(), y: o.y.rounded()))
    }
}
