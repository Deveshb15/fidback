import AppKit
import FidbackCore
import SwiftUI

final class OnboardingModel: ObservableObject {
    @Published var screenAllowed = CGPreflightScreenCaptureAccess()
    @Published var askedForScreen = false
    @Published var fnAction = FnKeyAction.current
    var onStart: () -> Void = {}

    func refresh() {
        screenAllowed = CGPreflightScreenCaptureAccess()
        fnAction = FnKeyAction.current
    }

    func allowScreen() {
        askedForScreen = true
        // The first call shows the system prompt; after that only System Settings can change it.
        if !CGRequestScreenCaptureAccess() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    func openKeyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }

    /// macOS often only lets an app capture after it relaunches.
    func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.6; open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}

@MainActor
enum Onboarding {
    private static var window: NSWindow?
    private static let model = OnboardingModel()
    private static var poll: Timer?

    static func show() {
        model.refresh()
        model.onStart = {
            window?.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { Controller.shared.start() }
        }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 720),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(red: 0.07, green: 0.07, blue: 0.075, alpha: 1)
            w.contentView = NSHostingView(rootView: OnboardingView(m: model))
            w.center()
            window = w
        }
        UserDefaults.standard.set(true, forKey: "onboarded")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard window?.isVisible == true else { poll?.invalidate(); return }
                withAnimation(Theme.pop) { model.refresh() }
            }
        }
    }
}

struct OnboardingView: View {
    @ObservedObject var m: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bob = false
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            Mascot(name: "nib-idle@256")
                .frame(width: 128, height: 128)
                .shadow(color: .black.opacity(0.45), radius: 14, y: 10)
                .offset(y: bob ? -5 : 3)
                .rotationEffect(.degrees(bob ? 2 : -2), anchor: .bottom)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.6, anchor: .bottom)
                .padding(.top, 30)

            Text("Draw on your screen.\nPaste the feedback.")
                .font(Theme.rounded(27, .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.text)
                .lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            Text("Scribble on any app, then paste every marked-up view wherever you give feedback.")
                .font(Theme.rounded(13.5))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: 330)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            VStack(spacing: 0) {
                Step(n: 1, title: "Start a session", detail: nil, keys: "⇧⌘2")
                Step(n: 2, title: "Hold fn and draw", detail: "Scroll or switch apps whenever. Each view becomes its own shot.", keys: "fn")
                Step(n: 3, title: "Copy every shot", detail: "Press it again, then paste anywhere.", keys: "⇧⌘2", last: true)
            }
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.raised))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
            .padding(.top, 22)

            VStack(spacing: 8) {
                Setup(icon: "record.circle", title: "Screen Recording",
                      detail: m.screenAllowed ? "Allowed" : (m.askedForScreen ? "Turn on Fidback, then reopen it" : "So Fidback can see what you draw on"),
                      done: m.screenAllowed) {
                    if m.askedForScreen {
                        Pill("Reopen", primary: false) { m.relaunch() }
                    }
                    Pill(m.askedForScreen ? "Settings" : "Allow", primary: true) { m.allowScreen() }
                }
                Setup(icon: "globe", title: "The fn key",
                      detail: m.fnAction == .nothing ? "Holding fn won't trigger anything else"
                          : "Set “Press 🌐 key to” Do Nothing, so holding fn doesn't also \(m.fnAction == .unknown ? "trigger the system action" : "open " + m.fnAction.label)",
                      done: m.fnAction == .nothing) {
                    Pill("Keyboard", primary: false) { m.openKeyboardSettings() }
                }
            }
            .padding(.top, 14)

            Spacer(minLength: 16)

            Button { m.onStart() } label: {
                HStack(spacing: 8) {
                    Text("Start drawing")
                    Kbd(keys: "⇧⌘2", dark: m.screenAllowed)
                }
                .font(Theme.rounded(14, .semibold))
                .foregroundStyle(m.screenAllowed ? Color.black : Theme.muted)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(Capsule(style: .continuous).fill(m.screenAllowed ? Color.white : Color.white.opacity(0.08)))
            }
            .buttonStyle(PressStyle())
            .disabled(!m.screenAllowed)
            .padding(.bottom, 26)
        }
        .padding(.horizontal, 30)
        .frame(width: 460, height: 720)
        .environment(\.colorScheme, .dark)
        .onAppear {
            withAnimation(Theme.pop) { appeared = true }
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { bob = true }
        }
    }
}

private struct Step: View {
    let n: Int
    let title: String
    let detail: String?
    let keys: String
    var last = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(Theme.rounded(12, .bold))
                .foregroundStyle(Theme.tomato)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.tomato.opacity(0.16)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.rounded(14, .semibold)).foregroundStyle(Theme.text)
                if let detail { Text(detail).font(Theme.rounded(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            Kbd(keys: keys)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 48) } }
    }
}

private struct Setup<Actions: View>: View {
    let icon: String
    let title: String
    let detail: String
    let done: Bool
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            Text(Image(systemName: icon))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.rounded(13.5, .semibold)).foregroundStyle(Theme.text)
                Text(detail).font(Theme.rounded(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(Color(red: 0.3, green: 0.85, blue: 0.5))
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            } else {
                HStack(spacing: 6) { actions() }.transition(.opacity)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
        .animation(Theme.pop, value: done)
    }
}

private struct Pill: View {
    let title: String
    let primary: Bool
    let action: () -> Void
    init(_ title: String, primary: Bool, action: @escaping () -> Void) {
        self.title = title
        self.primary = primary
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.rounded(12, .semibold))
                .foregroundStyle(primary ? .black : Theme.text)
                .padding(.horizontal, 12).frame(height: 26)
                .background(Capsule(style: .continuous).fill(primary ? Color.white : Color.white.opacity(0.1)))
        }
        .buttonStyle(PressStyle())
    }
}
