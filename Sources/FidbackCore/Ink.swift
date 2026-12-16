import AppKit

public enum Tool: String, CaseIterable, Identifiable {
    case pen, arrow, text, frame
    public var id: String { rawValue }
}

public enum Swatch: String, CaseIterable, Identifiable {
    case red, yellow, blue
    public var id: String { rawValue }

    public var cgColor: CGColor {
        switch self {
        case .red: CGColor(srgbRed: 1.0, green: 0.30, blue: 0.24, alpha: 1)
        case .yellow: CGColor(srgbRed: 1.0, green: 0.80, blue: 0.16, alpha: 1)
        case .blue: CGColor(srgbRed: 0.18, green: 0.48, blue: 1.0, alpha: 1)
        }
    }

    /// Text on a filled sticker: yellow is too light for white text.
    public var onColor: CGColor {
        self == .yellow ? CGColor(srgbRed: 0.12, green: 0.10, blue: 0.05, alpha: 1) : CGColor(gray: 1, alpha: 1)
    }
}

/// One thing drawn on a display. Points are in that display's AppKit view space (points, origin bottom-left).
public enum Mark: Equatable {
    case stroke([CGPoint], Swatch)
    case arrow(from: CGPoint, to: CGPoint, Swatch)
    case text(String, at: CGPoint, Swatch)
}

public enum Ink {
    public static let lineWidth: CGFloat = 4.5
    public static let textFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 15, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 15) } ?? base
    }()
    static let textPadding = CGSize(width: 11, height: 6)

    /// Draws marks into a context whose user space is display points. Needs no current NSGraphicsContext.
    public static func draw(_ marks: [Mark], in ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for mark in marks { draw(mark, in: ctx) }
        NSGraphicsContext.restoreGraphicsState()
    }

    static func draw(_ mark: Mark, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // A soft drop shadow keeps ink readable on both light and dark apps.
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: CGColor(gray: 0, alpha: 0.35))
        // One shadow for the whole mark, so overlapping parts (arrow shaft and head, sticker and text) don't shade each other.
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(lineWidth)

        switch mark {
        case let .stroke(points, swatch):
            ctx.setStrokeColor(swatch.cgColor)
            ctx.setFillColor(swatch.cgColor)
            if points.count == 1, let p = points.first {
                let r = lineWidth / 2 + 0.5
                ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            } else {
                ctx.addPath(smoothPath(points))
                ctx.strokePath()
            }

        case let .arrow(from, to, swatch):
            ctx.setStrokeColor(swatch.cgColor)
            ctx.setFillColor(swatch.cgColor)
            let (shaft, head) = arrowPaths(from: from, to: to)
            ctx.addPath(shaft)
            ctx.strokePath()
            ctx.addPath(head)
            ctx.drawPath(using: .fillStroke)

        case let .text(string, origin, swatch):
            let rect = textRect(string, at: origin)
            ctx.setFillColor(swatch.cgColor)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil))
            ctx.fillPath()
            let attrs: [NSAttributedString.Key: Any] = [.font: textFont, .foregroundColor: NSColor(cgColor: swatch.onColor)!]
            (string as NSString).draw(at: CGPoint(x: rect.minX + textPadding.width, y: rect.minY + textPadding.height - 0.5), withAttributes: attrs)
        }
    }

    /// The sticker's frame: `origin` is its left edge, vertically centred.
    public static func textRect(_ string: String, at origin: CGPoint) -> CGRect {
        let size = (string as NSString).size(withAttributes: [.font: textFont])
        let h = ceil(size.height) + textPadding.height * 2
        return CGRect(x: origin.x, y: origin.y - h / 2, width: ceil(size.width) + textPadding.width * 2, height: h)
    }

    /// Quadratic curves through the midpoints of the input: smooth ink from jittery mouse samples.
    public static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            points.dropFirst().forEach { path.addLine(to: $0) }
            return path
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    static func arrowPaths(from a: CGPoint, to b: CGPoint) -> (CGPath, CGPath) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(hypot(dx, dy), 0.001)
        let ux = dx / length, uy = dy / length
        let headLength = min(28, max(15, length * 0.3))
        let spread: CGFloat = .pi / 6.5
        func wing(_ angle: CGFloat) -> CGPoint {
            let c = cos(angle), s = sin(angle)
            return CGPoint(x: b.x - headLength * (ux * c - uy * s), y: b.y - headLength * (uy * c + ux * s))
        }
        let shaft = CGMutablePath()
        shaft.move(to: a)
        shaft.addLine(to: CGPoint(x: b.x - ux * headLength * 0.7, y: b.y - uy * headLength * 0.7))
        let head = CGMutablePath()
        head.move(to: b)
        head.addLine(to: wing(spread))
        head.addLine(to: wing(-spread))
        head.closeSubpath()
        return (shaft, head)
    }

    /// The finished shot: the captured display with the ink drawn over it at full pixel resolution.
    /// `crop`: the framed part to keep, in the same display points as the marks. Nil keeps the whole display.
    public static func composite(background: CGImage, pointSize: CGSize, marks: [Mark], crop: CGRect? = nil) -> CGImage? {
        let w = background.width, h = background.height
        let space = background.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(background, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: CGFloat(w) / pointSize.width, y: CGFloat(h) / pointSize.height)
        draw(marks, in: ctx)
        let image = ctx.makeImage()
        guard let crop else { return image }
        let sx = CGFloat(w) / pointSize.width, sy = CGFloat(h) / pointSize.height
        // Marks are bottom-left origin; image pixels are top-left.
        let px = CGRect(x: crop.minX * sx, y: (pointSize.height - crop.maxY) * sy, width: crop.width * sx, height: crop.height * sy)
        return image?.cropping(to: px.integral)
    }
}

/// The part of a display that shots keep.
public enum Framing {
    public static let minSide: CGFloat = 24

    /// The rectangle between two drag points, kept on the display. Nil when it's too small to mean anything (a click).
    public static func rect(from a: CGPoint, to b: CGPoint, in bounds: CGRect) -> CGRect? {
        let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(bounds)
        guard !r.isNull, r.width >= minSide, r.height >= minSide else { return nil }
        return r
    }

    /// `rect` moved by a drag, stopped at the display's edges.
    public static func moved(_ rect: CGRect, by d: CGVector, in bounds: CGRect) -> CGRect {
        let x = min(max(rect.minX + d.dx, bounds.minX), bounds.maxX - rect.width)
        let y = min(max(rect.minY + d.dy, bounds.minY), bounds.maxY - rect.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: rect.size)
    }
}
