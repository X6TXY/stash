import AppKit
import Common

/// Paste Stack: while it is on, everything copied is collected in order; each press of the paste-next shortcut
/// (⌃⌘V) pastes the oldest item and removes it, so a form can be filled in one value after another.
final class PasteStack {
    private(set) var active = false
    private(set) var items: [Clip] = []
    private let store: Store
    var onChange: () -> Void = {}

    init(store: Store) {
        self.store = store
        store.onCopy = { [weak self] clip in
            guard let self, self.active else { return }
            self.items.append(clip)
            self.onChange()
        }
    }

    func toggle() {
        active.toggle()
        items = []
        onChange()
        Toast.show(active ? "Paste Stack on — copy things, then ⌃⌘V pastes them in order" : "Paste Stack off")
    }

    /// Adds clips chosen in the panel (oldest first).
    func load(_ clips: [Clip]) {
        active = true
        items = clips
        onChange()
    }

    func pasteNext() {
        guard active else { toggle(); return }
        guard !items.isEmpty else { Toast.show("Paste Stack is empty"); return }
        let next = items.removeFirst()
        store.copy(next)
        postPasteKeystroke(after: 0.05)
        onChange()
        if items.isEmpty { Toast.show("Last item of the Paste Stack pasted") }
    }
}
