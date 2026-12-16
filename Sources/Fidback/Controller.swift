import AppKit
import Carbon.HIToolbox
import FidbackCore

/// One feedback session: hold fn to draw, every view you leave becomes a shot, the shortcut copies them all.
///
/// When a shot is taken:
/// 1. fn goes down on a fresh view → capture every display now (without our windows). That's the background.
/// 2. The screen is about to change (scroll, click, app or Space switch) → composite ink over that background,
///    save the PNG, clear the ink. Capturing at the change itself would be too late: the app is already moving.
/// 3. The shortcut → same as 2 for what's left, then copy every shot.
@MainActor
final class Controller {
    static let shared = Controller()

    private(set) var active = false
    var onActiveChange: ((Bool) -> Void)?

    /// Picking Text or Frame arms it: the next click places a note or starts a frame, no fn needed
    /// (clicking through would end the view).
    var tool: Tool = .pen {
        didSet {
            hud.model.tool = tool
            guard active, tool != oldValue else { return }
            if tool == .text { beginView() }
            updateCapture()
        }
    }
    /// The app you were marking up. Focus coming back to it (after a text note) is not a screen change.
    private var viewApp: pid_t?
    var swatch: Swatch = .red { didSet { hud.model.swatch = swatch } }
    var effectiveTool: Tool { tool != .frame && CGEventSource.flagsState(.combinedSessionState).contains(.maskShift) ? .arrow : tool }
    private var armed: Bool { tool == .text || tool == .frame }
    /// The part of one display shots keep. Stays across views until cleared.
    private(set) var framing: (display: CGDirectDisplayID, rect: CGRect)?

    private var sheet = Sheet<CGDirectDisplayID>()
    private var overlays: [OverlayPanel] = []
    private var background: Task<[CGDirectDisplayID: CGImage], Never>?
    private var shots: [URL] = []
    private var thumbs: [NSImage] = []
    private var folder: URL?
    private var chain: Task<Void, Never>?
    private var commits = 0
    /// The last session's cleanup is still running; a new one must wait or it would be torn down with it.
    private var closing = false
    private var fnDown = false
    private var ticker: Timer?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var undoKey: HotKey?

    let hud = HUDController()
    let toast = ToastController()

    private init() {
        hud.model.onTool = { [weak self] in self?.tool = $0 }
        hud.model.onSwatch = { [weak self] in self?.swatch = $0 }
        hud.model.onUndo = { [weak self] in self?.undo() }
        hud.model.onCopy = { [weak self] in self?.finish() }
        hud.model.onDiscard = { [weak self] in self?.discard() }
        hud.model.onClearFrame = { [weak self] in self?.clearFrame() }
    }

    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func marks(on display: CGDirectDisplayID) -> [Mark] { sheet.marks(on: display) }

    func add(_ mark: Mark, on display: CGDirectDisplayID) {
        sheet.add(mark, on: display)
        hud.model.hasInk = true
        overlay(display)?.ink.needsDisplay = true
    }

    func undo() {
        guard let display = sheet.undo() else { return }
        hud.model.hasInk = !sheet.isEmpty
        overlay(display)?.ink.needsDisplay = true
    }

    /// A frame was drawn or adjusted: it replaces any other, and the pen comes back so clicks reach your app.
    func setFrame(_ rect: CGRect, on display: CGDirectDisplayID) {
        framing = (display, rect)
        for o in overlays { o.ink.showFrame(o.displayID == display ? rect : nil) }
        hud.model.hasFrame = true
        if tool == .frame { tool = .pen }
    }

    func clearFrame() {
        framing = nil
        overlays.forEach { $0.ink.showFrame(nil) }
        hud.model.hasFrame = false
    }

    private func overlay(_ display: CGDirectDisplayID) -> OverlayPanel? {
        overlays.first { $0.displayID == display }
    }

    // MARK: Session

    func toggle() { active ? finish() : start() }

    func start() {
        guard !active, !closing else { return }
        guard CGPreflightScreenCaptureAccess() else {
            Onboarding.show()
            return
        }
        do { folder = try Shots.newSessionFolder() } catch {
            toast.showError("Couldn't make a folder for shots", detail: error.localizedDescription)
            return
        }
        active = true
        sheet = Sheet()
        shots = []
        thumbs = []
        background = nil
        framing = nil
        fnDown = false
        tool = .pen

        buildOverlays()
        hud.model.reset(tool: tool, swatch: swatch)
        hud.show(on: .withMouse)

        let ticker = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker

        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] event in
            if event.type == .scrollWheel, event.scrollingDeltaX == 0, event.scrollingDeltaY == 0 { return }
            MainActor.assumeIsolated { self?.screenWillChange() }
        }) { monitors.append(m) }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        })
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                // Fidback itself coming forward (the welcome window) is not a screen change.
                if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    let pid = app.processIdentifier
                    if pid == ProcessInfo.processInfo.processIdentifier { return }
                    if MainActor.assumeIsolated({ pid == self?.viewApp }) { return }
                }
                MainActor.assumeIsolated { self?.screenWillChange() }
            })
        }
        undoKey = HotKey(keyCode: kVK_ANSI_Z, modifiers: cmdKey | optionKey) { [weak self] in self?.undo() }
        onActiveChange?(true)
    }

    private func buildOverlays() {
        overlays = NSScreen.screens.map { OverlayPanel(screen: $0, controller: self) }
        overlays.forEach { $0.orderFrontRegardless() }
    }

    /// A display was added, removed or resized: save the view on the old layout, then rebuild for the new one.
    private func screensChanged() {
        // Not tested whether this fires without a real layout change; if it does, the view should not end for it.
        let layout = NSScreen.screens.map { "\($0.displayID) \($0.frame)" }
        guard active, layout != overlays.map({ "\($0.displayID) \($0.frame)" }) else { return }
        endAllEditing(restoreFocus: false)
        if !sheet.isEmpty, background != nil { commitView() }
        clearFrame()  // drawn on the old layout
        sheet = Sheet()  // ink with no capture can't be placed on the new layout
        hud.model.hasInk = false
        background = nil
        let old = overlays
        let pending = chain
        buildOverlays()
        updateCapture()
        hud.show(on: .withMouse)
        Task { @MainActor in
            await pending?.value
            try? await Task.sleep(for: .milliseconds(700))  // let the last shot finish flying
            old.forEach { $0.orderOut(nil) }
        }
    }

    private func tick() {
        let fn = CGEventSource.flagsState(.combinedSessionState).contains(.maskSecondaryFn)
        guard fn != fnDown else { return }
        fnDown = fn
        fn ? fnPressed() : fnReleased()
    }

    private func fnPressed() {
        beginView()
        updateCapture()
    }

    private func fnReleased() {
        overlays.forEach { $0.ink.finishLive() }
        updateCapture()
    }

    /// Recapture whenever you start marking up: keyboard scrolling, typing and video change the screen without telling us.
    private func beginView() {
        background = Task { await Capture.displays() }
        viewApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    /// The overlay catches the mouse while fn is held or Text/Frame is armed; otherwise clicks go to your app.
    private func updateCapture() {
        let on = fnDown || armed
        for o in overlays {
            o.setCapturing(on)
            o.ink.setDrawing(on, swatch: swatch)
            o.ink.setFrameEditing(tool == .frame)
        }
        hud.model.drawing = on
    }

    /// A note was finished with Return or Esc: back to the pen, so clicks reach your app again.
    func noteEnded() {
        if tool == .text { tool = .pen }
    }

    func endAllEditing(restoreFocus: Bool) {
        overlays.forEach { $0.ink.endEditing(commit: true, restoreFocus: restoreFocus) }
    }

    private func screenWillChange() {
        tick()  // the 60 Hz poll can be a frame behind a fast release-and-click
        guard active, !fnDown else { return }
        endAllEditing(restoreFocus: false)
        if armed { tool = .pen }
        if sheet.isEmpty {
            background = nil
        } else if background != nil {
            commitView()
        }
        // else: a capture already failed for this ink; keep it on screen rather than commit it onto nothing.
    }

    /// Turns the ink on screen into shots. Runs in order, so shot numbers follow what you did.
    private func commitView() {
        let backgroundTask = background
        let id = commits
        commits += 1
        // Each commit keeps its own ink, so a quick second scroll can't mix two views.
        let inkByDisplay = sheet.take()
        // These overlays, not whatever exists when the task runs: a display change may rebuild them meanwhile.
        let targets = overlays
        let crop = framing
        background = nil
        hud.model.hasInk = false
        hud.model.pending += inkByDisplay.count
        for o in targets { o.ink.frozen[id] = inkByDisplay[o.displayID] }

        let previous = chain
        chain = Task { @MainActor in
            await previous?.value
            let captured = await backgroundTask?.value ?? [:]
            for o in targets {
                guard let ink = inkByDisplay[o.displayID] else { continue }
                let area = crop?.display == o.displayID ? crop?.rect : nil
                guard let folder, let bg = captured[o.displayID],
                      let shot = Ink.composite(background: bg, pointSize: o.frame.size, marks: ink, crop: area) else {
                    // Never lose ink: put it back and say why.
                    sheet.restore(ink, on: o.displayID)
                    o.ink.frozen[id] = nil
                    hud.model.pending -= 1
                    hud.model.hasInk = true
                    toast.showError("Couldn't capture the screen", detail: "Check Screen Recording for Fidback in System Settings.")
                    continue
                }
                // Fly first: the ink shouldn't sit over the scrolled page while the PNG encodes.
                o.ink.frozen[id] = nil
                o.ink.fly(shot, from: area ?? o.ink.bounds, to: hud.stackRect(in: o), reduceMotion: reduceMotion)
                let name = "fidback-\(shots.count + 1).png"
                let saved = await Task.detached(priority: .userInitiated) { () -> URL? in
                    guard let data = Shots.png(shot) else { return nil }
                    // Fall back to the temp folder rather than lose the shot.
                    for dir in [folder, FileManager.default.temporaryDirectory] {
                        let url = dir.appendingPathComponent(name)
                        if (try? data.write(to: url)) != nil { return url }
                    }
                    return nil
                }.value
                guard let saved else {
                    hud.model.pending -= 1
                    toast.showError("Couldn't save a shot", detail: "The disk may be full.")
                    continue
                }
                shots.append(saved)
                let thumb = NSImage(cgImage: Shots.thumbnail(shot, maxPixels: 480) ?? shot, size: area?.size ?? o.frame.size)
                thumbs.append(thumb)
                // Let the shot land before the stack bumps.
                DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.42)) {
                    self.hud.model.add(thumb)
                }
            }
        }
    }

    func finish() { end(copying: true) }
    func discard() { end(copying: false) }

    private func end(copying: Bool) {
        guard active else { return }
        if fnDown {
            fnDown = false
            fnReleased()
        }
        endAllEditing(restoreFocus: true)
        if copying, !sheet.isEmpty {
            // A failed capture left ink without a background: try once more now.
            if background == nil { background = Task { await Capture.displays() } }
            commitView()
        }
        active = false
        closing = true
        ticker?.invalidate()
        ticker = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        undoKey = nil
        onActiveChange?(false)

        let pending = chain
        Task { @MainActor in
            await pending?.value
            // The last shot is still flying into the HUD.
            if copying, !shots.isEmpty, !reduceMotion { try? await Task.sleep(for: .milliseconds(520)) }
            overlays.forEach { $0.orderOut(nil) }
            overlays = []
            hud.hide()
            chain = nil
            let lostInk = copying && !sheet.isEmpty
            sheet = Sheet()
            if copying, !shots.isEmpty {
                Shots.copy(shots)
                toast.showCopied(thumbs: thumbs, files: shots)
            } else if lostInk {
                toast.showError("Couldn't capture your last view", detail: "Check Screen Recording for Fidback in System Settings.")
            }
            if !copying, let folder {
                try? FileManager.default.removeItem(at: folder)
            } else if let folder, (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
                try? FileManager.default.removeItem(at: folder)
            }
            closing = false
        }
    }
}
