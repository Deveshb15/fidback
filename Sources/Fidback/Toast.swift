import AppKit
import SwiftUI

final class ToastModel: ObservableObject {
    enum Kind { case copied(thumbs: [NSImage], files: [URL]), error(title: String, detail: String) }
    @Published var kind: Kind = .error(title: "", detail: "")
    @Published var visible = false
    @Published var hovering = false
    var onClose: () -> Void = {}
}

/// The card that says what just happened: bottom-right, like the macOS screenshot thumbnail.
@MainActor
final class ToastController {
    let model = ToastModel()
    private var panel: FloatingPanel?
    private var dismiss: DispatchWorkItem?

    init() { model.onClose = { [weak self] in self?.hide() } }

    func showCopied(thumbs: [NSImage], files: [URL]) { show(.copied(thumbs: thumbs, files: files)) }
    func showError(_ title: String, detail: String) { show(.error(title: title, detail: detail)) }

    private func show(_ kind: ToastModel.Kind) {
        let size = NSSize(width: 400, height: 190)
        let frame = NSScreen.withMouse.visibleFrame
        if panel == nil {
            let p = FloatingPanel(frame: .zero, level: .statusBar)
            p.contentView = FirstMouseHostingView(rootView: ToastView(m: model))
            panel = p
        }
        panel?.setFrame(NSRect(x: frame.maxX - size.width - 4, y: frame.minY + 4, width: size.width, height: size.height), display: true)
        model.visible = false
        model.kind = kind
        panel?.orderFrontRegardless()
        DispatchQueue.main.async { [model] in withAnimation(Theme.settle) { model.visible = true } }
        scheduleDismiss()
    }

    private func scheduleDismiss() {
        dismiss?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.model.hovering { self.scheduleDismiss() } else { self.hide() }
        }
        dismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
    }

    func hide() {
        dismiss?.cancel()
        withAnimation(.easeIn(duration: 0.18)) { model.visible = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            if self?.model.visible == false { self?.panel?.orderOut(nil) }
        }
    }
}

struct ToastView: View {
    @ObservedObject var m: ToastModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mascotIn = false

    var body: some View {
        card
            .frame(width: 330)
            .overlay(alignment: .topTrailing) { mascot }
            .scaleEffect(m.visible || reduceMotion ? 1 : 0.96, anchor: .bottomTrailing)
            .offset(x: m.visible || reduceMotion ? 0 : 28)
            .opacity(m.visible ? 1 : 0)
            .onHover { m.hovering = $0 }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 18).padding(.bottom, 18)
            .environment(\.colorScheme, .dark)
            .onChange(of: m.visible) { _, on in
                mascotIn = false
                if on { withAnimation(Theme.pop.delay(reduceMotion ? 0 : 0.14)) { mascotIn = true } }
            }
    }

    @ViewBuilder private var card: some View {
        Button {
            if case let .copied(_, files) = m.kind { NSWorkspace.shared.activateFileViewerSelecting(files) }
            m.onClose()
        } label: {
            HStack(spacing: 14) {
                switch m.kind {
                case let .copied(thumbs, _):
                    Fan(thumbs: thumbs, landed: m.visible)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(thumbs.count == 1 ? "Shot copied" : "\(thumbs.count) shots copied")
                            .font(Theme.rounded(15, .semibold))
                            .foregroundStyle(Theme.text)
                        HStack(spacing: 5) {
                            Text("Paste anywhere").foregroundStyle(Theme.muted)
                            Kbd(keys: "⌘V")
                        }
                        .font(Theme.rounded(12, .medium))
                        .fixedSize()
                    }
                case let .error(title, detail):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(red: 1, green: 0.75, blue: 0.2))
                        .frame(width: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(Theme.rounded(14, .semibold)).foregroundStyle(Theme.text)
                        Text(detail).font(Theme.rounded(12)).foregroundStyle(Theme.muted).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .padding(.trailing, 40)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface.opacity(0.97)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.hairline))
            .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
        }
        .buttonStyle(PressStyle())
        .help("Show in Finder")
    }

    @ViewBuilder private var mascot: some View {
        if case .copied = m.kind {
            Mascot(name: "nib-done@256")
                .frame(width: 78, height: 78)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
                .scaleEffect(mascotIn ? 1 : 0.3, anchor: .bottom)
                .rotationEffect(.degrees(mascotIn ? 8 : -12), anchor: .bottom)
                .opacity(mascotIn ? 1 : 0)
                .offset(x: -6, y: -46)
                .allowsHitTesting(false)
        }
    }
}

/// Up to three shots, dealt like photos.
private struct Fan: View {
    let thumbs: [NSImage]
    let landed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = Array(thumbs.suffix(3))
        ZStack {
            ForEach(Array(shown.enumerated()), id: \.offset) { i, thumb in
                let spread = Double(i) - Double(shown.count - 1) / 2
                Image(nsImage: thumb)
                    .resizable().interpolation(.medium).aspectRatio(contentMode: .fill)
                    .frame(width: 66, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    .rotationEffect(.degrees(landed || reduceMotion ? spread * 8 : 0))
                    .offset(x: landed || reduceMotion ? spread * 7 : 0, y: landed || reduceMotion ? abs(spread) * 2 : 0)
                    .animation(Theme.pop.delay(Double(i) * 0.05), value: landed)
            }
        }
        .frame(width: 84, height: 60)
    }
}
