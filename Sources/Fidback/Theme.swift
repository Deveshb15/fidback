import AppKit
import FidbackCore
import SwiftUI

enum Theme {
    static let surface = Color(red: 0.086, green: 0.086, blue: 0.094)       // #161618, the HUD and toast
    static let raised = Color.white.opacity(0.06)
    static let hairline = Color.white.opacity(0.09)
    static let text = Color.white.opacity(0.94)
    static let muted = Color.white.opacity(0.58)
    static let tomato = Color(red: 0.898, green: 0.325, blue: 0.239)        // #E5533D, Nib's felt

    /// Two curves, as in Klipper: one settle, one overshoot for toys (mascot, badges).
    static let settle = Animation.spring(response: 0.38, dampingFraction: 0.86)
    static let pop = Animation.spring(response: 0.42, dampingFraction: 0.58)

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension Swatch {
    var color: Color { Color(cgColor: cgColor) }
}

/// Mascot art from the app bundle, or the repo's `Resources/art` when run from `swift run`.
enum Art {
    private static var cache: [String: NSImage] = [:]

    /// Cached: SwiftUI asks again on every redraw of the HUD.
    static func image(_ name: String) -> NSImage? {
        if let hit = cache[name] { return hit }
        let dev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/art/\(name).png")
        let image = Bundle.main.url(forResource: name, withExtension: "png").flatMap(NSImage.init(contentsOf:)) ?? NSImage(contentsOf: dev)
        cache[name] = image
        return image
    }
}

/// A plush Nib, or a felt-red glyph until the art exists.
struct Mascot: View {
    let name: String
    var body: some View {
        if let img = Art.image(name) {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "scribble.variable")
                .resizable().aspectRatio(contentMode: .fit).padding(18)
                .foregroundStyle(.white)
                .background(Circle().fill(Theme.tomato))
        }
    }
}

/// A key cap, like ⇧⌘2.
struct Kbd: View {
    let keys: String
    var dark = false
    var body: some View {
        Text(keys)
            .font(Theme.rounded(11, .medium))
            .foregroundStyle(dark ? Color.black.opacity(0.55) : Theme.muted)
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(dark ? Color.black.opacity(0.08) : Color.white.opacity(0.08)))
    }
}

/// Press feedback for every custom button: a small, fast scale-down.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// NSHostingView that takes the first click, so buttons work in panels that never become key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
    var displayID: CGDirectDisplayID { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0 }
    static var withMouse: NSScreen { screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main ?? screens[0] }
}

/// A borderless, non-activating panel that floats over everything, on every Space, including full-screen apps.
class FloatingPanel: NSPanel {
    init(frame: NSRect, level: NSWindow.Level) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}
