<img src="docs/icon.png" width="128" alt="Stash icon">

# Stash

A clipboard history manager for the macOS menu bar. Native Swift (AppKit + SwiftUI), no third-party dependencies,
everything stays on your Mac.

![Stash panel](docs/panel.png)

[![Watch the Stash launch video](docs/launch-poster.png)](docs/launch.mp4)

▶ **[Watch the 25-second launch video](docs/launch.mp4)** — the interface in it is rendered from the app's own windows.

## What it does

- Remembers what you copy: text (with its formatting), links, images, files and hex colours — up to 500 clips.
- Opens as a strip of cards at the bottom of the screen; pick one and it is pasted into the app you were in.
- Search by typing, filter by kind, preview a clip full-size, edit text clips.
- **Pin** clips or file them into named **boards** to keep them forever.
- Select several clips and paste them as one block.
- Skips anything password managers mark as concealed; *Pause Capturing* stops recording entirely.

## Requirements

- macOS 15 or later
- Xcode or the Xcode command line tools (Swift 5.9+)

## Download

**[Download Stash (.dmg)](https://github.com/X6TXY/stash/releases/latest)** — universal, runs on Apple Silicon and Intel Macs.

1. Open the `.dmg` and drag **Stash** into **Applications**.
2. Launch it. The app is not notarized by Apple, so the first time macOS says it *"cannot be opened because Apple
   could not verify it"*. Click **Done**, then open **System Settings → Privacy & Security**, scroll down and click
   **Open Anyway** next to Stash. This is needed only once.
3. Grant the permission it asks for (see *First launch* below).

Prefer the terminal? This does the same as step 2:

```bash
xattr -dr com.apple.quarantine /Applications/Stash.app
```

## Build from source

```bash
git clone https://github.com/X6TXY/stash.git
cd stash
./Scripts/setup-signing.sh   # once, recommended — see below
./build.sh                   # produces build/Stash.app
open build/Stash.app
```

Leave the app in `build/` or copy it to `/Applications`.

### Why `setup-signing.sh`

macOS ties privacy permissions to an app's code signature. An unsigned local build gets a new signature every time it
is rebuilt, and macOS then silently forgets the permission. The script creates a self-signed certificate in a private
keychain in `.signing/` (git-ignored) and adds that keychain to your keychain search list so `codesign` can use it.
Your login keychain is not modified. macOS shows the certificate as "not trusted"; for local use that does not matter.

To undo: delete `.signing/` and run

```bash
security list-keychains -d user -s $(security list-keychains -d user | grep -v stash-signing | tr -d '"')
```

## First launch

Stash asks for **Accessibility** (System Settings → Privacy & Security → Accessibility). It needs it only to press ⌘V
for you in the previous app. Without it everything still works, but Enter just copies the clip and you paste yourself.

If the toggle is on but pasting still does not happen, remove Stash from the list with "–", add it again and relaunch
it — that means it was rebuilt without a stable signature.

## Using it

Click the menu-bar icon or press **⇧⌘V**. Right-click the icon for the menu: pause, clear history, launch at login,
settings (where the shortcut can be changed), quit.

| Key | Action |
| --- | --- |
| ← → , Home / End | Move selection |
| ↩ | Paste into the previous app |
| ⇧↩ | Paste as plain text |
| ⌘1–⌘9 | Paste the n-th clip |
| Space | Preview the clip |
| ⌘C | Copy without pasting |
| ⌘E | Edit a text clip |
| ⌘P | Pin / unpin |
| ⌘⌫ | Delete |
| ⇥ / ⇧⇥ | Next / previous filter |
| ⌘-click, ⇧← → | Select several clips; ↩ pastes them all |
| Esc | Clear selection / search, then close |

Start typing at any time to search. Double-click a card to paste it; right-click for all actions.

**Boards.** The "+" chip creates a board. Right-click a clip → *Board* to file it. Clips on a board, like pinned
clips, are never trimmed from history. Right-click a board chip to delete the board (its clips stay in history).

### Preview

Press Space on any clip:

![Preview](docs/preview.png)

## Where the data lives

`~/Library/Application Support/Stash/` — `history.json`, `boards.json` and the copied images. Nothing is uploaded.
Delete the folder to wipe everything.

## Limitations

- No sync between Macs.
- English-only interface.
- A personal project: it works for daily use but has no automated tests.

## Development

```
Sources/Common   global hotkeys, rebindable shortcuts, motion helpers, toast
Sources/Stash    clipboard store, panel, preview, editor
```

`./build.sh` builds and bundles. To check UI changes without running the app, render the panel offscreen:

```bash
"$(swift build -c release --show-bin-path)/Stash" --selftest /tmp/out   # writes PNGs with sample data
```
