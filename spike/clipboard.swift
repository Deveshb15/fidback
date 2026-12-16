// Phase 0 spike: which apps accept several images from one paste?
// Usage: swift spike/clipboard.swift <files|files+png|png|stitched>
import AppKit

let modes = ["files", "files+png", "png", "stitched"]
let mode = CommandLine.arguments.dropFirst().first ?? "files"
guard modes.contains(mode) else {
    print("mode must be one of: \(modes.joined(separator: ", "))")
    exit(2)
}

let outDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("out")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func png(width: Int, height: Int, draw: (NSRect) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(NSRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let colors: [NSColor] = [.systemBlue, .systemPink]
let shots: [Data] = colors.enumerated().map { i, color in
    png(width: 800, height: 450) { r in
        color.setFill(); r.fill()
        ("SHOT \(i + 1)" as NSString).draw(at: NSPoint(x: 60, y: 160), withAttributes: [
            .font: NSFont.boldSystemFont(ofSize: 140), .foregroundColor: NSColor.white,
        ])
    }
}
let urls = try shots.enumerated().map { i, data in
    let url = outDir.appendingPathComponent("shot-\(i + 1).png")
    try data.write(to: url)
    return url
}

let pb = NSPasteboard.general
pb.clearContents()
let ok: Bool
switch mode {
case "files", "files+png":
    // ponytail: writeObjects(urls as [NSURL]) wrote 0 items in testing here, so set the type by hand.
    ok = pb.writeObjects(zip(urls, shots).map { url, data in
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if mode == "files+png" { item.setData(data, forType: .png) }
        return item
    })
default:
    let images = mode == "stitched"
        ? [png(width: 800, height: 450 * shots.count) { _ in
            // AppKit's origin is bottom-left, so shot 1 goes on top.
            for (i, data) in shots.enumerated() {
                NSImage(data: data)!.draw(in: NSRect(x: 0, y: 450 * (shots.count - 1 - i), width: 800, height: 450))
            }
        }]
        : shots
    ok = pb.writeObjects(images.map { data in
        let item = NSPasteboardItem()
        item.setData(data, forType: .png)
        return item
    })
}
guard ok else { print("pasteboard write failed"); exit(1) }

// Read back what is actually on the clipboard now.
let items = pb.pasteboardItems ?? []
print("mode \(mode): \(items.count) item(s) on clipboard")
for (i, item) in items.enumerated() {
    print("  item \(i + 1): \(item.types.map(\.rawValue).joined(separator: ", "))")
}
