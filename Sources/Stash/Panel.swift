import AppKit
import Combine
import Common
import SwiftUI

struct Filter: Hashable, Identifiable {
    let id: String
    let title: String
    let symbol: String

    static let all = Filter(id: "all", title: "All", symbol: "square.stack")
    static let pinned = Filter(id: "pinned", title: "Pinned", symbol: "pin")
    static let text = Filter(id: "text", title: "Text", symbol: "text.alignleft")
    static let links = Filter(id: "link", title: "Links", symbol: "link")
    static let images = Filter(id: "image", title: "Images", symbol: "photo")
    static let files = Filter(id: "file", title: "Files", symbol: "doc")
    static let basics = [all, pinned, text, links, images, files]

    static func board(_ name: String) -> Filter { Filter(id: "board:" + name, title: name, symbol: "rectangle.stack") }
    var boardName: String? { id.hasPrefix("board:") ? String(id.dropFirst(6)) : nil }

    func matches(_ c: Clip) -> Bool {
        if let b = boardName { return c.board == b }
        switch id {
        case "pinned": return c.pinned
        case "text": return c.kind == .text || c.kind == .color
        case "link": return c.kind == .link
        case "image": return c.kind == .image
        case "file": return c.kind == .file
        default: return true
        }
    }
}

final class PanelModel: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { selection = 0 } } }
    @Published var filter: Filter = .all { didSet { if filter != oldValue { selection = 0 } } }
    @Published var selection = 0
    /// Extra clips picked with ⌘-click / ⇧-arrows; pasted together.
    @Published var multi: Set<UUID> = []
    @Published var showToken = 0
    /// Search narrowing: source app name and age in days (0 = any time).
    @Published var app: String? { didSet { if app != oldValue { selection = 0 } } }
    @Published var days = 0 { didSet { if days != oldValue { selection = 0 } } }

    var onPaste: (Clip, Bool) -> Void = { _, _ in }
    var onEdit: (Clip) -> Void = { _ in }
    var onNewBoard: (Clip?) -> Void = { _ in }
    var onDelete: (Clip) -> Void = { _ in }
    var onIgnore: (Clip) -> Void = { _ in }

    static let periods: [(days: Int, title: String)] = [(0, "Any Time"), (1, "Today"), (7, "Last 7 Days"), (30, "Last 30 Days"), (365, "Last Year")]

    /// Source apps, most frequent first.
    func apps(in store: Store) -> [String] {
        var count: [String: Int] = [:]
        for c in store.clips { if let a = c.appName { count[a, default: 0] += 1 } }
        return count.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(20).map(\.key)
    }

    func filters(in store: Store) -> [Filter] { Filter.basics + store.boards.map(Filter.board) }

    func items(in store: Store) -> [Clip] {
        let cutoff: Date? = days == 0 ? nil : (days == 1 ? Calendar.current.startOfDay(for: Date())
                                                       : Date().addingTimeInterval(-Double(days) * 86_400))
        return store.clips.filter { c in
            guard filter.matches(c) else { return false }
            if let app, c.appName != app { return false }
            if let cutoff, c.date < cutoff { return false }
            guard !query.isEmpty else { return true }
            let hay = [c.text, c.appName, c.board, c.files?.joined(separator: " ")].compactMap { $0 }.joined(separator: " ")
            return hay.localizedCaseInsensitiveContains(query)
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct KeyHint: View {
    let key: String
    let label: String
    var body: some View {
        HStack(spacing: 4) {
            Text(key).font(.system(size: 10, weight: .semibold, design: .rounded))
                .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 17)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            Text(tr(label)).font(.system(size: 11))
        }
        .foregroundStyle(.secondary)
    }
}

struct Chip: View {
    let filter: Filter
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: filter.symbol).font(.system(size: 10.5, weight: .semibold))
                Text(tr(filter.title)).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .padding(.horizontal, 10).frame(height: 26)
            .foregroundStyle(selected ? Color.white : .primary)
            .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary.opacity(hovered ? 1 : 0.6)),
                        in: Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovered = $0 }
        .animation(.hover, value: hovered)
    }
}

struct PanelView: View {
    @ObservedObject var store: Store
    @ObservedObject var model: PanelModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        let items = model.items(in: store)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    TextField("Search clipboard", text: $model.query)
                        .textFieldStyle(.plain).font(.system(size: 13))
                        .focused($searchFocused)
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }.buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 10).frame(width: 230, height: 28)
                .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                Menu {
                    Picker("Date", selection: $model.days) {
                        ForEach(PanelModel.periods, id: \.days) { Text($0.title).tag($0.days) }
                    }
                    .pickerStyle(.inline)
                    Picker("App", selection: $model.app) {
                        Text("All Apps").tag(String?.none)
                        ForEach(model.apps(in: store), id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    let active = model.app != nil || model.days != 0
                    HStack(spacing: 4) {
                        Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        if active {
                            Text([model.app, PanelModel.periods.first { $0.days == model.days && $0.days != 0 }?.title]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                        }
                    }
                    .foregroundStyle(active ? Color.accentColor : .secondary)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Filter by app and date")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.filters(in: store)) { f in
                            Chip(filter: f, selected: model.filter == f) { model.filter = f }
                                .contextMenu {
                                    if let b = f.boardName {
                                        Button("Delete Board “\(b)”", role: .destructive) {
                                            if model.filter == f { model.filter = .all }
                                            store.removeBoard(b)
                                        }
                                    }
                                }
                        }
                        Button { model.onNewBoard(nil) } label: {
                            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                                .frame(width: 26, height: 26).background(.quaternary.opacity(0.6), in: Circle())
                        }
                        .buttonStyle(PressStyle()).help("New board")
                    }
                }

                Spacer(minLength: 8)
                HStack(spacing: 12) {
                    if model.multi.isEmpty {
                        KeyHint(key: "↩", label: "Paste")
                        KeyHint(key: "␣", label: "Preview")
                        KeyHint(key: "⌘E", label: "Edit")
                        KeyHint(key: "⌘P", label: "Pin")
                    } else {
                        Text("\(model.multi.count) selected").font(.system(size: 11, weight: .semibold))
                        KeyHint(key: "↩", label: "Paste all")
                        KeyHint(key: "esc", label: "Clear")
                    }
                }
                .fixedSize()
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 4)

            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: store.clips.isEmpty ? "clipboard" : "magnifyingglass")
                        .font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
                    Text(store.clips.isEmpty ? "Copy something — it will show up here" : "Nothing here")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, clip in
                                CardView(clip: clip, store: store, index: index, selected: index == model.selection,
                                         checked: model.multi.contains(clip.id))
                                    .id(clip.id)
                                    .onTapGesture(count: 2) { model.onPaste(clip, false) }
                                    .onTapGesture {
                                        if NSEvent.modifierFlags.contains(.command) {
                                            model.multi.formSymmetricDifference([clip.id])
                                        } else {
                                            model.selection = index
                                        }
                                    }
                                    .contextMenu { menu(for: clip) }
                                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                            }
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                    }
                    // Keyboard navigation happens constantly: follow the selection instantly, no easing.
                    .onChange(of: model.selection) { _, new in
                        guard items.indices.contains(new) else { return }
                        proxy.scrollTo(items[new].id, anchor: .center)
                    }
                    .onChange(of: model.showToken) { _, _ in
                        if let first = items.first { proxy.scrollTo(first.id, anchor: .leading) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .onChange(of: model.showToken) { _, _ in searchFocused = true }
        .onAppear { searchFocused = true }
    }

    @ViewBuilder private func menu(for clip: Clip) -> some View {
        Button("Paste") { model.onPaste(clip, false) }
        Button("Paste as Plain Text") { model.onPaste(clip, true) }
        Button("Copy") { store.copy(clip) }
        if clip.kind != .image && clip.kind != .file { Button("Edit…") { model.onEdit(clip) } }
        Divider()
        Button(clip.pinned ? "Unpin" : "Pin") { store.togglePin(clip) }
        Menu("Board") {
            Button("None") { store.setBoard(nil, for: clip) }
            ForEach(store.boards, id: \.self) { b in
                Button((clip.board == b ? "✓ " : "") + b) { store.setBoard(b, for: clip) }
            }
            Divider()
            Button("New Board…") { model.onNewBoard(clip) }
        }
        Divider()
        if let app = clip.appName, clip.bundleID != nil {
            Button("Never Save from \(app)") { model.onIgnore(clip) }
        }
        Button("Delete", role: .destructive) { model.onDelete(clip) }
    }
}

struct CardView: View {
    let clip: Clip
    let store: Store
    let index: Int
    let selected: Bool
    let checked: Bool
    @State private var hovered = false

    private var tint: Color {
        switch clip.kind {
        case .text: return Color(red: 0.27, green: 0.47, blue: 0.96)
        case .link: return Color(red: 0.08, green: 0.62, blue: 0.64)
        case .image: return Color(red: 0.86, green: 0.30, blue: 0.54)
        case .file: return Color(red: 0.94, green: 0.55, blue: 0.14)
        case .color: return Color(nsColor: NSColor(hex: clip.text ?? "") ?? .gray)
        }
    }

    private var title: String {
        switch clip.kind {
        case .text: return "Text"
        case .link: return "Link"
        case .image: return "Image"
        case .file: return (clip.files?.count ?? 1) > 1 ? "Files" : "File"
        case .color: return "Color"
        }
    }

    private var footer: String {
        switch clip.kind {
        case .text, .link:
            return "\(clip.text?.count ?? 0) " + tr("characters") + (clip.rtf != nil || clip.html != nil ? " · " + tr("rich") : "")
        case .image: return clip.text ?? ""
        case .file: let n = clip.files?.count ?? 0; return n == 1 ? tr("1 file") : "\(n) " + tr("files")
        case .color: return clip.text?.uppercased() ?? ""
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(tr(title)).font(.system(size: 13, weight: .semibold))
                        if clip.pinned { Image(systemName: "pin.fill").font(.system(size: 9)) }
                    }
                    Text(clip.date, format: .relative(presentation: .named))
                        .font(.system(size: 10)).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let icon = appIcon {
                    Image(nsImage: icon).resizable().frame(width: 28, height: 28)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(LinearGradient(colors: [tint, tint.opacity(0.82)], startPoint: .top, endPoint: .bottom))

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()

            HStack(spacing: 6) {
                Text(footer).lineLimit(1)
                if let b = clip.board {
                    Text(b).lineLimit(1).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                Spacer(minLength: 0)
                if index < 9 { Text("⌘\(index + 1)").font(.system(size: 10, weight: .medium, design: .rounded)) }
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)
            .padding(.horizontal, 10).frame(height: 24)
        }
        .frame(width: 232, height: 232)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 1))
        // Selection ring sits outside the card with a gap. It tracks the keyboard exactly: no animation.
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: 3).padding(-5).opacity(selected ? 1 : 0))
        .overlay(alignment: .topLeading) {
            if checked {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20))
                    .symbolRenderingMode(.palette).foregroundStyle(.white, Color.accentColor)
                    .offset(x: -7, y: -7)
            }
        }
        .shadow(color: .black.opacity(hovered || selected ? 0.28 : 0.16), radius: hovered || selected ? 10 : 5, y: 3)
        .onHover { hovered = $0 }
        .animation(.hover, value: hovered)
    }

    @ViewBuilder private var content: some View {
        switch clip.kind {
        case .text:
            Text(String((clip.text ?? "").prefix(600)))
                .font(.system(size: 12)).lineSpacing(1.5).lineLimit(10).padding(11)
        case .link:
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let icon = store.linkIconImage(clip) {
                        Image(nsImage: icon).resizable().scaledToFit().padding(6)
                    } else {
                        Image(systemName: "link").font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
                    }
                }
                .frame(width: 36, height: 36).background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                if let title = clip.linkTitle, !title.isEmpty {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(3)
                    Text(URL(string: clip.text ?? "")?.host ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(URL(string: clip.text ?? "")?.host ?? "").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(clip.text ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(4)
                }
            }.padding(11)
        case .image:
            if let img = store.thumbnail(clip) {
                Image(nsImage: img).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.05))
            }
        case .file:
            VStack(alignment: .leading, spacing: 6) {
                if let first = clip.files?.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first)).resizable().frame(width: 52, height: 52)
                }
                ForEach((clip.files ?? []).prefix(4), id: \.self) { path in
                    Text((path as NSString).lastPathComponent).font(.system(size: 12)).lineLimit(1)
                }
            }.padding(11)
        case .color:
            tint.overlay(Text(clip.text?.uppercased() ?? "").font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(.white).shadow(radius: 2))
        }
    }

    private var appIcon: NSImage? {
        guard let id = clip.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

extension NSColor {
    convenience init?(hex: String) {
        let s = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Preview

struct PreviewView: View {
    let clip: Clip
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(clip.appName ?? "Unknown app").font(.system(size: 12, weight: .semibold))
                Text(clip.date, format: .dateTime.day().month().hour().minute()).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                KeyHint(key: "␣", label: "Close")
            }
            .padding(.horizontal, 16).frame(height: 38)
            Divider()
            Group {
                switch clip.kind {
                case .text, .link:
                    ScrollView {
                        Text(String((clip.text ?? "").prefix(20000)))
                            .font(.system(size: 13, design: clip.kind == .link ? .default : .monospaced))
                            .lineSpacing(2)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                case .image:
                    if let url = store.imageURL(clip), let img = NSImage(contentsOf: url) {
                        Image(nsImage: img).resizable().scaledToFit().padding(12)
                    }
                case .file:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(clip.files ?? [], id: \.self) { path in
                                HStack {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 28, height: 28)
                                    Text(path).font(.system(size: 12)).lineLimit(2)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }
                case .color:
                    Color(nsColor: NSColor(hex: clip.text ?? "") ?? .gray)
                        .overlay(Text(clip.text?.uppercased() ?? "").font(.system(size: 34, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white).shadow(radius: 3))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
    }
}

// MARK: - Edit window

struct EditView: View {
    @State var text: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            TextEditor(text: $text)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack {
                Text("⌘↩ to save").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Save") { onSave(text) }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(minWidth: 520, minHeight: 320)
    }
}

// MARK: - Panel window

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class PanelController: NSObject, NSWindowDelegate {
    private let store: Store
    private let model = PanelModel()
    private let panel: KeyPanel
    private let preview: NSPanel
    private let height: CGFloat = 322
    private let inset: CGFloat = 10
    private var previousApp: NSRunningApplication?
    private var monitor: Any?
    private var keepOpen = false
    private var editor: NSWindow?
    private var bag: Set<AnyCancellable> = []

    init(store: Store) {
        self.store = store
        panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        preview = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 440), styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        super.init()
        for p in [panel, preview] {
            p.level = .popUpMenu
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.animationBehavior = .none
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        }
        panel.contentView = NSHostingView(rootView: PanelView(store: store, model: model))
        panel.delegate = self
        model.onPaste = { [weak self] clip, plain in self?.paste(clip, plain: plain) }
        model.onEdit = { [weak self] clip in self?.edit(clip) }
        model.onNewBoard = { [weak self] clip in self?.newBoard(for: clip) }
        model.onDelete = { [weak self] clip in self?.delete(clip) }
        model.onIgnore = { [weak self] clip in
            guard let self, let id = clip.bundleID else { return }
            self.store.ignore(bundleID: id)
            Toast.show("Copies from \(clip.appName ?? id) won’t be saved")
        }
        // Keep the preview in sync with the selection (also when it changes by click).
        model.$selection.merge(with: model.$showToken).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPreview() }.store(in: &bag)
        store.$clips.receive(on: RunLoop.main).sink { [weak self] _ in self?.refreshPreview() }.store(in: &bag)
    }

    var isVisible: Bool { panel.isVisible }

    // Self-test hooks.
    func snapshot() -> Data? { panel.contentView?.snapshotPNG() }
    func openPreview() { if !preview.isVisible { togglePreview() } }
    func previewSnapshot() -> Data? { preview.contentView?.snapshotPNG() }
    func debugQuery(_ q: String) { model.query = q }
    func debugFilter(_ index: Int) {
        let all = model.filters(in: store)
        if all.indices.contains(index) { model.filter = all[index] }
    }
    func closePreview() { preview.orderOut(nil) }
    /// Fixed panel width for reproducible renders (nil = full screen width).
    var demoWidth: CGFloat?

    func debugSelect(_ index: Int, multi: [Int]) {
        let items = model.items(in: store)
        model.selection = index
        model.multi = Set(multi.compactMap { items.indices.contains($0) ? items[$0].id : nil })
    }

    /// Clicking the menu bar icon while the panel is open first closes it (it loses key); don't reopen it on that click.
    private var lastHide = Date.distantPast

    func toggle() {
        if isVisible { hide() } else if Date().timeIntervalSince(lastHide) > 0.3 { show() }
    }

    /// Opened by a hotkey, many times a day: it appears instantly, with no entrance animation.
    func show() {
        previousApp = NSWorkspace.shared.frontmostApplication
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!
        let f = screen.frame
        model.query = ""
        model.filter = .all
        model.selection = 0
        model.multi = []
        model.showToken += 1
        panel.setFrame(NSRect(x: f.minX + inset, y: f.minY + inset, width: demoWidth ?? (f.width - inset * 2), height: height), display: true)
        panel.makeKeyAndOrderFront(nil)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self, self.panel.isKeyWindow else { return e }
                return self.handle(e) ? nil : e
            }
        }
    }

    func hide() {
        if panel.isVisible { lastHide = Date() }
        preview.orderOut(nil)
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if !keepOpen && demoWidth == nil { hide() }
    }

    // MARK: Preview

    private var currentClip: Clip? {
        let items = model.items(in: store)
        return items.indices.contains(model.selection) ? items[model.selection] : nil
    }

    private func togglePreview() {
        if preview.isVisible { preview.orderOut(nil); return }
        guard currentClip != nil else { return }
        let pf = panel.frame
        let size = preview.frame.size
        preview.setFrameOrigin(NSPoint(x: pf.midX - size.width / 2, y: pf.maxY + 14))
        preview.orderFront(nil)
        refreshPreview(force: true)
    }

    private func refreshPreview(force: Bool = false) {
        guard preview.isVisible || force else { return }
        guard let clip = currentClip else { preview.orderOut(nil); return }
        preview.contentView = NSHostingView(rootView: PreviewView(clip: clip, store: store))
    }

    // MARK: Actions

    private func delete(_ clip: Clip) {
        let count = model.items(in: store).count
        // Neighbours close the gap instead of jumping; Reduce Motion gets a plain cut.
        if Motion.reduced { store.delete(clip) } else { withAnimation(.easeOutExpo(0.25)) { store.delete(clip) } }
        model.multi.remove(clip.id)
        model.selection = min(model.selection, max(0, count - 2))
    }

    private func edit(_ clip: Clip) {
        guard clip.kind != .image, clip.kind != .file else { return }
        hide()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 360),
                         styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Edit Clip"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: EditView(text: clip.text ?? "", onSave: { [weak self, weak w] text in
            self?.store.update(clip, text: text)
            w?.close()
        }, onCancel: { [weak w] in w?.close() }))
        w.center()
        editor = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private func newBoard(for clip: Clip?) {
        keepOpen = true
        defer {
            keepOpen = false
            panel.makeKeyAndOrderFront(nil)
        }
        let alert = NSAlert()
        alert.messageText = "New Board"
        alert.informativeText = "Boards keep clips forever, grouped by topic."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.window.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        store.addBoard(name)
        if let clip { store.setBoard(name, for: clip) }
    }

    // MARK: Keys

    private func handle(_ e: NSEvent) -> Bool {
        let items = model.items(in: store)
        let cmd = e.modifierFlags.contains(.command)
        let shift = e.modifierFlags.contains(.shift)
        let current = currentClip
        let digits: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8]

        func move(to new: Int) {
            let clamped = min(max(0, new), max(0, items.count - 1))
            if shift, let c = current, items.indices.contains(clamped) {
                model.multi.insert(c.id)
                model.multi.insert(items[clamped].id)
            } else if !shift {
                model.multi = []
            }
            model.selection = clamped
        }

        switch e.keyCode {
        case 53: // esc
            if preview.isVisible { preview.orderOut(nil) }
            else if !model.multi.isEmpty { model.multi = [] }
            else if model.query.isEmpty { hide() }
            else { model.query = "" }
            return true
        case 49 where model.query.isEmpty: // space
            togglePreview()
            return true
        case 123: move(to: model.selection - 1); return true
        case 124: move(to: model.selection + 1); return true
        case 115: move(to: 0); return true // home
        case 119: move(to: items.count - 1); return true // end
        case 36, 76: // return
            if !model.multi.isEmpty {
                pasteMany(items.filter { model.multi.contains($0.id) })
            } else if let c = current {
                paste(c, plain: shift)
            }
            return true
        case 48: // tab
            let all = model.filters(in: store)
            let i = all.firstIndex(of: model.filter) ?? 0
            model.filter = all[(i + (shift ? all.count - 1 : 1)) % all.count]
            return true
        case 51 where cmd: // cmd+delete
            if let c = current { delete(c) }
            return true
        case 35 where cmd: // cmd+P
            if let c = current { store.togglePin(c) }
            return true
        case 14 where cmd: // cmd+E
            if let c = current { edit(c) }
            return true
        case 8 where cmd: // cmd+C
            if let c = current { store.copy(c); hide() }
            return true
        default:
            if cmd, let i = digits[e.keyCode], items.indices.contains(i) {
                paste(items[i])
                return true
            }
            return false
        }
    }

    private func paste(_ clip: Clip, plain: Bool = false) {
        store.copy(clip, plainText: plain)
        sendPaste()
    }

    /// Pastes several clips as one block, oldest first.
    private func pasteMany(_ clips: [Clip]) {
        store.copyCombined(clips.reversed())
        sendPaste()
    }

    private func sendPaste() {
        hide()
        previousApp?.activate()
        postPasteKeystroke(after: 0.15)
    }
}

/// Presses ⌘V in the frontmost app. Needs Accessibility; without it the clip is only on the clipboard.
func postPasteKeystroke(after delay: TimeInterval) {
    guard AXIsProcessTrusted() else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let ev = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: down)
            ev?.flags = .maskCommand
            ev?.post(tap: .cghidEventTap)
        }
    }
}
