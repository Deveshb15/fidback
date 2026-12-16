import AppKit
import ScreenCaptureKit

enum Capture {
    /// Every display as it looks right now, without Fidback's own windows (ink is composited later, at full resolution).
    /// Empty when Screen Recording is not allowed.
    static func displays() async -> [CGDirectDisplayID: CGImage] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            NSLog("Fidback: screen capture is not allowed")
            return [:]
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        var shots: [CGDirectDisplayID: CGImage] = [:]
        // One display failing (a Sidecar or AirPlay screen) must not cost the others their shots.
        for display in content.displays {
            let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            config.captureResolution = .best
            do {
                shots[display.displayID] = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            } catch {
                NSLog("Fidback: capturing display \(display.displayID) failed: \(error.localizedDescription)")
            }
        }
        return shots
    }
}
