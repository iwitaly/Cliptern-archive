# Maccy Extended v3.1.0

A local clipboard manager for macOS 14 and later, built on [Maccy](https://github.com/p0deje/Maccy). Browse your history on a shelf across the bottom of the active display. Each card shows a preview and the source app when available.

## Get started

1. Open `~/Downloads/MaccyExtended/Maccy Extended.app` once. It stays in the menu bar. Enable **Launch at login** in **Settings → General** to start it automatically.
2. Copy a few items. Put the cursor where you want to paste and press **⌘⇧V**. If another app uses this shortcut, change it there or set a different shortcut in **Settings → General**.
3. Select a card and press **Return**. By default, **Shift-Return** pastes plain text.

If the clip is copied but the destination stays empty, press **⌘V** to paste manually. To enable automatic paste, open the shelf from the destination app and choose **Enable auto-paste…**. On macOS 27.3 or later, check **System Settings → Privacy & Security → System & App Protection Override** and allow Maccy Extended to control only the destination apps you trust. On earlier versions, check **Privacy & Security → Accessibility**.

## Shelf shortcuts

| Shortcut | Action |
| --- | --- |
| **⌘⇧V** | Open or close the shelf |
| **← / →** or **↑ / ↓** | Move to the previous or next clip |
| **⌘↑ / ⌘↓** | Jump to the first or last clip |
| **Shift + arrow** or **Shift-click** | Extend or shrink a range |
| **⌘-click** | Select individual cards or remove them from a group |
| **Space** | Toggle a large preview |
| **⌘F** or start typing | Search history |
| **Return** | Paste the selection in the default format |
| **Shift-Return** | Paste the selection in the other format |
| **Double-click** | Paste one card. Hold **Shift** to switch formats |
| **⌘1…9** | Paste a numbered card directly. Hold **Shift** to switch formats |
| **⌘C** or **⌥Return** | Copy the selection with its original formatting |
| **⌘⇧C** | Start a temporary Paste Queue with at least two selected clips |
| **⌘V** in the destination app | Paste the next clip in the queue |
| **⌘N** | Create a text clip |
| **⌘E** | Edit the selected text clip |
| **⌘R** | Rename the selected clip |
| **⌘⇧N** | Create a pinboard |
| **Esc** | Dismiss the preview, clear the search or close the shelf |

Use the trackpad or mouse wheel to scroll. Drag the top edge to resize the shelf. Filter clips by type, source app or time period. Create named, color-coded pinboards to organize clips you reuse. Right-click a card for its available actions.

## Pasting multiple clips

The numbers on selected cards show their paste order, starting with the first card you chose.

- **Paste together.** Press **Return** to paste the group in one step. In **Settings → General → Join text clips**, choose a new line (default), a space or a comma followed by a space. Support for multiple images, files and mixed selections depends on the receiving app.
- **Paste one at a time.** Select at least two clips and press **⌘⇧C**. Move between fields and press **⌘V** once in each. The queue stops when you copy something else or after five minutes of inactivity.

Paste Queue needs **System Settings → Privacy & Security → Input Monitoring** to detect **⌘V** in other apps. You can still paste the whole group with **Return** without enabling Input Monitoring.

In **Settings → General → Paste format**, choose **Original** (default) or **Plain text**. Holding **Shift** reverses that choice for one paste. The explicit **Paste** and **Paste as Plain Text** menu actions always use the original and plain formats respectively.

## Settings

Press **⌘,** while the shelf is open or choose **Settings…** from the shelf menu.

- **General** controls launch at login, shortcuts, search, paste format and the separator between clips.
- **Appearance** offers **System** (default), **Light** and **Dark** themes. Adjust the card width, shelf height and menu bar icon here. The shelf follows the active window when opened with the keyboard. A menu bar click opens it on the display you clicked.
- **History** lets you choose which types to save, how to sort clips and whether pinned items come first or last.
- **Privacy** lets you pause recording, exclude sensitive content and clear unpinned history or all clips and pinboards. Both manual clear actions ask for confirmation.

## History and privacy

- Under **Settings → History**, the defaults are **999 unpinned clips** and **No time limit**. You can also set clips to expire **7**, **30** or **90 days** after you last copied them. Shortening the retention period can permanently delete older clips. Pinned clips are exempt from both limits.
- **Settings → Privacy → Ignore passwords** is on by default. It skips copies identified as coming from supported password managers, including Apple Passwords and 1Password. It cannot recognize a password copied as ordinary text from another app. Clips marked as concealed are always excluded, even when this option is off.
- History and preferences are stored locally and separately from the original Maccy.

## Build or update locally

Install Xcode and create an **Apple Development** certificate in Xcode if you don't have one. From the repository root, check which certificate the installer will use. This check doesn't sign, build or launch anything.

```sh
./build-local.sh --check-signing
```

For the first signed build, the installer can select a single valid Apple Development certificate automatically. If you have several, run `security find-identity -v -p codesigning` and put the **40-character fingerprint** of the one you want in `~/Downloads/MaccyExtended/Signing.local`. This local file is ignored by Git. Keep your private key in Keychain.

To build and install, run the following command.

```sh
./build-local.sh
```

The script updates `~/Downloads/MaccyExtended/Maccy Extended.app` in place, launches it and checks that exactly one instance is running from that path. Use this script for updates. The first switch from ad hoc signing may prompt you to grant paste access again.

Later builds reuse the installed app's signing certificate. Before quitting the running app, the installer verifies that the update satisfies the previous version's [designated requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). If the certificate is missing, the installer stops without falling back to ad hoc signing. To try a renewed certificate, run `MACCY_SIGNING_IDENTITY=<fingerprint> ./build-local.sh` with its actual fingerprint. The update must still pass the same verification.

Run the isolated shortcut and formatting tests without starting the app.

```sh
swiftc Maccy/ShelfCommands.swift Tests/ShelfCommandsTests.swift -o /tmp/test-shelf
/tmp/test-shelf
```

## License

[MIT](./LICENSE). Based on [Maccy](https://github.com/p0deje/Maccy).
