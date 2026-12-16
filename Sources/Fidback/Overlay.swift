import AppKit
import FidbackCore

/// A clear sheet over one display. Click-through until fn is held.
final class OverlayPanel: FloatingPanel {
    let displayID: CGDirectDisplayID
    let ink: InkView

    init(screen: NSScreen, controller: Controller) {
        displayID = screen.displayID
        ink = InkView(frame: NSRect(origin: .zero, size: screen.frame.size), displayID: screen.displayID, controller: controller)
        super.init(frame: screen.frame, level: .screenSaver)
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        contentView = ink
    }

    /// Key only while a text note is open; otherwise keystrokes would stop reaching the app you're drawing on.
    override var canBecomeKey: Bool { ink.isEditing }

    /// While drawing, a 1/255 tint so every pixel is hit-testable: macOS can pass clicks through fully clear pixels.
    /// Not tested whether `ignoresMouseEvents = false` alone is enough.
    func setCapturing(_ on: Bool) {
        ignoresMouseEvents = !on
        backgroundColor = on ? NSColor(white: 0, alpha: 1.0 / 255) : .clear
    }
}

final class InkView: NSView, NSTextFieldDelegate {
    let displayID: CGDirectDisplayID
    weak var controller: Controller?

    /// Marks already handed off for compositing, by commit: still shown until that shot flies off.
    var frozen: [Int: [Mark]] = [:] { didSet { needsDisplay = true } }
    private var live: Mark?
    private var editor: NSTextField?
    private var editorPill: NSView?
    private var editorSwatch: Swatch = .red
    private var editorOrigin: CGPoint = .zero
    private let edge = CALayer()

    /// The frame: everything outside it is dimmed, since shots won't keep it.
    private var frameRect: CGRect?
    private let dim = CAShapeLayer()
    private let border = CAShapeLayer()
    private let handles = (0..<4).map { _ in CALayer() }
    private let sizeLabel = CATextLayer()
    private var frameEditing = false
    private enum FrameDrag { case new(anchor: CGPoint), resize(anchor: CGPoint), move(from: CGPoint, start: CGRect) }
    private var frameDrag: FrameDrag?
    private var dragRect: CGRect?

    init(frame: NSRect, displayID: CGDirectDisplayID, controller: Controller) {
        self.displayID = displayID
        self.controller = controller
        super.init(frame: frame)
        wantsLayer = true
        edge.borderWidth = 3
        edge.cornerRadius = 12
        edge.opacity = 0
        layer?.addSublayer(edge)

        dim.fillRule = .evenOdd
        dim.fillColor = CGColor(gray: 0, alpha: 0.42)
        border.fillColor = nil
        border.strokeColor = CGColor(gray: 1, alpha: 0.95)
        border.lineWidth = 1.5
        border.shadowColor = CGColor(gray: 0, alpha: 1)
        border.shadowOpacity = 0.35
        border.shadowRadius = 3
        border.shadowOffset = .zero
        for h in handles {
            h.bounds = CGRect(x: 0, y: 0, width: 10, height: 10)
            h.cornerRadius = 3
            h.backgroundColor = CGColor(gray: 1, alpha: 1)
            h.shadowColor = CGColor(gray: 0, alpha: 1)
            h.shadowOpacity = 0.4
            h.shadowRadius = 2
            h.shadowOffset = .zero
        }
        sizeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        sizeLabel.fontSize = 11
        sizeLabel.alignmentMode = .center
        sizeLabel.foregroundColor = CGColor(gray: 1, alpha: 1)
        sizeLabel.backgroundColor = CGColor(gray: 0.08, alpha: 0.85)
        sizeLabel.cornerRadius = 6
        for l in [dim, border, sizeLabel] + handles {
            l.opacity = 0
            layer?.addSublayer(l)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func layout() {
        super.layout()
        edge.frame = bounds
    }

    override func viewDidMoveToWindow() {
        sizeLabel.contentsScale = window?.backingScaleFactor ?? 2
    }

    /// The glowing frame that says "your clicks draw now".
    func setDrawing(_ on: Bool, swatch: Swatch) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(on ? 0.12 : 0.22)
        edge.borderColor = swatch.cgColor.copy(alpha: 0.75)
        edge.shadowColor = swatch.cgColor
        edge.shadowRadius = 10
        edge.shadowOpacity = on ? 0.6 : 0
        edge.shadowOffset = .zero
        edge.opacity = on ? 1 : 0
        CATransaction.commit()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let controller else { return }
        let held = frozen.keys.sorted().flatMap { frozen[$0]! }
        Ink.draw(held + controller.marks(on: displayID) + (live.map { [$0] } ?? []), in: ctx)
    }

    // MARK: Drawing

    override func mouseDown(with event: NSEvent) {
        guard let controller else { return }
        controller.endAllEditing(restoreFocus: false)
        let p = convert(event.locationInWindow, from: nil)
        switch controller.effectiveTool {
        case .pen: live = .stroke([p], controller.swatch)
        case .arrow: live = .arrow(from: p, to: p, controller.swatch)
        case .text: beginEditing(at: p, swatch: controller.swatch)
        case .frame: beginFrameDrag(at: p)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if frameDrag != nil { return dragFrame(to: p) }
        // Redraw only around the change: a full-screen redraw per mouse event is slow on big displays.
        let pad = Ink.lineWidth + 8
        switch live {
        case .stroke(var points, let swatch)?:
            guard let last = points.last, hypot(last.x - p.x, last.y - p.y) >= 1.5 else { return }
            points.append(p)
            live = .stroke(points, swatch)
            let recent = points.suffix(4)
            let xs = recent.map(\.x), ys = recent.map(\.y)
            setNeedsDisplay(CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -pad, dy: -pad))
        case let .arrow(from, to, swatch)?:
            live = .arrow(from: from, to: p, swatch)
            let headroom = pad + 30
            for end in [to, p] {
                setNeedsDisplay(CGRect(x: min(from.x, end.x), y: min(from.y, end.y), width: abs(end.x - from.x), height: abs(end.y - from.y)).insetBy(dx: -headroom, dy: -headroom))
            }
        default: return
        }
    }

    override func mouseUp(with event: NSEvent) {
        if frameDrag != nil { return endFrameDrag() }
        finishLive()
        if !isEditing { releaseKey() }
    }

    /// Ordering the key panel out and back in should hand the keyboard back to the app underneath (not tested on a real screen yet).
    private func releaseKey() {
        guard let window, window.isKeyWindow else { return }
        window.orderOut(nil)
        window.orderFrontRegardless()
    }

    /// Lands the mark being drawn (also called when fn is released mid-stroke).
    func finishLive() {
        defer { live = nil; needsDisplay = true }
        guard let mark = live else { return }
        if case let .arrow(from, to, _) = mark, hypot(to.x - from.x, to.y - from.y) < 8 { return }
        controller?.add(mark, on: displayID)
    }

    // MARK: Frame

    /// Handles and moving only while the Frame tool is armed; otherwise the frame is just a guide.
    func setFrameEditing(_ on: Bool) {
        frameEditing = on
        layoutFrame(frameRect, dashed: false)
    }

    func showFrame(_ rect: CGRect?) {
        frameRect = rect
        layoutFrame(rect, dashed: false, animated: true)
    }

    private func beginFrameDrag(at p: CGPoint) {
        guard let r = frameRect else { frameDrag = .new(anchor: p); return }
        let corners = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
        if let i = corners.firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) < 16 }) {
            frameDrag = .resize(anchor: corners[(i + 2) % 4])
        } else if r.contains(p) {
            frameDrag = .move(from: p, start: r)
        } else {
            frameDrag = .new(anchor: p)
        }
    }

    private func dragFrame(to p: CGPoint) {
        switch frameDrag {
        case .new(let anchor)?, .resize(let anchor)?: dragRect = Framing.rect(from: anchor, to: p, in: bounds)
        case let .move(from, start)?: dragRect = Framing.moved(start, by: CGVector(dx: p.x - from.x, dy: p.y - from.y), in: bounds)
        case nil: return
        }
        if case .new? = frameDrag, dragRect == nil { return }
        layoutFrame(dragRect ?? frameRect, dashed: true)
    }

    private func endFrameDrag() {
        defer { frameDrag = nil; dragRect = nil }
        // A click that drew nothing keeps the frame you had.
        guard let rect = dragRect else { return layoutFrame(frameRect, dashed: false) }
        controller?.setFrame(rect, on: displayID)
    }

    private func layoutFrame(_ rect: CGRect?, dashed: Bool, animated: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.18)
        let shown: Float = rect == nil ? 0 : 1
        dim.opacity = shown
        border.opacity = shown
        if let rect {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(rect)
            dim.path = path
            border.path = CGPath(rect: rect, transform: nil)
            border.lineDashPattern = dashed ? [6, 4] : nil
            let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
            for (h, c) in zip(handles, corners) { h.position = c }
            let scale = window?.backingScaleFactor ?? 2
            sizeLabel.string = "\(Int(rect.width * scale)) × \(Int(rect.height * scale))"
            let label = CGSize(width: 96, height: 20)
            // Under the frame, or inside it when the frame touches the bottom of the screen.
            let y = rect.minY - label.height - 8 >= 0 ? rect.minY - label.height - 8 : rect.minY + 8
            sizeLabel.frame = CGRect(x: rect.midX - label.width / 2, y: y, width: label.width, height: label.height)
        }
        for h in handles { h.opacity = rect != nil && frameEditing ? 1 : 0 }
        sizeLabel.opacity = rect != nil && (dashed || frameEditing) ? 1 : 0
        CATransaction.commit()
    }

    // MARK: Text notes

    private func beginEditing(at point: CGPoint, swatch: Swatch) {
        let pill = NSView()
        pill.wantsLayer = true
        pill.layer?.backgroundColor = swatch.cgColor
        let field = NSTextField()
        field.font = Ink.textFont
        field.textColor = NSColor(cgColor: swatch.onColor)
        field.drawsBackground = false
        field.isBordered = false
        field.focusRingType = .none
        field.placeholderAttributedString = NSAttributedString(string: "Type a note", attributes: [
            .font: Ink.textFont, .foregroundColor: NSColor(cgColor: swatch.onColor)!.withAlphaComponent(0.55),
        ])
        field.cell?.usesSingleLineMode = true
        (field.cell as? NSTextFieldCell)?.isScrollable = true
        field.delegate = self
        pill.addSubview(field)
        addSubview(pill)
        editor = field
        editorPill = pill
        editorSwatch = swatch
        editorOrigin = point
        resizeEditor()
        window?.makeKey()
        window?.makeFirstResponder(field)
    }

    /// The pill matches the sticker it becomes, so pressing Return changes nothing on screen.
    private func resizeEditor() {
        guard let field = editor, let pill = editorPill else { return }
        let rect = Ink.textRect(field.stringValue.isEmpty ? "Type a note" : field.stringValue, at: editorOrigin)
        pill.frame = rect.integral
        pill.layer?.cornerRadius = rect.height / 2
        // NSTextField adds ~2pt of its own inset around the text.
        field.frame = NSRect(x: 9, y: 4, width: rect.width - 18 + 12, height: rect.height - 8)
    }

    func controlTextDidChange(_ obj: Notification) { resizeEditor() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(insertNewline(_:)) { endEditing(commit: true, restoreFocus: true); controller?.noteEnded(); return true }
        if selector == #selector(cancelOperation(_:)) { endEditing(commit: false, restoreFocus: true); controller?.noteEnded(); return true }
        return false
    }

    /// `restoreFocus`: hand the keyboard back to the app you were typing over. Not when you just clicked another app.
    func endEditing(commit: Bool, restoreFocus: Bool) {
        guard let field = editor, let controller else { return }
        editor = nil
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        editorPill?.removeFromSuperview()
        editorPill = nil
        if commit, !text.isEmpty {
            controller.add(.text(text, at: editorOrigin, editorSwatch), on: displayID)
        }
        needsDisplay = true
        if restoreFocus { releaseKey() }
    }

    var isEditing: Bool { editor != nil }

    // MARK: The shot flies into the HUD

    /// `start`: where the shot is on screen now (the frame, or the whole display).
    func fly(_ image: CGImage, from start: CGRect, to target: CGRect?, reduceMotion: Bool) {
        let shot = CALayer()
        shot.contents = image
        shot.contentsGravity = .resize
        shot.frame = start
        shot.masksToBounds = true
        shot.borderColor = CGColor(gray: 1, alpha: 0.9)
        layer?.addSublayer(shot)

        let end = target ?? CGRect(x: bounds.midX - 40, y: 40, width: 80, height: 50)
        let duration = reduceMotion ? 0.25 : 0.62
        CATransaction.begin()
        CATransaction.setCompletionBlock { shot.removeFromSuperlayer() }
        if reduceMotion {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = duration
            shot.add(fade, forKey: "fade")
            shot.opacity = 0
        } else {
            let curve = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            func anim(_ key: String, _ from: Any, _ to: Any) -> CABasicAnimation {
                let a = CABasicAnimation(keyPath: key)
                a.fromValue = from
                a.toValue = to
                a.duration = duration
                a.timingFunction = curve
                return a
            }
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0]
            fade.keyTimes = [0, 0.78, 1]
            fade.duration = duration
            let group = CAAnimationGroup()
            group.animations = [
                anim("position", CGPoint(x: start.midX, y: start.midY), CGPoint(x: end.midX, y: end.midY)),
                anim("bounds", CGRect(origin: .zero, size: start.size), CGRect(origin: .zero, size: end.size)),
                anim("cornerRadius", 0, 5),
                anim("borderWidth", 0, 1.5),
                fade,
            ]
            group.duration = duration
            shot.add(group, forKey: "fly")
            shot.frame = end
            shot.cornerRadius = 5
            shot.opacity = 0
        }
        CATransaction.commit()
    }
}
