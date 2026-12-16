import AppKit
import Carbon.HIToolbox
import FidbackCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private let controller = Controller.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.global(qos: .utility).async { Shots.prune() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        setIcon(active: false)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        hotKey = HotKey(keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey) { [weak self] in self?.controller.toggle() }
        if hotKey == nil { NSLog("Fidback: ⇧⌘2 is taken by another app") }
        controller.onActiveChange = { [weak self] active in self?.setIcon(active: active) }

        if !UserDefaults.standard.bool(forKey: "onboarded") || !CGPreflightScreenCaptureAccess() { Onboarding.show() }
    }

    private func setIcon(active: Bool) {
        let image = NSImage(systemSymbolName: active ? "scribble.variable" : "scribble", accessibilityDescription: "Fidback")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.contentTintColor = active ? NSColor(red: 0.898, green: 0.325, blue: 0.239, alpha: 1) : nil
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let session = menu.addItem(withTitle: controller.active ? "Copy Shots and Finish" : "Start Feedback", action: #selector(toggle), keyEquivalent: "2")
        session.keyEquivalentModifierMask = [.command, .shift]
        if hotKey == nil {
            menu.addItem(withTitle: "⇧⌘2 is used by another app", action: nil, keyEquivalent: "").isEnabled = false
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Shots Folder", action: #selector(openFolder), keyEquivalent: "")
        menu.addItem(withTitle: "Welcome Guide", action: #selector(welcome), keyEquivalent: "")
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Fidback", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
    }

    @objc private func toggle() { controller.toggle() }
    @objc private func welcome() { Onboarding.show() }

    @objc private func openFolder() {
        try? FileManager.default.createDirectory(at: Shots.root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Shots.root)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            controller.toast.showError("Couldn't change Open at Login", detail: error.localizedDescription)
        }
    }
}

if let i = CommandLine.arguments.firstIndex(of: "--render-ui"), i + 1 < CommandLine.arguments.count {
    MainActor.assumeIsolated { RenderUI.run(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
