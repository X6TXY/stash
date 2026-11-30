import AppKit
import Common

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var store: Store!
    private var panel: PanelController!
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var openItem: NSMenuItem!
    private var pauseItem: NSMenuItem!
    private var loginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--selftest"), CommandLine.arguments.count > i + 1 {
            selfTest(outDir: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            return
        }

        store = Store()
        panel = PanelController(store: store)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuIcon.stash
        statusItem.button?.setAccessibilityLabel("Stash")

        menu = NSMenu()
        menu.delegate = self
        openItem = menu.addItem(withTitle: "Open Stash", action: #selector(toggle), keyEquivalent: "")
        openItem.target = self
        menu.addItem(.separator())
        pauseItem = menu.addItem(withTitle: "Pause Capturing", action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(withTitle: "Clear History (keeps pinned)", action: #selector(clear), keyEquivalent: "").target = self
        menu.addItem(.separator())
        loginItem = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        loginItem.target = self
        menu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Stash", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        // A click on the icon opens the clipboard right away; the menu lives on right-click (or ⌥-click).
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // ⇧⌘V
        Shortcuts.shared.register(id: "open", title: "Open Stash",
                                  default: Shortcut(keyCode: 9, modifiers: HotKey.cmd | HotKey.shift)) { [weak self] in
            self?.panel.toggle()
        }

        // Needed only for auto-paste into the previous app; without it clips are just copied.
        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        loginItem.state = LaunchAtLogin.isEnabled ? .on : .off
        Shortcuts.shared.shortcut("open")?.apply(to: openItem)
    }

    @objc private func settings() { SettingsWindow.show(title: "Stash Settings") }

    @objc private func toggle() { panel.toggle() }

    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.option) == true || event?.modifierFlags.contains(.control) == true {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            panel.toggle()
        }
    }

    @objc private func togglePause() {
        store.paused.toggle()
        pauseItem.title = store.paused ? "Resume Capturing" : "Pause Capturing"
        statusItem.button?.appearsDisabled = store.paused
    }

    @objc private func clear() {
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "Pinned items are kept."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { store.clearUnpinned() }
    }

    @objc private func toggleLogin() { LaunchAtLogin.toggle() }

    /// Renders the panel with sample data into PNGs (no hotkeys, no clipboard monitoring).
    private func selfTest(outDir: URL) {
        let dir = outDir.appendingPathComponent("store")
        try? FileManager.default.removeItem(at: dir)
        store = Store(dir: dir, monitor: false)
        let samples: [Clip] = [
            Clip(kind: .text, text: "func hello() {\n    print(\"Hello, Stash\")\n}\n\n// second paragraph of a longer snippet", appName: "Xcode", bundleID: "com.apple.dt.Xcode", pinned: true),
            Clip(kind: .link, text: "https://example.com/some/long/path?with=query", appName: "Safari", bundleID: "com.apple.Safari"),
            Clip(kind: .color, text: "#FF8800", appName: "Finder", bundleID: "com.apple.finder"),
            Clip(kind: .file, files: ["/System/Library/CoreServices/Finder.app", "/etc/hosts"], appName: "Finder", bundleID: "com.apple.finder"),
            Clip(kind: .text, text: "Просто текст на русском, чтобы проверить перенос строк и обрезку длинного содержимого в карточке.", appName: "Notes", bundleID: "com.apple.Notes"),
        ]
        samples.reversed().forEach(store.insert)
        store.addBoard("Work")
        store.setBoard("Work", for: store.clips[1])
        try? MenuIcon.preview(MenuIcon.stash)?.write(to: outDir.appendingPathComponent("menu-stash.png"))
        panel = PanelController(store: store)
        panel.show()
        panel.debugSelect(1, multi: [2, 4])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            try? self.panel.snapshot()?.write(to: outDir.appendingPathComponent("stash-panel.png"))
            self.panel.openPreview()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                try? self.panel.previewSnapshot()?.write(to: outDir.appendingPathComponent("stash-preview.png"))
                exit(0)
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
