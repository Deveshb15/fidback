import AppKit
import FidbackCore
import SwiftUI

final class HUDModel: ObservableObject {
    @Published var tool: Tool = .pen
    @Published var swatch: Swatch = .red
    @Published var drawing = false
    @Published var hasInk = false
    @Published var thumbs: [NSImage] = []
    /// Shots composited but not yet in the stack (saving or still flying).
    @Published var pending = 0
    @Published var visible = false
    @Published var confirmingDiscard = false
    /// Shots keep only the framed part of the screen.
    @Published var hasFrame = false
    /// The shot stack's frame in the hosting window (SwiftUI global space, top-left origin).
    var stackFrame: CGRect = .zero

    var onTool: (Tool) -> Void = { _ in }
    var onSwatch: (Swatch) -> Void = { _ in }
    var onUndo: () -> Void = {}
    var onCopy: () -> Void = {}
    var onDiscard: () -> Void = {}
    var onClearFrame: () -> Void = {}

    /// Shots the Copy button will hand over: the saved ones plus the view you're drawing on.
    var copyCount: Int { thumbs.count + pending + (hasInk ? 1 : 0) }

    func reset(tool: Tool, swatch: Swatch) {
        self.tool = tool
        self.swatch = swatch
        drawing = false
        hasInk = false
        thumbs = []
        pending = 0
        confirmingDiscard = false
        hasFrame = false
    }

    func add(_ thumb: NSImage) {
        withAnimation(Theme.pop) {
            thumbs.append(thumb)
            pending = max(0, pending - 1)
        }
    }
}

@MainActor
final class HUDController {
    let model = HUDModel()
    private var panel: FloatingPanel?
    private var hosting: FirstMouseHostingView<HUDView>?
    private var screen: NSScreen?

    func show(on screen: NSScreen) {
        panel?.orderOut(nil)
        self.screen = screen
        let hosting = FirstMouseHostingView(rootView: HUDView(m: model))
        let panel = FloatingPanel(frame: .zero, level: NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1))
        panel.contentView = hosting
        self.panel = panel
        self.hosting = hosting
        layout()
        panel.orderFrontRegardless()
        model.visible = false
        DispatchQueue.main.async { [model] in withAnimation(Theme.settle) { model.visible = true } }
    }

    /// The panel hugs the HUD (plus room for its shadow) and stays centred near the bottom of the screen.
    func layout() {
        guard let panel, let hosting, let screen else { return }
        let size = NSSize(width: 720, height: 120)
        let frame = screen.visibleFrame
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + 8, width: size.width, height: size.height), display: true)
        hosting.frame = NSRect(origin: .zero, size: size)
    }

    func hide() {
        withAnimation(.easeIn(duration: 0.16)) { model.visible = false }
        let panel = self.panel
        self.panel = nil
        hosting = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { panel?.orderOut(nil) }
    }

    /// Where a flying shot should land, in the overlay's view space; nil when the HUD is on another display.
    func stackRect(in overlay: OverlayPanel) -> CGRect? {
        guard let panel, model.stackFrame != .zero, overlay.frame.intersects(panel.frame) else { return nil }
        let f = model.stackFrame
        let onScreen = CGRect(x: panel.frame.minX + f.minX, y: panel.frame.maxY - f.maxY, width: f.width, height: f.height)
        return onScreen.offsetBy(dx: -overlay.frame.minX, dy: -overlay.frame.minY)
    }
}

// MARK: Views

struct HUDView: View {
    @ObservedObject var m: HUDModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Tool.allCases) { tool in
                ToolButton(tool: tool, selected: m.tool == tool) { m.onTool(tool) }
            }
            Sep()
            ForEach(Swatch.allCases) { s in
                SwatchDot(swatch: s, selected: m.swatch == s) { m.onSwatch(s) }
            }
            Sep()
            IconButton(symbol: "arrow.uturn.backward", help: "Undo (⌥⌘Z)", enabled: m.hasInk) { m.onUndo() }
            Sep()
            ShotStack(m: m)
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { m.stackFrame = g.frame(in: .global) }
                        .onChange(of: g.frame(in: .global)) { _, f in m.stackFrame = f }
                })
            CopyButton(count: m.copyCount) { m.onCopy() }
            DiscardButton(m: m)
        }
        .padding(.leading, 8)
        .padding(.trailing, 7)
        .frame(height: 52)
        .background(Capsule(style: .continuous).fill(Theme.surface.opacity(0.96)))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(m.drawing ? m.swatch.color.opacity(0.9) : Theme.hairline, lineWidth: m.drawing ? 1.5 : 1)
        )
        .background(alignment: .topLeading) {
            // Nib pops up from behind the HUD while fn is held, and ducks back when it's released.
            Mascot(name: "nib-drawing@256")
                .frame(width: 50, height: 50)
                .rotationEffect(.degrees(m.drawing ? -6 : 10), anchor: .bottom)
                .offset(x: 18, y: m.drawing ? -38 : -4)
                .opacity(m.drawing ? 1 : 0)
                .animation(m.drawing ? Theme.pop : .easeIn(duration: 0.14), value: m.drawing)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Group {
                if m.tool == .text {
                    Hint(text: "Click anywhere to add a note · Return to finish")
                } else if m.tool == .frame {
                    Hint(text: m.hasFrame ? "Drag a corner to resize, inside to move, outside for a new frame" : "Drag around the part your shots should keep")
                } else if m.hasFrame {
                    Hint(text: "Shots keep only the framed part") {
                        Button("Clear") { m.onClearFrame() }
                            .buttonStyle(PressStyle())
                            .font(Theme.rounded(12, .semibold))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 9).frame(height: 20)
                            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.14)))
                            .help("Shots go back to the whole screen")
                    }
                }
            }
            .offset(y: -36)
            .transition(.opacity.combined(with: .offset(y: 6)))
        }
        .animation(Theme.settle, value: m.tool)
        .animation(Theme.settle, value: m.hasFrame)
        .shadow(color: m.drawing ? m.swatch.color.opacity(0.35) : .clear, radius: 14)
        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
        .animation(.easeOut(duration: 0.15), value: m.drawing)
        .scaleEffect(m.visible ? 1 : (reduceMotion ? 1 : 0.94), anchor: .bottom)
        .offset(y: m.visible || reduceMotion ? 0 : 14)
        .opacity(m.visible ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 16)
        .environment(\.colorScheme, .dark)
    }
}

/// A small pill above the HUD that says what a click will do now.
private struct Hint<Accessory: View>: View {
    let text: String
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(Theme.rounded(12, .medium))
                .foregroundStyle(Theme.text)
            accessory()
        }
        .padding(.leading, 12).padding(.trailing, Accessory.self == EmptyView.self ? 12 : 3).frame(height: 26)
        .background(Capsule(style: .continuous).fill(Theme.surface.opacity(0.96)))
        .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline))
        .fixedSize()
        .allowsHitTesting(Accessory.self != EmptyView.self)
    }
}

extension Hint where Accessory == EmptyView {
    init(text: String) { self.init(text: text) { EmptyView() } }
}

private struct Sep: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(width: 1, height: 22).padding(.horizontal, 5) }
}

private struct ToolButton: View {
    let tool: Tool
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var symbol: String {
        switch tool {
        case .pen: "scribble"
        case .arrow: "arrow.up.right"
        case .text: "textformat"
        case .frame: "rectangle.dashed"
        }
    }

    var help: String {
        switch tool {
        case .pen: "Pen"
        case .arrow: "Arrow (or hold ⇧ while drawing)"
        case .text: "Text note"
        case .frame: "Frame: shots keep only the part you drag around"
        }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selected ? Theme.text : Theme.muted)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.white.opacity(selected ? 0.14 : (hover ? 0.07 : 0)))
                )
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}

private struct SwatchDot: View {
    let swatch: Swatch
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(swatch.color)
                .frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                .padding(4)
                .overlay(Circle().strokeBorder(.white.opacity(selected ? 0.95 : 0), lineWidth: 1.5))
                .scaleEffect(selected ? 1 : 0.86)
                .frame(width: 26, height: 34)
        }
        .buttonStyle(PressStyle())
        .animation(Theme.pop, value: selected)
        .help(swatch.rawValue.capitalized)
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    let enabled: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? Theme.text : Theme.muted.opacity(0.5))
                .frame(width: 32, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(hover && enabled ? 0.07 : 0)))
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .onHover { hover = $0 }
        .help(help)
    }
}

/// The shots taken so far, as a little fanned stack. Empty: a hint for the one gesture that matters.
private struct ShotStack: View {
    @ObservedObject var m: HUDModel

    var body: some View {
        Group {
            if m.thumbs.isEmpty && !m.hasInk && m.pending == 0 {
                HStack(spacing: 6) {
                    Text("Hold").foregroundStyle(Theme.muted)
                    Kbd(keys: "fn")
                    Text("to draw").foregroundStyle(Theme.muted)
                }
                .font(Theme.rounded(12, .medium))
                .padding(.horizontal, 6)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                HStack(spacing: 8) {
                    ZStack {
                        if m.hasInk || m.pending > 0 {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(m.swatch.color.opacity(0.9), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
                                .frame(width: 34, height: 22)
                                .rotationEffect(.degrees(m.thumbs.isEmpty ? 0 : 7))
                                .offset(x: m.thumbs.isEmpty ? 0 : 5)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                        ForEach(Array(m.thumbs.suffix(3).enumerated()), id: \.offset) { i, thumb in
                            let n = min(m.thumbs.count, 3)
                            Image(nsImage: thumb)
                                .resizable().interpolation(.medium).aspectRatio(contentMode: .fill)
                                .frame(width: 34, height: 22)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 1))
                                .rotationEffect(.degrees(Double(i - (n - 1)) * 6))
                                .offset(x: CGFloat(i - (n - 1)) * 2.5)
                                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                        }
                    }
                    .frame(width: 46, height: 34)
                    Text(m.thumbs.isEmpty ? "This view" : (m.thumbs.count == 1 ? "1 shot" : "\(m.thumbs.count) shots"))
                        .font(Theme.rounded(12, .medium))
                        .foregroundStyle(Theme.muted)
                        .contentTransition(.numericText())
                        .monospacedDigit()
                }
                .padding(.trailing, 6)
                .transition(.opacity)
            }
        }
        .animation(Theme.settle, value: m.hasInk)
        .animation(Theme.pop, value: m.thumbs.count)
    }
}

private struct CopyButton: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(count == 0 ? "Done" : "Copy \(count)")
                    .contentTransition(.numericText())
                Kbd(keys: "⇧⌘2", dark: count > 0)
            }
            .font(Theme.rounded(13, .semibold))
            .foregroundStyle(count > 0 ? Color.black : Theme.text)
            .padding(.leading, 13).padding(.trailing, 8)
            .frame(height: 34)
            .background(Capsule(style: .continuous).fill(count > 0 ? Color.white : Color.white.opacity(0.1)))
        }
        .buttonStyle(PressStyle())
        .animation(Theme.settle, value: count)
        .help(count == 0 ? "End the session" : "Copy every shot to the clipboard")
    }
}

/// × asks once, inline, when there is something to lose.
private struct DiscardButton: View {
    @ObservedObject var m: HUDModel

    var body: some View {
        Button {
            if m.confirmingDiscard || m.copyCount == 0 {
                m.onDiscard()
            } else {
                withAnimation(Theme.settle) { m.confirmingDiscard = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    withAnimation(Theme.settle) { m.confirmingDiscard = false }
                }
            }
        } label: {
            Group {
                if m.confirmingDiscard {
                    Text("Discard \(m.copyCount)?")
                        .font(Theme.rounded(12, .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .transition(.opacity)
                } else {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 30)
                        .transition(.opacity)
                }
            }
            .frame(height: 30)
            .background(Capsule(style: .continuous).fill(m.confirmingDiscard ? Color(red: 0.86, green: 0.2, blue: 0.18) : Color.white.opacity(0.0001)))
        }
        .buttonStyle(PressStyle())
        .help("Discard this session")
    }
}
