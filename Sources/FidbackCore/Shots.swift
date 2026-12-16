import AppKit
import UniformTypeIdentifiers

public enum Shots {
    public static var root: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Fidback")
    }

    /// A new, empty folder. Two sessions in the same second get "… (2)": sharing one would overwrite shots.
    public static func newSessionFolder(now: Date = Date(), parent: URL = root) throws -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = f.string(from: now)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        var n = 1
        while true {
            let url = parent.appendingPathComponent(n == 1 ? base : "\(base) (\(n))")
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
                return url
            } catch CocoaError.fileWriteFileExists {
                n += 1
            }
        }
    }

    /// Deletes sessions older than `days`. Only folders Fidback named (a session date) are touched.
    public static func prune(olderThan days: Int = 30, now: Date = Date(), parent: URL = root) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: parent.path)) ?? [] {
            // "2026-12-16 at 15.42.10" or "… (2)": the date is the first 22 characters.
            guard let date = f.date(from: String(name.prefix(22))), date < cutoff else { continue }
            try? fm.removeItem(at: parent.appendingPathComponent(name))
        }
    }

    public static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// A small copy for the HUD stack and the toast, so a session doesn't hold full-resolution images.
    public static func thumbnail(_ image: CGImage, maxPixels: Int) -> CGImage? {
        let scale = min(1, CGFloat(maxPixels) / CGFloat(max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * scale)), h = max(1, Int(CGFloat(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// One pasteboard item per file, the way Finder copies files. 2026-12-16 spike: one paste gave every image
    /// in T3 Code (seen) and, as the owner reported, in Slack, Linear, GitHub, AI chats, iMessage and Notion.
    @discardableResult
    public static func copy(_ files: [URL], to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        // writeObjects([NSURL]) wrote 0 items in the spike (cause not found, possibly the agent's sandbox);
        // these hand-built items are the format the paste test verified.
        return pasteboard.writeObjects(files.map { url in
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            return item
        })
    }
}

/// What macOS does when the fn / globe key is pressed on its own (System Settings → Keyboard → "Press 🌐 key to").
public enum FnKeyAction: Equatable {
    case nothing, changeInputSource, emoji, dictation, unknown

    /// `AppleFnUsageType` in the `com.apple.HIToolbox` domain.
    public init(usageType: Int?) {
        switch usageType {
        case 0: self = .nothing
        case 1: self = .changeInputSource
        case 2: self = .emoji
        case 3: self = .dictation
        default: self = .unknown
        }
    }

    public static var current: FnKeyAction {
        FnKeyAction(usageType: UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int)
    }

    public var label: String {
        switch self {
        case .nothing: "Do Nothing"
        case .changeInputSource: "Change Input Source"
        case .emoji: "Show Emoji & Symbols"
        case .dictation: "Start Dictation"
        case .unknown: "the system default"
        }
    }
}
