import AppKit
import FidbackCore
import SwiftUI

/// `Fidback --render-ui <dir>`: every surface in every state, as PNGs, for visual review without a screen.
@MainActor
enum RenderUI {
    static func run(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let page = samplePage()
        let thumb = NSImage(cgImage: page, size: NSSize(width: 1440, height: 900))

        func hud(_ name: String, _ setup: (HUDModel) -> Void) {
            let m = HUDModel()
            m.visible = true
            setup(m)
            save(HUDView(m: m).frame(width: 720, height: 120).background(backdrop), "hud-\(name)", dir)
        }
        hud("empty") { _ in }
        hud("drawing") { $0.drawing = true; $0.hasInk = true }
        hud("shots") { $0.thumbs = [thumb, thumb, thumb]; $0.hasInk = true; $0.tool = .arrow; $0.swatch = .blue }
        hud("discard") { $0.thumbs = [thumb, thumb]; $0.confirmingDiscard = true }
        hud("text-armed") { $0.tool = .text; $0.drawing = true; $0.hasInk = true }
        hud("frame-armed") { $0.tool = .frame; $0.drawing = true }
        hud("framed") { $0.hasFrame = true; $0.hasInk = true; $0.thumbs = [thumb] }

        func toast(_ name: String, _ kind: ToastModel.Kind) {
            let m = ToastModel()
            m.kind = kind
            m.visible = true
            save(ToastView(m: m).frame(width: 400, height: 190).background(backdrop), "toast-\(name)", dir)
        }
        toast("copied", .copied(thumbs: [thumb, thumb, thumb], files: []))
        toast("error", .error(title: "Couldn't capture the screen", detail: "Check Screen Recording for Fidback in System Settings."))

        let o = OnboardingModel()
        o.screenAllowed = false
        o.fnAction = .emoji
        save(OnboardingView(m: o).background(Color(red: 0.07, green: 0.07, blue: 0.075)), "onboarding-setup", dir)
        let ready = OnboardingModel()
        ready.screenAllowed = true
        ready.fnAction = .nothing
        save(OnboardingView(m: ready).background(Color(red: 0.07, green: 0.07, blue: 0.075)), "onboarding-ready", dir)

        // A finished shot: ink composited over a fake app at 2x.
        let marks: [Mark] = [
            .stroke(ellipse(center: CGPoint(x: 420, y: 610), rx: 150, ry: 46), .red),
            .arrow(from: CGPoint(x: 900, y: 300), to: CGPoint(x: 1080, y: 420), .red),
            .text("Button needs more contrast", at: CGPoint(x: 700, y: 270), .red),
            .text("Love this", at: CGPoint(x: 240, y: 520), .yellow),
            .stroke([CGPoint(x: 160, y: 200), CGPoint(x: 260, y: 208), CGPoint(x: 360, y: 196), CGPoint(x: 470, y: 206)], .blue),
        ]
        if let shot = Ink.composite(background: page, pointSize: CGSize(width: 1440, height: 900), marks: marks), let data = Shots.png(shot) {
            try? data.write(to: dir.appendingPathComponent("shot-composite.png"))
        }
        if let shot = Ink.composite(background: page, pointSize: CGSize(width: 1440, height: 900), marks: marks,
                                    crop: CGRect(x: 80, y: 360, width: 700, height: 340)), let data = Shots.png(shot) {
            try? data.write(to: dir.appendingPathComponent("shot-framed.png"))
        }
        print("rendered to \(dir.path)")
    }

    private static var backdrop: some View {
        LinearGradient(colors: [Color(red: 0.93, green: 0.94, blue: 0.96), Color(red: 0.80, green: 0.84, blue: 0.9)], startPoint: .top, endPoint: .bottom)
    }

    private static func save(_ view: some View, _ name: String, _ dir: URL) {
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.cgImage, let data = Shots.png(cg) else { print("failed: \(name)"); return }
        try? data.write(to: dir.appendingPathComponent("\(name).png"))
    }

    private static func ellipse(center c: CGPoint, rx: CGFloat, ry: CGFloat) -> [CGPoint] {
        stride(from: 0.0, through: 2.15 * .pi, by: 0.12).map { t in
            CGPoint(x: c.x + rx * cos(t) * (1 + 0.04 * sin(3 * t)), y: c.y + ry * sin(t))
        }
    }

    /// A plausible web page, drawn with CoreGraphics so the render needs no screen access.
    private static func samplePage() -> CGImage {
        let w = 2880, h = 1800
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: 2, y: 2)
        func fill(_ r: CGRect, _ g: CGFloat, _ radius: CGFloat = 0, color: CGColor? = nil) {
            ctx.setFillColor(color ?? CGColor(gray: g, alpha: 1))
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.fillPath()
        }
        fill(CGRect(x: 0, y: 0, width: 1440, height: 900), 0.97)
        fill(CGRect(x: 0, y: 840, width: 1440, height: 60), 1)
        fill(CGRect(x: 40, y: 858, width: 110, height: 24), 0.15, 6)
        for i in 0..<4 { fill(CGRect(x: 980 + i * 100, y: 862, width: 70, height: 16), 0.75, 4) }
        fill(CGRect(x: 120, y: 560, width: 620, height: 100), 0.12, 8)
        fill(CGRect(x: 120, y: 500, width: 520, height: 22), 0.6, 4)
        fill(CGRect(x: 120, y: 466, width: 440, height: 22), 0.6, 4)
        fill(CGRect(x: 120, y: 380, width: 170, height: 52), 0, 26, color: CGColor(srgbRed: 0.84, green: 0.86, blue: 0.9, alpha: 1))
        fill(CGRect(x: 820, y: 330, width: 500, height: 380), 0, 20, color: CGColor(srgbRed: 0.42, green: 0.55, blue: 0.98, alpha: 1))
        for i in 0..<3 { fill(CGRect(x: 120 + i * 420, y: 60, width: 380, height: 200), 1, 16) }
        return ctx.makeImage()!
    }
}
