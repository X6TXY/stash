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
    private var historyMenu = NSMenu()
    private var ignoredMenu = NSMenu()
    private var mcpItem: NSMenuItem!
    private var stackItem: NSMenuItem!
    private var previewItem: NSMenuItem!
    private var stack: PasteStack!
    private var updateItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--selftest"), CommandLine.arguments.count > i + 1 {
            selfTest(outDir: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            return
        }
        if let i = CommandLine.arguments.firstIndex(of: "--demo"), CommandLine.arguments.count > i + 1 {
            selfTest(outDir: URL(fileURLWithPath: CommandLine.arguments[i + 1]), demo: true)
            return
        }

        store = Store()
        panel = PanelController(store: store)
        stack = PasteStack(store: store)
        stack.onChange = { [weak self] in self?.updateStackBadge() }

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
        stackItem = menu.addItem(withTitle: "Paste Stack", action: #selector(toggleStack), keyEquivalent: "")
        stackItem.target = self
        menu.addItem(withTitle: "Keep History", action: nil, keyEquivalent: "").submenu = historyMenu
        menu.addItem(withTitle: "Never Save From", action: nil, keyEquivalent: "").submenu = ignoredMenu
        previewItem = menu.addItem(withTitle: "Load Link Previews", action: #selector(togglePreviews), keyEquivalent: "")
        previewItem.target = self
        menu.addItem(.separator())
        mcpItem = menu.addItem(withTitle: "Share History with AI Tools (MCP)", action: #selector(toggleMCP), keyEquivalent: "")
        mcpItem.target = self
        menu.addItem(withTitle: "Copy MCP Setup Command", action: #selector(copyMCPCommand), keyEquivalent: "").target = self
        menu.addItem(.separator())
        loginItem = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        loginItem.target = self
        menu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        Updater.start(repo: "X6TXY/stash")
        updateItem = Updater.shared.menuItem()
        menu.addItem(updateItem)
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
        // ⌃⌘C turns the Paste Stack on/off, ⌃⌘V pastes its next item.
        Shortcuts.shared.register(id: "stack", title: "Paste Stack On/Off",
                                  default: Shortcut(keyCode: 8, modifiers: HotKey.cmd | HotKey.control)) { [weak self] in
            self?.stack.toggle()
        }
        Shortcuts.shared.register(id: "stackNext", title: "Paste Next from Stack",
                                  default: Shortcut(keyCode: 9, modifiers: HotKey.cmd | HotKey.control)) { [weak self] in
            self?.stack.pasteNext()
        }

        // Needed only for auto-paste into the previous app; without it clips are just copied.
        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        loginItem.state = LaunchAtLogin.isEnabled ? .on : .off
        mcpItem.state = MCPServer.isEnabled ? .on : .off
        stackItem.state = stack.active ? .on : .off
        stackItem.title = tr("Paste Stack") + (stack.active ? " (\(stack.items.count))" : "")
        Shortcuts.shared.shortcut("stack")?.apply(to: stackItem)
        previewItem.state = Store.linkPreviews ? .on : .off
        historyMenu.removeAllItems()
        for (days, title) in [(0, "Forever"), (365, "1 Year"), (30, "1 Month"), (7, "1 Week"), (1, "1 Day")] {
            let item = historyMenu.addItem(withTitle: title, action: #selector(setRetention(_:)), keyEquivalent: "")
            item.target = self
            item.tag = days
            item.state = store.retentionDays == days ? .on : .off
        }
        ignoredMenu.removeAllItems()
        let header = ignoredMenu.addItem(withTitle: "Click an app to save its copies again", action: nil, keyEquivalent: "")
        header.isEnabled = false
        for id in store.ignoredApps {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
            let item = ignoredMenu.addItem(withTitle: name, action: #selector(unignore(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            if let url {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
        }
        ignoredMenu.addItem(.separator())
        let tip = ignoredMenu.addItem(withTitle: "Add apps from a clip’s right-click menu", action: nil, keyEquivalent: "")
        tip.isEnabled = false
        Shortcuts.shared.shortcut("open")?.apply(to: openItem)
        Updater.shared.refresh(updateItem)
        localize(menu)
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

    @objc private func toggleStack() { stack.toggle() }

    @objc private func togglePreviews() { Store.linkPreviews.toggle() }

    /// The number of waiting Paste Stack items next to the menu-bar icon.
    private func updateStackBadge() {
        guard let button = statusItem.button else { return }
        if stack.active {
            statusItem.length = NSStatusItem.variableLength
            button.title = " \(stack.items.count)"
            button.imagePosition = .imageLeading
        } else {
            button.title = ""
            statusItem.length = NSStatusItem.squareLength
        }
    }

    @objc private func setRetention(_ sender: NSMenuItem) { store.retentionDays = sender.tag }

    @objc private func unignore(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { store.unignore(bundleID: id) }
    }

    @objc private func toggleMCP() {
        let on = !MCPServer.isEnabled
        UserDefaults.standard.set(on, forKey: MCPServer.enabledKey)
        if on { Toast.show("AI tools can read your clipboard history") }
    }

    @objc private func copyMCPCommand() {
        let bin = Bundle.main.executablePath ?? "/Applications/Stash.app/Contents/MacOS/Stash"
        let cmd = "claude mcp add stash -- \"\(bin)\" --mcp"
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(cmd, forType: .string)
        Toast.show(MCPServer.isEnabled ? "Command copied — run it in a terminal" : "Command copied — also turn on sharing")
    }

    /// Renders the panel with sample data into PNGs (no hotkeys, no clipboard monitoring).
    /// With `demo` it plays a scripted session and writes one PNG per step, for the launch video.
    private func selfTest(outDir: URL, demo: Bool = false) {
        let dir = outDir.appendingPathComponent("store")
        try? FileManager.default.removeItem(at: dir)
        store = Store(dir: dir, monitor: false)

        // A sample picture for the image clip.
        let picture = NSImage(size: NSSize(width: 800, height: 520), flipped: false) { rect in
            NSGradient(colors: [NSColor(srgbRed: 1.0, green: 0.62, blue: 0.30, alpha: 1), NSColor(srgbRed: 0.93, green: 0.25, blue: 0.48, alpha: 1),
                                NSColor(srgbRed: 0.35, green: 0.25, blue: 0.85, alpha: 1)])?.draw(in: rect, angle: -35)
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: 560, y: 330, width: 110, height: 110)).fill()
            let hills = NSBezierPath()
            hills.move(to: CGPoint(x: 0, y: 0)); hills.line(to: CGPoint(x: 0, y: 150))
            hills.curve(to: CGPoint(x: 800, y: 120), controlPoint1: CGPoint(x: 260, y: 330), controlPoint2: CGPoint(x: 520, y: 20))
            hills.line(to: CGPoint(x: 800, y: 0)); hills.close()
            NSColor(srgbRed: 0.16, green: 0.12, blue: 0.4, alpha: 0.85).setFill(); hills.fill()
            return true
        }
        if let tiff = picture.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("sample.png"))
        }

        var samples: [Clip] = [
            Clip(kind: .text, text: "func greet(_ name: String) -> String {\n    \"Hello, \\(name)!\"\n}\n\nprint(greet(\"Stash\"))", appName: "Xcode", bundleID: "com.apple.dt.Xcode", pinned: true),
            Clip(kind: .link, text: "https://github.com/X6TXY/stash", appName: "Safari", bundleID: "com.apple.Safari"),
            Clip(kind: .image, text: "1600×1040", imageFile: "sample.png", appName: "Preview", bundleID: "com.apple.Preview"),
            Clip(kind: .color, text: "#1D4FD8", appName: "Finder", bundleID: "com.apple.finder"),
            Clip(kind: .text, text: "Meeting notes\n\n• Ship the clipboard manager\n• Record the launch video\n• Write the README", appName: "Notes", bundleID: "com.apple.Notes"),
            Clip(kind: .file, files: ["/System/Library/CoreServices/Finder.app", "/etc/hosts"], appName: "Finder", bundleID: "com.apple.finder"),
            Clip(kind: .text, text: "Просто текст на русском, чтобы проверить перенос строк и обрезку длинного содержимого в карточке.", appName: "Notes", bundleID: "com.apple.Notes"),
        ]
        samples[4].rtf = Data([0])
        samples.reversed().forEach(store.insert)
        store.addBoard("Work")
        store.setBoard("Work", for: store.clips[1])
        store.setBoard("Work", for: store.clips[4])
        try? MenuIcon.preview(MenuIcon.stash)?.write(to: outDir.appendingPathComponent("menu-stash.png"))
        panel = PanelController(store: store)

        guard demo else {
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
            return
        }

        // Scripted session: each step changes the real UI, then it is photographed.
        panel.demoWidth = 1720
        panel.show()
        let p = panel!
        let steps: [(String, () -> Void)] = [
            ("browse-1", { p.debugSelect(0, multi: []) }),
            ("browse-2", { p.debugSelect(1, multi: []) }),
            ("browse-3", { p.debugSelect(2, multi: []) }),
            ("browse-4", { p.debugSelect(3, multi: []) }),
            ("browse-5", { p.debugSelect(4, multi: []) }),
            ("search-1", { p.debugSelect(0, multi: []); p.debugQuery("n") }),
            ("search-2", { p.debugQuery("no") }),
            ("search-3", { p.debugQuery("not") }),
            ("search-4", { p.debugQuery("notes") }),
            ("filter-1", { p.debugQuery(""); p.debugFilter(4) }),   // Images
            ("filter-2", { p.debugFilter(3) }),                     // Links
            ("filter-3", { p.debugFilter(6) }),                     // board "Work"
            ("filter-4", { p.debugFilter(1) }),                     // Pinned
            ("multi-1", { p.debugFilter(0); p.debugSelect(0, multi: []) }),
            ("multi-2", { p.debugSelect(1, multi: [0, 1]) }),
            ("multi-3", { p.debugSelect(4, multi: [0, 1, 4]) }),
            ("preview-0", { p.debugSelect(0, multi: []); p.openPreview() }),
        ]
        func run(_ i: Int) {
            guard i < steps.count else {
                try? p.previewSnapshot()?.write(to: outDir.appendingPathComponent("preview-1.png"))
                p.closePreview()
                p.debugSelect(2, multi: [])
                p.openPreview()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    try? p.previewSnapshot()?.write(to: outDir.appendingPathComponent("preview-2.png"))
                    exit(0)
                }
                return
            }
            steps[i].1()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                try? p.snapshot()?.write(to: outDir.appendingPathComponent("\(steps[i].0).png"))
                run(i + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { run(0) }
    }
}

if CommandLine.arguments.contains("--mcp") { MCPServer.run() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
