import AppKit
import XCTest
@testable import FidbackCore

final class FidbackCoreTests: XCTestCase {
    /// A flat grey "screen" at 2x, like a Retina capture.
    func background(points: CGSize, scale: Int = 2) -> CGImage {
        let w = Int(points.width) * scale, h = Int(points.height) * scale
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    /// RGBA of a pixel, with (x, y) in image pixels from the top-left.
    func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let rep = NSBitmapImageRep(cgImage: image)
        let c = rep.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
        return (UInt8(c.redComponent * 255), UInt8(c.greenComponent * 255), UInt8(c.blueComponent * 255))
    }

    func testCompositeDrawsInkAtPixelResolutionAndRightPlace() {
        let size = CGSize(width: 200, height: 100)
        // Horizontal red stroke 20pt above the bottom edge.
        let marks: [Mark] = [.stroke([CGPoint(x: 20, y: 20), CGPoint(x: 100, y: 20), CGPoint(x: 180, y: 20)], .red)]
        let out = Ink.composite(background: background(points: size), pointSize: size, marks: marks)!

        XCTAssertEqual(out.width, 400)
        XCTAssertEqual(out.height, 200)
        // 20pt from the bottom at 2x = row 200 - 40 = 160 from the top.
        let ink = pixel(out, 200, 160)
        XCTAssertGreaterThan(ink.r, 200)
        XCTAssertLessThan(ink.g, 120)
        // Far from the stroke the screen is untouched grey.
        let bg = pixel(out, 200, 20)
        let corner = pixel(out, 0, 0)
        XCTAssertEqual(Int(bg.r), Int(bg.g), accuracy: 2)
        XCTAssertEqual(Int(bg.r), Int(corner.r), accuracy: 2)
    }

    func testTextStickerIsFilledWithItsSwatch() {
        let size = CGSize(width: 300, height: 100)
        let marks: [Mark] = [.text("Too much padding", at: CGPoint(x: 20, y: 50), .blue)]
        let out = Ink.composite(background: background(points: size), pointSize: size, marks: marks)!
        let rect = Ink.textRect("Too much padding", at: CGPoint(x: 20, y: 50))
        // A point inside the pill's left padding (no glyphs there).
        let p = pixel(out, Int((rect.minX + 4) * 2), Int((100 - rect.midY) * 2))
        XCTAssertGreaterThan(p.b, 200)
        XCTAssertLessThan(p.r, 100)
    }

    func testArrowHeadSitsAtTheTip() {
        let size = CGSize(width: 200, height: 100)
        let marks: [Mark] = [.arrow(from: CGPoint(x: 20, y: 50), to: CGPoint(x: 180, y: 50), .red)]
        let out = Ink.composite(background: background(points: size), pointSize: size, marks: marks)!
        // Inside the head, above the shaft's half-width: only the head covers it.
        let head = pixel(out, 172 * 2, (100 - 54) * 2)
        XCTAssertGreaterThan(head.r, 200)
        // Clear of the shaft near the tail: background.
        let tail = pixel(out, 40 * 2, (100 - 60) * 2)
        XCTAssertEqual(Int(tail.r), Int(pixel(out, 0, 0).r), accuracy: 2)
    }

    func testSmoothPathPassesThroughEndpoints() {
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 0), CGPoint(x: 30, y: 10)]
        let path = Ink.smoothPath(pts)
        XCTAssertEqual(path.currentPoint, CGPoint(x: 30, y: 10))
        XCTAssertTrue(path.boundingBoxOfPath.contains(CGPoint(x: 15, y: 4)))
    }

    func testPNGRoundTrip() {
        let img = background(points: CGSize(width: 10, height: 10))
        let data = Shots.png(img)!
        XCTAssertEqual(NSBitmapImageRep(data: data)?.pixelsWide, 20)
    }

    func testCopyPutsOneFileItemPerShot() throws {
        let pb = NSPasteboard(name: NSPasteboard.Name("fidback-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let urls = try (1...3).map { i -> URL in
            let u = dir.appendingPathComponent("fidback-\(i).png")
            try Shots.png(background(points: CGSize(width: 4, height: 4)))!.write(to: u)
            return u
        }
        XCTAssertTrue(Shots.copy(urls, to: pb))
        let items = pb.pasteboardItems ?? []
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items.compactMap { $0.string(forType: .fileURL) }.compactMap(URL.init(string:)), urls)
    }

    func testFnKeyActionMapping() {
        XCTAssertEqual(FnKeyAction(usageType: 0), .nothing)
        XCTAssertEqual(FnKeyAction(usageType: 2), .emoji)
        XCTAssertEqual(FnKeyAction(usageType: 3), .dictation)
        XCTAssertEqual(FnKeyAction(usageType: nil), .unknown)
    }
}

final class ThumbnailTests: XCTestCase {
    func testThumbnailKeepsAspectAndCapsLongSide() {
        let ctx = CGContext(data: nil, width: 2880, height: 1800, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let t = Shots.thumbnail(ctx.makeImage()!, maxPixels: 480)!
        XCTAssertEqual(t.width, 480)
        XCTAssertEqual(t.height, 300)
    }
}

final class SessionFolderTests: XCTestCase {
    func testSameSecondSessionsGetSeparateFolders() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: parent) }
        let now = Date()
        let a = try Shots.newSessionFolder(now: now, parent: parent)
        let b = try Shots.newSessionFolder(now: now, parent: parent)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(b.lastPathComponent.hasSuffix("(2)"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path))
    }
}
