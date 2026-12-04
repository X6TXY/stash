<img src="docs/icon.png" width="128" alt="Stash icon">

# Stash

A clipboard history manager for the macOS menu bar. Native Swift (AppKit + SwiftUI), no third-party dependencies,
everything stays on your Mac.

![Stash panel](docs/panel.png)

[![Watch the Stash launch video](docs/launch-poster.png)](docs/launch.mp4)

▶ **[Watch the 25-second launch video](docs/launch.mp4)** — the interface in it is rendered from the app's own windows.

## What it does

- Remembers what you copy: text (with its formatting), links, images, files and hex colours — with no limit by default
  (*Keep History* in the menu can drop clips after a day, a week, a month or a year).
- Opens as a strip of cards at the bottom of the screen; pick one and it is pasted into the app you were in.
- Search by typing, filter by kind, by the app you copied from and by date, preview a clip full-size, edit text clips.
- **Pin** clips or file them into named **boards** to keep them forever.
- Select several clips and paste them as one block.
- Skips anything password managers mark as concealed, and never saves copies from apps you exclude (1Password,
  Bitwarden, Keychain Access and Passwords are excluded out of the box). *Pause Capturing* stops recording entirely.
- Lets AI tools such as Claude Code read your history over MCP, only after you switch it on.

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

**Filter by app and date.** The funnel button next to the search field narrows the cards to one app (most-used first)
and/or a period: today, the last 7 or 30 days, the last year.

**Never save from an app.** Right-click a clip → *Never Save from …*. The list is in the menu under *Never Save From*;
click an app there to start saving its copies again.

**Boards.** The "+" chip creates a board. Right-click a clip → *Board* to file it. Clips on a board, like pinned
clips, are never trimmed from history. Right-click a board chip to delete the board (its clips stay in history).

### Preview

Press Space on any clip:

![Preview](docs/preview.png)

### Clipboard history for AI tools (MCP)

Stash includes a [Model Context Protocol](https://modelcontextprotocol.io) server, so Claude Code, Claude Desktop,
Cursor and other MCP clients can search what you copied ("find the API URL I copied yesterday").

1. Right-click the menu-bar icon → **Share History with AI Tools (MCP)**. While it is off, the server refuses every request.
2. Right-click → **Copy MCP Setup Command** and run it in a terminal. For Claude Code it is:

   ```sh
   claude mcp add stash -- "/Applications/Stash.app/Contents/MacOS/Stash" --mcp
   ```

   Other clients take the same command and the `--mcp` argument in their MCP settings.

Tools it offers: `recent_clips`, `search_clips` (text, app, last N days), `get_clip`, `list_pinboards`,
`copy_to_clipboard`. It reads only text, links, colours and file paths — images are listed by size, never sent.
It runs on your Mac and talks to the client over stdin/stdout; nothing goes over the network on its own.

### Paste Stack

⌃⌘C turns the Paste Stack on. Everything you copy is then collected in order (the count shows next to the menu-bar
icon); each ⌃⌘V pastes the next item. Handy for filling a form field by field. ⌃⌘C again turns it off.

### Link previews

Copied links show the page title and icon (macOS LinkPresentation). Stash fetches the page for that; turn it off with
*Load Link Previews* in the menu.

### Updates

*Check for Updates…* asks GitHub for the latest release once a day and offers the release page when there is one.

## Where the data lives

`~/Library/Application Support/Stash/` — `history.json`, `boards.json` and the copied images. Nothing is uploaded.
Delete the folder to wipe everything.

## Limitations

- No sync between Macs or with iPhone (that needs iCloud entitlements from a paid Apple developer account), no shared
  team pinboards, no AI suggestions of what to paste next.
- English and Russian interface (follows the system language).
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
